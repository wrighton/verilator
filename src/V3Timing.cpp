// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Prepare AST for timing features
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
// TimingSuspendableVisitor does not perform any AST transformations.
// Instead it propagates two types of flags:
// - flag "suspendable": (for detecting what will need to become a coroutine)
//     The visitor locates all C++ functions and processes that contain timing controls,
//     and marks them as suspendable. If a process calls a suspendable function,
//     then it is also marked as suspendable. If a function calls or overrides
//     a suspendable function, it is also marked as suspendable.
//     TimingSuspendableVisitor creates a dependency graph to propagate this property.
// - flag "needs process": (for detecting what needs a VlProcess argument in signature)
//   The visitor distinguishes 4 types of nodes:
//     - T_ALLOCS_PROC: nodes that can allocate VlProcess (forks, always, initial etc.),
//     - T_FORCES_PROC: nodes that make it necessary for the previous type to allocate VlProcess
//       (like process::self which then wraps it, allowing use inside Verilog).
//     - T_NEEDS_PROC: nodes that should obtain VlProcess if it will be allocated
//       (all of the previous type + timing controls, so they could update process state),
//     - T_HAS_PROC: nodes that are going to be emitted with a VlProcess argument.
//   T_FORCES_PROC and T_NEEDS_PROC are propagated upwards up to the nodes of type T_ALLOCS_PROC,
//   this is to detect which processes have to allocate VlProcess. Then nodes of these processes
//   get marked as T_HAS_PROC and the flag is propagated downwards through nodes
//   type T_NEEDS_PROC. Using only nodes type T_NEEDS_PROC assures the flags are only propagated
//   through paths leading to nodes that actually use VlProcess.
//
// TimingControlVisitor is the one that actually performs transformations:
// - keep combinational coroutines scheduler-activated and guard them against reentry
// - for each intra-assignment timing control:
//     - if it's a continuous assignment, transform it into an always
//     - introduce an intermediate variable
//     - write the original RHS to the intermediate variable before the timing control
//     - write the intermediate variable to the original LHS after the timing control
// - for each '->>' event trigger with a timing control:
//     - put the control and the trigger in a fork..join_none, as for an NBA
// - for each delay:
//     - scale it according to the module's timescale
//     - replace it with a CAwait statement waiting on the global delay scheduler (with the
//       specified delay value)
//       - if there is no global delay scheduler (see verilated_timing.{h,cpp}), create it
// - for each event control:
//     - if there is no corresponding trigger scheduler (see verilated_timing.{h,cpp}), create it
//     - replace with a CAwait statement waiting on the corresponding trigger scheduler
//     - if a trigger scheduler cannot be used (e.g. in a class), a wait only on an event variable
//       whose storage outlives the wait, not through a handle and without 'iff', becomes a CAwait
//       on the event's wait list in the dynamic trigger scheduler, resumed after the event fires;
//       a wait on a wait queue of std::mailbox becomes a CAwait for its turn on the queue's wait
//       list; other waits evaluate their trigger on every trigger evaluation
//     - a wait only on a clocking block event of a virtual interface, or on an event of a class
//       object, never assigned another event, through a chain of up to 16 class and virtual
//       interface handle variables, or elements of dynamic, queue or fixed arrays of them
//       selected by indices reading integral variables of tasks, functions or classes, whose
//       every write is in a statement a notification can follow, as a blocking assignment
//       ("tracked handles", see TimingHandleVisitor), with an 'iff' without effects if any, still
//       evaluates its trigger, but only at the trigger evaluations after the event fires or a
//       tracked handle is written: while the handles are set, it awaits the event's wait list
//       instead of every trigger evaluation, and each write of a tracked handle notifies the
//       dynamic trigger scheduler (an assignment of a variable as a whole with a pure value only
//       if it changed it). No wait is listed this way if evaluating a trigger may start or end a
//       process, fire an event, or call a DPI import not declared pure, or if the design has user
//       C++ code ('$c' not declared pure, '`systemc_*') or DPI export tasks that may suspend at a
//       timing control. In a model with a wait listed this way, or with a 'wait fork', which
//       awaits trigger evaluation on the wait list of the fork-done event of its process, the
//       waits awaiting trigger evaluation are ordered among the listed ones (evaluationKeyed).
// - for each initial in a program (always suspendable):
//     - start it with a CAwait moving it to the Reactive region of the delay scheduler
// - for each wait(cond) statement:
//     - replace it with a loop like: while (!cond) @(<vars from cond>)
// - for each fork:
//     - if it's not a fork..join_none:
//         - create a join sync variable
//         - create statements that sync the main process with its children
//
// MailboxWaitVisitor, which runs earlier, before calls of functions become calls of C++
// functions, chooses how std::mailbox waits: on the wait queues of the mailbox, unless the
// condition of a wait or the expression of an event control, outside the std package, may
// change a mailbox or a semaphore, or kill a process, which may resume another one, or the
// design references a variable of the std package, such as a member of a mailbox, or has a
// program, whose threads resume in the Reactive region. Such a
// condition could change a mailbox while the triggers are evaluated, and a member changed
// directly does not wake the waiters, which would then resume otherwise than if they tested
// their conditions, so they then do (see verilated_std.sv and VlWaitQueue). The conditions,
// and the subroutines they may call, are scanned for what may do that (see
// MailboxWaitVisitor::mayChange), such as a construction or a copy of an object, a call of a
// virtual method reaching every method of its name. Each subroutine is scanned at most once,
// so the expected work of the choice is linear in the size of the design.
//
// See the internals documentation docs/internals.rst for more details.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Timing.h"

#include "V3CallTargets.h"
#include "V3Const.h"
#include "V3EmitV.h"
#include "V3File.h"
#include "V3Global.h"
#include "V3Graph.h"
#include "V3LinkLValue.h"
#include "V3MemberMap.h"
#include "V3SenExprBuilder.h"
#include "V3SenTree.h"
#include "V3SharedTmps.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"

#include <limits>
#include <queue>
#include <unordered_map>
#include <unordered_set>

VL_DEFINE_DEBUG_FUNCTIONS;

// ######################################################################

enum NodeFlag : uint8_t {
    T_SUSPENDEE = 1 << 0,  // Suspendable (due to dependence on another suspendable)
    T_SUSPENDER = 1 << 1,  // Suspendable due to a timing control (own or in a callee)
    T_ALLOCS_PROC = 1 << 2,  // Can allocate VlProcess
    T_FORCES_PROC = 1 << 3,  // Forces VlProcess allocation
    T_NEEDS_PROC = 1 << 4,  // Needs access to VlProcess if it's allocated
    T_HAS_PROC = 1 << 5,  // Has VlProcess argument in the signature
    T_NBA_UPDATE = 1 << 6,  // Fork branch of a pending NBA update, which is not a subprocess
    T_DPI_CALL = 1 << 7,  // Calls a context DPI imported task, directly or indirectly
};

enum ForkType : uint8_t {
    F_NONE = 0,  // Not under a fork
    F_MIGHT_SUSPEND = 1 << 0,  // Fork might suspend the execution of current process
    F_MIGHT_NEED_PROC = 1 << 1,  // Fork might need a process (any fork really)
};

enum PropagationType : uint8_t {
    P_CALL = 1,  // Propagation through call to a function/task/method
    P_FORK = 2,  // Propagation due to fork's behavior
    P_SIGNATURE = 3,  // Propagation required to maintain C++ function's signature requirements
};

// Add timing flag to a node
static void addFlags(AstNode* const nodep, uint8_t flags) { nodep->user2Or(flags); }
// Check if a node has ALL of the expected flags set
static bool hasFlags(AstNode* const nodep, uint8_t flags) { return !(~nodep->user2() & flags); }
// Whether calling the function may suspend the caller: the functions TimingControlVisitor makes
// coroutines. Shared by the analysis of handle writes and the notifications after them, which
// must agree, as a write the analysis takes as complete when the call returns is notified then.
static bool callSuspends(AstCFunc* const funcp) { return hasFlags(funcp, T_SUSPENDEE); }

static AstDeferredAssertFlush* takeDeferredAssertFlush(AstNode* nodep) {
    AstDeferredAssertFlush* const flushp = VN_CAST(nodep, DeferredAssertFlush);
    return flushp ? flushp->unlinkFrBack() : nullptr;
}

// ######################################################################
//  Detect nodes affected by timing and/or requiring a process

class TimingSuspendableVisitor final : public VNVisitor {
    // TYPES
    // Vertex of a dependency graph of suspendable nodes, e.g. if a node (process or task) is
    // suspendable, all its dependents should also be suspendable
    class DepVtx VL_NOT_FINAL : public V3GraphVertex {
        VL_RTTI_IMPL(DepVtx, V3GraphVertex)
        AstClass* const m_classp;  // Class associated with a method
        AstNode* const m_nodep;  // AST node represented by this graph vertex

        // ACCESSORS
        string name() const override {
            if (m_classp) {
                if (VN_IS(nodep(), CFunc)) {
                    return cvtToHex(nodep()) + ' ' + classp()->name() + "::" + nodep()->name();
                }
            }
            return cvtToHex(nodep()) + ' ' + nodep()->prettyTypeNameQ();
        }
        FileLine* fileline() const override { return nodep()->fileline(); }

    public:
        // CONSTRUCTORS
        DepVtx(V3Graph* graphp, AstNode* nodep, AstClass* classp)
            : V3GraphVertex{graphp}
            , m_classp{classp}
            , m_nodep{nodep} {}
        ~DepVtx() override = default;

        // ACCESSORS
        virtual AstNode* nodep() const VL_MT_STABLE { return m_nodep; }
        virtual AstNode* classp() const VL_MT_STABLE { return m_classp; }
    };

    class SuspendDepVtx final : public DepVtx {
        VL_RTTI_IMPL(SuspendDepVtx, DepVtx)
        string dotColor() const override {
            if (hasFlags(nodep(), T_SUSPENDER)) return "red";
            if (hasFlags(nodep(), T_SUSPENDEE)) return "blue";
            return "black";
        }

    public:
        SuspendDepVtx(V3Graph* graphp, AstNode* nodep, AstClass* classp)
            : DepVtx{graphp, nodep, classp} {}
        ~SuspendDepVtx() override = default;
    };

    class NeedsProcDepVtx final : public DepVtx {
        VL_RTTI_IMPL(NeedsProcDepVtx, DepVtx)
        string dotColor() const override {
            if (hasFlags(nodep(), T_HAS_PROC)) return "blue";
            if (hasFlags(nodep(), T_NEEDS_PROC)) return "green";
            if (hasFlags(nodep(), T_FORCES_PROC)) return "red";
            return "black";
        }

    public:
        NeedsProcDepVtx(V3Graph* graphp, AstNode* nodep, AstClass* classp)
            : DepVtx{graphp, nodep, classp} {}
        ~NeedsProcDepVtx() override = default;
    };

    // NODE STATE
    //  AstClass::user1() -> bool.  Class member cache has been refreshed.
    //  Ast{NodeProcedure,CFunc,ForkItem}::user2()  -> uint64_t.  Set to >= T_SUSP if
    //                                                            process/task suspendable
    //                                                            and to T_PROC if it
    //                                                            needs process metadata.
    //  Ast{NodeProcedure,CFunc,ForkItem}::user3()  -> DependencyVertex*.  Vertex in m_suspGraph
    //  Ast{NodeProcedure,CFunc,ForkItem}::user4()  -> DependencyVertex*.  Vertex in m_procGraph
    const VNUser3InUse m_user3InUse;
    const VNUser4InUse m_user4InUse;

    // STATE
    VMemberMap m_memberMap;  // Member names cached for fast lookup
    AstClass* m_classp = nullptr;  // Current class
    AstNode* m_procp = nullptr;  // NodeProcedure/CFunc/ForkItem we're under
    bool m_edgesOnly = false;  // Under an AstActive sensitive to edges only
    uint8_t m_underFork = F_NONE;  // F_NONE or flags of a fork we are under
    bool m_underWith = false;  // Under the 'with' clause of an array method, a C++ lambda
    // Calls in a 'with' clause, not awaited, see visit(AstWith)
    std::vector<AstNodeCCall*> m_withCallps;
    size_t m_statEdgeVisits = 0;  // Dependency edges visited propagating flags
    size_t m_statSenTrees = 0;  // Sensitivities classified, once per AstActive
    V3Graph m_suspGraph;  // Dependency graph where a node is a dependency of another if it being
                          // suspendable makes the other node suspendable
    V3Graph m_procGraph;  // Dependency graph where a node is a dependency of another if it being
                          // suspendable makes the other node suspendable
    std::vector<AstCFunc*> m_dpiImportTaskCallers;  // Process/functions containing DPI task calls
    std::vector<AstCFunc*> m_dpiExports;  // Contains DPI exports
    unsigned m_suspendableExports = 0;  // Suspendable DPI exports counted for statistics

    // METHODS
    // Get or create the dependency vertex for the given node
    DepVtx* getSuspendDepVtx(AstNode* const nodep) {
        AstClass* classp = nullptr;
        if (AstCFunc* funcp = VN_CAST(nodep, CFunc)) {
            if (funcp->scopep() && funcp->scopep()->modp()) {
                classp = VN_CAST(funcp->scopep()->modp(), Class);
            }
        }
        if (!nodep->user3p()) nodep->user3p(new SuspendDepVtx{&m_suspGraph, nodep, classp});
        return nodep->user3u().to<SuspendDepVtx*>();
    }
    DepVtx* getNeedsProcDepVtx(AstNode* const nodep) {
        AstClass* classp = nullptr;
        if (AstCFunc* funcp = VN_CAST(nodep, CFunc)) {
            if (funcp->scopep() && funcp->scopep()->modp()) {
                classp = VN_CAST(funcp->scopep()->modp(), Class);
            }
        }
        if (!nodep->user4p()) nodep->user4p(new NeedsProcDepVtx{&m_procGraph, nodep, classp});
        return nodep->user4u().to<NeedsProcDepVtx*>();
    }
    // Pass timing flag between nodes
    bool passFlag(const AstNode* fromp, AstNode* top, NodeFlag flag) {
        if ((fromp->user2() & flag) && !(top->user2() & flag)) {
            addFlags(top, flag);
            return true;
        }
        return false;
    }
    // Return the number of edges of graph
    static size_t edgeCount(const V3Graph& graph) {
        size_t count = 0;
        for (const V3GraphVertex& vtx : graph.vertices()) count += vtx.outEdges().size();
        return count;
    }
    // Propagate flag to all nodes that depend on the given one
    void propagateFlags(DepVtx* const vxp, NodeFlag flag) {
        auto* const parentp = vxp->nodep();
        for (V3GraphEdge& edge : vxp->outEdges()) {
            ++m_statEdgeVisits;
            auto* const depVxp = static_cast<DepVtx*>(edge.top());
            AstNode* const depp = depVxp->nodep();
            if (passFlag(parentp, depp, flag)) propagateFlags(depVxp, flag);
        }
    }
    template <typename T_Predicate>
    void propagateFlagsIf(DepVtx* const vxp, NodeFlag flag, T_Predicate p) {
        auto* const parentp = vxp->nodep();
        for (V3GraphEdge& edge : vxp->outEdges()) {
            ++m_statEdgeVisits;
            auto* const depVxp = static_cast<DepVtx*>(edge.top());
            AstNode* const depp = depVxp->nodep();
            if (p(&edge) && passFlag(parentp, depp, flag)) propagateFlagsIf(depVxp, flag, p);
        }
    }
    template <typename T_Predicate>
    void propagateFlagsReversedIf(DepVtx* const vxp, NodeFlag flag, T_Predicate p) {
        auto* const parentp = vxp->nodep();
        for (V3GraphEdge& edge : vxp->inEdges()) {
            ++m_statEdgeVisits;
            auto* const depVxp = static_cast<DepVtx*>(edge.fromp());
            AstNode* const depp = depVxp->nodep();
            if (p(&edge) && passFlag(parentp, depp, flag))
                propagateFlagsReversedIf(depVxp, flag, p);
        }
    }

    // VISITORS
    void visit(AstClass* nodep) override {
        UASSERT_OBJ(!m_classp, nodep, "Class under class");
        VL_RESTORER(m_classp);
        m_classp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstActive* nodep) override {
        VL_RESTORER(m_edgesOnly);
        m_edgesOnly = nodep->sentreep() && nodep->sentreep()->hasOnlyEdges();
        ++m_statSenTrees;
        iterateChildren(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER(m_procp);
        m_procp = nodep;
        getNeedsProcDepVtx(nodep);
        addFlags(nodep, T_ALLOCS_PROC);
        if (VN_IS(nodep, Always)) {
            UINFO(9, "Always does " << (nodep->needsVlProcess() ? "" : "NOT ") << "need process");
        }
        iterateChildren(nodep);
    }
    void visit(AstInitial* nodep) override {
        visit(static_cast<AstNodeProcedure*>(nodep));
        // Suspends to start in the Reactive region, see TimingControlVisitor
        if (nodep->inReactive()) {
            v3Global.setUsesTiming();
            addFlags(nodep, T_SUSPENDEE | T_SUSPENDER);
        }
    }
    void visit(AstDisableFork* nodep) override {
        visit(static_cast<AstNode*>(nodep));
        addFlags(m_procp, T_FORCES_PROC | T_NEEDS_PROC);
    }
    void visit(AstWaitFork* nodep) override {
        visit(static_cast<AstNode*>(nodep));
        addFlags(m_procp, T_FORCES_PROC | T_NEEDS_PROC);
    }
    void visit(AstWait* nodep) override {
        UINFO(9, "suspendable-visit " << nodep);
        AstNodeExpr* const condp = V3Const::constifyEdit(nodep->condp());
        if (AstConst* const constp = VN_CAST(condp, Const)) {
            if (!nodep->fileline()->warnIsOff(V3ErrorCode::WAITCONST)) {
                condp->v3warn(WAITCONST, "Wait statement condition is constant");
            }
            if (!constp->isZero()) {
                // Remove AstWait before we track process as T_SUSPENDER
                if (AstNode* const flushp = takeDeferredAssertFlush(nodep->stmtsp())) {
                    VL_DO_DANGLING(pushDeletep(flushp), flushp);
                }
                if (AstNode* const stmtsp = nodep->stmtsp()) {
                    stmtsp->unlinkFrBackWithNext();
                    nodep->replaceWith(stmtsp);
                } else {
                    nodep->unlinkFrBack();
                }
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                return;
            }
        }
        v3Global.setUsesTiming();
        if (m_procp) addFlags(m_procp, T_SUSPENDEE | T_SUSPENDER | T_NEEDS_PROC);
        iterateChildren(nodep);
    }
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_procp);
        m_procp = nodep;
        iterateChildren(nodep);
        if (nodep->dpiExportImpl()) m_dpiExports.push_back(nodep);
        if (nodep->needsVlProcess()) addFlags(nodep, T_FORCES_PROC | T_NEEDS_PROC);
        if (nodep->isProcessKill())
            addFlags(nodep, T_SUSPENDEE);  // kill() either returns at once or never resumes
        DepVtx* const sVxp = getSuspendDepVtx(nodep);
        DepVtx* const pVxp = getNeedsProcDepVtx(nodep);
        if ((nodep->dpiImportWrapper() && nodep->dpiContext()) || nodep->dpiExportImpl()) {
            // C/C++ code of a context import may call any export; non-context
            // imports cannot call exports (IEEE 1800-2023 35.5.3).
            AstNetlist* const netlistp = v3Global.rootp();
            addFlags(nodep, T_NEEDS_PROC);
            DepVtx* const dpiVxp = getNeedsProcDepVtx(netlistp);
            if (nodep->dpiExportImpl()) {
                new V3GraphEdge{&m_procGraph, pVxp, dpiVxp, P_CALL};
            } else {
                new V3GraphEdge{&m_procGraph, dpiVxp, pVxp, P_CALL};
            }
        }
        if (!m_classp) return;

        // Go over overridden functions. Visit each base class once, as interface classes can
        // inherit the same class along many paths.

        std::set<const AstClass*> visited;
        std::queue<AstClassExtends*> extends;
        if (m_classp->extendsp()) extends.push(m_classp->extendsp());

        while (!extends.empty()) {
            AstClassExtends* ext_listp = extends.front();
            extends.pop();

            for (AstClassExtends* cextp = ext_listp; cextp;
                 cextp = VN_AS(cextp->nextp(), ClassExtends)) {
                if (!visited.emplace(cextp->classp()).second) continue;
                // TODO: It is possible that a methods the same name in the base class is not
                // actually overridden by our method. If this causes a problem, traverse to
                // the root of the inheritance hierarchy and check if the original method is
                // virtual or not.
                if (auto* const overriddenp
                    = VN_CAST(m_memberMap.findMember(cextp->classp(), nodep->name()), CFunc)) {
                    // Suspendability and process affects typing, so they propagate both ways
                    DepVtx* const overriddenSVxp = getSuspendDepVtx(overriddenp);
                    DepVtx* const overriddenPVxp = getNeedsProcDepVtx(overriddenp);
                    // A base call can run this method only if the base is virtual
                    if (overriddenp->isVirtual()) {
                        new V3GraphEdge{&m_suspGraph, sVxp, overriddenSVxp, P_SIGNATURE};
                    }
                    new V3GraphEdge{&m_suspGraph, overriddenSVxp, sVxp, P_SIGNATURE};
                    new V3GraphEdge{&m_procGraph, pVxp, overriddenPVxp, P_SIGNATURE};
                    new V3GraphEdge{&m_procGraph, overriddenPVxp, pVxp, P_SIGNATURE};
                } else {
                    AstClassExtends* more_extendsp = cextp->classp()->extendsp();
                    if (more_extendsp) extends.push(more_extendsp);
                }
            }
        }
    }
    void visit(AstSenTree* nodep) override {
        // The scheduler evaluates the sensitivity list of a process, not the process
        if (m_procp) iterateChildren(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        AstCFunc* const funcp = nodep->funcp();
        UASSERT_OBJ(funcp, nodep, "AstNodeCCall must have non-null funcp post-link");
        UASSERT_OBJ(m_procp, nodep, "AstNodeCCall must be inside a procedure/CFunc/ForkItem");

        UINFO(9, "V3Timing: Processing CCall to " << funcp->name() << " in dependency graph\n");
        if (m_underWith) {
            // Not awaited, so does not make the caller suspendable, see visit(AstWith)
            m_withCallps.push_back(nodep);
        } else {
            new V3GraphEdge{&m_suspGraph, getSuspendDepVtx(funcp), getSuspendDepVtx(m_procp),
                            P_CALL};
        }

        new V3GraphEdge{&m_procGraph, getNeedsProcDepVtx(funcp), getNeedsProcDepVtx(m_procp),
                        P_CALL};

        iterateChildren(nodep);
    }
    void visit(AstWith* nodep) override {
        // The 'with' clause of an array method is a C++ lambda its method calls, which cannot
        // await. A function suspends only through kill(), which returns at once unless it kills
        // the calling process; that one then ends at its next suspension, in the same time step
        // (IEEE 1800-2023 9.7). So such a function called here runs without being awaited.
        VL_RESTORER(m_underWith);
        m_underWith = true;
        iterateChildren(nodep);
    }
    void visit(AstForkItem* nodep) override {
        VL_RESTORER(m_procp);
        VL_RESTORER(m_underFork);

        if (m_underFork & F_MIGHT_SUSPEND) {
            new V3GraphEdge{&m_suspGraph, getSuspendDepVtx(nodep), getSuspendDepVtx(m_procp),
                            P_FORK};
        }

        new V3GraphEdge{&m_procGraph, getNeedsProcDepVtx(nodep), getNeedsProcDepVtx(m_procp),
                        P_CALL};

        addFlags(nodep, T_NEEDS_PROC | T_ALLOCS_PROC);

        m_procp = nodep;
        m_underFork = 0;
        iterateChildren(nodep);
    }
    void visit(AstFork* nodep) override {
        UINFO(9, "suspendable-visit " << nodep);
        VL_RESTORER(m_underFork);

        v3Global.setUsesTiming();  // Even if there are no event controls, we have to set this flag
                                   // so that transformForks() in V3SchedTiming gets called and
                                   // removes all forks
        if (nodep->isTimingControl() && m_procp) {
            addFlags(m_procp, T_SUSPENDEE | T_SUSPENDER);
            m_underFork |= F_MIGHT_SUSPEND;
        }
        m_underFork |= F_MIGHT_NEED_PROC;
        iterateChildren(nodep);
    }
    void visit(AstAssignW* nodep) override {
        if (nodep->timingControlp()) v3Global.setUsesTiming();
        // Containing process will not suspend, don't mark it
    }
    void visit(AstAssignDly* nodep) override {
        if (!VN_IS(m_procp, Always) || !m_edgesOnly || !V3Timing::delayedNbaKeepsStatic(nodep)) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }
        UINFO(9, "suspendable-visit " << nodep);
        v3Global.setUsesTiming();
        // The process does not suspend at the delay: TimingControlVisitor puts it and the update
        // in a fork branch that the process does not wait for (IEEE 1800-2023 9.4.5)
        iterate(nodep->rhsp());
        iterate(nodep->lhsp());
    }
    void visit(AstCFuncHard* nodep) override {
        if (!VN_IS(m_procp, CFunc)) return;
        AstCFunc* const cfuncp = VN_AS(m_procp, CFunc);
        if (nodep->function() == VCFunction::CALL_IMPORT_TASK && cfuncp->dpiContext()) {
            m_dpiImportTaskCallers.push_back(cfuncp);
        }
    }
    void visit(AstNode* nodep) override {
        if (nodep->isTimingControl()) {
            v3Global.setUsesTiming();
            if (m_procp) addFlags(m_procp, T_SUSPENDEE | T_SUSPENDER | T_NEEDS_PROC);
        }
        iterateChildren(nodep);
    }

    //--------------------
    void visit(AstVar*) override {}  // Accelerate

public:
    // CONSTRUCTORS
    explicit TimingSuspendableVisitor(AstNetlist* nodep) {
        iterate(nodep);
        // Opaque DPI calls may introduce cycles; flag propagation visits each vertex once.
        for (AstCFunc* const dpiExportp : m_dpiExports) {
            new V3GraphEdge{&m_suspGraph, getSuspendDepVtx(dpiExportp), getSuspendDepVtx(nodep),
                            P_CALL};
        }
        for (AstCFunc* const cfuncp : m_dpiImportTaskCallers) {
            addFlags(cfuncp, T_DPI_CALL);
            new V3GraphEdge{&m_suspGraph, getSuspendDepVtx(nodep), getSuspendDepVtx(cfuncp),
                            P_CALL};
        }

        // Propagate suspendability
        for (V3GraphVertex& vtx : m_suspGraph.vertices()) {
            DepVtx& depVtx = static_cast<DepVtx&>(vtx);
            if (hasFlags(depVtx.nodep(), T_SUSPENDEE)) propagateFlags(&depVtx, T_SUSPENDEE);
            if (hasFlags(depVtx.nodep(), T_DPI_CALL)) propagateFlags(&depVtx, T_DPI_CALL);
            if (hasFlags(depVtx.nodep(), T_SUSPENDER)) propagateFlags(&depVtx, T_SUSPENDER);
        }

        // A 'with' clause, an expression, cannot run a timing control (IEEE 1800-2023 13.4.4)
        for (AstNodeCCall* const callp : m_withCallps) {
            UASSERT_OBJ(!hasFlags(callp->funcp(), T_SUSPENDER), callp,
                        "'with' clause calling a function that may wait on a timing control");
        }

        for (AstCFunc* const dpiExportp : m_dpiExports) {
            if (hasFlags(dpiExportp, T_SUSPENDEE) || hasFlags(dpiExportp, T_SUSPENDER)) {
                ++m_suspendableExports;
                v3Global.setUsesSuspendableExports();
            }
            // Only one that may wait at a timing control can be killed while suspended in it,
            // which runs its C++ caller later; one only killing its own process returns to its
            // caller at once, as after a return (see TimingHandleVisitor)
            if (hasFlags(dpiExportp, T_SUSPENDER)) v3Global.setUsesTimingControlExports();
        }

        if (dumpGraphLevel() >= 6) m_suspGraph.dumpDotFilePrefixed("timing_deps");

        // Propagate T_HAS_PROCESS
        for (V3GraphVertex& vtx : m_procGraph.vertices()) {
            DepVtx& depVtx = static_cast<DepVtx&>(vtx);
            // Find processes that'll allocate VlProcess
            if (hasFlags(depVtx.nodep(), T_FORCES_PROC)) {
                propagateFlagsIf(&depVtx, T_FORCES_PROC, [&](const V3GraphEdge* ep) -> bool {
                    return !hasFlags(static_cast<DepVtx*>(ep->fromp())->nodep(), T_ALLOCS_PROC);
                });
            }
            // Mark nodes on paths between processes and statements that use VlProcess
            if (hasFlags(depVtx.nodep(), T_NEEDS_PROC)) {
                propagateFlagsIf(&depVtx, T_NEEDS_PROC, [&](const V3GraphEdge* ep) -> bool {
                    return !hasFlags(static_cast<DepVtx*>(ep->top())->nodep(), T_ALLOCS_PROC);
                });
            }
        }
        for (V3GraphVertex& vtx : m_procGraph.vertices()) {
            DepVtx& depVtx = static_cast<DepVtx&>(vtx);
            // Mark nodes that will be emitted with a VlProcess argument
            const AstCFunc* const cfuncp = VN_CAST(depVtx.nodep(), CFunc);
            // An export entered directly from C receives its process from the dispatcher.
            if (hasFlags(depVtx.nodep(), T_FORCES_PROC)
                && (hasFlags(depVtx.nodep(), T_ALLOCS_PROC)
                    || (cfuncp && cfuncp->dpiExportImpl()))) {
                addFlags(depVtx.nodep(), T_HAS_PROC);
                propagateFlagsReversedIf(&depVtx, T_HAS_PROC, [&](const V3GraphEdge* ep) -> bool {
                    return hasFlags(static_cast<DepVtx*>(ep->fromp())->nodep(), T_NEEDS_PROC);
                });
            }
        }
        if (dumpGraphLevel() >= 6) m_procGraph.dumpDotFilePrefixed("proc_deps");
    }
    ~TimingSuspendableVisitor() override {
        V3Stats::addStat("Timing, suspendable DPI exports", m_suspendableExports);
        V3Stats::addStat("Timing, dependency edges",
                         edgeCount(m_suspGraph) + edgeCount(m_procGraph));
        V3Stats::addStat("Timing, dependency edges visited", m_statEdgeVisits);
        V3Stats::addStat("Timing, sensitivities classified", m_statSenTrees);
    }
};

// ######################################################################
//  Find the class and virtual interface handle variables whose writes can be tracked

class TimingHandleVisitor final : public VNVisitorConst {
    // A wait through class and virtual interface handles follows the handles when they change
    // (IEEE 1800-2023 9.4.2). A handle variable is a tracked handle if each of its writes is a
    // blocking assignment to the whole variable, after which the scheduler is notified (V3Task
    // already turned the output arguments of calls into such assignments), and it cannot be
    // written from outside the model. A fixed, dynamic or queue array of handles is tracked the
    // same way, its elements also written by blocking assignments and the array by method call
    // statements, and so is an integral variable of a task, function or class, which may select
    // an element of one. The objects and interfaces themselves stay in place while
    // referenced, so the handles reach another event only after a tracked handle is written. An
    // event waited on this way must never be assigned another event, so it stays the event
    // waited on. User '$c' code not declared pure, and '`systemc_*' code, may write any variable,
    // assign any event, or fire it, by name or through others, so no wait is listed in a design
    // with such code, other than the std package's (see isStdModule). No wait is listed either in
    // a design with DPI export tasks that may suspend at a timing control: killing a process
    // suspended in one runs the C++ code that called it, which may fire an event, while the killed
    // waiter is dropped from its wait list at a trigger evaluation.
    // A wait woken on a wait list evaluates its trigger at its place among the triggers
    // evaluated at every trigger evaluation (see VlDynamicTriggerScheduler::startWait). This
    // needs the handles not to change, no wait to start, and no event to fire while triggers are
    // evaluated: a handle written by evaluating a trigger, through any function it calls, is not
    // a tracked handle, and no wait is listed if evaluating a trigger may start or end a process,
    // fire an event, or call a DPI import not declared pure, whose C++ code may call back into
    // the model, through DPI exports or the public functions of the model, and do either.

    // TYPES
    struct Writer final {  // A function, or all trigger expressions
        std::vector<const AstVar*> m_handleps;  // Handle variables it writes
        std::vector<const AstVar*> m_writtenps;  // Variables it writes
        std::vector<const AstCFunc*> m_calleeps;  // Functions it calls
        bool m_procControl = false;  // Starts or ends processes
        bool m_fires = false;  // Fires events
    };

    // STATE
    // Handle variables written in another way, with why
    std::unordered_map<const AstVar*, std::string> m_untracked;
    std::unordered_set<const AstVar*> m_assignedEvents;  // Events assigned another event
    std::unordered_map<const AstCFunc*, Writer> m_funcWriters;  // Writes of each function
    std::unordered_map<std::string, std::vector<const AstCFunc*>> m_virtualps;  // By name
    Writer m_triggerWriter;  // Writes of the trigger expressions
    // Variables written while evaluating triggers, through any function they call
    std::unordered_set<const AstVar*> m_triggerWrittenps;
    Writer* m_writerp = nullptr;  // The writer of the code being visited, if any
    const AstClass* m_classp = nullptr;  // The class being visited, if any
    bool m_inFire = false;  // Under firing an event, which does not assign it
    bool m_inStd = false;  // In the std package, or a class declared in it
    std::string m_userCReason;  // Why no wait may be listed, if the design has user '$c' code
                                // not declared pure, else empty
    std::unordered_set<const AstNodeExpr*> m_trackedRefps;  // References written trackably
    std::string m_orderReason;  // Why no wait may be listed, if evaluating a trigger may change
                                // the order of evaluation, else empty

    // METHODS
    static bool isHandleDType(const AstNodeDType* const dtypep) {
        const AstIfaceRefDType* const ifacep = VN_CAST(dtypep->skipRefp(), IfaceRefDType);
        return VN_IS(dtypep->skipRefp(), ClassRefDType) || (ifacep && ifacep->isVirtual());
    }
    static bool isHandle(const AstVar* const varp) { return isHandleDType(varp->dtypep()); }
    // Whether the variable is a fixed, dynamic or queue array of handles, whose elements may be
    // waited through, selected by an index
    static bool isHandleArray(const AstVar* const varp) {
        return isHandleArrayDType(varp->dtypep());
    }
    // Whether the variable may select an element of a handle array waited through: an integral
    // variable of a task, function or class, as variables of modules are not tracked
    static bool isIndex(const AstVar* const varp) {
        const AstBasicDType* const basicp = VN_CAST(varp->dtypep()->skipRefp(), BasicDType);
        return basicp && basicp->isIntegralOrPacked()
               && (varp->isFuncLocal() || varp->isClassMember());
    }
    // Whether all writes of the variable are noted, so it may be tracked
    static bool isTrackable(const AstVar* const varp) {
        return isHandle(varp) || isHandleArray(varp) || isIndex(varp);
    }
    void noteWrite(const AstNodeExpr* const refp, const AstVar* const varp) {
        if (m_writerp) m_writerp->m_writtenps.push_back(varp);
        if (isTrackable(varp)) {
            // The reason is kept as text, as the write may be deleted before it is used
            const auto pair = m_untracked.emplace(varp, "");
            if (pair.second) {
                pair.first->second = "written other than as a whole by a blocking assignment at "
                                     + refp->fileline()->ascii();
            }
            if (m_writerp) m_writerp->m_handleps.push_back(varp);
        }
        if (!m_inFire && isEvent(varp)) m_assignedEvents.emplace(varp);
    }
    // Whether the module is the std package, a class declared in it, or the package of such a
    // class. V3Class moved the classes out of the packages declaring them, but the scope of a
    // class, and of its package, stays under the scope of the package declaring it.
    // Only the built-in std package counts: without it, a package named std is the user's.
    static bool isStdModule(const AstNodeModule* const modp) {
        const AstPackage* const stdp = v3Global.rootp()->stdPackagep();
        if (!stdp || !v3Global.opt.stdPackage()) return false;
        if (modp == stdp) return true;
        const AstClass* const classp = VN_CAST(modp, Class);
        if (!classp && !VN_IS(modp, ClassPackage)) return false;
        const AstScope* scopep = nullptr;
        for (const AstNode* itemp = classp ? classp->membersp() : modp->stmtsp(); itemp && !scopep;
             itemp = itemp->nextp()) {
            scopep = VN_CAST(itemp, Scope);
        }
        // Without a scope it is not known to be std, so its C++ code counts as the user's
        return scopep && scopep->aboveScopep() && scopep->aboveScopep()->modp() == stdp;
    }
    void noteProcControl() {
        if (m_writerp) m_writerp->m_procControl = true;
    }
    // Iterate a trigger expression
    void iterateTrigger(AstNode* const nodep) {
        VL_RESTORER(m_writerp);
        m_writerp = &m_triggerWriter;
        iterateAndNextConstNull(nodep);
    }
    // Untrack the handles that functions called while evaluating triggers write, and note if
    // they may start or end processes, or fire events
    void untrackTriggerWrites() {
        std::unordered_set<const AstCFunc*> visited;
        std::unordered_set<std::string> expandedNames;  // Of virtual methods
        std::vector<const AstCFunc*> pending;
        const auto addCallee = [&](const AstCFunc* const funcp) {
            if (visited.emplace(funcp).second) pending.push_back(funcp);
        };
        const auto addWriter = [&](const Writer& writer) {
            for (const AstVar* const varp : writer.m_handleps) {
                m_untracked[varp] = "written while evaluating a trigger";
            }
            m_triggerWrittenps.insert(writer.m_writtenps.begin(), writer.m_writtenps.end());
            if (m_orderReason.empty() && writer.m_procControl) {
                m_orderReason = "evaluating a trigger may start or end a process";
            }
            if (m_orderReason.empty() && writer.m_fires) {
                m_orderReason = "evaluating a trigger may fire an event";
            }
            for (const AstCFunc* const calleep : writer.m_calleeps) {
                addCallee(calleep);
                // A virtual method may be overridden by any method of the same name, each
                // name expanded once
                if (calleep->isVirtual() && expandedNames.emplace(calleep->name()).second) {
                    for (const AstCFunc* const overp : m_virtualps[calleep->name()]) {
                        addCallee(overp);
                    }
                }
                // The C++ code of a DPI import may call back into the model, not only through
                // DPI exports, unless it is declared pure (IEEE 1800-2023 35.5.2)
                if (m_orderReason.empty() && calleep->dpiImportWrapper() && !calleep->dpiPure()) {
                    m_orderReason = "evaluating a trigger may call a DPI import";
                }
            }
        };
        addWriter(m_triggerWriter);
        while (!pending.empty()) {
            const AstCFunc* const funcp = pending.back();
            pending.pop_back();
            const auto it = m_funcWriters.find(funcp);
            if (it != m_funcWriters.end()) addWriter(it->second);
        }
    }
    // Iterate the handles selecting a written member, which are marked as written, but are only
    // read
    void iterateMemberBase(AstNodeExpr* const fromp) {
        if (VN_IS(fromp, NodeVarRef)) return;
        if (AstMemberRef* const memberp = VN_CAST(fromp, MemberRef)) {
            iterateMemberBase(memberp->fromp());
            return;
        }
        iterateAndNextConstNull(fromp);
    }
    // Iterate the value of an assignment. A variable as a whole is only read, even if it is
    // marked as also written: V3Task copies an inout argument in by such an assignment, and back
    // by another.
    void iterateAssignedValue(AstNodeExpr* const rhsp) {
        if (VN_IS(rhsp, NodeVarRef)) return;
        if (AstMemberRef* const memberp = VN_CAST(rhsp, MemberRef)) {
            iterateMemberBase(memberp->fromp());
            return;
        }
        iterateAndNextConstNull(rhsp);
    }

    // Note the writes of handles by the statement that can be tracked, which are then iterated
    // as reads, returning the references writing them
    std::vector<const AstNodeExpr*> noteTrackedWrites(AstNode* const nodep) {
        std::vector<const AstNodeExpr*> refps;
        foreachTrackedWrite(
            nodep, [](AstCFunc* const funcp) { return callSuspends(funcp); },
            [&](const AstNodeExpr* refp, const AstVar* varp) {
                if (!isTrackable(varp)) return;
                if (m_writerp) {
                    m_writerp->m_handleps.push_back(varp);
                    m_writerp->m_writtenps.push_back(varp);
                }
                if (m_trackedRefps.emplace(refp).second) refps.push_back(refp);
            });
        return refps;
    }
    void forgetTrackedWrites(const std::vector<const AstNodeExpr*>& refps) {
        for (const AstNodeExpr* const refp : refps) m_trackedRefps.erase(refp);
    }

    // VISITORS
    void visit(AstNodeAssign* const nodep) override {
        const std::vector<const AstNodeExpr*> refps = noteTrackedWrites(nodep);
        iterateAndNextConstNull(nodep->lhsp());
        iterateAssignedValue(nodep->rhsp());
        iterateAndNextConstNull(nodep->timingControlp());
        forgetTrackedWrites(refps);
    }
    void visit(AstStmtExpr* const nodep) override {
        const std::vector<const AstNodeExpr*> refps = noteTrackedWrites(nodep);
        iterateChildrenConst(nodep);
        forgetTrackedWrites(refps);
    }
    void visit(AstNodeVarRef* const nodep) override {
        if (m_trackedRefps.count(nodep)) return;
        if (nodep->access().isWriteOrRW()) noteWrite(nodep, nodep->varp());
    }
    void visit(AstMemberRef* const nodep) override {
        if (m_trackedRefps.count(nodep)) {
            iterateMemberBase(nodep->fromp());
            return;
        }
        if (nodep->access().isWriteOrRW()) {
            noteWrite(nodep, nodep->varp());
            iterateMemberBase(nodep->fromp());
            return;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstFireEvent* const nodep) override {
        // A delayed fire only fires in the NBA region, not while triggers are evaluated
        if (m_writerp && !nodep->isDelayed()) m_writerp->m_fires = true;
        VL_RESTORER(m_inFire);
        m_inFire = true;
        iterateChildrenConst(nodep);
    }
    // Note user '$c' code not declared pure ('$cpure'), or '`systemc_*' code. The std package's
    // writes only the state of processes (std::process self(), set_status(), kill(),
    // set_randstate()) and reads mailbox messages: it writes no handle of a class or virtual
    // interface, and fires no event. Its methods that end processes or let them run again are
    // taken as process control (see visit(AstCFunc*)).
    void noteUserC(const AstNode* const nodep, const bool pure) {
        if (pure || m_inStd || !m_userCReason.empty()) return;
        m_userCReason = "the design has user C++ code at " + nodep->fileline()->ascii();
    }
    void visit(AstCStmtUser* const nodep) override {
        noteUserC(nodep, false);
        iterateChildrenConst(nodep);
    }
    void visit(AstCExprUser* const nodep) override {
        noteUserC(nodep, nodep->isPure());
        iterateChildrenConst(nodep);
    }
    void visit(AstSystemCSection* const nodep) override { noteUserC(nodep, false); }
    void visit(AstNodeModule* const nodep) override {
        VL_RESTORER(m_inStd);
        m_inStd = isStdModule(nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstClass* const nodep) override {
        VL_RESTORER(m_classp);
        VL_RESTORER(m_inStd);
        m_classp = nodep;
        m_inStd = isStdModule(nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstCFunc* const nodep) override {
        VL_RESTORER(m_writerp);
        Writer& writer = m_funcWriters[nodep];
        m_writerp = &writer;
        if (nodep->isVirtual()) m_virtualps[nodep->name()].push_back(nodep);
        // The methods of the std::process class that end processes or let them run again, in
        // their '$c' code: kill() and set_status(). The others reach these through calls
        // (killQueue(), resume()), or only read the state of a process (status(), self()), and a
        // pure status() is often called in a wait condition (as in UVM), so not every method of
        // the class referencing a process is taken as a control.
        if (m_classp && m_classp == v3Global.rootp()->stdPackageProcessp()) {
            // The name of the method, as V3Task names the function of a method not inlined
            const std::string& name = nodep->name();
            static const std::string prefix = "__VnoInFunc_";  // See V3Task
            const std::string methodName
                = VString::startsWith(name, prefix) ? name.substr(prefix.size()) : name;
            if (methodName == "kill" || methodName == "set_status") writer.m_procControl = true;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* const nodep) override {
        if (m_writerp) m_writerp->m_calleeps.push_back(nodep->funcp());
        iterateChildrenConst(nodep);
    }
    void visit(AstFork* const nodep) override {
        noteProcControl();
        iterateChildrenConst(nodep);
    }
    void visit(AstDisableFork* const nodep) override {
        noteProcControl();
        iterateChildrenConst(nodep);
    }
    void visit(AstSenItem* const nodep) override {
        iterateTrigger(nodep->sensp());
        iterateTrigger(nodep->condp());
    }
    void visit(AstWait* const nodep) override {
        // Its condition may become a trigger (see TimingControlVisitor::visit(AstWait))
        iterateTrigger(nodep->condp());
        iterateAndNextConstNull(nodep->stmtsp());
    }
    void visit(AstNode* const nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit TimingHandleVisitor(AstNetlist* const nodep) {
        iterateConst(nodep);
        untrackTriggerWrites();
    }
    ~TimingHandleVisitor() override = default;

    // METHODS
    // Whether the type is a fixed, dynamic or queue array of class or virtual interface handles
    static bool isHandleArrayDType(const AstNodeDType* const dtypep) {
        const AstNodeDType* const skipp = dtypep->skipRefp();
        return (VN_IS(skipp, UnpackArrayDType) || VN_IS(skipp, DynArrayDType)
                || VN_IS(skipp, QueueDType))
               && isHandleDType(skipp->subDTypep());
    }
    static bool isEvent(const AstVar* const varp) {
        const AstBasicDType* const basicp = varp->dtypep()->skipRefp()->basicp();
        return basicp && basicp->isEvent();
    }
    // The variable a reference writes as a whole, else nullptr
    static const AstVar* wholeWriteVarp(const AstNodeExpr* const exprp) {
        if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) {
            if (refp->access().isWriteOrRW()) return refp->varp();
        } else if (const AstMemberRef* const memberp = VN_CAST(exprp, MemberRef)) {
            if (memberp->access().isWriteOrRW()) return memberp->varp();
        }
        return nullptr;
    }
    // The reference to a handle array whose element an expression writes, else nullptr
    static const AstNodeExpr* elementWriteArrayp(const AstNodeExpr* const exprp) {
        const AstNodeExpr* fromp = nullptr;
        if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
            fromp = selp->fromp();
        } else if (const AstDynArraySel* const selp = VN_CAST(exprp, DynArraySel)) {
            fromp = selp->fromp();
        } else if (const AstQueueSel* const selp = VN_CAST(exprp, QueueSel)) {
            fromp = selp->fromp();
        }
        if (!fromp) return nullptr;
        const AstVar* const varp = wholeWriteVarp(fromp);
        return varp && isHandleArray(varp) ? fromp : nullptr;
    }
    // Call 'f' with the reference, and its variable, if the expression writes a variable as a
    // whole, or an element of a handle array
    template <typename T_Func>
    static void foreachWriteOf(const AstNodeExpr* const exprp, T_Func f) {
        if (const AstVar* const varp = wholeWriteVarp(exprp)) {
            f(exprp, varp);
        } else if (const AstNodeExpr* const arrayp = elementWriteArrayp(exprp)) {
            f(arrayp, wholeWriteVarp(arrayp));
        }
    }
    // Call 'f' with each reference, and its variable, that the statement writes as a whole, or
    // whose handle array element it writes, in a way that may be tracked, after which a
    // notification can follow it: a blocking assignment to it, a '$cast' to it whose result is
    // assigned or ignored, a method call statement on a handle array, or an argument written by
    // reference by a function call statement, if the function cannot suspend (see 'suspends')
    template <typename T_Suspends, typename T_Func>
    static void foreachTrackedWrite(AstNode* const stmtp, T_Suspends suspends, T_Func f) {
        if (const AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
            if (assignp->timingControlp()) return;
            foreachWriteOf(assignp->lhsp(), f);
            if (const AstCastDynamic* const castp = VN_CAST(assignp->rhsp(), CastDynamic)) {
                foreachWriteOf(castp->top(), f);
            }
        } else if (const AstStmtExpr* const stmtExprp = VN_CAST(stmtp, StmtExpr)) {
            if (const AstCastDynamic* const castp = VN_CAST(stmtExprp->exprp(), CastDynamic)) {
                foreachWriteOf(castp->top(), f);
                return;
            }
            // The method of a handle array, as 'new[]', 'push_back()' or 'delete()', writes it
            if (const AstCMethodHard* const methodp = VN_CAST(stmtExprp->exprp(), CMethodHard)) {
                const AstVar* const varp = wholeWriteVarp(methodp->fromp());
                if (varp && isHandleArray(varp)) f(methodp->fromp(), varp);
                return;
            }
            const AstNodeCCall* const callp = VN_CAST(stmtExprp->exprp(), NodeCCall);
            if (!callp || suspends(callp->funcp())) return;
            for (const AstNodeExpr* argp = callp->argsp(); argp;
                 argp = VN_AS(argp->nextp(), NodeExpr)) {
                foreachWriteOf(argp, f);
            }
        }
    }
    // Whether all writes of the variable are seen, so it is a tracked handle. Not a port
    // other than an input, which a reference argument would alias, nor visible from outside the
    // model (a forceable handle is not supported).
    bool isTracked(const AstVar* const varp) const {
        return isTrackable(varp) && !m_untracked.count(varp) && (!varp->isIO() || varp->isInput())
               && !varp->isSigPublic();
    }
    // Why the variable is not a tracked handle, for debug
    string untrackedReason(const AstVar* const varp) const {
        const auto it = m_untracked.find(varp);
        if (it != m_untracked.end()) return it->second;
        if (varp->isSigPublic()) return "public";
        return "a port";
    }
    // Whether the event may be assigned another event
    bool isAssignedEvent(const AstVar* const varp) const { return m_assignedEvents.count(varp); }
    // Whether the variable may be written while evaluating a trigger
    bool writtenByTriggers(const AstVar* const varp) const {
        return m_triggerWrittenps.count(varp);
    }
    // Why no wait may be listed, as evaluating a trigger may change the order of evaluation, or
    // empty if none
    const std::string& orderReason() const { return m_orderReason; }
    // Why no wait may be listed, as the design has user C++ code, or empty if none
    const std::string& userCReason() const { return m_userCReason; }
    // Why no wait may be listed, as the design has DPI export tasks that may suspend, or empty
    static std::string exportReason() {
        return v3Global.usesTimingControlExports()
                   ? "the design has DPI export tasks that may suspend"
                   : "";
    }
};

// ######################################################################
//  Finish the transformation in one traversal: key the trigger evaluations of waits, and find the
//  writes of tracked handles waited through, which TimingControlVisitor notifies

class TimingFinishVisitor final : public VNVisitor {
    // STATE
    const std::unordered_set<const AstVar*>& m_waitedHandles;  // Tracked handles waited through
    const bool m_keyed;  // Key the trigger evaluations (see SCHED_EVALUATION_KEYED)
    // Writes of waited handles, in the order notified: under each scope its blocking
    // assignments, then its other statements; then those under no scope
    std::vector<std::pair<AstNodeStmt*, AstScope*>> m_writeps;
    std::vector<AstNodeStmt*> m_assignps;  // Assignments writing them, of the current scope
    std::vector<AstNodeStmt*> m_stmtps;  // Statement expressions writing them, likewise

    // METHODS
    bool writesWaited(AstNodeStmt* const stmtp) const {
        bool writes = false;
        TimingHandleVisitor::foreachTrackedWrite(
            stmtp,
            [](AstCFunc* const funcp) {
                UDEBUGONLY(UASSERT_OBJ(callSuspends(funcp) == funcp->isCoroutine(), funcp,
                                       "Suspending call not a coroutine, or the reverse"););
                return callSuspends(funcp);
            },
            [&](const AstNodeExpr*, const AstVar* varp) {
                // Also for an automatic variable of a task, which the branches of a fork
                // within it may share, so another process may wait through it
                writes = writes || m_waitedHandles.count(varp);
            });
        return writes;
    }
    void addWrites(AstScope* const scopep) {
        for (AstNodeStmt* const stmtp : m_assignps) m_writeps.emplace_back(stmtp, scopep);
        for (AstNodeStmt* const stmtp : m_stmtps) m_writeps.emplace_back(stmtp, scopep);
        m_assignps.clear();
        m_stmtps.clear();
    }

    // VISITORS
    void visit(AstScope* nodep) override {
        // Those found before under no scope are added at the end
        VL_RESTORER_CLEAR(m_assignps);
        VL_RESTORER_CLEAR(m_stmtps);
        iterateChildren(nodep);
        addWrites(nodep);
    }
    void visit(AstAssign* nodep) override {
        if (!m_waitedHandles.empty() && writesWaited(nodep)) m_assignps.push_back(nodep);
        iterateChildren(nodep);
    }
    void visit(AstStmtExpr* nodep) override {
        if (!m_waitedHandles.empty() && writesWaited(nodep)) m_stmtps.push_back(nodep);
        iterateChildren(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        if (m_keyed && nodep->method() == VCMethod::SCHED_EVALUATION) {
            nodep->method(VCMethod::SCHED_EVALUATION_KEYED);
        }
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    TimingFinishVisitor(AstNetlist* nodep, const std::unordered_set<const AstVar*>& waitedHandles,
                        bool keyed)
        : m_waitedHandles{waitedHandles}
        , m_keyed{keyed} {
        iterate(nodep);
        addWrites(nullptr);
    }
    ~TimingFinishVisitor() override = default;
    const std::vector<std::pair<AstNodeStmt*, AstScope*>>& writeps() const { return m_writeps; }
};

// ######################################################################
//  Find the variables a dynamic trigger reads, and the elements, bits and sizes it selects from
//  them, if it only reads those, so its evaluation may be skipped while they keep their values
//  (see VlDynamicTriggerScheduler::evaluationSkippable and evaluationSelects)

class TimingSkippableTriggerVisitor final : public VNVisitorConst {
    // CONSTANTS
    // Most variables a trigger skipping evaluation reads, the handles on the way included
    static constexpr size_t MAX_LINKS = 8;
    // Largest variable whose value a skipping wait copies and compares: comparing a larger one,
    // such as an array each of many waiters reads one element of, may cost more than evaluating
    // the trigger
    static constexpr int MAX_LINK_BYTES = 8;
    // Most nodes of the elements, bits and sizes a trigger reads again at each of its evaluations,
    // each copied into the wait (see createSkippableWait), so the copies of selects nested in
    // selects, as of a computed index, stay small
    static constexpr int MAX_SELECT_NODES = 64;

    // STATE
    std::vector<AstNodeExpr*> m_handleps;  // Handles on the way to the others, outermost first
    std::vector<AstNodeExpr*> m_leafps;  // The other variables read
    // The elements, bits and sizes selected, each a small value read again as a whole at each
    // trigger evaluation (see VlComputedLink), once the variables above are found unchanged
    std::vector<AstNodeExpr*> m_selectps;
    int m_selectNodes = 0;  // The nodes of 'm_selectps'
    bool m_skippable = true;  // Whether the trigger only reads such variables
    bool m_inSelect = false;  // Under a select, read again as a whole

    // METHODS
    // Add a variable unless already added, giving up past MAX_LINKS, so the scan is bounded
    void addOnce(std::vector<AstNodeExpr*>& linkps, AstNodeExpr* const exprp) {
        for (const AstNodeExpr* const linkp : linkps) {
            if (linkp->sameTree(exprp)) return;
        }
        linkps.push_back(exprp);
        if (m_handleps.size() + m_leafps.size() + m_selectps.size() > MAX_LINKS) {
            m_skippable = false;
        }
    }
    // Add the handles a member is read through, each a variable or member holding a handle,
    // outermost first
    void addHandles(AstNodeExpr* const fromp) {
        UASSERT_OBJ(isHandleType(fromp->dtypep()), fromp,
                    "Member selected from a value other than a handle");
        if (const AstMemberRef* const memberp = VN_CAST(fromp, MemberRef)) {
            if (!memberp->access().isReadOnly()) m_skippable = false;
            addHandles(memberp->fromp());
        } else if (const AstVarRef* const refp = VN_CAST(fromp, VarRef)) {
            // A sentree from a cycle delay of a synchronous drive may write it
            if (!refp->access().isReadOnly()) m_skippable = false;
        } else {
            m_skippable = false;
        }
        if (m_skippable) addOnce(m_handleps, fromp);
    }

    // VISITORS
    // Whether a variable is only read as a value, which may be a handle compared rather than
    // read through
    bool isLeaf(const VAccess access, const AstNodeDType* const dtypep) {
        if (access.isReadOnly() && (isValueType(dtypep) || isHandleType(dtypep))) return true;
        m_skippable = false;
        return false;
    }
    void visit(AstVarRef* nodep) override {
        if (isLeaf(nodep->access(), nodep->dtypep())) addOnce(m_leafps, nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (!isLeaf(nodep->access(), nodep->dtypep())) return;
        addHandles(nodep->fromp());
        addOnce(m_leafps, nodep);
    }
    // An element, bits or the size selected from a variable, of a small value: the variable is
    // read through what it is selected from, of any type, and the index as other variables
    void visitSelect(AstNodeExpr* const nodep, AstNodeExpr* const fromp,
                     AstNodeExpr* const indexp) {
        if (!isValueType(nodep->dtypep())) {
            m_skippable = false;
            return;
        }
        {
            VL_RESTORER(m_inSelect);
            m_inSelect = true;
            iterateFrom(fromp);
            if (m_skippable && indexp) iterateConst(indexp);
        }
        if (!m_skippable) return;
        // Read again only where the trigger reads it, under the conditions of the operators
        // evaluating it only on a condition, as those V3Unknown guards a select that may be out of
        // range with: so the operator outermost of those is read again instead
        AstNodeExpr* linkp = nodep;
        for (AstNodeExpr *childp = nodep, *parentp = VN_CAST(nodep->backp(), NodeExpr); parentp;
             childp = parentp, parentp = VN_CAST(parentp->backp(), NodeExpr)) {
            if (evaluatesOnCondition(parentp, childp)) linkp = parentp;
        }
        for (const AstNodeExpr* const selectp : m_selectps) {
            if (selectp->sameTree(linkp)) return;
        }
        if (linkp->isLargerThan(MAX_SELECT_NODES - m_selectNodes)) {
            m_skippable = false;
            return;
        }
        // The operators around it may compute a wide value too (see iterateFrom). Bounded by
        // MAX_SELECT_NODES.
        if (linkp != nodep && linkp->exists([](const AstNodeExpr* exprp) {
                return exprp->isWide() && !VN_IS(exprp, NodeVarRef) && !VN_IS(exprp, MemberRef)
                       && !VN_IS(exprp, ArraySel) && !VN_IS(exprp, Const);
            })) {
            m_skippable = false;
            return;
        }
        m_selectNodes += linkp->nodeCount();
        addOnce(m_selectps, linkp);
    }
    // Whether 'parentp' evaluates its operand 'childp' only on a condition
    static bool evaluatesOnCondition(const AstNodeExpr* const parentp,
                                     const AstNodeExpr* const childp) {
        if (const AstCond* const condp = VN_CAST(parentp, Cond)) {
            return childp != condp->condp();
        }
        if (VN_IS(parentp, LogAnd) || VN_IS(parentp, LogOr) || VN_IS(parentp, LogIf)) {
            return childp == VN_AS(parentp, NodeBiop)->rhsp();
        }
        return false;
    }
    // What a select reads from: a variable or member read, or an element of one. A wide value
    // computed on the way, as an element of a queue, is computed into a temporary before the
    // statement (see V3Premit), so read again it would not change: only storage is read in
    // place, a variable, a member, or an element of a fixed array.
    void iterateFrom(AstNodeExpr* const fromp) {
        if (const AstVarRef* const refp = VN_CAST(fromp, VarRef)) {
            if (!refp->access().isReadOnly()) m_skippable = false;
        } else if (const AstMemberRef* const memberp = VN_CAST(fromp, MemberRef)) {
            if (!memberp->access().isReadOnly()) m_skippable = false;
            if (m_skippable) addHandles(memberp->fromp());
        } else if (VN_IS(fromp, ArraySel) || VN_IS(fromp, DynArraySel) || VN_IS(fromp, QueueSel)) {
            AstNodeSel* const selp = VN_AS(fromp, NodeSel);
            if (!VN_IS(selp, ArraySel) && selp->isWide()) m_skippable = false;
            if (m_skippable) iterateFrom(selp->fromp());
            if (m_skippable) iterateConst(selp->bitp());
        } else {
            m_skippable = false;
        }
    }
    void visit(AstArraySel* nodep) override { visitSelect(nodep, nodep->fromp(), nodep->bitp()); }
    void visit(AstDynArraySel* nodep) override {
        visitSelect(nodep, nodep->fromp(), nodep->bitp());
    }
    void visit(AstQueueSel* nodep) override { visitSelect(nodep, nodep->fromp(), nodep->bitp()); }
    void visit(AstSel* nodep) override {
        // Bits of a small value are read with the value
        if (isValueType(nodep->fromp()->dtypep())) {
            visitOperator(nodep);
        } else {
            visitSelect(nodep, nodep->fromp(), nodep->lsbp());
        }
    }
    void visit(AstCMethodHard* nodep) override {
        // The size of a queue or dynamic array, and no other method
        if (nodep->method() == VCMethod::DYN_SIZE && !nodep->pinsp()) {
            visitSelect(nodep, nodep->fromp(), nullptr);
        } else {
            m_skippable = false;
        }
    }
    void visit(AstConst*) override {}
    void visit(AstNodeUniop* nodep) override { visitOperator(nodep); }
    void visit(AstNodeBiop* nodep) override { visitOperator(nodep); }
    void visit(AstNodeTriop* nodep) override { visitOperator(nodep); }
    void visit(AstNode*) override { m_skippable = false; }
    void visitOperator(AstNodeExpr* const nodep) {
        if (!nodep->isPure()) m_skippable = false;
        // A wide value computed under a select is computed before the statement (see iterateFrom)
        if (m_inSelect && nodep->isWide()) m_skippable = false;
        if (m_skippable) iterateChildrenConst(nodep);
    }

public:
    static bool isHandleType(const AstNodeDType* const dtypep) {
        const AstNodeDType* const skipp = dtypep->skipRefp();
        return VN_IS(skipp, ClassRefDType) || VN_IS(skipp, IfaceRefDType);
    }
    // Whether a variable of the type keeps its storage, and copying and comparing its value is
    // cheap: a scalar or packed value of at most MAX_LINK_BYTES
    static bool isValueType(const AstNodeDType* const dtypep) {
        const AstNodeDType* const skipp = dtypep->skipRefp();
        if (skipp->widthTotalBytes() > MAX_LINK_BYTES) return false;
        if (const AstBasicDType* const basicp = VN_CAST(skipp, BasicDType)) {
            return !basicp->isString() && !basicp->isEvent() && !basicp->isOpaque();
        }
        return VN_IS(skipp, PackArrayDType) || VN_IS(skipp, EnumDType)
               || (VN_IS(skipp, StructDType) && VN_AS(skipp, StructDType)->packed());
    }

    // CONSTRUCTORS
    explicit TimingSkippableTriggerVisitor(const AstSenTree* const sentreep) {
        for (const AstSenItem* itemp = sentreep->sensesp(); itemp && m_skippable;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            if (itemp->edgeType() == VEdgeType::ET_EVENT || !itemp->sensp()) {
                m_skippable = false;
                break;
            }
            iterateConst(itemp->sensp());
            if (itemp->condp() && m_skippable) iterateConst(itemp->condp());
        }
    }
    // The variables read, or empty if the trigger does not only read variables: first the
    // handles read through, outermost first, then the variables read as values, then the
    // elements, bits and sizes selected, which are only read while those are unchanged
    std::vector<AstNodeExpr*> linkps() const {
        if (!m_skippable) return {};
        std::vector<AstNodeExpr*> linkps{m_handleps};
        linkps.insert(linkps.end(), m_leafps.begin(), m_leafps.end());
        linkps.insert(linkps.end(), m_selectps.begin(), m_selectps.end());
        return linkps;
    }
    // How many of the variables are handles read through
    size_t handles() const { return m_handleps.size(); }
    // How many of the last ones are elements, bits or sizes selected
    size_t selects() const { return m_selectps.size(); }
};

// ######################################################################
//  Find the one value a dynamic trigger reads that stays in place, if it otherwise only reads
//  tracked variables (see TimingHandleVisitor), so its evaluation may wait until the value
//  changed or a tracked variable was written (see VlDynamicTriggerScheduler::evaluationWatched)

class TimingWatchedTriggerVisitor final : public VNVisitorConst {
    // CONSTANTS
    // Most members and elements selected on the way, as the null check clones each prefix
    static constexpr int MAX_SELECTS = 16;
    // Most tracked variables a write compares (see VlSkippableLinks)
    static constexpr size_t MAX_LINKS = 8;

    // STATE
    const TimingHandleVisitor& m_handles;  // The tracked variables
    AstNodeExpr* m_valuep = nullptr;  // The value read, an element of an unpacked array
    std::vector<AstNodeExpr*> m_linkps;  // The tracked variables read, outermost handles first
    std::unordered_set<const AstVar*> m_readVarps;  // Their variables
    int m_selects = 0;  // Members and elements selected on the way to the variables read
    bool m_watchable = true;  // Whether the trigger only reads the value and tracked variables
    string m_reason;  // Why it does not, for debug

    // METHODS
    void notWatchable(const AstNode* const nodep, const string& why) {
        if (m_watchable) m_reason = why + " " + nodep->prettyTypeNameQ();
        m_watchable = false;
    }
    // Whether the variable holds values in place, which nothing else may write unseen: not a
    // variable of a task or function, whose storage another process may outlive, nor one written
    // while evaluating triggers, as the value is compared between trigger evaluations
    bool holdsValues(const AstVar* const varp) const {
        return !varp->isFuncLocal() && !m_handles.writtenByTriggers(varp);
    }
    // Whether the expression reads a fixed unpacked array of values that stays in place
    bool isValueArray(const AstNodeExpr* const exprp) const {
        const AstUnpackArrayDType* const arrayp
            = VN_CAST(exprp->dtypep()->skipRefp(), UnpackArrayDType);
        if (!arrayp || !TimingSkippableTriggerVisitor::isValueType(arrayp->subDTypep())) {
            return false;
        }
        if (const AstMemberRef* const memberp = VN_CAST(exprp, MemberRef)) {
            return holdsValues(memberp->varp());
        }
        const AstVarRef* const refp = VN_CAST(exprp, VarRef);
        return refp && holdsValues(refp->varp());
    }
    // Note the value read, which must be the only one
    void setValue(AstNodeExpr* const nodep) {
        if (m_valuep && !m_valuep->sameTree(nodep)) notWatchable(nodep, "reads another value");
        m_valuep = nodep;
    }
    // Note a tracked variable read, once. A write of a tracked variable only resumes the wait
    // to evaluate its trigger if one of them changed (see VlSkippableLinks), so they are few,
    // and handles or small values, as each waiter keeps a copy of each, not arrays of handles,
    // nor reached through an element of one, whose storage may move.
    void addRead(AstNodeExpr* const nodep, const AstVar* const varp) {
        if (TimingHandleVisitor::isHandleArrayDType(nodep->dtypep())) {
            notWatchable(nodep, "reads an array of handles");
            return;
        }
        if (!TimingSkippableTriggerVisitor::isHandleType(nodep->dtypep())
            && !TimingSkippableTriggerVisitor::isValueType(nodep->dtypep())) {
            notWatchable(nodep, "reads a tracked variable too large to copy");
            return;
        }
        for (const AstNodeExpr* const linkp : m_linkps) {
            if (linkp->sameTree(nodep)) return;
        }
        if (m_linkps.size() >= MAX_LINKS) {
            notWatchable(nodep, "reads too many tracked variables up to");
            return;
        }
        m_readVarps.emplace(varp);
        m_linkps.push_back(nodep);
    }
    // Iterate a handle selected from, on the way to the value or a tracked variable
    void iterateFrom(AstNodeExpr* const fromp) {
        if (++m_selects > MAX_SELECTS) notWatchable(fromp, "selects too many from");
        if (m_watchable) iterateConst(fromp);
    }

    // VISITORS
    void visit(AstArraySel* nodep) override {
        if (isValueArray(nodep->fromp())) {
            // The element is the value read, selected by tracked variables, of an array reached
            // through tracked handles if a member
            setValue(nodep);
            if (const AstMemberRef* const memberp = VN_CAST(nodep->fromp(), MemberRef)) {
                iterateFrom(memberp->fromp());
            }
            if (m_watchable) iterateConst(nodep->bitp());
            return;
        }
        notWatchable(nodep, "selects an element not watched of");
    }
    void visit(AstMemberRef* nodep) override {
        // A pure expression may still write, as the handle a cycle delay drives through
        if (!nodep->access().isReadOnly() || !m_handles.isTracked(nodep->varp())) {
            notWatchable(nodep, nodep->access().isReadOnly() ? "reads untracked" : "writes");
            return;
        }
        // The handles reaching it come first
        iterateFrom(nodep->fromp());
        addRead(nodep, nodep->varp());
    }
    void visit(AstVarRef* nodep) override {
        if (!nodep->access().isReadOnly() || !m_handles.isTracked(nodep->varp())) {
            notWatchable(nodep, nodep->access().isReadOnly() ? "reads untracked" : "writes");
            return;
        }
        addRead(nodep, nodep->varp());
    }
    void visit(AstConst*) override {}
    void visit(AstNodeUniop* nodep) override { iterateChildrenConst(nodep); }
    void visit(AstNodeBiop* nodep) override { iterateChildrenConst(nodep); }
    void visit(AstNodeTriop* nodep) override { iterateChildrenConst(nodep); }
    void visit(AstNode* nodep) override { notWatchable(nodep, "reads"); }

public:
    // CONSTRUCTORS
    TimingWatchedTriggerVisitor(const AstSenTree* const sentreep,
                                const TimingHandleVisitor& handles)
        : m_handles{handles} {
        for (const AstSenItem* itemp = sentreep->sensesp(); itemp && m_watchable;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            // The trigger of an edge or a level only changes when what it reads does, as
            // evaluating it as when polling would find
            const VEdgeType edge = itemp->edgeType();
            const bool edgeOrLevel = edge == VEdgeType::ET_TRUE || edge == VEdgeType::ET_CHANGED
                                     || edge == VEdgeType::ET_BOTHEDGE
                                     || edge == VEdgeType::ET_POSEDGE
                                     || edge == VEdgeType::ET_NEGEDGE;
            if (!edgeOrLevel || !itemp->sensp() || !itemp->sensp()->isPure()) {
                notWatchable(itemp, edgeOrLevel ? "has effects in" : "is not an edge or level");
                break;
            }
            iterateConst(itemp->sensp());
            if (AstNodeExpr* const condp = itemp->condp()) {
                if (!condp->isPure()) notWatchable(itemp, "has effects in");
                if (m_watchable) iterateConst(condp);
            }
        }
        if (!m_valuep) notWatchable(sentreep, "reads no value in");
    }
    // The value read, or nullptr if the trigger does not only read it and tracked variables
    AstNodeExpr* valuep() const { return m_watchable ? m_valuep : nullptr; }
    // The tracked variables read
    const std::unordered_set<const AstVar*>& readVarps() const { return m_readVarps; }
    // The references to them, outermost handles first
    const std::vector<AstNodeExpr*>& linkps() const { return m_linkps; }
    // Why the trigger may not watch a value, for debug
    const string& reason() const { return m_reason; }
};

// ######################################################################
//  Targets of delayed nonblocking assignments whose unchanged updates need not be scheduled

// The state of such a target (see TimingControlVisitor::skipUnchangedUpdate)
struct TimingUnchangedNbaTarget final {
    // The value it holds once its pending updates are made, with a set bit above it, zero until an
    // update is scheduled
    AstVarScope* lastVscp = nullptr;
    // The delay of its updates in ticks, and the index of that delay among those of all such
    // targets
    uint64_t ticks = 0;
    uint32_t delayIndex = 0;
};

// Find the targets of nonblocking assignments with an intra-assignment delay that need not
// schedule an update not changing the value the target will hold. The value a variable holds
// once its pending updates are made is the value of the last one scheduled when they are made
// in the order they were scheduled, and nothing else writes it meanwhile. The updates of such
// assignments due at the same time are made in the order they were scheduled (IEEE 1800-2023
// 4.6, 10.4.2), so with the same constant nonzero delay, all are made in that order. An update
// to the value the variable will hold then changes nothing, so makes no update event (IEEE
// 1800-2023 4.3), so no process waits on it, and is not observable, but for its time slot,
// which is kept (see VlDelayScheduler::keepNbaTimeSlot). So a target qualifies if every write of
// it is the whole variable written by such an assignment, all with the same delay, all in one
// process sensitive to edges only, in the active region set, and nothing else may write it: no
// force, VPI, DPI, user C++ (but the std package's), SystemC or C++ harness, and its type is
// integral or packed. A static initializer of the target runs before any process, so may write it
// too.
class TimingUnchangedNbaVisitor final : public VNVisitorConst {
    // TYPES
    struct Candidate final {
        const AstAlways* alwaysp = nullptr;  // The process of its assignments
        uint64_t ticks = 0;  // Their delay in ticks
        std::vector<const AstAssignDly*> sitesp;  // Its assignments
        bool rejected = false;  // Does not qualify
    };

    // STATE
    std::unordered_map<const AstVarScope*, size_t> m_indices;  // Index in m_candidates
    // Each variable written, in order of the first write, for deterministic temporaries
    std::vector<std::pair<AstVarScope*, Candidate>> m_candidates;
    const AstScope* m_scopep = nullptr;  // Current scope
    const AstActive* m_activep = nullptr;  // Current active
    const AstNode* m_procp = nullptr;  // NodeProcedure/NodeFTask/CFunc we are under
    bool m_underFork = false;  // Under a fork
    bool m_userCode = false;  // Has user C++ code, which may write any variable
    const AstAssignDly* m_sitep = nullptr;  // Qualifying assignment whose target is visited
    uint64_t m_siteTicks = 0;  // The delay of m_sitep in ticks

    // Result
    std::unordered_map<const AstAssignDly*, TimingUnchangedNbaTarget> m_sites;
    size_t m_statTargets = 0;  // Number of qualifying targets
    size_t m_statLastVars = 0;  // Number of variables keeping their values

    // METHODS
    Candidate& candidate(AstVarScope* vscp) {
        const auto pair = m_indices.emplace(vscp, m_candidates.size());
        if (pair.second) m_candidates.emplace_back(vscp, Candidate{});
        return m_candidates[pair.first->second].second;
    }
    // Whether a write of 'vscp' by an assignment as below may be the only kind of write of it
    static bool targetQualifies(const AstVarScope* vscp) {
        const AstVar* const varp = vscp->varp();
        if (varp->isSigPublic() || varp->isSigUserRdPublic() || varp->isSigUserRWPublic()
            || varp->isForced() || varp->isWrittenByDpi() || varp->isSc() || varp->isPrimaryIO()) {
            return false;
        }
        const AstModule* const modp = VN_CAST(vscp->scopep()->modp(), Module);
        return modp && !modp->isProgram() && varp->dtypep()->skipRefp()->isIntegralOrPacked();
    }
    // Whether 'nodep' may be an assignment as above, so set its delay in m_site*
    bool siteQualifies(const AstAssignDly* nodep) {
        if (!m_scopep || !m_activep || m_underFork || !VN_IS(m_procp, Always)) return false;
        const AstSenTree* const sentreep = m_activep->sentreep();
        if (!sentreep || !sentreep->sensesp() || !sentreep->hasOnlyEdges()) return false;
        const AstVarRef* const lhsp = VN_CAST(nodep->lhsp(), VarRef);
        if (!lhsp || !lhsp->varScopep() || lhsp->varScopep()->scopep() != m_scopep) return false;
        if (nodep->rhsp()->width() != lhsp->width()) return false;
        const AstDelay* const delayp = VN_CAST(nodep->timingControlp(), Delay);
        if (!delayp || delayp->isCycleDelay() || delayp->rhsp() || delayp->stmtsp()) return false;
        if (!VN_IS(delayp->lhsp(), Const)) return false;
        uint64_t ticksPerUnit = 1;
        AstNodeExpr* const ticksp = V3Timing::delayToTicks(delayp->lhsp()->cloneTree(false),
                                                           delayp->timeunit(), &ticksPerUnit);
        const AstConst* const constp = VN_CAST(ticksp, Const);
        // A delay in ticks representable in 64 bits, as scheduled (see delayPhase)
        const bool qualifies
            = constp && !constp->isZero() && constp->width() <= 64
              && constp->toUQuad() <= std::numeric_limits<uint64_t>::max() / ticksPerUnit;
        if (qualifies) m_siteTicks = constp->toUQuad() * ticksPerUnit;
        VL_DO_DANGLING(ticksp->deleteTree(), ticksp);
        return qualifies;
    }
    void addSite(AstVarScope* vscp) {
        Candidate& cand = candidate(vscp);
        if (cand.rejected) return;
        if (cand.sitesp.empty()) {
            if (!targetQualifies(vscp)) {
                cand.rejected = true;
                return;
            }
            cand.alwaysp = VN_AS(m_procp, Always);
            cand.ticks = m_siteTicks;
        } else if (cand.alwaysp != m_procp || cand.ticks != m_siteTicks) {
            cand.rejected = true;
            return;
        }
        cand.sitesp.push_back(m_sitep);
    }

    // VISITORS
    void visit(AstScope* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstActive* nodep) override {
        VL_RESTORER(m_activep);
        m_activep = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER(m_procp);
        VL_RESTORER(m_underFork);
        m_procp = nodep;
        m_underFork = false;
        iterateChildrenConst(nodep);
    }
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_procp);
        m_procp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstFork* nodep) override {
        VL_RESTORER(m_underFork);
        m_underFork = true;
        iterateChildrenConst(nodep);
    }
    // User C++ code may write any variable, but that of the std package (see V3Class naming its
    // classes), which writes none
    void userCode() {
        const AstNodeModule* modp = m_scopep ? m_scopep->modp() : nullptr;
        if (const AstClassPackage* const packagep = VN_CAST(modp, ClassPackage)) {
            modp = packagep->classp();
        }
        const AstPackage* const stdp = v3Global.rootp()->stdPackagep();
        if (modp && stdp
            && (modp == stdp || VString::startsWith(modp->name(), stdp->name() + "__03A__03A"))) {
            return;
        }
        m_userCode = true;
    }
    void visit(AstCStmtUser* nodep) override {
        userCode();
        iterateChildrenConst(nodep);
    }
    void visit(AstCExprUser* nodep) override {
        userCode();
        iterateChildrenConst(nodep);
    }
    void visit(AstAssignDly* nodep) override {
        if (!siteQualifies(nodep)) {
            iterateChildrenConst(nodep);
            return;
        }
        {
            VL_RESTORER(m_sitep);
            m_sitep = nodep;
            iterateConst(nodep->lhsp());
        }
        iterateConst(nodep->rhsp());
        iterateAndNextConstNull(nodep->timingControlp());
    }
    void visit(AstVarRef* nodep) override {
        AstVarScope* const vscp = nodep->varScopep();
        if (!vscp || !nodep->access().isWriteOrRW()) return;
        if (m_sitep && m_sitep->lhsp() == nodep) {
            addSite(vscp);
        } else if (!VN_IS(m_procp, InitialStatic)) {
            candidate(vscp).rejected = true;
        }
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit TimingUnchangedNbaVisitor(AstNetlist* nodep) {
        iterateConst(nodep);
        if (m_userCode) return;
        // The values kept beside the targets, shared by the scopes of a module
        V3SharedTmps lastTmps{"__VnbaLast", VVarType::MODULETEMP};
        std::unordered_set<const AstVar*> lastVarps;
        std::map<uint64_t, uint32_t> delayIndices;
        for (const auto& pair : m_candidates) {
            AstVarScope* const vscp = pair.first;
            const Candidate& cand = pair.second;
            if (cand.rejected || cand.sitesp.empty()) continue;
            const auto indexPair = delayIndices.emplace(cand.ticks, delayIndices.size());
            if (indexPair.first->second >= VL_NBA_KEPT_DELAYS) {
                delayIndices.erase(indexPair.first);
                continue;
            }
            ++m_statTargets;
            TimingUnchangedNbaTarget target;
            // A temporary, so zero initially
            target.lastVscp = lastTmps.make(vscp->fileline(), vscp->scopep(), vscp->width() + 1,
                                            vscp->varp()->name());
            lastVarps.insert(target.lastVscp->varp());
            target.ticks = cand.ticks;
            target.delayIndex = indexPair.first->second;
            for (const AstAssignDly* const sitep : cand.sitesp) m_sites.emplace(sitep, target);
        }
        m_statLastVars = lastVarps.size();
    }
    ~TimingUnchangedNbaVisitor() override {
        V3Stats::addStat("Timing, delayed NBA targets skipping unchanged updates", m_statTargets);
        V3Stats::addStat("Timing, delayed NBA target value variables", m_statLastVars);
    }
    // The qualifying assignments, and the state of their targets
    std::unordered_map<const AstAssignDly*, TimingUnchangedNbaTarget>& sites() { return m_sites; }
};

// ######################################################################
//  Transform nodes affected by timing

class TimingControlVisitor final : public VNVisitor {
    // NODE STATE
    //  Ast{Initial,NodeCCall,Fork,NodeAssign}::user1() -> bool.         Set true if the node has
    //                                                                   been processed.
    //  AstAssignW::user1()                             -> bool.         Set true if the assignment
    //                                                                   represents the net delay
    //  AstSenTree::user1()                             -> AstVarScope*. Trigger scheduler assigned
    //                                                                   to this sentree
    //  Ast{NodeProcedure,CFunc,ForkItem}::user2()      -> bool.         Set true if process/task
    //                                                                   is suspendable
    //  Ast{EventControl}::user2()                      -> bool.         Set true if event control
    //                                                                   should immediately be
    //                                                                   committed
    //  AstSenTree::user2()                             -> AstCExpr*.    Debug info passed to the
    //                                                                   timing schedulers
    // const VNUser1InUse m_user1InUse;      (Allocated for use in SuspendableVisitor)
    // const VNUser2InUse m_user2InUse;      (Allocated for use in SuspendableVisitor)

    // STATE
    // Current context
    AstNetlist* const m_netlistp;  // Root node
    AstTopScope* const m_topScopep = m_netlistp->topScopep();  // The AstTopScope
    AstScope* const m_scopeTopp = m_topScopep->scopep();  // Scope at the top
    AstClass* m_classp = nullptr;  // Current class
    AstScope* m_scopep = nullptr;  // Current scope
    AstActive* m_activep = nullptr;  // Current active
    AstNode* m_procp = nullptr;  // NodeProcedure/CFunc/ForkItem we're under
    bool m_underWith = false;  // Under the 'with' clause of an array method, a C++ lambda
    bool m_hasProcess = false;  // True if current scope has a VlProcess handle available
    int m_forkCnt = 0;  // Number of forks inside a module
    bool m_hasStaticZeroDelay = false;  // True if we have a static #0 delay
    std::vector<FileLine*> m_unknownDelayFlps;  // Locations of AstDelay with non-constant value
    // Delayed nonblocking assignments skipping unchanged updates, and the state of their targets
    std::unordered_map<const AstAssignDly*, TimingUnchangedNbaTarget> m_unchangedNbas;
    // The functions a call may call, for forks in the functions a procedure calls
    std::unique_ptr<V3CallTargets> m_callTargetsp;
    // Function -> Whether it, or a function it may call, has a fork starting late
    enum class ForksLate : uint8_t { WALKING, NO, YES };
    std::unordered_map<const AstCFunc*, ForksLate> m_funcForksLate;
    // Functions found to fork nothing but through a function still being walked, not yet known
    std::vector<const AstCFunc*> m_forksLatePending;
    size_t m_statUnchangedNbaSites = 0;  // Number of those assignments

    // Unique names
    V3UniqueNames m_dlyforkNames{"__Vdlyfork"};  // Names for temp AssignW vars
    V3UniqueNames m_intraValueNames{"__Vintraval"};  // Intra assign delay value var names
    V3UniqueNames m_intraIndexNames{"__Vintraidx"};  // Intra assign delay index var names
    V3UniqueNames m_intraLsbNames{"__Vintralsb"};  // Intra assign delay LSB var names
    V3UniqueNames m_intraHandleNames{"__Vintrahnd"};  // Intra assign delay handle var names
    V3UniqueNames m_trigSchedNames{"__VtrigSched"};  // Trigger scheduler name generator
    V3UniqueNames m_dynTrigNames{"__VdynTrigger"};  // Dynamic trigger name generator
    V3UniqueNames m_eventCountNames{"__VeventCount"};  // Event control count var names
    V3UniqueNames m_handlePrevNames{"__VhandlePrev"};  // Handle values before writes
    // Module level temporary variables, shared by instances
    V3SharedTmps m_assignWTmps{"__VassignWtmp", VVarType::MODULETEMP};  // Delayed AssignW values
    V3SharedTmps m_assignWGens{"__VassignWgen", VVarType::MODULETEMP};  // AssignW generations
    // Combinational active flags
    V3SharedTmps m_combActive{"__VcombActive", VVarType::MODULETEMP};

    // DTypes
    AstBasicDType* m_forkDtp = nullptr;  // Fork variable type
    AstBasicDType* m_trigSchedDtp = nullptr;  // Trigger scheduler type

    // CONSTANTS
    // Most handles in a chain of a listed wait (see notListedReason)
    static constexpr int MAX_HANDLE_LINKS = 16;
    // Why a wait whose 'iff' has effects is not listed (see notListedReason)
    static constexpr const char* IFF_EFFECTS_REASON = "'iff' with effects";

    // Timing-related globals
    AstVarScope* m_delaySchedp = nullptr;  // Global delay scheduler
    AstVarScope* m_dynamicSchedp = nullptr;  // Global dynamic trigger scheduler
    AstSenTree* m_delaySensesp = nullptr;  // Domain to trigger if a delayed coroutine is resumed
    AstSenTree* m_dynamicSensesp = nullptr;  // Domain to trigger if a dynamic trigger is set

    // Other
    SenTreeFinder m_finder{m_netlistp};  // Sentree finder and uniquifier
    // Tracked class and interface handles, if any wait on an event through handles
    const std::unique_ptr<const TimingHandleVisitor> m_handlesp;
    std::unordered_set<const AstVar*> m_waitedHandles;  // Tracked handles waited through
    SenExprBuilder* m_senExprBuilderp = nullptr;  // Sens expression builder for current m_scope
    // Sentrees of the 'wait fork' controls not lowered yet, which wait on the fork-done event of
    // their process instead of polling
    std::unordered_set<const AstSenTree*> m_forkWaitSenTreeps;

    // Stats
    size_t m_statZeroDelays = 0;  // Number of statically known #0 delays
    size_t m_statConstDelays = 0;  // Number of statically known #const (non-zero) delays
    size_t m_statVariableDelays = 0;  // Number of delays with value unknown at compile time
    size_t m_statSuspendableProcs = 0;  // Number of suspendable processes
    size_t m_statEventListWaits = 0;  // Number of event controls on an event's wait list
    size_t m_statQueueWaits = 0;  // Number of event controls on a wait queue
    size_t m_statForkWaits = 0;  // Number of 'wait fork' on the fork-done event of the process
    size_t m_statHandleEventWaits = 0;  // Number of event controls on an interface event's list
    size_t m_statClassEventWaits = 0;  // Number of event controls on a class object event's list
    size_t m_statSkippableWaits = 0;  // Number of event controls that may skip trigger evaluation
    size_t m_statSelectLinks = 0;  // Elements, bits and sizes such event controls read again
    size_t m_statWatchedWaits = 0;  // Number of event controls evaluated on value changes
    // Number of event controls on an event of an array element, read in place (see SenExprBuilder)
    size_t m_statInPlaceEvents = 0;
    size_t m_statHandleWrites = 0;  // Number of writes of tracked handles notifying the scheduler
    size_t m_statHandleChangedWrites = 0;  // Number of those notifying only if the value changed
    size_t m_statHandleEffectWaits = 0;  // Number of those event controls whose 'iff' has effects
    size_t m_statHandlePolledWaits = 0;  // Number of event controls on clocking events polled
    size_t m_statClassPolledWaits = 0;  // Number of event controls on class events polled

    // METHODS
    // Replace valuep of a statement with a temporary assigned just before beforep. A pending
    // update (NBA or '->>' with a timing control) keeps its own value.
    void replaceWithIntermediate(AstNodeStmt* nodep, AstNode* beforep, AstNodeExpr* valuep,
                                 const std::string& name, bool pending) {
        FileLine* const flp = nodep->fileline();
        AstVarScope* const newvscp = createTemp(flp, name, valuep->dtypep());
        if (!VN_IS(m_procp, NodeProcedure)) {
            // The new vars are locals of the function or fork item, as each of its runs needs its
            // own, and only a process is not re-entered. They are passed to forked processes by
            // value.
            localizeVars(m_procp, {newvscp});
        } else if (pending) {
            newvscp->forkByValue(true);
        }
        valuep->replaceWith(new AstVarRef{flp, newvscp, VAccess::READ});
        beforep->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, newvscp, VAccess::WRITE}, valuep});
    }
    // Pending updates evaluate the indices selecting the target now (IEEE 1800-2023 10.4.2), in
    // order, each as a whole, also the selects and function calls in it. So follow the selects of
    // the target up from the variable, not into their indices. As an example, this transforms
    // 'x[a[i]][f(j)] <= #1 y' into 't0 = a[i]; t1 = f(j); x[t0][t1] <= #1 y'.
    // The class or virtual interface handles the target is a member of are evaluated now too.
    // V3Const has split NBAs to concatenations, also streamed, into NBAs to each part.
    void evaluateTargetIndicesNow(AstNodeStmt* nodep, AstNode* beforep, AstNodeExpr* targetp) {
        for (AstNode* exprp = targetp->baseFromp(true); exprp != nodep;
             exprp = exprp->firstAbovep()) {
            if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                // widthp should be const
                if (!VN_IS(selp->lsbp(), Const)) {
                    replaceWithIntermediate(nodep, beforep, selp->lsbp(),
                                            m_intraLsbNames.get(nodep), true);
                }
            } else if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                if (!VN_IS(selp->bitp(), Const)) {
                    replaceWithIntermediate(nodep, beforep, selp->bitp(),
                                            m_intraIndexNames.get(nodep), true);
                }
            } else if (const AstMemberRef* const memberp = VN_CAST(exprp, MemberRef)) {
                AstNodeExpr* const handlep = memberp->fromp();
                const AstNodeDType* const dtypep = handlep->dtypep()->skipRefp();
                if (VN_IS(dtypep, ClassRefDType) || VN_IS(dtypep, IfaceRefDType)) {
                    V3LinkLValue::linkLValueSet(handlep, VAccess::READ);
                    replaceWithIntermediate(nodep, beforep, handlep, m_intraHandleNames.get(nodep),
                                            true);
                }
            }
        }
    }
    // A delayed nonblocking assignment found by TimingUnchangedNbaVisitor schedules its update
    // only if it may change the value its target will hold, as 'if ({1, value} != last) { last =
    // {1, value}; <the fork scheduling the update> }', and has the delay scheduler keep the time
    // slot the update is due in either way, as branching on it costs more. 'forkp' holds the
    // update, and the value is the intermediate the update makes.
    void skipUnchangedUpdate(AstAssignDly* nodep, AstNodeStmt* forkp) {
        const auto it = m_unchangedNbas.find(nodep);
        if (it == m_unchangedNbas.end()) return;
        const TimingUnchangedNbaTarget& target = it->second;
        FileLine* const flp = nodep->fileline();
        AstVarScope* const valueVscp = VN_AS(nodep->rhsp(), VarRef)->varScopep();
        const auto newMarkedp = [&]() {
            AstConcat* const concatp = new AstConcat{flp, new AstConst{flp, AstConst::BitTrue{}},
                                                     new AstVarRef{flp, valueVscp, VAccess::READ}};
            concatp->dtypeFrom(target.lastVscp);
            return concatp;
        };
        AstNodeExpr* const condp
            = new AstNeq{flp, newMarkedp(), new AstVarRef{flp, target.lastVscp, VAccess::READ}};
        condp->dtypeSetBit();
        // With the delay the update is scheduled with (see scheduledDelayp)
        AstCMethodHard* const keepp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE},
            VCMethod::SCHED_KEEP_NBA_TIME_SLOT, new AstConst{flp, target.delayIndex}};
        keepp->addPinsp(new AstConst{flp, AstConst::Unsized64{}, target.ticks});
        keepp->dtypeSetVoid();
        AstIf* const ifp = new AstIf{flp, condp};
        forkp->replaceWith(ifp);
        ifp->addHereThisAsNext(keepp->makeStmt());
        ifp->addThensp(
            new AstAssign{flp, new AstVarRef{flp, target.lastVscp, VAccess::WRITE}, newMarkedp()});
        ifp->addThensp(forkp);
        ++m_statUnchangedNbaSites;
    }
    // The process executing a pending update evaluates its delay (IEEE 1800-2023 4.9.4), not the
    // forked process, if it has side effects, e.g. calling a function that checks its process. A
    // pure one is evaluated as the forked process starts, at once.
    void evaluateImpureDelayNow(AstNodeStmt* nodep, AstNode* beforep, AstNode* timingp) {
        if (AstDelay* const delayp = VN_CAST(timingp, Delay)) {
            if (!delayp->lhsp()->isPure()) {
                replaceWithIntermediate(nodep, beforep, delayp->lhsp(),
                                        m_intraValueNames.get(nodep), true);
            }
        }
    }
    static bool staticallyNonZeroDelay(const AstNodeExpr* valuep) {
        if (const AstConst* const constp = VN_CAST(valuep, Const)) return !constp->isZero();
        if (const AstCond* const condp = VN_CAST(valuep, Cond)) {
            return staticallyNonZeroDelay(condp->thenp())
                   && staticallyNonZeroDelay(condp->elsep());
        }
        if (const AstMul* const mulp = VN_CAST(valuep, Mul)) {
            const AstConst* const lhsConstp = VN_CAST(mulp->lhsp(), Const);
            const AstConst* const rhsConstp = VN_CAST(mulp->rhsp(), Const);
            if (lhsConstp && !lhsConstp->isZero()) return staticallyNonZeroDelay(mulp->rhsp());
            if (rhsConstp && !rhsConstp->isZero()) return staticallyNonZeroDelay(mulp->lhsp());
        }
        return false;
    }
    // Creates the global delay scheduler variable
    AstVarScope* getCreateDelayScheduler() {
        if (m_delaySchedp) return m_delaySchedp;
        auto* const dlySchedDtp = new AstBasicDType{
            m_scopeTopp->fileline(), VBasicDTypeKwd::DELAY_SCHEDULER, VSigning::UNSIGNED};
        m_netlistp->typeTablep()->addTypesp(dlySchedDtp);
        m_delaySchedp = m_topScopep->createTemp("__VdlySched", dlySchedDtp);
        // Delay scheduler has to be accessible from top
        m_delaySchedp->varp()->sigPublic(true);
        m_netlistp->delaySchedulerp(m_delaySchedp->varp());
        return m_delaySchedp;
    }
    // Creates the delay sentree
    AstSenTree* getCreateDelaySenTree() {
        if (m_delaySensesp) return m_delaySensesp;
        FileLine* const flp = m_scopeTopp->fileline();
        auto* const awaitingCurrentTimep
            = new AstCMethodHard{flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::READ},
                                 VCMethod::SCHED_AWAITING_CURRENT_TIME};
        awaitingCurrentTimep->dtypeSetBit();
        m_delaySensesp
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, awaitingCurrentTimep}};
        m_netlistp->topScopep()->addSenTreesp(m_delaySensesp);
        return m_delaySensesp;
    }
    // Assigns the wait sequence to 'consumedSeqp', and increases it (see VlEvent::firedSince)
    static AstAssign* newConsumeWaitSeqp(FileLine* flp, AstVarScope* consumedSeqp) {
        return new AstAssign{flp, new AstVarRef{flp, consumedSeqp, VAccess::WRITE},
                             new AstCExpr{flp, "vlSymsp->__Vm_waitSeq++", 64}};
    }
    // Creates the global dynamic trigger scheduler variable
    AstVarScope* getCreateDynamicTriggerScheduler() {
        if (m_dynamicSchedp) return m_dynamicSchedp;
        auto* const dynSchedDtp
            = new AstBasicDType{m_scopeTopp->fileline(), VBasicDTypeKwd::DYNAMIC_TRIGGER_SCHEDULER,
                                VSigning::UNSIGNED};
        m_netlistp->typeTablep()->addTypesp(dynSchedDtp);
        m_dynamicSchedp = m_topScopep->createTemp("__VdynSched", dynSchedDtp);
        return m_dynamicSchedp;
    }
    // Creates the dynamic trigger sentree
    AstSenTree* getCreateDynamicTriggerSenTree() {
        if (m_dynamicSensesp) return m_dynamicSensesp;
        FileLine* const flp = m_scopeTopp->fileline();
        auto* const awaitingCurrentTimep = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::READ},
            VCMethod::SCHED_EVALUATE};
        awaitingCurrentTimep->dtypeSetBit();
        m_dynamicSensesp
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, awaitingCurrentTimep}};
        m_netlistp->topScopep()->addSenTreesp(m_dynamicSensesp);
        return m_dynamicSensesp;
    }
    // Returns true if we are under a class or the given tree has any references to locals. These
    // are cases where static, globally-evaluated triggers are not suitable. A fork branch may run
    // as several processes at once, so its automatic variables are local to each process.
    bool needDynamicTrigger(AstNode* const nodep) const {
        const bool inForkItem = VN_IS(m_procp, ForkItem);
        return m_classp || nodep->exists([inForkItem](AstNode* const nodep) {
            if (AstNodeVarRef* varp = VN_CAST(nodep, NodeVarRef)) {
                return varp->varp()->isFuncLocal()
                       || (inForkItem && varp->varp()->lifetime().isAutomatic());
            }
            return !nodep->isPure();
        });
    }
    // Return the event variable if the sentree only waits on it, and its storage outlives the
    // wait, so the process can wait on the event's own list (IEEE 1800-2023 15.5), else nullptr.
    // That is static storage, a member of 'this' (kept alive by VL_KEEP_THIS), or any event when
    // events are assignable, as the list then shares ownership. An event reached through a class
    // or virtual interface handle is not listed, as the wait follows the handle if it changes
    // (IEEE 1800-2023 9.4.2). Neither is an 'iff' wait, whose condition is evaluated when the
    // event occurs (IEEE 1800-2023 9.4.2.3).
    static AstVarRef* listedEventp(const AstSenTree* const sentreep) {
        const AstSenItem* const itemp = sentreep->sensesp();
        if (itemp->nextp() || itemp->condp() || itemp->edgeType() != VEdgeType::ET_EVENT) {
            return nullptr;
        }
        AstVarRef* const refp = VN_CAST(itemp->sensp(), VarRef);
        if (!refp) return nullptr;
        const AstVar* const varp = refp->varp();
        if (varp->lifetime().isStatic() || varp->isClassMember() || v3Global.assignsEvents()) {
            return refp;
        }
        return nullptr;
    }
    // Return the wait queue if the sentree only waits on one, else nullptr. Only std::mailbox
    // and std::semaphore have wait queues (see V3Param::markStdMailboxInternals).
    static AstVarRef* waitQueuep(const AstSenTree* const sentreep) {
        const AstSenItem* const itemp = sentreep->sensesp();
        if (itemp->nextp() || itemp->condp()) return nullptr;
        AstVarRef* const refp = VN_CAST(itemp->sensp(), VarRef);
        if (!refp) return nullptr;
        const AstBasicDType* const basicp = refp->varp()->basicp();
        if (!basicp || !basicp->isWaitQueue()) return nullptr;
        UASSERT_OBJ(refp->varp()->isInternal(), refp,
                    "Wait queue outside std::mailbox or std::semaphore");
        return refp;
    }
    // Create the wait of an event control on the wait list of its event, or for its turn on a
    // wait queue. The event or queue is only read: the wait list it links is runtime state of
    // the scheduler, not of the design.
    AstCAwait* createEventListWait(AstSenTree* const sentreep, AstVarRef* const eventp,
                                   const VCMethod method) {
        FileLine* const flp = sentreep->fileline();
        AstCMethodHard* const methodp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE}, method,
            eventp->cloneTree(false)};
        methodp->dtypeSetVoid();
        addProcessInfo(methodp);
        addEventDebugInfo(methodp, sentreep);
        return new AstCAwait{flp, methodp, getCreateDynamicTriggerSenTree()};
    }
    // Why reading 'linkp', the handle an event is selected from, may reach another event other
    // than after a write of a tracked variable, or "" if it may not. Each link is a member
    // selected from a handle, or an element of a handle array selected by an index reading only
    // tracked variables, and the root is a variable, all tracked. If 'varsp', adds the variables
    // read to it.
    string handleChainReason(const AstNodeExpr* linkp, std::vector<const AstVar*>* varsp) const {
        int links = 0;
        while (true) {
            const AstNodeExpr* fromp = nullptr;
            if (const AstMemberRef* const memberp = VN_CAST(linkp, MemberRef)) {
                // The null check of a chain clones each prefix of it (see createHandleEventWait),
                // as when the trigger is evaluated, so only short chains are listed
                if (++links >= MAX_HANDLE_LINKS) {
                    return "a chain of more than " + std::to_string(MAX_HANDLE_LINKS) + " handles";
                }
                const string reason = trackedReason(memberp, memberp->varp(), varsp);
                if (!reason.empty()) return reason;
                fromp = memberp->fromp();
            } else if (const AstNodeExpr* const arrayp = elementArrayp(linkp, varsp)) {
                if (++links >= MAX_HANDLE_LINKS) {
                    return "a chain of more than " + std::to_string(MAX_HANDLE_LINKS) + " handles";
                }
                if (arrayp == linkp) return "an element selected by an untracked index";
                fromp = arrayp;
            } else {
                break;
            }
            linkp = fromp;
        }
        const AstVarRef* const rootp = VN_CAST(linkp, VarRef);
        if (!rootp) return "not through variables";
        return trackedReason(rootp, rootp->varp(), varsp);
    }
    // Why the variable is not tracked, or "" if it is, then adding it to 'varsp' if set
    string trackedReason(const AstNodeExpr* const refp, const AstVar* const varp,
                         std::vector<const AstVar*>* varsp) const {
        if (!m_handlesp->isTracked(varp)) {
            return refp->prettyNameQ() + " " + m_handlesp->untrackedReason(varp);
        }
        if (varsp) varsp->push_back(varp);
        return "";
    }
    // If 'linkp' selects an element of a handle array, return the array, or 'linkp' if the index
    // reads other than tracked variables through pure operators, else nullptr. A dynamic array
    // or queue read out of range gives null, as a fixed array read by a constant index in range.
    // A fixed array read by a variable index goes through V3Unknown's '?:', whose event the
    // trigger reads from a copy (see SenExprBuilder::getPrev), so it is not listed.
    const AstNodeExpr* elementArrayp(const AstNodeExpr* const linkp,
                                     std::vector<const AstVar*>* varsp) const {
        const AstNodeExpr* fromp = nullptr;
        AstNodeExpr* indexp = nullptr;
        if (const AstArraySel* const arrSelp = VN_CAST(linkp, ArraySel)) {
            fromp = arrSelp->fromp();
            indexp = arrSelp->bitp();
        } else if (const AstDynArraySel* const dynSelp = VN_CAST(linkp, DynArraySel)) {
            fromp = dynSelp->fromp();
            indexp = dynSelp->bitp();
        } else if (const AstQueueSel* const queueSelp = VN_CAST(linkp, QueueSel)) {
            fromp = queueSelp->fromp();
            indexp = queueSelp->bitp();
        }
        if (!fromp || !TimingHandleVisitor::isHandleArrayDType(fromp->dtypep())) {
            return nullptr;
        }
        return readsOnlyTracked(indexp, varsp) ? fromp : linkp;
    }
    // Whether the expression only reads tracked variables through pure operators, through at
    // most MAX_HANDLE_LINKS members and selects of elements (MemberRef and NodeSel, not a
    // select of bits), then adding them to 'varsp' if set. Anything
    // else, as '$time' or a method call, may change with no write of a tracked variable. The
    // operators are checked to be pure once all else is, as isPure() of a select asks the whole
    // chain of selects it is in, so the selects are bounded first.
    bool readsOnlyTracked(AstNodeExpr* const exprp, std::vector<const AstVar*>* varsp) const {
        std::vector<const AstVar*> readps;
        int links = 0;
        const bool untracked = exprp->exists([&](AstNode* const np) {
            if ((VN_IS(np, MemberRef) || VN_IS(np, NodeSel)) && ++links > MAX_HANDLE_LINKS) {
                return true;
            }
            const AstVar* varp = nullptr;
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                varp = refp->varp();
            } else if (const AstMemberRef* const memberp = VN_CAST(np, MemberRef)) {
                varp = memberp->varp();
            } else {
                return !VN_IS(np, Const) && !VN_IS(np, NodeUniop) && !VN_IS(np, NodeBiop)
                       && !VN_IS(np, NodeTriop);
            }
            if (!m_handlesp->isTracked(varp)) return true;
            readps.push_back(varp);
            return false;
        });
        if (untracked || !exprp->isPure()) return false;
        if (varsp) varsp->insert(varsp->end(), readps.begin(), readps.end());
        return true;
    }
    // Why a wait on the sentree, which waits on a clocking block event if 'onClocking', and on a
    // class event if 'onClass', through handles, does not wait on the wait list of the event, or
    // "" if it does
    string notListedReason(const AstSenTree* const sentreep, const bool onClocking,
                           const bool onClass) const {
        if (!m_handlesp->userCReason().empty()) return m_handlesp->userCReason();
        if (v3Global.usesTimingControlExports()) return TimingHandleVisitor::exportReason();
        if (!m_handlesp->orderReason().empty()) return m_handlesp->orderReason();
        const AstSenItem* const itemp = sentreep->sensesp();
        const AstMemberRef* const eventp = VN_CAST(itemp->sensp(), MemberRef);
        if (itemp->nextp() || itemp->edgeType() != VEdgeType::ET_EVENT || !eventp
            || !isHandleEvent(eventp)) {
            if (!onClass) return "not only on a clocking block event";
            return onClocking ? "not only on a clocking block or class event"
                              : "not only on a class event";
        }
        // The event of a clocking block lives as long as its interface, and the event of a class
        // object at least until a handle reaching it is written (see VlEventWaitLink). It stays
        // the event waited on unless it is assigned another event.
        if (m_handlesp->isAssignedEvent(eventp->varp())) {
            return isClockingEvent(eventp) ? "the clocking block event is assigned another event"
                                           : "the class event is assigned another event";
        }
        const string chainReason = handleChainReason(eventp->fromp(), nullptr);
        if (!chainReason.empty()) return chainReason;
        // Its trigger is evaluated less often, which must not be observable: impure nodes, and
        // drawing a random number, which advances the random generator, are effects
        if (itemp->condp() && itemp->condp()->exists([](AstNode* const np) {
                return !np->isPure() || VN_IS(np, Rand);
            })) {
            return IFF_EFFECTS_REASON;
        }
        return "";
    }
    // Whether the event is the event of a clocking block, which the compiler creates, of a
    // virtual interface
    static bool isClockingEvent(const AstMemberRef* const refp) {
        return refp->varp()->isTemp() && VN_IS(refp->fromp()->dtypep()->skipRefp(), IfaceRefDType);
    }
    // Whether the event is an event member of a class object
    static bool isClassEvent(const AstMemberRef* const refp) {
        return TimingHandleVisitor::isEvent(refp->varp())
               && VN_IS(refp->fromp()->dtypep()->skipRefp(), ClassRefDType);
    }
    // Whether the event is reached through a handle, so it may be waited on through handles
    static bool isHandleEvent(const AstMemberRef* const refp) {
        return isClockingEvent(refp) || isClassEvent(refp);
    }
    // Whether any event control waits on an event through handles
    static bool hasHandleEventWaits(AstNetlist* const netlistp) {
        return netlistp->exists([](const AstSenItem* const itemp) {
            const AstMemberRef* const refp = VN_CAST(itemp->sensp(), MemberRef);
            return refp && isHandleEvent(refp);
        });
    }
    // Whether a wait may watch a value of an unpacked array or reached through handles (see
    // TimingWatchedTriggerVisitor), so the tracked variables are needed
    static bool hasWatchableWaits(AstNetlist* const netlistp) {
        const auto reads = [](AstNode* const exprp) {
            return exprp && exprp->exists([](const AstNode* const np) {
                const AstArraySel* const selp = VN_CAST(np, ArraySel);
                return VN_IS(np, MemberRef) || (selp && !VN_IS(selp->bitp(), Const));
            });
        };
        return netlistp->exists([&](AstNode* const np) {
            if (AstSenItem* const itemp = VN_CAST(np, SenItem)) {
                return reads(itemp->sensp()) || reads(itemp->condp());
            }
            AstWait* const waitp = VN_CAST(np, Wait);
            return waitp && reads(waitp->condp());
        });
    }
    // Create the await of the trigger evaluation of an event control whose trigger only reads the
    // variables 'linkps' (see TimingSkippableTriggerVisitor): once the trigger was evaluated, and
    // while the handles among them are set, await an evaluation the scheduler may skip while the
    // variables keep their values, else 'evalAwaitp'
    AstIf* createSkippableWait(AstSenTree* const sentreep, const std::vector<AstNodeExpr*>& linkps,
                               size_t handles, size_t selects, AstVarScope* const evaluatedVscp,
                               AstVarScope* const missesVscp, AstCAwait* const evalAwaitp) {
        FileLine* const flp = sentreep->fileline();
        ++m_statSkippableWaits;
        // A wait reading elements, bits or sizes again keeps its links out of its frame
        AstCMethodHard* const methodp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
            selects ? VCMethod::SCHED_EVALUATION_SELECTS : VCMethod::SCHED_EVALUATION_SKIPPABLE};
        methodp->dtypeSetVoid();
        addProcessInfo(methodp);
        addEventDebugInfo(methodp, sentreep);
        if (selects) methodp->addPinsp(new AstVarRef{flp, missesVscp, VAccess::READWRITE});
        AstNodeExpr* setp = new AstVarRef{flp, evaluatedVscp, VAccess::READ};
        const size_t firstSelect = linkps.size() - selects;
        for (size_t i = 0; i < linkps.size(); ++i) {
            AstNodeExpr* const linkp = linkps[i];
            if (i >= firstSelect) {
                // Read again at each trigger evaluation, in the frame of the coroutine, by a
                // lambda: the AST has no node for one, and the select inside stays an AST node
                ++m_statSelectLinks;
                AstCExpr* const computedp = new AstCExpr{flp, "vl_computed_link([&]() { return "};
                computedp->add(linkp->cloneTreePure(false));
                computedp->add("; })");
                computedp->dtypeFrom(linkp);
                methodp->addPinsp(computedp);
                continue;
            }
            methodp->addPinsp(linkp->cloneTreePure(false));
            // The handles read through come first, outermost first, so each is read only if set
            if (handles) {
                --handles;
                setp = new AstLogAnd{flp, setp,
                                     new AstNeq{flp, linkp->cloneTreePure(false),
                                                new AstConst{flp, AstConst::Null{}}}};
            }
        }
        // While what it reads changes about as often as it is evaluated, its trigger is
        // evaluated at each step instead (see VlDynamicTriggerScheduler::selectsSkip)
        if (selects) {
            AstCMethodHard* const skipp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::READ},
                VCMethod::SCHED_SELECTS_SKIP, new AstVarRef{flp, missesVscp, VAccess::READWRITE}};
            skipp->dtypeSetBit();
            setp = new AstLogAnd{flp, setp, skipp};
        }
        return new AstIf{flp, setp, new AstCAwait{flp, methodp, getCreateDynamicTriggerSenTree()},
                         evalAwaitp};
    }
    // Whether waits may watch values, as waits on events through handles may be listed (see
    // notListedReason)
    bool watchesAllowed() const {
        return m_handlesp && m_handlesp->userCReason().empty()
               && !v3Global.usesTimingControlExports() && m_handlesp->orderReason().empty();
    }
    // Create the await of the trigger evaluation of an event control whose trigger only reads the
    // value 'watched' found (see TimingWatchedTriggerVisitor), and tracked variables: once the
    // trigger was evaluated, and while the handles reaching what it reads are set, await an
    // evaluation once the value changed or a tracked variable was written, else 'evalAwaitp'
    AstIf* createWatchedWait(AstSenTree* const sentreep,
                             const TimingWatchedTriggerVisitor& watched,
                             AstVarScope* const pollsVscp, AstVarScope* const siteVscp,
                             AstCAwait* const evalAwaitp) {
        FileLine* const flp = sentreep->fileline();
        ++m_statWatchedWaits;
        AstNodeExpr* const valuep = watched.valuep();
        AstArraySel* const elementp = VN_AS(valuep, ArraySel);
        // A class object holding the value is reached only through tracked handles (see
        // TimingWatchedTriggerVisitor), which are links, so the links the waiter keeps keep it
        // alive
        AstNodeExpr* const storagep = elementp->fromp();
        AstNodeExpr* const indexp = elementp->bitp()->cloneTreePure(false);
        AstCMethodHard* const methodp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
            VCMethod::SCHED_EVALUATION_WATCHED};
        methodp->dtypeSetVoid();
        addProcessInfo(methodp);
        addEventDebugInfo(methodp, sentreep);
        methodp->addPinsp(new AstVarRef{flp, pollsVscp, VAccess::READWRITE});
        methodp->addPinsp(new AstVarRef{flp, siteVscp, VAccess::READWRITE});
        methodp->addPinsp(storagep->cloneTreePure(false));
        methodp->addPinsp(indexp);
        // The handles read through, and any variable reached through them, set, so the pins
        // may be read
        // Polled for its first evaluation, and while the scheduler found its value changing too
        // often to be worth watching: until 'polls' counts down to 1 (see watchPolls)
        AstNodeExpr* setp = new AstEq{flp, new AstVarRef{flp, pollsVscp, VAccess::READ},
                                      new AstConst{flp, AstConst::WidthedValue{}, 32, 1}};
        const auto addGuard = [&](AstNodeExpr* const exprp) {
            if (AstNodeExpr* const guardp = SenExprBuilder::newNullGuard(exprp)) {
                setp = new AstLogAnd{flp, setp, guardp};
            }
        };
        addGuard(valuep);
        for (const AstVar* const varp : watched.readVarps()) m_waitedHandles.emplace(varp);
        for (AstNodeExpr* const linkp : watched.linkps()) {
            addGuard(linkp);
            methodp->addPinsp(linkp->cloneTreePure(false));
        }
        AstIf* const countp = new AstIf{
            flp,
            new AstNeq{flp, new AstVarRef{flp, pollsVscp, VAccess::READ},
                       new AstConst{flp, AstConst::WidthedValue{}, 32, 1}},
            new AstAssign{flp, new AstVarRef{flp, pollsVscp, VAccess::WRITE},
                          new AstSub{flp, new AstVarRef{flp, pollsVscp, VAccess::READ},
                                     new AstConst{flp, AstConst::WidthedValue{}, 32, 1}}}};
        // Either evaluation is staged, then awaited at one suspension point, so the frame of the
        // coroutine grows little
        AstCMethodHard* const unwatchedp = VN_AS(evalAwaitp->exprp()->unlinkFrBack(), CMethodHard);
        VL_DO_DANGLING(pushDeletep(evalAwaitp), evalAwaitp);
        unwatchedp->method(VCMethod::SCHED_EVALUATION_UNWATCHED);
        AstNode::addNext<AstNode, AstNode>(countp, unwatchedp->makeStmt());
        AstCMethodHard* const stagedp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
            VCMethod::SCHED_STAGED_AWAIT};
        stagedp->dtypeSetVoid();
        AstIf* const ifp = new AstIf{flp, setp, methodp->makeStmt(), countp};
        AstNode::addNext<AstNode, AstNode>(
            ifp, new AstCAwait{flp, stagedp, getCreateDynamicTriggerSenTree()});
        return ifp;
    }
    // Return the event if the sentree only waits on a clocking block event of a virtual
    // interface, or an event of a class object, through a chain of tracked handles (see
    // TimingHandleVisitor), with an 'iff' without effects if any, else nullptr. Then the trigger
    // can only be set at a trigger evaluation after the event fired or a tracked handle was
    // written, so only these evaluate it, in the same order as all triggers (see
    // VlDynamicTriggerScheduler::evaluate).
    AstMemberRef* handleEventp(const AstSenTree* const sentreep) {
        if (!m_handlesp) return nullptr;
        bool onClocking = false;
        bool onClass = false;
        for (const AstSenItem* itemp = sentreep->sensesp(); itemp;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            if (const AstMemberRef* const refp = VN_CAST(itemp->sensp(), MemberRef)) {
                onClocking = onClocking || isClockingEvent(refp);
                onClass = onClass || isClassEvent(refp);
            }
        }
        if (!onClocking && !onClass) return nullptr;
        const string reason = notListedReason(sentreep, onClocking, onClass);
        if (!reason.empty()) {
            UINFO(4, "Polled, " << reason << ", wait at " << sentreep->fileline());
            if (reason == IFF_EFFECTS_REASON) ++m_statHandleEffectWaits;
            // A wait on both kinds of events counts as each
            if (onClocking) ++m_statHandlePolledWaits;
            if (onClass) ++m_statClassPolledWaits;
            return nullptr;
        }
        return VN_AS(sentreep->sensesp()->sensp(), MemberRef);
    }
    // Create the await of the trigger evaluation of an event control on an event through handles:
    // while the handles are set, await the wait list of the event, else the evaluation step.
    // Either way the trigger is then evaluated as usual.
    AstIf* createHandleEventWait(AstSenTree* const sentreep, AstMemberRef* const eventp,
                                 AstCAwait* const evalAwaitp) {
        FileLine* const flp = sentreep->fileline();
        if (isClockingEvent(eventp)) {
            ++m_statHandleEventWaits;
        } else {
            ++m_statClassEventWaits;
        }
        // The handles are set if each is not null, as when the trigger is evaluated
        AstNodeExpr* const setp = SenExprBuilder::newNullGuard(eventp);
        UASSERT_OBJ(setp, eventp, "No handle to check");
        std::vector<const AstVar*> varps;
        const string reason = handleChainReason(eventp->fromp(), &varps);
        UASSERT_OBJ(reason.empty(), eventp, "Wait listed through untracked variables");
        for (const AstVar* const varp : varps) m_waitedHandles.emplace(varp);
        AstCMethodHard* const methodp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
            VCMethod::SCHED_EVENT_EVALUATION, eventp->cloneTree(false)};
        methodp->dtypeSetVoid();
        addProcessInfo(methodp);
        addEventDebugInfo(methodp, sentreep);
        // Then the handles reaching the event, outermost first, so a write of another handle
        // does not make it evaluate its trigger (see
        // VlDynamicTriggerScheduler::takeHandleWaiters). Not through an element of an array, whose
        // storage may move, so any handle write makes such a wait evaluate its trigger.
        std::vector<AstNodeExpr*> linkps;
        for (AstNodeExpr* linkp = eventp->fromp(); linkp;) {
            linkps.push_back(linkp);
            AstMemberRef* const memberp = VN_CAST(linkp, MemberRef);
            linkp = memberp ? memberp->fromp() : nullptr;
        }
        if (VN_IS(linkps.back(), VarRef)) {
            for (auto it = linkps.rbegin(); it != linkps.rend(); ++it) {
                methodp->addPinsp((*it)->cloneTreePure(false));
            }
        }
        return new AstIf{flp, setp, new AstCAwait{flp, methodp, getCreateDynamicTriggerSenTree()},
                         evalAwaitp};
    }
    // Notify the dynamic trigger scheduler after each write of a tracked handle waited through.
    // Done after the transformation, which may delete or copy writes. The notification only sets
    // an atomic flag, so logic writing such a handle may still run in parallel MTasks (see
    // V3OrderMTaskFixHazards).
    void notifyHandleWrites(const std::vector<std::pair<AstNodeStmt*, AstScope*>>& writeps) {
        for (const auto& pair : writeps) {
            AstNodeStmt* const stmtp = pair.first;
            FileLine* const flp = stmtp->fileline();
            // Only a read, as the notification is safe in parallel MTasks
            AstCMethodHard* const methodp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::READ},
                VCMethod::SCHED_HANDLES_WRITTEN};
            methodp->dtypeSetVoid();
            if (AstNodeExpr* const changedp = makeHandleChanged(stmtp, pair.second)) {
                ++m_statHandleChangedWrites;
                stmtp->addNextHere(new AstIf{flp, changedp, methodp->makeStmt()});
            } else {
                stmtp->addNextHere(methodp->makeStmt());
            }
        }
        m_statHandleWrites += writeps.size();
    }
    // For a blocking assignment of a waited handle variable as a whole, not of a member, which
    // the write may move, with a pure value, save the variable before the assignment, and return
    // whether the assignment changed it, else nullptr. A handle written its own value reaches no
    // other event, so the waits through it need not evaluate their triggers, as in a loop like
    // 'forever begin vif = m_cfg.vif; @(vif.cb); ... end'.
    AstNodeExpr* makeHandleChanged(AstNodeStmt* const stmtp, AstScope* const scopep) {
        AstAssign* const assignp = VN_CAST(stmtp, Assign);
        if (!assignp || !scopep) return nullptr;
        AstVarRef* const lhsp = VN_CAST(assignp->lhsp(), VarRef);
        if (!lhsp || !lhsp->access().isWriteOrRW()) return nullptr;
        if (assignp->rhsp()->exists([](AstNode* const np) { return !np->isPure(); })) {
            return nullptr;
        }
        UASSERT_OBJ(m_waitedHandles.count(lhsp->varp()), lhsp, "Write of an unwaited handle");
        // A handle array is not compared, so its whole writes always notify
        if (TimingHandleVisitor::isHandleArrayDType(lhsp->dtypep())) return nullptr;
        // A virtual interface handle is a C++ pointer, which has no value before its first write
        // if not reset, so it cannot be read before
        if (!lhsp->varp()->needsCReset() && VN_IS(lhsp->dtypep()->skipRefp(), IfaceRefDType)) {
            return nullptr;
        }
        FileLine* const flp = assignp->fileline();
        AstVarScope* const prevVscp = createTemp(flp, m_handlePrevNames.get(lhsp), lhsp->dtypep(),
                                                 addCLocalScope(flp, assignp), scopep);
        assignp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, prevVscp, VAccess::WRITE},
                          new AstVarRef{flp, lhsp->varScopep(), VAccess::READ}});
        return new AstNeq{flp, new AstVarRef{flp, lhsp->varScopep(), VAccess::READ},
                          new AstVarRef{flp, prevVscp, VAccess::READ}};
    }
    // Creates a trigger scheduler variable
    AstVarScope* getCreateTriggerSchedulerp(AstSenTree* const sentreep) {
        if (!sentreep->user1p()) {
            if (!m_trigSchedDtp) {
                m_trigSchedDtp
                    = new AstBasicDType{m_scopeTopp->fileline(), VBasicDTypeKwd::TRIGGER_SCHEDULER,
                                        VSigning::UNSIGNED};
                m_netlistp->typeTablep()->addTypesp(m_trigSchedDtp);
            }
            AstVarScope* const trigSchedp
                = m_topScopep->createTemp(m_trigSchedNames.get(sentreep), m_trigSchedDtp);
            sentreep->user1p(trigSchedp);
        }
        return VN_AS(sentreep->user1p(), VarScope);
    }
    // Creates a string describing the sentree
    AstCExpr* createEventDescription(AstSenTree* const sentreep) const {
        if (!sentreep->user2p()) {
            std::stringstream ss;
            V3EmitV::verilogForTree(sentreep, ss);
            // possibly a multiline string
            // Names were hashed by V3Name, show the user the original text
            std::string comment = VName::dehash(ss.str());
            std::replace(comment.begin(), comment.end(), '\n', ' ');
            // Escape quotes, e.g. from string-indexed event array selects
            comment = '"' + V3OutFormatter::quoteNameControls(comment) + '"';
            AstCExpr* const commentp = new AstCExpr{sentreep->fileline(), comment};
            commentp->dtypeSetString();
            sentreep->user2p(commentp);
            return commentp;
        }
        return VN_AS(sentreep->user2p(), CExpr)->cloneTree(false);
    }
    // Adds debug info to a hardcoded method call
    void addDebugInfo(AstCMethodHard* const methodp) const {
        FileLine* const flp = methodp->fileline();
        const bool protectIds = v3Global.opt.protectIds();
        AstCExpr* const ap = new AstCExpr{flp, protectIds ? "VL_UNKNOWN_FILENAME"
                                                          : '"' + flp->filenameEsc() + '"'};
        ap->dtypeSetString();
        methodp->addPinsp(ap);
        AstCExpr* const bp = new AstCExpr{flp, protectIds ? "0" : cvtToStr(flp->lineno())};
        bp->dtypeSetString();
        methodp->addPinsp(bp);
    }
    // Adds debug info to a trigSched.trigger() call
    void addEventDebugInfo(AstCMethodHard* const methodp, AstSenTree* const sentreep) const {
        if (v3Global.opt.protectIds()) {
            FileLine* const flp = sentreep->fileline();
            AstCExpr* const descp = new AstCExpr{flp, "VL_UNKNOWN_FILENAME"};
            descp->dtypeSetString();
            methodp->addPinsp(descp);
            addDebugInfo(methodp);
            return;
        }
        methodp->addPinsp(createEventDescription(sentreep));
        addDebugInfo(methodp);
    }
    // Adds process pointer to a hardcoded method call
    void addProcessInfo(AstCMethodHard* const methodp) const {
        FileLine* const flp = methodp->fileline();
        AstCExpr* const ap
            = new AstCExpr{flp, (m_procp && m_hasProcess) ? "vlProcess" : "nullptr"};
        methodp->addPinsp(ap);
    }
    // Creates the fork handle type and returns it
    AstBasicDType* getCreateForkSyncDTypep() {
        if (m_forkDtp) return m_forkDtp;
        m_forkDtp = new AstBasicDType{m_scopeTopp->fileline(), VBasicDTypeKwd::FORK_SYNC,
                                      VSigning::UNSIGNED};
        m_netlistp->typeTablep()->addTypesp(m_forkDtp);
        return m_forkDtp;
    }
    // Move `nodep` into `AstCLocalScope`.
    AstCLocalScope* addCLocalScope(FileLine* const flp, AstNodeStmt* const nodep) const {
        if (!nodep) return nullptr;
        VNRelinker handle;
        nodep->unlinkFrBack(&handle);
        AstCLocalScope* const cscopep = new AstCLocalScope{flp, nodep};
        handle.relink(cscopep);
        return cscopep;
    }
    // Create a temp variable and optionally put it in the specified local scope (mark local if so)
    AstVarScope* createTemp(FileLine* const flp, const std::string& name,
                            AstNodeDType* const dtypep, AstCLocalScope* const cscopep = nullptr,
                            AstScope* scopep = nullptr) {
        if (!scopep) scopep = m_scopep;
        AstVar* const varp
            = new AstVar{flp, cscopep ? VVarType::BLOCKTEMP : VVarType::MODULETEMP, name, dtypep};
        AstVarScope* const vscp = new AstVarScope{flp, scopep, varp};
        if (cscopep) {
            varp->funcLocal(true);
            cscopep->addVarsp(varp);
            // Not under the scope, as a pass deleting the statements deletes the variable
            cscopep->addVarScopesp(vscp);
        } else {
            scopep->modp()->addStmtsp(varp);
            scopep->addVarsp(vscp);
        }
        return vscp;
    }
    // Add a done() call on the fork sync
    void addForkDone(AstForkItem* const itemp, AstVarScope* const forkVscp) const {
        FileLine* const flp = itemp->fileline();
        auto* const donep = new AstCMethodHard{
            itemp->fileline(), new AstVarRef{flp, forkVscp, VAccess::WRITE}, VCMethod::FORK_DONE};
        donep->dtypeSetVoid();
        addDebugInfo(donep);
        itemp->addStmtsp(donep->makeStmt());
    }
    static bool hasDisableQueuePushSelfPrefix(AstForkItem* const itemp) {
        // LinkJump prepends disable-by-name registration as:
        //   __VprocessQueue_*.push_back(std::process::self())
        // V3LiftExpr lifts std::process::self() into an assignment to a temporary, then V3Task
        // lowers that assignment's function call into a leading comment and AstStmtExpr. Thus the
        // push_back is no longer necessarily the first statement. Scan across this generated
        // prefix for it, stopping at the fork-start sentinel or the branch body. Registrations for
        // nested forks live in sub-blocks and so are not in this statement list.
        for (AstNode* const stmtp : itemp->stmtspList()) {
            if (VN_IS(stmtp, Comment)) continue;
            AstStmtExpr* const stmtExprp = VN_CAST(stmtp, StmtExpr);
            if (!stmtExprp) break;
            if (stmtExprp->isDisableQueuePushSelfStmt()) return true;
        }
        return false;
    }
    // Register a callback so killing a process-backed fork branch decrements the join counter
    void addForkOnKill(AstForkItem* const itemp, AstVarScope* const forkVscp) const {
        if (!itemp->needsVlProcess() && !hasDisableQueuePushSelfPrefix(itemp)) return;
        FileLine* const flp = itemp->fileline();
        AstCMethodHard* const onKillp = new AstCMethodHard{
            flp, new AstVarRef{flp, forkVscp, VAccess::WRITE}, VCMethod::FORK_ON_KILL};
        onKillp->dtypeSetVoid();
        AstCExpr* const processp = new AstCExpr{flp, "vlProcess"};
        processp
            ->dtypeSetVoid();  // Opaque process reference; type is irrelevant for hardcoded emit
        onKillp->addPinsp(processp);
        AstNodeStmt* const stmtp = onKillp->makeStmt();
        itemp->prependStmtsp(stmtp);
    }
    // Handle the 'join' part of a fork..join
    void makeForkJoin(AstFork* const forkp) {
        // Create a fork sync var
        FileLine* const flp = forkp->fileline();
        // Declare the sync var in a scope around the fork. Make sure all references to the fork
        // var are contained within a single scope to prevent moving statements accessing it in
        // case of large functions splitting.
        AstCLocalScope* const cscopep = addCLocalScope(flp, forkp);
        AstVarScope* forkVscp
            = createTemp(flp, forkp->name() + "__sync", getCreateForkSyncDTypep(), cscopep);
        unsigned joinCount = 0;  // Needed for join counter
        // Add a <fork sync>.done() to each fork item
        for (AstForkItem* const itemp : forkp->forkspList()) {
            addForkOnKill(itemp, forkVscp);
            addForkDone(itemp, forkVscp);
            joinCount++;
        }
        if (forkp->joinType().joinAny()) joinCount = 1;
        // Set the join counter
        auto* const initp = new AstCMethodHard{flp, new AstVarRef{flp, forkVscp, VAccess::WRITE},
                                               VCMethod::FORK_INIT, new AstConst{flp, joinCount}};
        initp->dtypeSetVoid();
        addProcessInfo(initp);
        forkp->addHereThisAsNext(initp->makeStmt());
        // Await the join at the end
        auto* const joinp = new AstCMethodHard{flp, new AstVarRef{flp, forkVscp, VAccess::WRITE},
                                               VCMethod::FORK_JOIN};
        joinp->dtypeSetVoid();
        addProcessInfo(joinp);
        addDebugInfo(joinp);
        forkp->addNextHere(new AstCAwait{flp, joinp});
    }

    // `procp` shall be a NodeProcedure/CFunc/ForkItem, in which the vars of `vscps` are placed.
    // `vscps` vector of variable scopes of vars which shall be localized.
    static void localizeVars(AstNode* const procp, const std::vector<AstVarScope*>& vscps) {
        UASSERT(procp, "procp is nullptr");
        // A process is not re-entered, so its vars can stay in the module
        if (VN_IS(procp, NodeProcedure)) return;
        AstVar* newVarsp = nullptr;
        for (AstVarScope* const vscp : vscps) {
            vscp->varp()->funcLocal(true);
            newVarsp = AstNode::addNextNull(newVarsp, vscp->varp()->unlinkFrBack());
        }
        if (AstCFunc* const cfuncp = VN_CAST(procp, CFunc)) {
            cfuncp->prependVarsp(newVarsp);
        } else if (AstForkItem* const itemp = VN_CAST(procp, ForkItem)) {
            itemp->addDeclsp(newVarsp);
            // Not under the scope, as a pass deleting the branch deletes the variables
            for (AstVarScope* const vscp : vscps) itemp->addVarScopesp(vscp->unlinkFrBack());
        } else {
            procp->v3fatalSrc(
                procp->prettyNameQ()
                << " is not of an expected type NodeProcedure/CFunc/ForkItem instead it is: "
                << procp->prettyTypeNameQ());
        }
    }

    AstNodeExpr* delayToIntegral(AstDelay* nodep, AstNodeExpr* valuep,
                                 uint64_t* ticksPerUnitp = nullptr) {
        return V3Timing::delayToTicks(valuep, nodep->timeunit(), ticksPerUnitp);
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        UASSERT_OBJ(!m_classp, nodep, "Module or class under class");
        VL_RESTORER(m_classp);
        m_classp = VN_CAST(nodep, Class);
        VL_RESTORER(m_forkCnt);
        m_forkCnt = 0;
        iterateChildren(nodep);
    }
    void visit(AstScope* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        SenExprBuilder senExprBuilder{m_scopep, "__VdynTrigprevexpr"};
        senExprBuilder.captureEvents(true);
        {  // Restore m_senExprBuilderp before destroying senExprBuilder
            VL_RESTORER(m_senExprBuilderp);
            m_senExprBuilderp = &senExprBuilder;
            iterateChildren(nodep);
        }
        m_statInPlaceEvents += senExprBuilder.inPlaceEvents();
    }
    void visit(AstActive* nodep) override {
        VL_RESTORER(m_activep);
        m_activep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER(m_procp);
        VL_RESTORER(m_hasProcess);
        m_procp = nodep;
        m_hasProcess = hasFlags(nodep, T_HAS_PROC);
        iterateChildren(nodep);
        const AstInitial* const initialp = VN_CAST(nodep, Initial);
        if (initialp && initialp->inReactive()) {
            // Start in the Reactive region, where the thread then keeps resuming
            FileLine* const flp = nodep->fileline();
            AstCMethodHard* const reactivep = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE},
                VCMethod::SCHED_REACTIVE};
            reactivep->dtypeSetVoid();
            addProcessInfo(reactivep);
            addDebugInfo(reactivep);
            // The delay trigger also resumes design processes deferred by program threads
            nodep->prependStmtsp(new AstCAwait{flp, reactivep, getCreateDelaySenTree()});
            v3Global.setUsesReactiveTiming();
        }
        if (hasFlags(nodep, T_SUSPENDEE)) {
            nodep->setSuspendable();
            ++m_statSuspendableProcs;
        }
        if (hasFlags(nodep, T_HAS_PROC)) nodep->setNeedsVlProcess();
    }
    void visit(AstInitial* nodep) override {
        if (nodep->user1SetOnce()) return;
        visit(static_cast<AstNodeProcedure*>(nodep));
        if (nodep->needsVlProcess()) {
            nodep->addStmtsp(
                new AstCStmt{nodep->fileline(), "vlProcess->state(VlProcess::FINISHED);"});
        }
    }
    // Whether a forked process waits a nonzero delay before doing anything
    static bool startsWithDelay(const AstForkItem* itemp) {
        const AstNode* stmtp = itemp->stmtsp();
        const AstDelay* const startp = VN_CAST(stmtp, Delay);
        if (startp && startp->isForkBranchStart()) stmtp = stmtp->nextp();
        const AstDelay* const delayp = VN_CAST(stmtp, Delay);
        if (!delayp || delayp->isForkBranchStart()) return false;
        const AstConst* const constp = VN_CAST(delayp->lhsp(), Const);
        return constp && !constp->isZero();
    }
    // Whether the processes a fork starts would start after the region of the forking procedure
    static bool forkStartsLate(const AstFork* forkp) {
        if (!forkp->joinType().joinNone() || forkp->immediateStart()) return false;
        for (const AstForkItem* const itemp : forkp->forkspList()) {
            if (!startsWithDelay(itemp)) return true;
        }
        return false;
    }
    // Whether 'nodep', or a function it may call, has a fork starting late. A function called
    // also by a waiting process collects nothing then, as only this procedure collects. 'openr'
    // is set if a "no" rests on a function still being walked, through recursion.
    bool forksStartLate(AstNode* nodep, bool& openr) {
        if (nodep->exists([](const AstFork* forkp) { return forkStartsLate(forkp); })) {
            return true;
        }
        return nodep->exists([&](const AstNodeCCall* callp) {
            if (!m_callTargetsp) m_callTargetsp = V3CallTargets::build();
            for (AstCFunc* const funcp : m_callTargetsp->getTargets(callp)) {
                const auto pair = m_funcForksLate.emplace(funcp, ForksLate::WALKING);
                if (!pair.second) {
                    if (pair.first->second == ForksLate::YES) return true;
                    if (pair.first->second == ForksLate::WALKING) openr = true;
                    continue;
                }
                const size_t pendingStart = m_forksLatePending.size();
                bool open = false;
                const bool forks = forksStartLate(funcp, open);
                if (forks) {
                    // Those pending below may or may not reach it: walked again if called
                    for (size_t i = pendingStart; i < m_forksLatePending.size(); ++i) {
                        m_funcForksLate.erase(m_forksLatePending[i]);
                    }
                    m_forksLatePending.resize(pendingStart);
                    m_funcForksLate[funcp] = ForksLate::YES;
                    return true;
                }
                if (open) {
                    // Not known until the functions being walked are
                    m_forksLatePending.push_back(funcp);
                    openr = true;
                } else {
                    // Every function walked below, pending on this walk only, forks nothing
                    for (size_t i = pendingStart; i < m_forksLatePending.size(); ++i) {
                        m_funcForksLate[m_forksLatePending[i]] = ForksLate::NO;
                    }
                    m_forksLatePending.resize(pendingStart);
                    m_funcForksLate[funcp] = ForksLate::NO;
                }
            }
            return false;
        });
    }
    void visit(AstAlways* nodep) override {
        if (v3Global.usesSuspendableExports() && hasFlags(nodep, T_DPI_CALL)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Potentially suspending DPI import in always process.");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        VL_RESTORER(m_procp);
        VL_RESTORER(m_hasProcess);
        m_procp = nodep;
        m_hasProcess = hasFlags(nodep, T_HAS_PROC);
        // Workaround for killing `always` processes (doing that is pretty much UB)
        // TODO: Disallow killing `always` at runtime (throw an error)
        if (hasFlags(nodep, T_HAS_PROC)
            && !(m_activep && m_activep->sentreep() && m_activep->sentreep()->hasCombo()))
            addFlags(nodep, T_SUSPENDEE);

        // The processes this one forks start when it returns, in its region (IEEE 1800-2023
        // 9.3.2), not after it, unless they start the same at any point of the time step
        bool open = false;
        const bool forksStart = forksStartLate(nodep, open);
        // No function is walked any more: those pending fork nothing if this procedure does not,
        // else are not known, as they may or may not reach the fork found
        for (const AstCFunc* const funcp : m_forksLatePending) {
            if (forksStart) {
                m_funcForksLate.erase(funcp);
            } else {
                m_funcForksLate[funcp] = ForksLate::NO;
            }
        }
        m_forksLatePending.clear();
        iterateChildren(nodep);
        if (hasFlags(nodep, T_HAS_PROC)) nodep->setNeedsVlProcess();
        if (!hasFlags(nodep, T_SUSPENDEE)) {
            if (forksStart && m_activep && m_activep->sentreep()
                && !m_activep->sentreep()->hasCombo()) {
                const auto newCallp = [&](VCMethod method) {
                    FileLine* const flp = nodep->fileline();
                    AstCMethodHard* const callp = new AstCMethodHard{
                        flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE},
                        method};
                    callp->dtypeSetVoid();
                    return callp->makeStmt();
                };
                nodep->stmtsp()->addHereThisAsNext(newCallp(VCMethod::SCHED_COLLECT_FORK_STARTS));
                nodep->addStmtsp(newCallp(VCMethod::SCHED_RESUME_FORK_STARTS));
            }
            return;
        }
        FileLine* const flp = nodep->fileline();
        AstSenTree* const sentreep = m_activep->sentreep();
        if (sentreep->hasCombo() && !hasFlags(nodep, T_SUSPENDER)) {
            // Suspendable only due to kill(). Stays scheduler-activated (not lowered to
            // 'initial forever'), so mark it suspendable here: V3Order emits it as a coroutine.
            // Leave active set permanently when killed.
            nodep->setSuspendable();
            ++m_statSuspendableProcs;
            AstVarScope* const activeVscp = m_combActive.make(flp, m_scopep, 1);
            activeVscp->varp()->setIgnoreSchedWrite();  // Do not retrigger on guard changes
            AstNodeStmt* const bodyp = nodep->stmtsp()->unlinkFrBackWithNext();
            AstIf* const ifp = new AstIf{
                flp, new AstLogNot{flp, new AstVarRef{flp, activeVscp, VAccess::READ}}};
            ifp->addThensp(new AstAssign{flp, new AstVarRef{flp, activeVscp, VAccess::WRITE},
                                         new AstConst{flp, AstConst::BitTrue{}}});
            ifp->addThensp(bodyp);
            ifp->addThensp(new AstAssign{flp, new AstVarRef{flp, activeVscp, VAccess::WRITE},
                                         new AstConst{flp, AstConst::BitFalse{}}});
            nodep->addStmtsp(ifp);
            return;
        }
        if (sentreep->hasClocked()) {
            AstNodeStmt* const bodysp = nodep->stmtsp()->unlinkFrBackWithNext();
            auto* const controlp = new AstEventControl{flp, sentreep->cloneTree(false), bodysp};
            nodep->addStmtsp(controlp);
            iterate(controlp);
        }
        // A suspendable 'always' is an 'initial forever', which stops on $finish
        AstLoop* const loopp = new AstLoop{flp};
        loopp->addStmtsp(new AstLoopTest{
            flp, loopp, new AstCExpr{flp, "VL_LIKELY(!vlSymsp->_vm_contextp__->gotFinish())", 1}});
        loopp->addStmtsp(nodep->stmtsp()->unlinkFrBackWithNext());
        AstInitial* const initialp = new AstInitial{flp, loopp};
        initialp->user1(true);  // Already processed
        initialp->setSuspendable();
        ++m_statSuspendableProcs;
        if (nodep->needsVlProcess()) initialp->setNeedsVlProcess();
        auto* const activep = new AstActive{
            flp, "", new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Initial{}}}};
        activep->senTreeStorep(activep->sentreep());
        activep->addProcsp(initialp);
        m_activep->addNextHere(activep);
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_procp);
        VL_RESTORER(m_hasProcess);
        m_procp = nodep;
        m_hasProcess = hasFlags(nodep, T_HAS_PROC);
        iterateChildren(nodep);
        if (hasFlags(nodep, T_HAS_PROC)) nodep->setNeedsVlProcess();
        if (!hasFlags(nodep, T_SUSPENDEE)) return;

        nodep->rtnType("VlCoroutine");

        if (nodep->isProcessKill()) {
            FileLine* const flp = nodep->fileline();
            AstCExpr* const processp = new AstCExpr{flp, "vlProcess"};
            processp->dtypeSetVoid();
            AstCMethodHard* const isKilledp
                = new AstCMethodHard{flp, processp, VCMethod::PROCESS_IS_KILLED};
            isKilledp->usePtr(true);
            isKilledp->dtypeSetBit();
            AstIf* const ifp = new AstIf{flp, isKilledp};

            AstCMethodHard* const foreverMethodp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE},
                VCMethod::SCHED_WAIT_FOREVER};
            foreverMethodp->dtypeSetVoid();
            addProcessInfo(foreverMethodp);
            addDebugInfo(foreverMethodp);
            AstCAwait* const awaitp = new AstCAwait{flp, foreverMethodp};
            ifp->addThensp(awaitp);

            nodep->addStmtsp(ifp);
        }
        // If in a class, create a shared pointer to 'this'
        if (m_classp) {
            AstCStmt* const cstmtp
                = new AstCStmt{nodep->fileline(), "VL_KEEP_THIS;", VCStmtType::KEEP_THIS};
            nodep->prependStmtsp(cstmtp);
        }
    }
    void visit(AstCFuncHard* nodep) override {
        if (nodep->function() == VCFunction::CALL_IMPORT_FUNCTION
            || nodep->function() == VCFunction::CALL_IMPORT_TASK) {
            if (m_hasProcess) {
                AstCExpr* const processp = VN_AS(nodep->pinsp(), CExpr);
                processp->replaceWith(new AstCExpr{nodep->fileline(), "vlProcess"});
                VL_DO_DANGLING(pushDeletep(processp), processp);
            }
        }
        if (nodep->function() == VCFunction::CALL_IMPORT_TASK) {
            // Do not use awaitable DPI dispatcher, if there are no suspendable DPI exports
            if (!v3Global.usesSuspendableExports()) return;
            // Only emit awaitable dispatcher when the enclosing scope can suspend
            if (!hasFlags(m_procp, T_SUSPENDEE)) return;
            AstStmtExpr* const stmtExprp = VN_AS(nodep->backp(), StmtExpr);
            nodep->function(VCFunction::AWAIT_IMPORT_TASK);
            AstCFuncHard* const cFuncp = nodep->unlinkFrBack();
            stmtExprp->replaceWith(new AstCAwait{nodep->fileline(), cFuncp});
            VL_DO_DANGLING(pushDeletep(stmtExprp), stmtExprp);
        }
    }
    void visit(AstWith* nodep) override {
        VL_RESTORER(m_underWith);
        m_underWith = true;
        iterateChildren(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        AstCFunc* const funcp = nodep->funcp();

        // Skip automatic covergroup sampling calls
        if (funcp->isCovergroupSample()) {
            iterateChildren(nodep);
            return;
        }

        if (funcp->needsVlProcess()) m_hasProcess = true;
        // Not awaited in a 'with' clause, see TimingSuspendableVisitor::visit(AstWith)
        if (hasFlags(funcp, T_SUSPENDEE) && m_underWith) nodep->inCallerProcess(true);
        if (hasFlags(funcp, T_SUSPENDEE) && !m_underWith
            && !nodep->user1SetOnce()) {  // If suspendable
            if (VN_IS(nodep, CNew)) {
                if (VN_IS(nodep->dtypep(), VoidDType)) {
                    iterateChildren(nodep);
                    return;
                }
                AstAssign* const assignp = VN_AS(nodep->backp(), Assign);
                AstCAwait* const awaitp = new AstCAwait{nodep->fileline(), nodep->unlinkFrBack()};
                awaitp->resultp(assignp->lhsp()->unlinkFrBack());
                assignp->replaceWith(awaitp);
                VL_DO_DANGLING(pushDeletep(assignp), assignp);
                iterateChildren(awaitp);
                return;
            }
            // Calls to suspendables are always void return type, hence parent must be StmtExpr
            AstStmtExpr* const stmtp = VN_AS(nodep->backp(), StmtExpr);
            stmtp->replaceWith(new AstCAwait{nodep->fileline(), nodep->unlinkFrBack()});
            VL_DO_DANGLING(pushDeletep(stmtp), stmtp);
        }
        iterateChildren(nodep);
    }
    // Return the arguments of the delay of 'nodep', its value and the ticks per unit of the value,
    // deciding scheduling support for #0. The runtime scales the value, as the product may be
    // past the maximum time (IEEE 1800-2023 9.4.1).
    AstNodeExpr* scheduledDelayp(AstDelay* nodep) {
        uint64_t ticksPerUnit = 1;
        AstNodeExpr* const valuep
            = delayToIntegral(nodep, nodep->lhsp()->unlinkFrBack(), &ticksPerUnit);

        // Statistics
        if (valuep->isZero()) {
            ++m_statZeroDelays;
        } else if (VN_IS(valuep, Const)) {
            ++m_statConstDelays;
        } else {
            ++m_statVariableDelays;
        }

        // Decide scheduling support for #0
        if (v3Global.opt.schedZeroDelay().isSetTrue()) {
            // User said to schedule for #0 support, nothing else to do
            v3Global.setUsesZeroDelay();
        } else if (v3Global.opt.schedZeroDelay().isSetFalse()) {
            // User said to schedule without #0 support. Still warn if a static #0 delay exists
            if (valuep->isZero()) {
                nodep->v3warn(
                    ZERODLY,
                    "Static #0 delay exists, but '--no-sched-zero-delay' was given.\n"
                        << nodep->warnMore()  //
                        << "... Can proceed, but this will fail at runtime if executed.");
            }
        } else {
            // User did not express preference, decide based on presence of delays
            if (valuep->isZero()) {
                // Statically known #0 delay exists, schedule for #0 support
                v3Global.setUsesZeroDelay();
                if (!v3Global.zeroDelayFlp()) v3Global.zeroDelayFlp(nodep->fileline());
                m_hasStaticZeroDelay = true;
                // Don't warn on variable delays, as no point
                m_unknownDelayFlps.clear();
            } else if (staticallyNonZeroDelay(valuep)) {
                // Delay is dynamic, but every statically known outcome is non-zero.
                // So we don't need #0 delay support and there should be no warning.
            } else if (!VN_IS(valuep, Const)) {
                // Delay is not known at compiile time. Conservatively schedule for #0 support,
                // but warn if no static #0 delays used as performance might be improved
                v3Global.setUsesZeroDelay();
                if (!m_hasStaticZeroDelay) m_unknownDelayFlps.push_back(nodep->fileline());
            }
        }
        valuep->addNext(new AstConst{nodep->fileline(), AstConst::Unsized64{}, ticksPerUnit});
        return valuep;
    }
    void visit(AstDelay* nodep) override {
        UASSERT_OBJ(!nodep->isCycleDelay(), nodep,
                    "Cycle delays should have been handled in V3AssertPre");
        FileLine* const flp = nodep->fileline();

        // Replace self with a 'co_await dlySched.delay(<value>)', or 'forkStart()'
        AstVarRef* const schedRefp = new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE};
        AstCMethodHard* const delayMethodp
            = nodep->isForkBranchStart()
                  ? new AstCMethodHard{flp, schedRefp, VCMethod::SCHED_FORK_START}
                  : new AstCMethodHard{flp, schedRefp, VCMethod::SCHED_DELAY,
                                       scheduledDelayp(nodep)};
        delayMethodp->dtypeSetVoid();
        addProcessInfo(delayMethodp);
        addDebugInfo(delayMethodp);
        // Create the co_await
        AstNode* const awaitp = new AstCAwait{flp, delayMethodp, getCreateDelaySenTree()};
        // Relink child statements after the co_await
        if (AstNode* const stmtsp = nodep->stmtsp()) {
            awaitp->addNext(stmtsp->unlinkFrBackWithNext());
        }
        nodep->replaceWith(awaitp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstEventControl* nodep) override {
        // Do not allow waiting on local named events, as they get enqueued for clearing, but can
        // go out of scope before that happens
        if (!nodep->sentreep()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Event control with implicit sensitivity (@*)"
                          " in this context; use an explicit sensitivity list instead");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        FileLine* const flp = nodep->fileline();
        if (AstNodeExpr* const countp = nodep->countp()) {
            // Wait for the event as many times, counted in a variable of this process, as a
            // cycle delay of a pending synchronous drive runs in parallel with others
            AstVarScope* const cntVscp
                = createTemp(flp, m_eventCountNames.get(nodep), countp->dtypep());
            localizeVars(m_procp, {cntVscp});
            AstNode* const stmtsp
                = nodep->stmtsp() ? nodep->stmtsp()->unlinkFrBackWithNext() : nullptr;
            AstAssign* const initp = new AstAssign{
                flp, new AstVarRef{flp, cntVscp, VAccess::WRITE}, countp->unlinkFrBack()};
            nodep->replaceWith(initp);
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(new AstLoopTest{
                flp, loopp,
                new AstGt{flp, new AstVarRef{flp, cntVscp, VAccess::READ}, new AstConst{flp, 0}}});
            loopp->addStmtsp(nodep);
            loopp->addStmtsp(
                new AstAssign{flp, new AstVarRef{flp, cntVscp, VAccess::WRITE},
                              new AstSub{flp, new AstVarRef{flp, cntVscp, VAccess::READ},
                                         new AstConst{flp, 1}}});
            initp->addNextHere(loopp);
            if (stmtsp) loopp->addNextHere(stmtsp);
            // The loop is visited next, as the replacement of this event control
            return;
        }
        // Relink child statements after the event control
        if (nodep->stmtsp()) nodep->addNextHere(nodep->stmtsp()->unlinkFrBackWithNext());
        if (AstVarRef* const queuep = waitQueuep(nodep->sentreep())) {
            ++m_statQueueWaits;
            nodep->replaceWith(
                createEventListWait(nodep->sentreep(), queuep, VCMethod::SCHED_QUEUE_WAIT));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        const bool dynamic = needDynamicTrigger(nodep->sentreep());
        if (AstVarRef* const eventp = dynamic ? listedEventp(nodep->sentreep()) : nullptr) {
            ++m_statEventListWaits;
            nodep->replaceWith(
                createEventListWait(nodep->sentreep(), eventp, VCMethod::SCHED_EVENT_TRIGGER));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        if (dynamic) {
            // Create the trigger variable and init it with 0
            AstVarScope* const trigvscp
                = createTemp(flp, m_dynTrigNames.get(nodep), nodep->findBitDType());
            localizeVars(m_procp, {trigvscp});
            auto* const initp = new AstAssign{flp, new AstVarRef{flp, trigvscp, VAccess::WRITE},
                                              new AstConst{flp, AstConst::BitFalse{}}};
            // Await the eval step with the dynamic trigger scheduler. First, create the method
            // call
            auto* const evalMethodp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
                VCMethod::SCHED_EVALUATION};
            evalMethodp->dtypeSetVoid();
            addProcessInfo(evalMethodp);
            auto* const sentreep = nodep->sentreep();
            addEventDebugInfo(evalMethodp, sentreep);
            // Create the co_await
            AstCAwait* const awaitEvalp
                = new AstCAwait{flp, evalMethodp, getCreateDynamicTriggerSenTree()};
            // Construct the sen expression for this sentree
            UASSERT_OBJ(m_senExprBuilderp, nodep, "No SenExprBuilder for this scope");
            auto* const assignp = new AstAssign{flp, new AstVarRef{flp, trigvscp, VAccess::WRITE},
                                                m_senExprBuilderp->build(sentreep).first};
            // Get the SenExprBuilder results
            const SenExprBuilder::Results senResults = m_senExprBuilderp->getAndClearResults();
            localizeVars(m_procp, senResults.m_vscps);
            // A wait on events takes the wait sequence when it starts and each time it evaluates
            // its trigger (see VlEvent::firedSince)
            AstVarScope* const consumedSeqp = senResults.m_consumedSeqp;
            // Create the trigger eval loop, which will await the evaluation step and check the
            // trigger
            AstNodeExpr* const condp
                = new AstLogNot{flp, new AstVarRef{flp, trigvscp, VAccess::READ}};
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(new AstLoopTest{flp, loopp, condp});
            AstMemberRef* const handleEventRefp = handleEventp(sentreep);
            // A trigger only reading variables may skip its evaluation while they keep the values
            // they had when it was last evaluated, but a 'wait fork' also depends on other state,
            // and an event fires changing no value (see TimingSkippableTriggerVisitor). An edge
            // from X is emulated only for static triggers (--x-initial-edge), and the first
            // evaluation of a wait is never skipped anyway.
            const bool mayBeSkippable = !handleEventRefp && !m_forkWaitSenTreeps.count(sentreep);
            const TimingSkippableTriggerVisitor skippable{sentreep};
            const std::vector<AstNodeExpr*> linkps
                = mayBeSkippable ? skippable.linkps() : std::vector<AstNodeExpr*>{};
            AstVarScope* evaluatedVscp = nullptr;  // Set once the trigger was evaluated
            // Evaluations in a row the selects a trigger reads again changed at (see
            // VlDynamicTriggerScheduler::evaluationSelects)
            AstVarScope* missesVscp = nullptr;
            AstVarScope* pollsVscp = nullptr;  // Evaluations left to poll a watched wait
            // The trigger evaluation until which the waits here evaluate their triggers
            AstVarScope* siteVscp = nullptr;
            // A trigger not skippable, or only skippable reading elements, bits or sizes again
            // at each trigger evaluation, may still wait for the one value it reads to change,
            // if it otherwise only reads tracked variables, which costs less: it is then not
            // evaluated, nor checked, until that value changes
            const bool mayBeWatched
                = mayBeSkippable && (linkps.empty() || skippable.selects()) && watchesAllowed();
            const std::unique_ptr<const TimingWatchedTriggerVisitor> watchedp{
                mayBeWatched ? new TimingWatchedTriggerVisitor{sentreep, *m_handlesp} : nullptr};
            const bool watched = watchedp && watchedp->valuep();
            if (handleEventRefp) {
                loopp->addStmtsp(createHandleEventWait(sentreep, handleEventRefp, awaitEvalp));
            } else if (!linkps.empty() && !watched) {
                evaluatedVscp = createTemp(flp, m_dynTrigNames.get(nodep), nodep->findBitDType());
                localizeVars(m_procp, {evaluatedVscp});
                if (skippable.selects()) {
                    // Carried over to the next wait here of the process, as are 'polls'
                    missesVscp
                        = createTemp(flp, m_dynTrigNames.get(nodep), nodep->findUInt32DType());
                    localizeVars(m_procp, {missesVscp});
                }
                loopp->addStmtsp(createSkippableWait(sentreep, linkps, skippable.handles(),
                                                     skippable.selects(), evaluatedVscp,
                                                     missesVscp, awaitEvalp->cloneTree(false)));
            } else if (watched) {
                pollsVscp = createTemp(flp, m_dynTrigNames.get(nodep), nodep->findUInt32DType());
                localizeVars(m_procp, {pollsVscp});
                // Shared by the processes waiting here, as each may wait here once
                siteVscp = createTemp(flp, m_dynTrigNames.get(nodep), nodep->findUInt64DType(),
                                      nullptr, v3Global.rootp()->topScopep()->scopep());
                loopp->addStmtsp(createWatchedWait(sentreep, *watchedp, pollsVscp, siteVscp,
                                                   awaitEvalp->cloneTree(false)));
            } else {
                if (watchedp) {
                    UINFO(4, "Not watched, " << watchedp->reason() << ", wait at "
                                             << sentreep->fileline());
                }
                loopp->addStmtsp(awaitEvalp);
            }
            // Put pre updates before the trigger check and assignment
            for (AstNodeStmt* const stmtp : senResults.m_preUpdates) loopp->addStmtsp(stmtp);
            // Then the trigger check and assignment
            loopp->addStmtsp(assignp);
            // Let the dynamic trigger scheduler know if this trigger was set
            // If it was, a call to the scheduler's evaluate() will return true
            AstCMethodHard* const anyTriggeredMethodp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::WRITE},
                VCMethod::SCHED_ANY_TRIGGERED, new AstVarRef{flp, trigvscp, VAccess::READ}};
            anyTriggeredMethodp->dtypeSetVoid();
            loopp->addStmtsp(anyTriggeredMethodp->makeStmt());
            if (evaluatedVscp) {
                loopp->addStmtsp(new AstAssign{flp,
                                               new AstVarRef{flp, evaluatedVscp, VAccess::WRITE},
                                               new AstConst{flp, AstConst::BitTrue{}}});
            }
            if (consumedSeqp) {
                loopp->addStmtsp(newConsumeWaitSeqp(flp, consumedSeqp));
                // A wait on events awaits the post update step, so it evaluates its trigger
                // after the waits on values, seeing the events their conditions fire then
                AstCAwait* const awaitPostUpdatep = awaitEvalp->cloneTree(false);
                VN_AS(awaitPostUpdatep->exprp(), CMethodHard)->method(VCMethod::SCHED_POST_UPDATE);
                loopp->addStmtsp(awaitPostUpdatep);
            }
            // Put the post updates at the end of the loop
            for (AstNodeStmt* const stmtp : senResults.m_postUpdates) loopp->addStmtsp(stmtp);
            // Finally, await the resumption step in 'act'
            AstCAwait* const awaitResumep = awaitEvalp->cloneTree(false);
            VN_AS(awaitResumep->exprp(), CMethodHard)->method(VCMethod::SCHED_RESUMPTION);
            AstNode::addNext<AstNodeStmt, AstNodeStmt>(loopp, awaitResumep);
            if (!awaitEvalp->backp()) VL_DO_DANGLING(pushDeletep(awaitEvalp), awaitEvalp);
            // A 'wait fork' only evaluates its trigger after a child of its process completes
            if (m_forkWaitSenTreeps.erase(sentreep)) {
                evalMethodp->method(VCMethod::SCHED_FORK_EVALUATION);
                evalMethodp->pinsp()->addHereThisAsNext(
                    new AstCExpr{flp, "vlProcess->forkDoneEvent()"});
            }
            // Replace the event control with one explicit stmt chain:
            //   init -> [inits] -> [wait sequence taken] -> loop -> awaitResumption
            AstNodeStmt* chainp = nullptr;
            chainp = AstNode::addNextNull(chainp, initp);
            if (evaluatedVscp) {
                chainp = AstNode::addNextNull(
                    chainp, new AstAssign{flp, new AstVarRef{flp, evaluatedVscp, VAccess::WRITE},
                                          new AstConst{flp, AstConst::BitFalse{}}});
            }
            if (pollsVscp) {
                // The trigger evaluations left to poll carry over to the next wait here of the
                // process, or start from those of the site at its first wait here, so waits
                // ending as often as their values change keep evaluating their triggers, also
                // in processes started for each wait. Each evaluates its trigger at least once
                // before watching its value.
                AstCMethodHard* const sitePollsp = new AstCMethodHard{
                    flp, new AstVarRef{flp, getCreateDynamicTriggerScheduler(), VAccess::READ},
                    VCMethod::SCHED_WATCH_POLLS, new AstVarRef{flp, siteVscp, VAccess::READ}};
                sitePollsp->addPinsp(new AstVarRef{flp, pollsVscp, VAccess::READ});
                sitePollsp->dtypeSetUInt32();
                chainp = AstNode::addNextNull(
                    chainp,
                    new AstIf{flp,
                              new AstGt{flp, new AstConst{flp, AstConst::WidthedValue{}, 32, 2},
                                        new AstVarRef{flp, pollsVscp, VAccess::READ}},
                              new AstAssign{flp, new AstVarRef{flp, pollsVscp, VAccess::WRITE},
                                            sitePollsp}});
            }
            for (AstNodeStmt* const stmtp : senResults.m_inits) {
                chainp = AstNode::addNextNull(chainp, stmtp);
            }
            if (consumedSeqp) {
                chainp = AstNode::addNextNull(chainp, newConsumeWaitSeqp(flp, consumedSeqp));
            }
            chainp = AstNode::addNextNull(chainp, loopp);
            nodep->replaceWith(chainp);
        } else {
            auto* const sentreep = m_finder.getSenTree(nodep->sentreep());
            nodep->sentreep()->unlinkFrBack()->deleteTree();
            // Get this sentree's trigger scheduler
            // Replace self with a 'co_await trigSched.trigger()'
            auto* const triggerMethodp = new AstCMethodHard{
                flp, new AstVarRef{flp, getCreateTriggerSchedulerp(sentreep), VAccess::WRITE},
                VCMethod::SCHED_TRIGGER};
            triggerMethodp->dtypeSetVoid();
            // If it should be committed immediately, pass true, otherwise false
            triggerMethodp->addPinsp(nodep->user2() ? new AstConst{flp, AstConst::BitTrue{}}
                                                    : new AstConst{flp, AstConst::BitFalse{}});
            addProcessInfo(triggerMethodp);
            addEventDebugInfo(triggerMethodp, sentreep);
            // Create the co_await
            AstCAwait* const awaitp = new AstCAwait{flp, triggerMethodp, sentreep};
            nodep->replaceWith(awaitp);
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstNodeAssign* nodep) override {
        // Only process once to avoid infinite loops (due to the net delay)
        if (nodep->user1SetOnce()) return;
        UINFO(9, "control-visit " << nodep);
        FileLine* const flp = nodep->fileline();
        AstNodeStmt* controlp = V3Timing::factorOutTimingControl(nodep, nodep->timingControlp());
        const bool inAssignDly = VN_IS(nodep, AssignDly);
        // Handle the intra assignment timing control
        if (!controlp) {
            iterateChildren(nodep);
            return;
        }
        // The timing control, which is put in a fork for an NBA
        AstNode* const timingp = controlp;
        // Special case for NBA
        if (inAssignDly) {
            // Put it in a fork so it doesn't block
            // Could already be the only thing directly under a fork, reuse that if possible
            AstFork* forkp = !nodep->nextp() ? VN_CAST(nodep->firstAbovep(), Fork) : nullptr;
            if (!forkp) forkp = new AstFork{flp, VJoinType::JOIN_NONE};
            controlp->replaceWith(forkp);
            AstForkItem* const itemp = new AstForkItem{nodep->fileline(), controlp};
            forkp->addForksp(itemp);
            addFlags(itemp, T_NBA_UPDATE);
            itemp->setNbaUpdate();
            controlp = forkp;
        }
        UASSERT_OBJ(nodep, controlp, "Assignment should have timing control");
        // NBAs with delays evaluate the indices selecting the target now (IEEE 1800-2023 10.4.2)
        if (inAssignDly) evaluateTargetIndicesNow(nodep, controlp, nodep->lhsp());
        // Replace the RHS with an intermediate value var
        replaceWithIntermediate(nodep, controlp, nodep->rhsp(), m_intraValueNames.get(nodep),
                                inAssignDly);
        if (inAssignDly) {
            evaluateImpureDelayNow(nodep, controlp, timingp);
            skipUnchangedUpdate(VN_AS(nodep, AssignDly), controlp);
        }
    }
    void visit(AstFireEvent* nodep) override {
        AstNodeStmt* const controlp
            = V3Timing::factorOutTimingControl(nodep, nodep->timingControlp());
        if (!controlp) {
            iterateChildren(nodep);
            return;
        }
        // Put the trigger in a fork so the process doesn't block, as for an NBA
        FileLine* const flp = nodep->fileline();
        AstFork* const forkp = new AstFork{flp, VJoinType::JOIN_NONE};
        controlp->replaceWith(forkp);
        AstForkItem* const itemp = new AstForkItem{flp, controlp};
        forkp->addForksp(itemp);
        addFlags(itemp, T_NBA_UPDATE);
        evaluateTargetIndicesNow(nodep, forkp, nodep->operandp());
        evaluateImpureDelayNow(nodep, forkp, controlp);
    }
    void visit(AstAssignW* nodep) override {
        FileLine* const flp = nodep->fileline();
        // Get the net delay unless this assignment was created for handling the net delay (user1)
        AstDelay* const netDelayp = nodep->user1() ? nullptr : nodep->getLhsNetDelay();
        if (netDelayp) {
            if (nodep->timingControlp()) {
                // If this assignment has a delay, create another one to handle the net delay
                AstVarScope* const newvscp = m_assignWTmps.make(flp, m_scopep, nodep->dtypep());
                AstAssignW* assignp = new AstAssignW{
                    nodep->fileline(), nodep->lhsp()->unlinkFrBack(),
                    new AstVarRef{flp, newvscp, VAccess::READ}, netDelayp->cloneTree(false)};
                assignp->user1(true);
                nodep->addNextHere(assignp);
                nodep->lhsp(new AstVarRef{flp, newvscp, VAccess::WRITE});
            } else {
                // Else just use this one with the net delay
                nodep->timingControlp(netDelayp->cloneTree(false));
            }
        }
        if (!nodep->timingControlp()) return;
        // There will be some circular logic here, suppress the warning for newly created vars
        flp->modifyWarnOff(V3ErrorCode::UNOPTFLAT, true);
        // Also suppress the warning for the LHS var, for cases like `assign #1 clk = ~clk;`
        // TODO: Restore the warning for other, non-delayed drivers
        nodep->lhsp()->foreach([](AstVarRef* refp) {
            if (refp->access().isWriteOrRW()) {
                refp->varp()->fileline()->modifyWarnOff(V3ErrorCode::UNOPTFLAT, true);
            }
        });
        // Should be under an always
        AstAlways* const alwaysp = VN_AS(m_procp, Always);
        // Convert it to an Assign; the new assign with intra delay will be handled by
        // visit(AstNodeAssign*)
        AstNodeExpr* const lhs1p = nodep->lhsp()->unlinkFrBack();
        AstNodeExpr* const rhs1p = nodep->rhsp()->unlinkFrBack();
        AstNode* const controlp = nodep->timingControlp()->unlinkFrBack();
        if (AstDelay* const delayp = VN_CAST(controlp, Delay)) {
            if (AstNodeExpr* fallDelayp = delayp->fallDelay()) {
                fallDelayp = fallDelayp->unlinkFrBack();
                AstNodeExpr* lhsp = delayp->lhsp()->unlinkFrBack();
                // Use fall only for an all-zero value, rise otherwise.
                lhsp = delayToIntegral(delayp, lhsp);
                fallDelayp = delayToIntegral(delayp, fallDelayp);
                delayp->lhsp(
                    new AstCond{flp, new AstEq{flp, rhs1p->cloneTree(false), new AstConst{flp, 0}},
                                fallDelayp, lhsp});
                // Both values are now in ticks, so visit(AstDelay) must not scale them again
                delayp->timeunit(v3Global.rootp()->timeprecision());
            }
        }
        AstAssign* const assignp = new AstAssign{nodep->fileline(), lhs1p, rhs1p, controlp};
        // Put the assignment in a fork..join_none.
        AstFork* const forkp = new AstFork{flp, VJoinType::JOIN_NONE};
        nodep->replaceWith(forkp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        AstForkItem* const itemp = new AstForkItem{flp, assignp};
        forkp->addForksp(itemp);
        visit(forkp);  // Visit now as we need to do some post-processing
        // IEEE 1800-2023 10.3.3 - if the RHS value differs from the currently scheduled value to
        // be assigned, the currently scheduled assignment is descheduled. To keep track if an
        // assignment should be descheduled, each scheduled assignment event has a 'generation',
        // and if at assignment time its generation differs from the current generation, it won't
        // be performed
        AstAssign* const preAssignp = VN_AS(itemp->stmtsp(), Assign);
        UASSERT_OBJ(preAssignp, alwaysp, "Pre-assign should be there from visit(AstFork)");
        AstAssign* const postAssignp = VN_AS(preAssignp->nextp()->nextp(), Assign);
        UASSERT_OBJ(postAssignp, alwaysp, "Post-assign should be there from visit(AstFork)");
        // Increment generation and copy it to a local
        AstVarScope* const generationVarp
            = m_assignWGens.make(flp, m_scopep, alwaysp->findUInt64DType());
        AstVarScope* const genLocalVarp = createTemp(
            flp, generationVarp->varp()->name() + "__local", alwaysp->findUInt64DType());
        localizeVars(itemp, {genLocalVarp});
        preAssignp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, generationVarp, VAccess::WRITE},
                          new AstAdd{flp, new AstVarRef{flp, generationVarp, VAccess::READ},
                                     new AstConst{flp, 1}}});
        preAssignp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, genLocalVarp, VAccess::WRITE},
                          new AstVarRef{flp, generationVarp, VAccess::READ}});
        // If the current generation is same as the one saved in the local var, assign
        itemp->addStmtsp(
            new AstIf{flp,
                      new AstEq{flp, new AstVarRef{flp, generationVarp, VAccess::READ},
                                new AstVarRef{flp, genLocalVarp, VAccess::READ}},
                      postAssignp->unlinkFrBack()});
        // Save scheduled RHS value before delay
        AstVarScope* const tmpVarp
            = m_assignWTmps.make(flp, m_scopep, preAssignp->rhsp()->dtypep());
        AstVarRef* const tmpAssignRhsp = VN_AS(preAssignp->lhsp(), VarRef)->cloneTree(false);
        tmpAssignRhsp->access(VAccess::WRITE);
        preAssignp->addNextHere(
            new AstAssign{flp, new AstVarRef{flp, tmpVarp, VAccess::WRITE}, tmpAssignRhsp});
        // If the RHS is different from the currently scheduled value, schedule the new assignment
        // The generation will increase, effectively 'descheduling' the previous assignment.
        AstNodeExpr* const didNotInitp
            = new AstLogNot{flp, new AstCExpr{flp, "vlSymsp->__Vm_didInit", 1}};
        AstVarRef* const firstIterp
            = new AstVarRef{flp, m_netlistp->stlFirstIterationp(), VAccess::READ};
        AstNodeExpr* const schedCondp
            = new AstLogOr{flp,
                           SenExprBuilder::newChangedp(flp, preAssignp->rhsp()->cloneTree(false),
                                                       new AstVarRef{flp, tmpVarp, VAccess::READ}),
                           new AstLogAnd{flp, didNotInitp, firstIterp}};
        alwaysp->addStmtsp(new AstIf{flp, schedCondp, forkp->unlinkFrBack()});
    }
    void visit(AstDeferredAssertFlush* nodep) override {
        iterateChildren(nodep);
        nodep->replaceWith(nodep->stmtsp()->unlinkFrBackWithNext());
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstDisableFork* nodep) override {
        if (m_hasProcess) return;
        // never reached by any process; remove to avoid compilation error
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void visit(AstWaitFork* nodep) override {
        if (m_hasProcess) {
            // Waits as for 'wait (vlProcess->completedFork())', if not completed already
            FileLine* const flp = nodep->fileline();
            AstCExpr* const condp = new AstCExpr{flp, "vlProcess->completedFork()", 1};
            AstSenTree* const sentreep = new AstSenTree{
                flp, new AstSenItem{flp, VEdgeType::ET_TRUE, condp->cloneTree(false)}};
            m_forkWaitSenTreeps.emplace(sentreep);
            ++m_statForkWaits;
            nodep->replaceWith(new AstIf{
                flp, new AstLogNot{flp, condp},
                new AstEventControl{flp, sentreep, takeDeferredAssertFlush(nodep->nextp())}});
        } else {
            // never reached by any process; remove to avoid compilation error
            nodep->unlinkFrBack();
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstWait* nodep) override {
        // Wait on changed events related to the vars in the wait statement
        UINFO(9, "control-visit " << nodep);
        FileLine* const flp = nodep->fileline();
        AstDeferredAssertFlush* const flushp = takeDeferredAssertFlush(nodep->stmtsp());
        AstNode* const stmtsp = nodep->stmtsp();
        if (stmtsp) stmtsp->unlinkFrBackWithNext();
        AstNodeExpr* const condp = V3Const::constifyEdit(nodep->condp()->unlinkFrBack());
        auto* const constp = VN_CAST(condp, Const);
        if (constp) {
            if (constp->isZero()) {
                // We have to await forever instead of simply returning in case we're deep in a
                // callstack
                AstCMethodHard* const foreverMethodp = new AstCMethodHard{
                    flp, new AstVarRef{flp, getCreateDelayScheduler(), VAccess::WRITE},
                    VCMethod::SCHED_WAIT_FOREVER};
                foreverMethodp->dtypeSetVoid();
                addProcessInfo(foreverMethodp);
                addDebugInfo(foreverMethodp);
                AstCAwait* const awaitp = new AstCAwait{flp, foreverMethodp};
                nodep->replaceWith(awaitp);
                if (flushp) VL_DO_DANGLING(flushp->deleteTree(), flushp);
                if (stmtsp) VL_DO_DANGLING(stmtsp->deleteTree(), stmtsp);
                VL_DO_DANGLING(condp->deleteTree(), condp);
            } else {
                nodep->v3fatalSrc("constant wait should have been removed in "
                                  "TimingSuspendableVisitor::visit(AstWait)");
            }
        } else if (needDynamicTrigger(condp)) {
            // No point in making a sentree, just use the expression as sensitivity
            // Put the event control in an if so we only wait if the condition isn't met already
            AstNodeExpr* const senCondp = condp->cloneTree(false);
            UASSERT_OBJ(m_senExprBuilderp, nodep, "No SenExprBuilder for this scope");
            AstNodeExpr* const initialCondp = m_senExprBuilderp->guardExpr(condp);
            auto* const ifp = new AstIf{
                flp, new AstLogNot{flp, initialCondp},
                new AstEventControl{
                    flp, new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, senCondp}},
                    flushp}};
            if (stmtsp) AstNode::addNext<AstNode, AstNode>(ifp, stmtsp);
            nodep->replaceWith(ifp);
        } else {
            // We are using a global sentree, so we cannot use ET_TRUE, as that could lead to the
            // active region never converging. Because of this, we need to use ET_CHANGED in a
            // loop.
            AstEventControl* const controlp = new AstEventControl{
                flp,
                new AstSenTree{
                    flp, new AstSenItem{flp, VEdgeType::ET_CHANGED, condp->cloneTree(false)}},
                nullptr};
            controlp->user2(true);  // Commit immediately
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLogNot{flp, condp}});
            loopp->addStmtsp(controlp);
            if (flushp) controlp->addStmtsp(flushp);
            if (stmtsp) AstNode::addNext<AstNode, AstNode>(loopp, stmtsp);
            nodep->replaceWith(loopp);
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstForkItem* nodep) override {
        VL_RESTORER(m_procp);
        VL_RESTORER(m_hasProcess);
        m_hasProcess |= hasFlags(nodep, T_HAS_PROC);
        // A pending NBA update is not a subprocess of the process that scheduled it, so it is
        // unaffected by 'disable fork' and 'wait fork' (IEEE 1800-2023 9.6.1, 9.6.3)
        if (hasFlags(nodep, T_NBA_UPDATE)) m_hasProcess = false;
        m_procp = nodep;
        if (m_hasProcess) nodep->setNeedsVlProcess();
        iterateChildren(nodep);
    }
    void visit(AstFork* nodep) override {
        if (nodep->user1SetOnce()) return;
        UINFO(9, "control-visit " << nodep);
        v3Global.setUsesTiming();

        // Create a unique name for this fork
        nodep->name("__Vfork_" + std::to_string(++m_forkCnt));

        // TODO: Should process nodep->stmtsp() in case an earlier pass
        //       inserted something there, but as of today we don't need to.

        // Process each fork item
        for (AstForkItem* const itemp : nodep->forkspList()) {
            iterate(itemp);
            // Note: Even if we do not find any awaits, we cannot simply inline
            // the process here, as new awaits could be added later.
            if (itemp->needsVlProcess()) {
                itemp->addStmtsp(
                    new AstCStmt{itemp->fileline(), "vlProcess->state(VlProcess::FINISHED);"});
            }
        }
        if (!nodep->joinType().joinNone()) makeForkJoin(nodep);
    }

    //--------------------
    void visit(AstVar*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit TimingControlVisitor(AstNetlist* nodep)
        : m_netlistp{nodep}
        , m_handlesp{hasHandleEventWaits(nodep) || hasWatchableWaits(nodep)
                         ? new TimingHandleVisitor{nodep}
                         : nullptr} {
        m_unchangedNbas = std::move(TimingUnchangedNbaVisitor{nodep}.sites());
        iterate(nodep);
        // Each trigger evaluation of dynamic waits on events starts taking the wait sequence (see
        // VlEvent::firedSince)
        if (v3Global.waitsDynamicEvents()) {
            AstCMethodHard* const evaluatep
                = VN_AS(m_dynamicSensesp->sensesp()->sensp(), CMethodHard);
            FileLine* const flp = evaluatep->fileline();
            evaluatep->method(VCMethod::SCHED_EVALUATE_WAIT_SEQ);
            evaluatep->addPinsp(new AstCExpr{flp, "vlSymsp->__Vm_waitSeq", 64});
            evaluatep->addPinsp(new AstCExpr{flp, "vlSymsp->__Vm_waitSeqEvaluated", 64});
        }
        // Order the waits awaiting trigger evaluation among the waits woken on wait lists only if
        // any wait is listed, so a design listing none pays nothing for it
        const bool keyed = m_statHandleEventWaits || m_statClassEventWaits || m_statForkWaits
                           || m_statWatchedWaits;
        if (keyed || !m_waitedHandles.empty()) {
            const TimingFinishVisitor finish{nodep, m_waitedHandles, keyed};
            notifyHandleWrites(finish.writeps());
        }

        // If there is no static #0 in the design, but an unknown delay was found,
        // and the user did not specify preference, then warn on all unknown delays
        // as we will be assuming they can be #0, which can cause performance degradation.
        for (FileLine* const flp : m_unknownDelayFlps) {
            flp->v3warn(ZERODLY,
                        "Value of # delay control statically unknown. Assuming it can be #0.\n"
                            << flp->warnMore()  //
                            << "... If all # delays are non-zero at runtime,\n"
                            << flp->warnMore()  //
                            << "... use '--no-sched-zero-delay' for improved performance.\n"
                            << flp->warnMore()  //
                            << "... If a real #0 is expected at runtime,\n"
                            << flp->warnMore()  //
                            << "... use '--sched-zero-delay' to suppress this warning.");
        }
    }
    ~TimingControlVisitor() override {
        V3Stats::addStat("Timing, known #0 delays", m_statZeroDelays);
        V3Stats::addStat("Timing, known #const delays", m_statConstDelays);
        V3Stats::addStat("Timing, delayed NBAs skipping unchanged updates",
                         m_statUnchangedNbaSites);
        V3Stats::addStat("Timing, unknown #variable delays", m_statVariableDelays);
        V3Stats::addStat("Timing, suspendable processes", m_statSuspendableProcs);
        V3Stats::addStat("Timing, event controls on event wait lists", m_statEventListWaits);
        V3Stats::addStat("Timing, event controls on wait queues", m_statQueueWaits);
        V3Stats::addStat("Timing, wait fork without polling", m_statForkWaits);
        UASSERT(m_forkWaitSenTreeps.empty(), "'wait fork' control not lowered");
        V3Stats::addStat("Timing, event controls skipping unchanged trigger evaluations",
                         m_statSkippableWaits);
        V3Stats::addStat("Timing, elements, bits and sizes read again to skip evaluations",
                         m_statSelectLinks);
        V3Stats::addStat("Timing, event controls evaluated on value changes", m_statWatchedWaits);
        V3Stats::addStat("Timing, event controls on events of array elements read in place",
                         m_statInPlaceEvents);
        V3Stats::addStat("Timing, event controls on interface events through handles",
                         m_statHandleEventWaits);
        V3Stats::addStat("Timing, event controls on class events through handles",
                         m_statClassEventWaits);
        V3Stats::addStat("Timing, writes of handles notifying event controls", m_statHandleWrites);
        V3Stats::addStat("Timing, writes of handles notifying event controls if changed",
                         m_statHandleChangedWrites);
        V3Stats::addStat("Timing, event controls through handles with 'iff' effects",
                         m_statHandleEffectWaits);
        V3Stats::addStat("Timing, event controls on clocking block events evaluated always",
                         m_statHandlePolledWaits);
        V3Stats::addStat("Timing, event controls on class events through handles evaluated always",
                         m_statClassPolledWaits);
        V3Stats::addStat("Timing, triggers changing the order of evaluation, keeping all polling",
                         m_handlesp && !m_handlesp->orderReason().empty() ? 1 : 0);
        V3Stats::addStat("Timing, user C++ code, keeping all polling",
                         m_handlesp && !m_handlesp->userCReason().empty() ? 1 : 0);
        V3Stats::addStat("Timing, DPI export tasks that may suspend, keeping all polling",
                         m_handlesp && v3Global.usesTimingControlExports() ? 1 : 0);
    }
};

//######################################################################
// MailboxWaitVisitor

class MailboxWaitVisitor final : public VNVisitorConst {
    // NODE STATE
    //  AstNodeFTask::user1()  -> bool. Queued to be scanned (see queueCall)
    //  AstVar::user1()        -> bool. Declared in the std package
    const VNUser1InUse m_user1InUse;

    // STATE
    AstPackage* const m_stdp = v3Global.rootp()->stdPackagep();  // The std package
    bool m_inStd = false;  // Under the std package
    // If evaluating a condition or event expression may change a mailbox or a semaphore, or kill
    // a process, or the design uses a variable of the std package, such as a member of a
    // mailbox, which its methods would not tell (see mayChange)
    bool m_mayChange = false;
    const AstNode* m_mayChangep = nullptr;  // The first node found that may, for debug
    std::vector<AstNodeFTask*> m_taskps;  // Subroutines that conditions may call, to scan
    // Methods outside the std package by name, any of which a call of a virtual method of that
    // name may run
    std::unordered_map<std::string, std::vector<AstNodeFTask*>> m_methodps;
    std::vector<std::string> m_virtualNames;  // Names of virtual methods called, to queue
    std::unordered_set<std::string> m_virtualNamesQueued;  // Those in 'm_virtualNames' so far
    // The ifs in the std package choosing to poll, in order
    std::vector<AstIf*> m_choiceps;
    size_t m_statTasks = 0;  // Subroutines scanned

    // METHODS
    // If evaluating 'nodep' may change a mailbox or a semaphore, or kill a process, which may
    // resume another one, noting it if so (see mayChangeNode)
    bool mayChange(AstNode* const nodep) {
        if (!mayChangeNode(nodep)) return false;
        m_mayChangep = nodep;
        return true;
    }
    // If 'nodep' may: a write of a member of a class of the std package, such as the messages of
    // a mailbox, C++ code that is not pure, such as the methods of std::process that kill, which
    // a 'disable' of a block calls, a DPI import that is not pure, 'disable fork', or a
    // construction of an object, which may run the initializers of its properties and C++ code of
    // its classes, or a shallow copy, which may run C++ copy constructors of its members. Queues
    // a subroutine it calls to scan.
    bool mayChangeNode(AstNode* const nodep) {
        if (VN_IS(nodep, DisableFork) || VN_IS(nodep, CStmtUser)) return true;
        if (VN_IS(nodep, New) || VN_IS(nodep, NewCopy)) return true;
        if (VN_IS(nodep, CExpr) || VN_IS(nodep, CExprUser)) return !nodep->isPure();
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            const AstVar* const varp = refp->varp();
            return varp->user1() && varp->isClassMember() && refp->access().isWriteOrRW();
        }
        if (const AstNodeFTaskRef* const refp = VN_CAST(nodep, NodeFTaskRef)) {
            UASSERT_OBJ(refp->taskp(), refp, "Unlinked call scanned");
            // A pure DPI import has no side effect (IEEE 1800-2023 35.5.2)
            if (refp->taskp()->dpiImport() && !refp->taskp()->dpiPure()) return true;
            queueCall(refp->taskp());
        }
        return false;
    }
    // Queue a subroutine to scan, and for a virtual method the methods of its name outside the std
    // package, which include every method that may override it
    void queueCall(AstNodeFTask* const taskp) {
        if (taskp->user1()) return;
        taskp->user1(true);
        m_taskps.push_back(taskp);
        if (taskp->isVirtual() && m_virtualNamesQueued.emplace(taskp->name()).second) {
            m_virtualNames.push_back(taskp->name());
        }
    }
    // Notes if evaluating a condition 'nodep' may change a mailbox (see mayChange)
    void scanCondition(AstNode* const nodep) {
        if (m_mayChange) return;
        m_mayChange = nodep->exists([this](AstNode* np) { return mayChange(np); });
    }
    // Scan the subroutines that the conditions may call, each once, until one may change a
    // mailbox. The methods a virtual method call may run are known once the whole design is
    // visited.
    void scanCalled() {
        while (!m_mayChange) {
            // Queuing a method may note another name, along with queuing the method
            std::vector<std::string> names;
            names.swap(m_virtualNames);
            for (const std::string& name : names) {
                for (AstNodeFTask* const taskp : m_methodps[name]) queueCall(taskp);
            }
            if (m_taskps.empty()) return;
            AstNodeFTask* const taskp = m_taskps.back();
            m_taskps.pop_back();
            ++m_statTasks;
            m_mayChange = taskp->exists([this](AstNode* np) { return mayChange(np); });
        }
    }

    // VISITORS
    void visit(AstPackage* nodep) override {
        VL_RESTORER(m_inStd);
        m_inStd = m_inStd || nodep == m_stdp;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        // Methods of the std package override none
        if (nodep->classMethod() && !m_inStd) m_methodps[nodep->name()].push_back(nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstIf* nodep) override {
        const AstCMethodHard* const methodp = VN_CAST(nodep->condp(), CMethodHard);
        if (methodp && methodp->method() == VCMethod::WAIT_QUEUE_POLLED) {
            m_choiceps.push_back(nodep);
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (!m_inStd && nodep->varp()->user1() && !m_mayChange) {
            m_mayChange = true;
            m_mayChangep = nodep;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (!m_inStd && nodep->varp()->user1() && !m_mayChange) {
            m_mayChange = true;
            m_mayChangep = nodep;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstWait* nodep) override {
        if (!m_inStd) scanCondition(nodep->condp());
        iterateChildrenConst(nodep);
    }
    void visit(AstSenItem* nodep) override {
        if (!m_inStd) {
            if (nodep->sensp()) scanCondition(nodep->sensp());
            if (nodep->condp()) scanCondition(nodep->condp());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstInitial* nodep) override {
        // A selected waiter resumes with the turn of its wait queue, in the region of the
        // process passing it, so a program thread waits polling to resume in the Reactive region
        if (nodep->inReactive() && !m_mayChange) {
            m_mayChange = true;
            m_mayChangep = nodep;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit MailboxWaitVisitor(AstNetlist* nodep) {
        if (m_stdp) m_stdp->foreach([](AstVar* varp) { varp->user1(true); });
        iterateConst(nodep);
        scanCalled();
        if (m_mayChangep) {
            UINFO(4, "Mailbox waits polled for " << m_mayChangep->prettyTypeNameQ() << " at "
                                                 << m_mayChangep->fileline());
        }
        V3Stats::addStat("Timing, mailbox wait subroutines scanned", m_statTasks);
    }
    ~MailboxWaitVisitor() = default;

    // ACCESSORS
    bool polled() const { return m_mayChange; }
    const std::vector<AstIf*>& choiceps() const { return m_choiceps; }
};

//######################################################################
// Keep the processes of reactive logic in the reactive region set

class TimingReactiveVisitor final : public VNVisitor {
    // A process started by reactive logic, such as a concurrent assertion action, is in the
    // reactive region set (IEEE 1800-2023 4.4.2.6), also after it suspends. V3Sched sets
    // __VinReactive while running the reactive region set. Before each await in reactive logic,
    // or in a function it may call, note whether the process runs in it, and if so make it
    // continue there: an event wait waits in a twin of its trigger scheduler, which V3Sched
    // resumes in the reactive region set, a #0 waits for the next pass of the reactive region
    // set, as for the Re-Inactive region (IEEE 1800-2023 4.4.2.7), and after other waits, the
    // process waits in a scheduler V3Sched resumes in the reactive region set, before any of
    // its statements run.

    // STATE
    AstNetlist* const m_netlistp;  // The netlist
    AstTopScope* const m_topScopep;  // The top scope
    std::unordered_set<const AstCFunc*> m_reactiveFuncps;  // Functions reactive logic may call
    AstNode* m_ownerp = nullptr;  // Current process, function or fork branch, owning the process
    AstCFunc* m_funcp = nullptr;  // Current function reactive logic may call
    bool m_inReactiveProc = false;  // In reactive logic, only running in the reactive region set
    AstScope* m_scopep = nullptr;  // Current scope
    size_t m_delayCount = 0;  // Delay values held
    struct Await final {
        AstCAwait* m_awaitp;  // The await
        AstCFunc* m_funcp;  // Its function, or nullptr in reactive logic
        const AstNode* m_ownerp;  // Owner of its process
        AstScope* m_scopep;  // Its scope
    };
    std::vector<Await> m_awaits;  // The awaits to keep in the reactive region set
    std::unordered_map<AstCFunc*, AstVarScope*> m_wasReactiveps;  // Origin before an await
    // Trigger scheduler -> its twin, for processes waiting in the reactive region set
    std::unordered_map<AstVarScope*, AstVarScope*> m_reactiveSchedps;

    // METHODS
    AstBasicDType* schedDTypep() const {
        return m_netlistp->typeTablep()->findBasicDType(m_netlistp->fileline(),
                                                        VBasicDTypeKwd::TRIGGER_SCHEDULER);
    }
    // The scheduler of the processes continuing in the next pass of the reactive region set,
    // for the Re-Inactive region, or else resumed outside it
    AstVarScope* getCreateSchedp(bool reInactive) {
        AstVarScope* vscp = reInactive ? m_netlistp->reInactSchedp() : m_netlistp->reactSchedp();
        if (vscp) return vscp;
        vscp = m_topScopep->createTemp(reInactive ? "__VreInactSched" : "__VreactSched",
                                       schedDTypep());
        if (reInactive) {
            m_netlistp->reInactSchedp(vscp);
        } else {
            m_netlistp->reactSchedp(vscp);
        }
        return vscp;
    }
    // The flag V3Sched sets while running the reactive region set
    AstVarScope* getCreateInReactivep() {
        if (!m_netlistp->inReactivep()) {
            m_netlistp->inReactivep(m_topScopep->createTemp("__VinReactive", 1));
        }
        return m_netlistp->inReactivep();
    }
    static bool hasProcess(const AstNode* ownerp) {
        if (const AstCFunc* const funcp = VN_CAST(ownerp, CFunc)) return funcp->needsVlProcess();
        if (const AstForkItem* const itemp = VN_CAST(ownerp, ForkItem)) {
            return itemp->needsVlProcess();
        }
        return VN_AS(ownerp, NodeProcedure)->needsVlProcess();
    }
    // An await resuming in the next pass of the reactive region set
    AstCAwait* newResumeAwaitp(FileLine* flp, bool reInactive, const AstNode* ownerp) {
        AstCMethodHard* const methodp = new AstCMethodHard{
            flp, new AstVarRef{flp, getCreateSchedp(reInactive), VAccess::WRITE},
            VCMethod::SCHED_TRIGGER};
        methodp->dtypeSetVoid();
        methodp->addPinsp(new AstConst{flp, AstConst::BitTrue{}});  // Ready at once
        methodp->addPinsp(new AstCExpr{flp, hasProcess(ownerp) ? "vlProcess" : "nullptr"});
        const bool protectIds = v3Global.opt.protectIds();
        AstCExpr* const descp
            = new AstCExpr{flp, protectIds ? "VL_UNKNOWN_FILENAME" : "\"reactive region set\""};
        descp->dtypeSetString();
        methodp->addPinsp(descp);
        AstCExpr* const filep = new AstCExpr{flp, protectIds ? "VL_UNKNOWN_FILENAME"
                                                             : '"' + flp->filenameEsc() + '"'};
        filep->dtypeSetString();
        methodp->addPinsp(filep);
        AstCExpr* const linep = new AstCExpr{flp, protectIds ? "0" : cvtToStr(flp->lineno())};
        linep->dtypeSetString();
        methodp->addPinsp(linep);
        return new AstCAwait{flp, methodp};
    }
    // A function can run in either region. Save the caller's region in its coroutine frame.
    AstVarScope* entryReactivep(FileLine* const flp, AstCFunc* const funcp) {
        AstVarScope*& vscp = m_wasReactiveps[funcp];
        if (vscp) return vscp;
        AstVar* const varp
            = new AstVar{flp, VVarType::BLOCKTEMP, "__VwasReactive", m_netlistp->findBitDType()};
        varp->funcLocal(true);
        varp->noReset(true);
        funcp->addVarsp(varp);
        vscp = new AstVarScope{flp, funcp->scopep(), varp};
        funcp->scopep()->addVarsp(vscp);
        AstAssign* const initp
            = new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE},
                            new AstVarRef{flp, getCreateInReactivep(), VAccess::READ}};
        AstNodeStmt* const stmtsp = funcp->stmtsp();
        UASSERT_OBJ(stmtsp, funcp, "Function with a continuation but no statements");
        stmtsp->addHereThisAsNext(initp);
        return vscp;
    }
    AstIf* newRestoreReactivep(FileLine* const flp, AstCFunc* const funcp,
                               const AstNode* const ownerp) {
        return new AstIf{
            flp,
            new AstLogAnd{
                flp, new AstVarRef{flp, entryReactivep(flp, funcp), VAccess::READ},
                new AstLogNot{flp, new AstVarRef{flp, getCreateInReactivep(), VAccess::READ}}},
            newResumeAwaitp(flp, false, ownerp)};
    }
    // Mailbox get/peek must release the queue turn in the dynamic scheduler, but must not
    // assign through the user's ref there. Keep the message in the coroutine frame until all
    // queue bookkeeping has finished, then restore the region and publish it to the ref.
    void deferMailboxResult(AstCFunc* const funcp) {
        if (!funcp->exists([](const AstCMethodHard* const methodp) {
                return methodp->method() == VCMethod::WAIT_QUEUE_RELEASE;
            })) {
            return;
        }
        AstVar* resultp = nullptr;
        for (AstVar* const argp : funcp->argspList()) {
            if (!argp->isRef()) continue;
            UASSERT_OBJ(!resultp, funcp, "Mailbox method has more than one ref result");
            resultp = argp;
        }
        if (!resultp) return;  // put has no ref result
        std::vector<AstVarRef*> resultRefps;
        funcp->foreach([&](AstVarRef* const refp) {
            if (refp->varp() == resultp) resultRefps.push_back(refp);
        });
        UASSERT_OBJ(!resultRefps.empty(), funcp, "Mailbox method does not write its result");
        FileLine* const flp = funcp->fileline();
        AstVar* const varp
            = new AstVar{flp, VVarType::BLOCKTEMP, "__VmailboxMessage", resultp->dtypep()};
        varp->funcLocal(true);
        varp->noReset(true);
        funcp->addVarsp(varp);
        AstVarScope* const vscp = new AstVarScope{flp, funcp->scopep(), varp};
        funcp->scopep()->addVarsp(vscp);
        AstVarRef* const outp = resultRefps.front()->cloneTree(false);
        for (AstVarRef* refp : resultRefps) {
            UASSERT_OBJ(refp->access().isWriteOnly(), refp, "Mailbox method reads its result");
            refp->replaceWith(new AstVarRef{refp->fileline(), vscp, VAccess::WRITE});
            VL_DO_DANGLING(pushDeletep(refp), refp);
        }
        funcp->addStmtsp(newRestoreReactivep(flp, funcp, funcp));
        funcp->addStmtsp(new AstAssign{flp, outp, new AstVarRef{flp, vscp, VAccess::READ}});
    }
    // Make the continuation of 'awaitp' in 'funcp', or in reactive logic if null, stay in the
    // reactive region set
    void keepReactive(AstCAwait* awaitp, AstCFunc* funcp, const AstNode* ownerp,
                      AstScope* scopeOfp) {
        FileLine* const flp = awaitp->fileline();
        AstVarScope* const inReactivep = getCreateInReactivep();
        AstCMethodHard* const methodp = VN_CAST(awaitp->exprp(), CMethodHard);
        const AstConst* const delayp = methodp && methodp->method() == VCMethod::SCHED_DELAY
                                           ? VN_CAST(methodp->pinsp(), Const)
                                           : nullptr;
        if (methodp && methodp->method() == VCMethod::SCHED_FORK_START) {
            // The start of a forked process (see V3Fork), which starts in the Reactive region
            VNRelinker handle;
            awaitp->unlinkFrBack(&handle);
            handle.relink(new AstIf{flp, new AstVarRef{flp, inReactivep, VAccess::READ},
                                    newResumeAwaitp(flp, false, ownerp), awaitp});
            return;
        }
        if (delayp && delayp->isZero()) {
            // Re-Inactive, if waiting in the reactive region set
            VNRelinker handle;
            awaitp->unlinkFrBack(&handle);
            handle.relink(new AstIf{flp, new AstVarRef{flp, inReactivep, VAccess::READ},
                                    newResumeAwaitp(flp, true, ownerp), awaitp});
            return;
        }
        AstNodeExpr* const valuep
            = methodp && methodp->method() == VCMethod::SCHED_DELAY ? methodp->pinsp() : nullptr;
        if (valuep && !delayp) {
            // Also for a delay that is zero when run: evaluate it once, into a local; otherwise
            // continue as below
            AstScope* const scopep = funcp ? funcp->scopep() : scopeOfp;
            AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP,
                                            "__VreactiveDelay" + std::to_string(m_delayCount++),
                                            valuep->dtypep()};
            varp->funcLocal(true);
            AstVarScope* const vscp = new AstVarScope{flp, scopep, varp};
            VNRelinker handle;
            awaitp->unlinkFrBack(&handle);
            valuep->replaceWith(new AstVarRef{flp, vscp, VAccess::READ});
            AstCLocalScope* const cscopep = new AstCLocalScope{
                flp, new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, valuep}};
            cscopep->addVarsp(varp);
            cscopep->addVarScopesp(vscp);
            AstNodeExpr* const zerop
                = new AstEq{flp, new AstVarRef{flp, vscp, VAccess::READ},
                            new AstConst{flp, AstConst::WidthedValue{}, valuep->width(), 0}};
            cscopep->addStmtsp(new AstIf{
                flp, new AstLogAnd{flp, new AstVarRef{flp, inReactivep, VAccess::READ}, zerop},
                newResumeAwaitp(flp, true, ownerp), awaitp});
            handle.relink(cscopep);
        }
        if (methodp && methodp->method() == VCMethod::SCHED_TRIGGER) {
            // Wait in the twin of the scheduler, which V3Sched resumes in the reactive region
            // set, also for a trigger the reactive region set fires
            AstVarScope* const schedp = VN_AS(methodp->fromp(), VarRef)->varScopep();
            AstVarScope*& twinpr = m_reactiveSchedps[schedp];
            if (!twinpr) {
                twinpr = m_topScopep->createTemp(schedp->varp()->name() + "__Vreactive",
                                                 schedp->dtypep());
            }
            AstCAwait* const twinp = awaitp->cloneTree(false);
            twinp->reactive(true);
            AstVarRef* const twinRefp = VN_AS(VN_AS(twinp->exprp(), CMethodHard)->fromp(), VarRef);
            twinRefp->varScopep(twinpr);
            twinRefp->varp(twinpr->varp());
            VNRelinker handle;
            awaitp->unlinkFrBack(&handle);
            handle.relink(
                new AstIf{flp, new AstVarRef{flp, inReactivep, VAccess::READ}, twinp, awaitp});
            return;
        }
        if (methodp && methodp->method() == VCMethod::SCHED_EVENT_TRIGGER) {
            // A listed event can fire in Reactive. Route the waiter to its region at drain
            // time, before Re-NBA, rather than resuming in Active and hopping back afterward.
            AstCAwait* const reactAwaitp = funcp ? awaitp->cloneTree(false) : awaitp;
            AstCMethodHard* const reactMethodp = VN_AS(reactAwaitp->exprp(), CMethodHard);
            reactMethodp->method(VCMethod::SCHED_EVENT_TRIGGER_REACTIVE);
            reactMethodp->addPinsp(new AstVarRef{flp, getCreateSchedp(false), VAccess::WRITE});
            if (funcp) {
                // The same method can also be called from Active; keep ordinary registrations.
                VNRelinker handle;
                awaitp->unlinkFrBack(&handle);
                handle.relink(new AstIf{flp, new AstVarRef{flp, inReactivep, VAccess::READ},
                                        reactAwaitp, awaitp});
            }
            return;
        }
        // A dynamic trigger found set when evaluated, also in the reactive region set, resumes
        // the process from the 'act' region; one of the reactive region set is resumed in it
        // instead (see V3Sched)
        const bool resumption = methodp && methodp->method() == VCMethod::SCHED_RESUMPTION;
        if (!funcp) {
            // Reactive logic only runs in the reactive region set
            if (resumption) {
                awaitp->replaceWith(newResumeAwaitp(flp, false, ownerp));
                VL_DO_DANGLING(pushDeletep(awaitp), awaitp);
                return;
            }
            awaitp->addNextHere(
                new AstIf{flp, new AstLogNot{flp, new AstVarRef{flp, inReactivep, VAccess::READ}},
                          newResumeAwaitp(flp, false, ownerp)});
            return;
        }
        if (resumption) {
            AstVarScope* const wasp = entryReactivep(flp, funcp);
            VNRelinker handle;
            awaitp->unlinkFrBack(&handle);
            handle.relink(new AstIf{flp, new AstVarRef{flp, wasp, VAccess::READ},
                                    newResumeAwaitp(flp, false, ownerp), awaitp});
            return;
        }
        awaitp->addNextHere(newRestoreReactivep(flp, funcp, ownerp));
    }

    // VISITORS
    void visit(AstCFunc* nodep) override {
        if (!m_reactiveFuncps.count(nodep)) return;
        VL_RESTORER(m_ownerp);
        VL_RESTORER(m_funcp);
        m_ownerp = nodep;
        m_funcp = nodep;
        iterateChildren(nodep);
        deferMailboxResult(nodep);
    }
    void visit(AstScope* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstAlwaysReactive* nodep) override {
        VL_RESTORER(m_ownerp);
        VL_RESTORER(m_inReactiveProc);
        m_ownerp = nodep;
        m_inReactiveProc = true;
        iterateChildren(nodep);
    }
    void visit(AstForkItem* nodep) override {
        VL_RESTORER(m_ownerp);
        m_ownerp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstCAwait* nodep) override {
        if (!m_funcp && !m_inReactiveProc) return;
        if (const AstCMethodHard* const methodp = VN_CAST(nodep->exprp(), CMethodHard)) {
            // Restore the region only at a continuation. Internal evaluation and post-updates
            // must stay in the dynamic scheduler's own steps. Queue waits stay there through
            // release of the selected turn; get/peek restore the region before writing the ref.
            const VCMethod method = methodp->method();
            if (method != VCMethod::SCHED_DELAY && method != VCMethod::SCHED_FORK_START
                && method != VCMethod::SCHED_TRIGGER && method != VCMethod::SCHED_RESUMPTION
                && method != VCMethod::SCHED_EVENT_TRIGGER && method != VCMethod::FORK_JOIN) {
                return;
            }
        }
        m_awaits.push_back({nodep, m_funcp, m_ownerp, m_scopep});
    }
    void visit(AstNodeExpr*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit TimingReactiveVisitor(AstNetlist* netlistp)
        : m_netlistp{netlistp}
        , m_topScopep{netlistp->topScopep()} {
        // Find the functions reactive logic may call
        const std::unique_ptr<V3CallTargets> callTargetsp = V3CallTargets::build();
        std::vector<AstCFunc*> todo;
        const auto addCalls = [&](AstNode* nodep) {
            nodep->foreach([&](AstNodeCCall* callp) {
                for (AstCFunc* const funcp : callTargetsp->getTargets(callp)) {
                    if (m_reactiveFuncps.insert(funcp).second) todo.push_back(funcp);
                }
            });
        };
        netlistp->foreach([&](AstAlwaysReactive* procp) { addCalls(procp); });
        while (!todo.empty()) {
            AstCFunc* const funcp = todo.back();
            todo.pop_back();
            addCalls(funcp);
        }
        iterate(netlistp);
        for (const Await& await : m_awaits) {
            keepReactive(await.m_awaitp, await.m_funcp, await.m_ownerp, await.m_scopep);
        }
    }
    ~TimingReactiveVisitor() override = default;
};

//######################################################################
// Timing class functions

AstNodeStmt* V3Timing::factorOutTimingControl(AstNodeStmt* nodep, AstNode* controlp) {
    AstNodeStmt* stmtp = nodep;
    if (AstDelay* const delayp = VN_CAST(controlp, Delay)) {
        stmtp->replaceWith(delayp->unlinkFrBack());
        delayp->addStmtsp(stmtp);
        stmtp = delayp;
    } else if (AstSenTree* const sentreep = VN_CAST(controlp, SenTree)) {
        AstEventControl* const eventControlp
            = new AstEventControl{sentreep->fileline(), sentreep->unlinkFrBack(), nullptr};
        stmtp->replaceWith(eventControlp);
        eventControlp->addStmtsp(stmtp);
        stmtp = eventControlp;
    } else if (AstEventControl* const eventControlp = VN_CAST(controlp, EventControl)) {
        // Cycle delay from V3AssertPre
        stmtp->replaceWith(eventControlp->unlinkFrBack());
        eventControlp->addStmtsp(stmtp);
        stmtp = eventControlp;
    }
    return stmtp == nodep ? nullptr : stmtp;
}

AstNodeExpr* V3Timing::delayToTicks(AstNodeExpr* valuep, VTimescale timeunit,
                                    uint64_t* ticksPerUnitp) {
    FileLine* const flp = valuep->fileline();
    if (const AstConst* const constp = VN_CAST(valuep, Const)) {
        if (constp->num().is1Step()) {
            // A step is one tick of the global time precision (IEEE 1800-2023 3.14.3)
            VL_DO_DANGLING(valuep->deleteTree(), valuep);
            AstConst* const tickp = new AstConst{flp, AstConst::Unsized64{}, 1};
            tickp->dtypeSetBitSized(64, VSigning::UNSIGNED);
            return tickp;
        }
        if (constp->isZero()) return valuep;
    }
    UASSERT_OBJ(!timeunit.isNone(), valuep, "timeunit must be set");
    const double timescaleFactorD
        = std::pow(10.0, timeunit.powerOfTen() - v3Global.rootp()->timeprecision().powerOfTen());
    if (valuep->dtypep()->skipRefp()->isDouble()) {
        AstConst* const tsfp = new AstConst{flp, AstConst::RealDouble{}, timescaleFactorD};
        valuep = new AstMulD{flp, valuep, tsfp};
        valuep = new AstRToIRoundS{flp, valuep};
        valuep->dtypeSetBitSized(64, VSigning::UNSIGNED);
    } else {
        valuep->dtypeSetBitSized(64, VSigning::UNSIGNED);
        const uint64_t timescaleFactorU = static_cast<uint64_t>(timescaleFactorD);
        if (ticksPerUnitp) {
            *ticksPerUnitp = timescaleFactorU;
            return valuep;
        }
        AstConst* const tsfp = new AstConst{flp, AstConst::Unsized64{}, timescaleFactorU};
        valuep = new AstMul{flp, valuep, tsfp};
    }
    return V3Const::constifyEdit(valuep);  // Simplify
}

void V3Timing::chooseMailboxWaits(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    {
        const MailboxWaitVisitor visitor{nodep};
        VNDeleter deleter;
        for (AstIf* const ifp : visitor.choiceps()) {
            AstNode* const keptp = visitor.polled() ? ifp->thensp() : ifp->elsesp();
            UASSERT_OBJ(keptp, ifp, "Mailbox wait without both forms");
            ifp->replaceWith(keptp->unlinkFrBackWithNext());
            VL_DO_DANGLING(deleter.pushDeletep(ifp), ifp);
        }
        V3Stats::addStat("Timing, std waits polled",
                         visitor.polled() ? visitor.choiceps().size() : 0);
    }
    V3Global::dumpCheckGlobalTree("mailboxwait", 0, dumpTreeEitherLevel() >= 6);
}

// When no process suspends, a flush of the pending deferred assertion reports of a process,
// which V3Assert placed where the process resumes, runs where it is
static void inlineDeferredAssertFlushes(AstNetlist* nodep) {
    std::vector<AstDeferredAssertFlush*> flushps;
    nodep->foreach([&](AstDeferredAssertFlush* flushp) { flushps.push_back(flushp); });
    for (AstDeferredAssertFlush* const flushp : flushps) {
        flushp->replaceWith(flushp->stmtsp()->unlinkFrBackWithNext());
        VL_DO_DANGLING(flushp->deleteTree(), flushp);
    }
}

void V3Timing::timingAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    {
        const VNUser1InUse m_user1InUse;
        const VNUser2InUse m_user2InUse;
        { TimingSuspendableVisitor{nodep}; }
        if (v3Global.usesTiming()) {
            TimingControlVisitor{nodep};
        } else {
            inlineDeferredAssertFlushes(nodep);
        }
    }
    if (v3Global.usesTiming() && nodep->exists([](const AstAlwaysReactive*) { return true; })) {
        TimingReactiveVisitor{nodep};
    }
    V3Global::dumpCheckGlobalTree("timing", 0, dumpTreeEitherLevel() >= 3);
}

//######################################################################
// Delayed nonblocking assignments leaving their processes static

bool V3Timing::delayedNbaKeepsStatic(const AstAssignDly* nodep) {
    const AstDelay* const delayp = VN_CAST(nodep->timingControlp(), Delay);
    return delayp && !delayp->isCycleDelay() && !delayp->rhsp() && VN_IS(delayp->lhsp(), Const)
           && !nodep->keepsSuspendable();
}

//######################################################################
// Delays the model may reach

bool V3Timing::delaysReachable(AstNetlist* nodep) {
    const AstVar* const schedVarp = nodep->delaySchedulerp();
    if (!schedVarp) return false;
    // A function of a class or its package runs only if called; all else may run: logic,
    // initializers, functions of the model, and what C++ may call. A call of a virtual method may
    // run its overrides, the virtual methods of that name in the classes extending or
    // implementing its class, transitively.
    std::unordered_map<const AstCFunc*, const AstClass*> classOf;
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> extending;
    // Class -> name -> its virtual methods of that name
    std::unordered_map<const AstClass*, std::unordered_map<std::string, std::vector<AstCFunc*>>>
        virtuals;
    std::vector<AstCFunc*> queue;
    std::unordered_set<const AstCFunc*> reached;
    // Called virtual methods whose overrides are reached
    std::unordered_set<const AstCFunc*> overridden;
    size_t classVisits = 0;
    const auto reach = [&](AstCFunc* funcp) {
        if (reached.emplace(funcp).second) queue.push_back(funcp);
    };
    for (AstNodeModule* modp = nodep->modulesp(); modp; modp = VN_AS(modp->nextp(), NodeModule)) {
        const AstClass* const classp = VN_CAST(modp, Class);
        if (classp) {
            for (const AstClassExtends* extp = classp->extendsp(); extp;
                 extp = VN_AS(extp->nextp(), ClassExtends)) {
                if (const AstClass* const basep = extp->classOrNullp()) {
                    extending[basep].push_back(classp);
                }
            }
        }
        const bool inClass = classp || VN_IS(modp, ClassPackage);
        modp->foreach([&](AstCFunc* funcp) {
            if (classp) {
                classOf.emplace(funcp, classp);
                if (funcp->isVirtual()) virtuals[classp][funcp->name()].push_back(funcp);
            }
            if (!inClass || funcp->funcPublic() || funcp->dpiExportImpl()) reach(funcp);
        });
    }
    const auto reachOverrides = [&](const AstClass* classp, const std::string& name) {
        std::vector<const AstClass*> classes{classp};
        std::unordered_set<const AstClass*> visited{classp};
        while (!classes.empty()) {
            const AstClass* const basep = classes.back();
            classes.pop_back();
            const auto extIt = extending.find(basep);
            if (extIt == extending.end()) continue;
            for (const AstClass* const subp : extIt->second) {
                if (!visited.emplace(subp).second) continue;
                ++classVisits;
                classes.push_back(subp);
                const auto virtIt = virtuals.find(subp);
                if (virtIt == virtuals.end()) continue;
                const auto nameIt = virtIt->second.find(name);
                if (nameIt == virtIt->second.end()) continue;
                for (AstCFunc* const overridep : nameIt->second) reach(overridep);
            }
        }
    };
    bool found = false;
    while (!found && !queue.empty()) {
        AstCFunc* const funcp = queue.back();
        queue.pop_back();
        funcp->foreach([&](const AstNode* subp) {
            if (const AstCMethodHard* const methodp = VN_CAST(subp, CMethodHard)) {
                const AstVarRef* const refp = VN_CAST(methodp->fromp(), VarRef);
                if (refp && refp->varp() == schedVarp
                    && (methodp->method() == VCMethod::SCHED_DELAY
                        || methodp->method() == VCMethod::SCHED_DELAYED_NBA
                        || methodp->method() == VCMethod::SCHED_DELAY_NBA
                        || methodp->method() == VCMethod::SCHED_FORK_START)) {
                    found = true;
                }
            } else if (const AstNodeCCall* const callp = VN_CAST(subp, NodeCCall)) {
                AstCFunc* const calleep = callp->funcp();
                reach(calleep);
                if (!calleep->isVirtual() || !overridden.emplace(calleep).second) return;
                const auto it = classOf.find(calleep);
                if (it != classOf.end()) reachOverrides(it->second, calleep->name());
            }
        });
        if (found) UINFO(4, "Delay reachable in " << funcp);
    }
    V3Stats::addStat("Timing, lib-create delay check, override class visits", classVisits);
    return found;
}
