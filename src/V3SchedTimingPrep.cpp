// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Code scheduling
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
//
// Prepares the TimingKit used by V3Sched.cpp to integrate static scheduling
// with timing features. Creates the processes resuming the timing schedulers,
// and computes the variables written by suspendable processes, together with
// their external domains: the sentrees the writing processes can resume on.
// These are computed over the call graph of the code executed by suspendable
// processes, including the processes started by forks, condensed into its
// strongly connected components. Code that may run on resuming after a zero
// delay is also instrumented to flag its writes of what combinational logic
// reads, for the 'inact' region to trigger that logic.
//
// See the internals documentation docs/internals.rst for more details.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Ast.h"
#include "V3CallTargets.h"
#include "V3Graph.h"
#include "V3Sched.h"
#include "V3Stats.h"

#include <algorithm>
#include <tuple>
#include <unordered_map>
#include <unordered_set>

VL_DEFINE_DEBUG_FUNCTIONS;

namespace V3Sched {

//============================================================================
// Creates the processes resuming the timing schedulers

class ResumeProcessBuilder final {
    // NODE STATE
    //  AstVarScope::user1()  -> bool.  Set true if the scheduler has been visited.
    const VNUser1InUse m_inuser1;

    // STATE
    AstScope* const m_scopeTopp;  // Scope at the top
    ProcessList m_procList;  // Timing resume processes
    AstNodeStmt* m_postUpdatesp = nullptr;  // Post updates for the trigger eval function

    // METHODS
    // Create a process with a timing scheduler resume() call
    void createResumeProcess(AstCAwait* const awaitp) {
        AstCMethodHard* const methodp = VN_AS(awaitp->exprp(), CMethodHard);
        AstVarScope* const schedp = VN_AS(methodp->fromp(), VarRef)->varScopep();
        AstSenTree* const sentreep = awaitp->sentreep();
        FileLine* const flp = sentreep->fileline();
        // Create a resume() call on the timing scheduler
        AstNodeExpr* const schedRefp = new AstVarRef{flp, schedp, VAccess::READWRITE};
        AstCMethodHard* const resumep = new AstCMethodHard{flp, schedRefp, VCMethod::SCHED_RESUME};
        resumep->dtypeSetVoid();
        AstBasicDType* const basicp = schedp->dtypep()->basicp();
        if (basicp->isTriggerScheduler()) {
            // Pass on the event description, the third argument of trigger(), see V3Timing
            AstNode* const descp = methodp->pinsp()->nextp()->nextp();
            resumep->addPinsp(VN_AS(descp, NodeExpr)->cloneTree(false));
        } else if (basicp->isDynamicTriggerScheduler()) {
            AstCMethodHard* const postp = resumep->cloneTree(false);
            postp->method(VCMethod::SCHED_DO_POST_UPDATES);
            UASSERT_OBJ(!m_postUpdatesp, awaitp, "Multiple dynamic trigger schedulers");
            m_postUpdatesp = postp->makeStmt();
        }
        // Reactive twins have their own resumption process.
        AstNodeProcedure* const procp
            = awaitp->reactive()
                  ? static_cast<AstNodeProcedure*>(
                        new AstAlwaysReactive{flp, nullptr, resumep->makeStmt()})
                  : new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, resumep->makeStmt()};
        m_procList.add({m_scopeTopp, sentreep, procp, {}});
    }

    // CONSTRUCTORS
    explicit ResumeProcessBuilder(AstNetlist* netlistp)
        : m_scopeTopp{netlistp->topScopep()->scopep()} {
        netlistp->foreach([&](AstCAwait* awaitp) {
            if (!awaitp->sentreep()) return;
            AstCMethodHard* const methodp = VN_AS(awaitp->exprp(), CMethodHard);
            if (!VN_AS(methodp->fromp(), VarRef)->varScopep()->user1SetOnce()) {
                createResumeProcess(awaitp);
            }
        });
    }

public:
    // Returns the resume processes and the post updates for the trigger eval function
    static std::pair<ProcessList, AstNodeStmt*> apply(AstNetlist* netlistp) {
        ResumeProcessBuilder builder{netlistp};
        return {std::move(builder.m_procList), builder.m_postUpdatesp};
    }
};

//============================================================================
// Computes the variables written by suspendables, and their external domains

class ExternalDomainsVisitor final : public VNVisitorConst {
    // TYPES
    using SenTreeSet = std::set<AstSenTree*>;
    // Vertex of what is approximately a call graph. Each vertex represents either a:
    // - suspendable process
    // - coroutine, or function called by suspendable code
    // - fork
    class Vertex final : public V3GraphVertex {
        VL_RTTI_IMPL(Vertex, V3GraphVertex)
    public:
        std::set<AstSenTree*> m_domains;  // Sentrees waited on
        // The domains with those of callers and callees, see computeExternalDomains
        const SenTreeSet* m_domainsp = nullptr;
        std::set<AstVarScope*> m_writes;  // Variables written
        // Disable counts written, which trigger nothing but order the logic making the reports
        // they drop around a #0 (see ZeroDelayPinning)
        std::set<AstVarScope*> m_disableCountWrites;
        bool m_zeroDelay = false;  // May run on resuming after a zero delay
        std::set<AstSenTree*> m_waits;  // Sentrees waited on, other than for delays
        // The waits with those of callers and callees, see computeExternalDomains
        const SenTreeSet* m_waitsp = nullptr;
        std::set<AstVarScope*> m_reads;  // Variables read
        std::set<const AstVar*> m_memberReads;  // Class members read
        std::set<const AstVar*> m_memberWrites;  // Class members written
        bool m_wakeAny = false;  // Awaits something other than a delay or a sentree
        // Variables written, and the statements writing them
        std::vector<std::pair<AstNodeStmt*, const AstVar*>> m_writeStmts;
        bool m_sideEffect = false;  // Has an output or DPI effect
        bool m_assertCtl = false;  // Changes the assertion controls
        bool m_contextDpi = false;  // Calls a context DPI import
        bool m_foreign = false;  // Runs user C code or a DPI import
        bool m_spins = false;  // May resume after a zero delay without an event in a loop
        // Has no code: stands for the functions a dynamically dispatched call may call, see
        // dispatchVertex
        bool m_dispatch = false;
        explicit Vertex(V3Graph* graphp)
            : V3GraphVertex{graphp} {}
    };

    // NODE STATE
    //  AstCFunc::user1()          -> Vertex*.  Vertex, if coroutine or called by suspendable code
    //  AstFork::user1()           -> Vertex*.  Vertex
    //  AstNodeProcedure::user1()  -> Vertex*.  Vertex, if suspendable
    const VNUser1InUse m_inuser1;

    // STATE
    // To get the functions a virtual call may call
    std::unique_ptr<V3CallTargets> m_callTargetsp;
    V3Graph m_graph;  // The call graph used for analysis
    Vertex* m_vtxp = nullptr;  // Vertex of the current body, if suspendable code
    bool m_inSchedAwait = false;  // Under the await of a scheduler's method
    const AstNodeExpr* m_loopCondp = nullptr;  // Condition of the current loop test
    // A loop around the current statement, in suspendable code
    struct LoopFrame final {
        size_t m_condDepth;  // Conditional statements around the loop's own statements
        bool m_waits = false;  // Each iteration waits for an event or a nonzero delay
        bool m_zero = false;  // An iteration may resume after a zero delay, a call or a join
        bool m_jumps = false;  // Jumps, so may skip the waits
    };
    std::vector<LoopFrame> m_loops;  // Loops around the current statement, innermost last
    size_t m_condDepth = 0;  // Conditional statements, and loops, around the current one
    bool m_inProcess = false;  // In a suspendable process, coroutine or fork
    bool m_inComb = false;  // In combinational logic, or a function it calls
    std::unordered_set<const AstCFunc*> m_combFuncps;  // Functions called by such logic
    AstNodeStmt* m_stmtp = nullptr;  // Current statement
    // Variables read by combinational logic, which the delay scheduler's triggers evaluate
    std::unordered_set<const AstVar*> m_readps;
    AstVarScope* m_dirtyp = nullptr;  // Flag set by writes after a zero delay, see instrument
    std::vector<AstCFunc*> m_funcps;  // Functions not yet recorded when visited
    // The vertex of each list of functions a call may call, if more than one, see dispatchVertex
    std::unordered_map<const std::vector<AstCFunc*>*, Vertex*> m_dispatchVtxps;
    // The lists of functions combinational logic may call, already walked for their reads
    std::unordered_set<const std::vector<AstCFunc*>*> m_combTargetps;
    // External domains of the variables written by suspendables, and each distinct set of
    // sentrees of the vertices
    ExternalDomains m_externalDomains;
    // The union of each list of sets of sentrees, made once
    std::map<std::vector<const SenTreeSet*>, const SenTreeSet*> m_unionps;
    size_t m_nElements = 0;  // Elements copied to make the sets of sentrees, for complexity
    std::vector<SuspendableCode> m_suspendables;  // Bodies, for partitioning around 'inact'

    // METHODS
    // Get the call graph vertex of the given function, process or fork. If it is new,
    // walk the body with it to record its contents and callees.
    Vertex* recordBody(AstNode* nodep) {
        if (!nodep->user1p()) {
            Vertex* const vtxp = new Vertex{&m_graph};
            nodep->user1p(vtxp);
            VL_RESTORER(m_vtxp);
            VL_RESTORER(m_inProcess);
            VL_RESTORER(m_stmtp);
            VL_RESTORER(m_inComb);
            m_vtxp = vtxp;
            m_inComb = false;
            const AstCFunc* const funcp = VN_CAST(nodep, CFunc);
            m_inProcess = !funcp || funcp->isCoroutine();
            m_stmtp = nullptr;
            iterateChildrenConst(nodep);
        }
        return nodep->user1u().to<Vertex*>();
    }

    // Add an edge from m_vtxp (current body) to the given vertex
    void addEdge(Vertex* const vtxp) { new V3GraphEdge{&m_graph, m_vtxp, vtxp, 1}; }

    // The vertex standing for the given functions a dynamically dispatched call may call, with
    // an edge to each, made once. Each call has an edge to it, not to every function, as a call
    // of a method overridden in many classes from many places would otherwise give an edge for
    // each place and each class. The domains reach the same vertices: what a call's callee
    // gets from the call's caller, each function gets from every caller of the method, which
    // has the domains of all of the functions already.
    Vertex* dispatchVertex(const std::vector<AstCFunc*>& cfuncps) {
        Vertex*& vtxpr = m_dispatchVtxps[&cfuncps];
        if (!vtxpr) {
            vtxpr = new Vertex{&m_graph};
            vtxpr->m_dispatch = true;
            for (AstCFunc* const cfuncp : cfuncps) {
                // Only class methods are dispatched dynamically, and a DPI import is not one, so
                // the calling code has no effect of calling one
                UASSERT_OBJ(!cfuncp->dpiImportWrapper(), cfuncp,
                            "DPI import dispatched dynamically");
                new V3GraphEdge{&m_graph, vtxpr, recordBody(cfuncp), 1};
            }
        }
        return vtxpr;
    }

    // Contract each strongly connected component of the call graph (direct or mutual recursion,
    // including through forks) into a single vertex. This effectively treats the whole SCC as a
    // single body of code.
    void contractSCCs() {
        m_graph.removeRedundantEdgesMax(&V3GraphEdge::followAlwaysTrue);
        m_graph.stronglyConnected(&V3GraphEdge::followAlwaysTrue);
        std::unordered_map<uint32_t, Vertex*> colorToVtxp;
        for (V3GraphVertex* const vtxp : m_graph.vertices().unlinkable()) {
            // Zero color means the vertex is in no cycle, so it is a component on its own
            if (!vtxp->color()) continue;

            // The first vertex is the one all others of the same SCC are merged into
            Vertex*& keepp = colorToVtxp[vtxp->color()];
            if (!keepp) {
                keepp = vtxp->as<Vertex>();
                continue;
            }

            // Merge the other vertices into the first one
            Vertex* const mergep = vtxp->as<Vertex>();
            keepp->m_domains.insert(mergep->m_domains.begin(), mergep->m_domains.end());
            keepp->m_writes.insert(mergep->m_writes.begin(), mergep->m_writes.end());
            keepp->m_disableCountWrites.insert(mergep->m_disableCountWrites.begin(),
                                               mergep->m_disableCountWrites.end());
            keepp->m_zeroDelay |= mergep->m_zeroDelay;
            keepp->m_waits.insert(mergep->m_waits.begin(), mergep->m_waits.end());
            keepp->m_reads.insert(mergep->m_reads.begin(), mergep->m_reads.end());
            keepp->m_memberReads.insert(mergep->m_memberReads.begin(),
                                        mergep->m_memberReads.end());
            keepp->m_memberWrites.insert(mergep->m_memberWrites.begin(),
                                         mergep->m_memberWrites.end());
            keepp->m_wakeAny |= mergep->m_wakeAny;
            keepp->m_writeStmts.insert(keepp->m_writeStmts.end(), mergep->m_writeStmts.begin(),
                                       mergep->m_writeStmts.end());
            keepp->m_sideEffect |= mergep->m_sideEffect;
            keepp->m_assertCtl |= mergep->m_assertCtl;
            keepp->m_contextDpi |= mergep->m_contextDpi;
            keepp->m_foreign |= mergep->m_foreign;
            keepp->m_spins |= mergep->m_spins;
            keepp->m_dispatch &= mergep->m_dispatch;
            for (V3GraphEdge* const ep : mergep->outEdges().unlinkable()) ep->relinkFromp(keepp);
            for (V3GraphEdge* const ep : mergep->inEdges().unlinkable()) ep->relinkTop(keepp);
            VL_DO_DANGLING(mergep->unlinkDelete(&m_graph), mergep);
        }
        // Edges within a component are now self loops on its vertex, remove them
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            for (V3GraphEdge* const edgep : vtx.outEdges().unlinkable()) {
                if (edgep->top() == &vtx) VL_DO_DANGLING(edgep->unlinkDelete(), edgep);
            }
        }
    }

    // The stored copy of the given set of sentrees
    const SenTreeSet* intern(SenTreeSet&& set) {
        return &*m_externalDomains.m_sets.emplace(std::move(set)).first;
    }
    // The union of the given sets of sentrees, made once. The propagation gives many vertices
    // and variables the same, often large, set, so a union is usually one of the sets.
    const SenTreeSet* unite(std::vector<const SenTreeSet*>&& setps) {
        std::sort(setps.begin(), setps.end());
        setps.erase(std::unique(setps.begin(), setps.end()), setps.end());
        setps.erase(std::remove_if(setps.begin(), setps.end(),
                                   [](const SenTreeSet* setp) { return setp->empty(); }),
                    setps.end());
        if (setps.empty()) return intern(SenTreeSet{});
        if (setps.size() == 1) return setps.front();
        const auto it = m_unionps.find(setps);
        if (it != m_unionps.end()) return it->second;
        // The largest set, if it holds all the others, else a new one
        const SenTreeSet* const largestp = *std::max_element(
            setps.begin(), setps.end(),
            [](const SenTreeSet* ap, const SenTreeSet* bp) { return ap->size() < bp->size(); });
        const bool holdsAll = std::all_of(setps.begin(), setps.end(), [&](const SenTreeSet* setp) {
            if (setp == largestp) return true;
            return std::all_of(setp->begin(), setp->end(),
                               [&](AstSenTree* senTreep) { return largestp->count(senTreep); });
        });
        const SenTreeSet* resultp = largestp;
        if (!holdsAll) {
            SenTreeSet set;
            for (const SenTreeSet* const setp : setps) {
                set.insert(setp->begin(), setp->end());
                m_nElements += setp->size();
            }
            resultp = intern(std::move(set));
        }
        m_unionps.emplace(std::move(setps), resultp);
        return resultp;
    }

    void computeExternalDomains() {
        // Two passes over the graph to propagate the domains up and down, this ensures
        // a sensitivity anywhere in the call graph reaches all relevant variables. This
        // over-approximates: only the awaits that can precede a write ("reaching awaits")
        // are needed for correctness. The sets of sentrees each vertex gets are stored once
        // and shared, as copying them for each vertex would be quadratic.

        // Propagate the domains up the graph. The graph is in topological order, callers first,
        // so the callees of a vertex already have their final set.
        std::vector<Vertex*> vtxps;
        for (V3GraphVertex& vtx : m_graph.vertices()) vtxps.push_back(vtx.as<Vertex>());
        for (Vertex* const vtxp : vlstd::reverse_view(vtxps)) {
            m_nElements += vtxp->m_domains.size() + vtxp->m_waits.size();
            std::vector<const SenTreeSet*> domainps{intern(std::move(vtxp->m_domains))};
            std::vector<const SenTreeSet*> waitps{intern(std::move(vtxp->m_waits))};
            for (const V3GraphEdge& edge : vtxp->outEdges()) {
                const Vertex* const calleep = edge.top()->as<Vertex>();
                domainps.push_back(calleep->m_domainsp);
                // A caller continues after the callee's zero delay, and other awaits
                vtxp->m_zeroDelay |= calleep->m_zeroDelay;
                waitps.push_back(calleep->m_waitsp);
                vtxp->m_wakeAny |= calleep->m_wakeAny;
            }
            vtxp->m_domainsp = unite(std::move(domainps));
            vtxp->m_waitsp = unite(std::move(waitps));
        }
        // Propagate the domains down the graph. The callers of a vertex already have their
        // final set.
        for (Vertex* const vtxp : vtxps) {
            std::vector<const SenTreeSet*> domainps{vtxp->m_domainsp};
            std::vector<const SenTreeSet*> waitps{vtxp->m_waitsp};
            for (const V3GraphEdge& edge : vtxp->inEdges()) {
                const Vertex* const callerp = edge.fromp()->as<Vertex>();
                domainps.push_back(callerp->m_domainsp);
                vtxp->m_zeroDelay |= callerp->m_zeroDelay;
                waitps.push_back(callerp->m_waitsp);
                vtxp->m_wakeAny |= callerp->m_wakeAny;
            }
            vtxp->m_domainsp = unite(std::move(domainps));
            vtxp->m_waitsp = unite(std::move(waitps));
        }

        // Mark variables written by suspendables, and compute their external domains, the
        // union of the domains of the vertices writing them
        std::map<const AstVarScope*, std::vector<const SenTreeSet*>> writerDomainps;
        // The variables in each set of waits
        std::map<const SenTreeSet*, std::shared_ptr<const std::unordered_set<const AstVarScope*>>>
            waitTriggers;
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            const Vertex* const vtxp = vtx.as<Vertex>();
            for (AstVarScope* const vscp : vtxp->m_writes) {
                writerDomainps[vscp].push_back(vtxp->m_domainsp);
                vscp->varp()->setWrittenBySuspendable();
            }
            // Record the body for partitioning around the 'inact' region
            if (!v3Global.usesZeroDelay() || vtxp->m_dispatch) continue;
            SuspendableCode code;
            code.m_reads.insert(vtxp->m_reads.begin(), vtxp->m_reads.end());
            code.m_writes.insert(vtxp->m_writes.begin(), vtxp->m_writes.end());
            const auto& dcw = vtxp->m_disableCountWrites;
            code.m_writes.insert(dcw.begin(), dcw.end());
            code.m_memberReads.insert(vtxp->m_memberReads.begin(), vtxp->m_memberReads.end());
            code.m_memberWrites.insert(vtxp->m_memberWrites.begin(), vtxp->m_memberWrites.end());
            std::shared_ptr<const std::unordered_set<const AstVarScope*>>& triggersp
                = waitTriggers[vtxp->m_waitsp];
            if (!triggersp) {
                std::unordered_set<const AstVarScope*> triggers;
                for (AstSenTree* const senTreep : *vtxp->m_waitsp) {
                    senTreep->foreach(
                        [&](const AstVarRef* refp) { triggers.emplace(refp->varScopep()); });
                }
                triggersp = std::make_shared<const std::unordered_set<const AstVarScope*>>(
                    std::move(triggers));
                m_nElements += triggersp->size();
            }
            code.m_triggersp = triggersp;
            code.m_zeroDelay = vtxp->m_zeroDelay;
            code.m_wakeAny = vtxp->m_wakeAny;
            code.m_sideEffect = vtxp->m_sideEffect;
            code.m_assertCtl = vtxp->m_assertCtl;
            code.m_contextDpi = vtxp->m_contextDpi;
            code.m_foreign = vtxp->m_foreign;
            code.m_spins = vtxp->m_spins;
            m_suspendables.push_back(std::move(code));
        }
        for (auto& vscpDomainps : writerDomainps) {
            m_externalDomains.m_domainps.emplace(vscpDomainps.first,
                                                 unite(std::move(vscpDomainps.second)));
        }

        if (v3Global.opt.stats()) {
            size_t nDomains = 0;
            std::set<const AstSenTree*> sentreeps;
            std::set<const SenTreeSet*> setps;
            for (const auto& vscpDomains : m_externalDomains.m_domainps) {
                nDomains += vscpDomains.second->size();
                if (setps.emplace(vscpDomains.second).second) {
                    sentreeps.insert(vscpDomains.second->begin(), vscpDomains.second->end());
                }
            }
            V3Stats::addStat("Scheduling, Timing, variables written by suspendables",
                             m_externalDomains.m_domainps.size());
            V3Stats::addStat("Scheduling, Timing, external sensitivities, total", nDomains);
            V3Stats::addStat("Scheduling, Timing, unique external sentrees", sentreeps.size());
            V3Stats::addStatSum("Scheduling, Timing, external domain elements copied",
                                m_nElements);
        }
    }

    // Code resumed after a zero delay runs in the 'inact' region, which fires no trigger, so
    // logic reading what it writes would not see the write. Set a flag before each statement
    // that may write such a variable, or a writable argument of a coroutine, for the
    // 'inact' region to fire the triggers of the delay scheduler, see createEval. No await is
    // inside a statement before its write, so the flag is still set when the code suspends.
    void instrument() {
        std::vector<AstNodeStmt*> stmtps;
        std::unordered_set<const AstNodeStmt*> seen;
        for (const V3GraphVertex& vtx : m_graph.vertices()) {
            const Vertex* const vtxp = vtx.as<Vertex>();
            if (!vtxp->m_zeroDelay) continue;
            for (const auto& stmtVar : vtxp->m_writeStmts) {
                const AstVar* const varp = stmtVar.second;
                if (!m_readps.count(varp) && !(varp->isFuncLocal() && varp->isWritable())) {
                    continue;
                }
                if (seen.insert(stmtVar.first).second) stmtps.push_back(stmtVar.first);
            }
        }
        V3Stats::addStat("Scheduling, Timing, zero delay writes flagged", stmtps.size());
        if (stmtps.empty()) return;
        // Stores in concurrently run code all set it to 1, read only in the 'inact' region
        m_dirtyp = v3Global.rootp()->topScopep()->createTemp("__VzeroDelayDirty", 1);
        m_dirtyp->varp()->setIgnoreSchedWrite();
        for (AstNodeStmt* const stmtp : stmtps) {
            FileLine* const flp = stmtp->fileline();
            stmtp->addHereThisAsNext(new AstAssign{flp,
                                                   new AstVarRef{flp, m_dirtyp, VAccess::WRITE},
                                                   new AstConst{flp, AstConst::BitTrue{}}});
        }
    }

    // Record an output effect of suspendable code. Internal C code, unlike the user's, e.g. of
    // $c, only interacts with the scheduler.
    void noteEffect(AstNode* nodep) {
        if (!m_vtxp || !util::accessesRuntimeState(nodep)) return;
        // C code made for scheduling: the arguments of a scheduler's method describing the
        // process, and the test for $finish of a loop, which $finish is ordered against anyway
        if ((VN_IS(nodep, CExpr) || VN_IS(nodep, CStmt))
            && (m_inSchedAwait || nodep == m_loopCondp)) {
            return;
        }
        m_vtxp->m_sideEffect = true;
        const AstCStmt* const cstmtp = VN_CAST(nodep, CStmt);
        if (cstmtp && cstmtp->stmtType() == VCStmtType::ASSERT_CTL) m_vtxp->m_assertCtl = true;
        if (VN_IS(nodep, CExprUser) || VN_IS(nodep, CStmtUser)) m_vtxp->m_foreign = true;
    }

    // VISITORS
    void visit(AstActive* const nodep) override {
        VL_RESTORER(m_inComb);
        m_inComb = nodep->sentreep()->hasCombo() || nodep->sentreep()->hasHybrid();
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeStmt* const nodep) override {
        noteEffect(nodep);
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        VL_RESTORER(m_condDepth);
        if (VN_IS(nodep, If)) ++m_condDepth;
        if (VN_IS(nodep, JumpGo) && !m_loops.empty()) m_loops.back().m_jumps = true;
        if (!m_vtxp || !VN_IS(nodep, Loop)) {
            iterateChildrenConst(nodep);
            return;
        }
        // The statements of a loop run only if the loop does, so are conditional for loops
        // around it
        ++m_condDepth;
        m_loops.push_back(LoopFrame{m_condDepth});
        iterateChildrenConst(nodep);
        const LoopFrame frame = m_loops.back();
        m_loops.pop_back();
        if (frame.m_zero && (!frame.m_waits || frame.m_jumps)) m_vtxp->m_spins = true;
        if (!m_loops.empty()) m_loops.back().m_zero |= frame.m_zero;
    }
    void visit(AstNodeProcedure* const nodep) override {
        UASSERT_OBJ(!m_vtxp, nodep, "Should not nest");
        // If the process is suspendable, record its body
        if (nodep->isSuspendable()) {
            recordBody(nodep);
            return;
        }
        // A non-suspendable process is walked only to find its forks
        iterateChildrenConst(nodep);
    }
    void visit(AstCFunc* const nodep) override {
        UASSERT_OBJ(!m_vtxp, nodep, "Should not nest");
        // A coroutine is suspendable, so record its body
        if (nodep->isCoroutine()) {
            recordBody(nodep);
            return;
        }
        // Gather regular functions not yet recorded during the walk,
        // they will be analyzed at the end to minimize repeated traversals
        if (!nodep->user1p()) m_funcps.push_back(nodep);
    }
    void visit(AstFork* nodep) override {
        // Fork branches are always suspendable, so record their body
        Vertex* const vtxp = recordBody(nodep);
        // Add edge if started from suspendable code
        if (m_vtxp) addEdge(vtxp);
    }
    void visit(AstCAwait* nodep) override {
        UASSERT_OBJ(m_vtxp, nodep, "Await not in suspendable code");
        const AstCMethodHard* const methodp = VN_CAST(nodep->exprp(), CMethodHard);
        const bool isDelay = methodp && methodp->method() == VCMethod::SCHED_DELAY;
        // Record the domain
        if (AstSenTree* const senTreep = nodep->sentreep()) {
            m_vtxp->m_domains.insert(senTreep);
            if (!isDelay) m_vtxp->m_waits.insert(senTreep);
        }
        if (!m_loops.empty()) {
            LoopFrame& frame = m_loops.back();
            const AstConst* const constp = isDelay ? VN_CAST(methodp->pinsp(), Const) : nullptr;
            const bool waits
                = isDelay ? constp && !constp->isZero() : nodep->sentreep() != nullptr;
            if (!waits) {
                frame.m_zero = true;
            } else if (m_condDepth == frame.m_condDepth) {
                frame.m_waits = true;
            }
        }
        if (isDelay) {
            // A delay not known to be nonzero may be zero
            const AstConst* const constp = VN_CAST(methodp->pinsp(), Const);
            if (!constp || constp->isZero()) m_vtxp->m_zeroDelay = true;
        } else if (!nodep->sentreep() && !VN_IS(nodep->exprp(), NodeCCall)) {
            // Something else, e.g. a join, that anything may complete. A call is a coroutine,
            // recorded with its own awaits.
            m_vtxp->m_wakeAny = true;
        }
        VL_RESTORER(m_inSchedAwait);
        if (methodp) m_inSchedAwait = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* const nodep) override {
        iterateChildrenConst(nodep);
        const std::vector<AstCFunc*>& cfuncps = m_callTargetsp->getTargets(nodep);
        // Walk the functions combinational logic calls for their reads, each list of them once
        if (m_inComb && m_combTargetps.insert(&cfuncps).second) {
            for (AstCFunc* const cfuncp : cfuncps) {
                if (!cfuncp->isCoroutine() && m_combFuncps.insert(cfuncp).second) {
                    iterateChildrenConst(cfuncp);
                }
            }
        }
        if (!m_vtxp) return;  // Not in suspendable code
        if (cfuncps.size() == 1) {
            AstCFunc* const cfuncp = cfuncps.front();
            if (cfuncp->dpiImportWrapper()) {
                // Accessing public variables of the library is subsumed by being foreign,
                // ending the time step by having a side effect
                if (util::addDpiImportEffects(cfuncp, m_vtxp->m_sideEffect, m_vtxp->m_foreign,
                                              m_vtxp->m_contextDpi, m_vtxp->m_foreign,
                                              m_vtxp->m_sideEffect, m_vtxp->m_sideEffect,
                                              m_vtxp->m_sideEffect)) {
                    // Generated library wrappers call eval entry points only from
                    // processes that do not suspend
                    return;  // LCOV_EXCL_LINE
                }
            }
            addEdge(recordBody(cfuncp));
            return;
        }
        // A virtual call, to any of several functions
        addEdge(dispatchVertex(cfuncps));
    }
    void visit(AstNodeVarRef* nodep) override {
        // A function's own variable is read by that function only
        if (nodep->access().isReadOrRW() && m_inComb && !nodep->varp()->isFuncLocal()) {
            m_readps.insert(nodep->varp());
        }
        if (!m_vtxp) return;  // Not in suspendable code, or outside processes/functions
        if (nodep->access().isReadOrRW()) m_vtxp->m_reads.insert(nodep->varScopep());
        if (nodep->access().isWriteOrRW() && nodep->varp()->disableCount()) {
            m_vtxp->m_disableCountWrites.insert(nodep->varScopep());
        }
        if (nodep->access().isWriteOrRW() && !nodep->varp()->ignoreSchedWrite()) {
            m_vtxp->m_writes.insert(nodep->varScopep());
            // A writable argument of a function, unlike of a coroutine, which may wait before
            // returning, is written at the call, see instrument
            const AstVar* const varp = nodep->varp();
            const bool callArg = varp->isFuncLocal() && varp->isWritable() && !m_inProcess;
            if (m_stmtp && !callArg) m_vtxp->m_writeStmts.emplace_back(m_stmtp, varp);
        }
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        // A member of a class object, maybe written through another reference to the object
        if (nodep->access().isReadOrRW() && m_inComb) m_readps.insert(nodep->varp());
        if (m_vtxp && m_stmtp && nodep->access().isWriteOrRW()) {
            m_vtxp->m_writeStmts.emplace_back(m_stmtp, nodep->varp());
        }
        if (m_vtxp && nodep->access().isReadOrRW()) m_vtxp->m_memberReads.insert(nodep->varp());
        if (m_vtxp && nodep->access().isWriteOrRW()) {
            m_vtxp->m_memberWrites.insert(nodep->varp());
        }
    }
    void visit(AstConst*) override {}  // Accelerate
    void visit(AstVar*) override {}  // Accelerate
    void visit(AstVarScope*) override {}  // Accelerate
    void visit(AstLoopTest* nodep) override {
        noteEffect(nodep);
        VL_RESTORER(m_loopCondp);
        m_loopCondp = nodep->condp();
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        noteEffect(nodep);
        iterateChildrenConst(nodep);
    }

    // CONSTRUCTORS
    explicit ExternalDomainsVisitor(AstNetlist* nodep)
        : m_callTargetsp{V3CallTargets::build()} {
        // Record the bodies of suspendable processes, coroutines, and forks
        iterateConst(nodep);
        // Regular functions not called by any of the above are walked only to find their forks
        for (AstCFunc* const funcp : m_funcps) {
            if (!funcp->user1p()) iterateChildrenConst(funcp);
        }
        if (v3Global.opt.stats()) {
            size_t nEdges = 0;
            for (const V3GraphVertex& vtx : m_graph.vertices()) nEdges += vtx.outEdges().size();
            V3Stats::addStat("Scheduling, Timing, call graph edges", nEdges);
        }
        // Contract each strongly connected component into a single vertex
        contractSCCs();
        // Topological order, callers first
        m_graph.order();
        // Propagate the domains up and down the graph to compute external sensitivities
        computeExternalDomains();
        instrument();
    }

public:
    // Returns the external domains of variables written by suspendables, the flag set by
    // writes after a zero delay that logic reads, if any, and the bodies of suspendable code
    static std::tuple<ExternalDomains, AstVarScope*, std::vector<SuspendableCode>>
    apply(AstNetlist* nodep) {
        ExternalDomainsVisitor visitor{nodep};
        return std::make_tuple(std::move(visitor.m_externalDomains), visitor.m_dirtyp,
                               std::move(visitor.m_suspendables));
    }
};

TimingKit prepareTiming(AstNetlist* const netlistp) {
    if (!v3Global.usesTiming()) return {};
    std::pair<ProcessList, AstNodeStmt*> resumes = ResumeProcessBuilder::apply(netlistp);
    auto domainsDirty = ExternalDomainsVisitor::apply(netlistp);
    return {std::move(resumes.first), resumes.second, std::move(std::get<0>(domainsDirty)),
            std::get<1>(domainsDirty), std::move(std::get<2>(domainsDirty))};
}

}  // namespace V3Sched
