// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Commit expression widths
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
// Remove all $signed, $unsigned, we're done with them.
//
// This step is only called on real V3Width, not intermediate e.g. widthParams
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "config_build.h"
#include "verilatedos.h"

#include "V3WidthCommit.h"

#include "V3Class.h"
#include "V3Const.h"
#include "V3MemberMap.h"
#include "V3SenExprBuilder.h"
#include "V3Stats.h"
#include "V3Task.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

// Hash a std::pair automatically
struct PairHash final {
    template <typename T, typename U>
    std::size_t operator()(const std::pair<T, U>& x) const {
        return std::hash<T>()(x.first) + std::hash<U>()(x.second);
    }
};

//######################################################################
// Determine if calling a task may block the caller, as the task contains a blocking timing
// control outside a fork..join_none, or calls a task that does

class WidthTaskBlocksVisitor final : public VNVisitorConst {
    // STATE
    std::unordered_map<const AstNodeFTask*, bool>& m_cache;  // Result per task
    bool m_found = false;  // Found a statement that blocks

    // VISITORS
    void visit(AstFork* nodep) override {
        if (!nodep->joinType().joinNone()) iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (VN_IS(nodep->taskp(), Task) && blocks(m_cache, nodep->taskp())) m_found = true;
    }
    void visit(AstAssignDly*) override {}  // Non-blocking, even with a timing control
    void visit(AstFireEvent*) override {}  // Likewise '->>'
    void visit(AstNode* nodep) override {
        if (nodep->isTimingControl()) m_found = true;
        iterateChildrenConst(nodep);
    }

    // CONSTRUCTORS
    explicit WidthTaskBlocksVisitor(std::unordered_map<const AstNodeFTask*, bool>& cache)
        : m_cache{cache} {}

public:
    static bool blocks(std::unordered_map<const AstNodeFTask*, bool>& cache, AstNodeFTask* taskp) {
        // Insert false first, so recursive calls terminate
        if (!cache.emplace(taskp, false).second) return cache[taskp];
        WidthTaskBlocksVisitor visitor{cache};
        visitor.iterateChildrenConst(taskp);
        cache[taskp] = visitor.m_found;
        return visitor.m_found;
    }
};

//######################################################################
// Variables read by statements, for an implicit sensitivity list

class WidthCommitReadsVisitor final : public VNVisitorConst {
    // STATE
    std::vector<std::pair<AstNodeExpr*, const AstVar*>> m_reads;  // Read expression, its variable
    std::set<const AstVar*> m_locals;  // Variables declared in the statements

    // VISITORS
    void visit(AstVar* nodep) override { m_locals.insert(nodep); }
    void visit(AstNodeVarRef* nodep) override {
        // The process queue of a disable by name is not a value the statements read
        if (nodep->access().isReadOrRW() && !nodep->varp()->processQueue()) {
            m_reads.emplace_back(nodep, nodep->varp());
        }
    }
    // A member of a handle is read as a whole, e.g. a signal of a virtual interface
    void visit(AstMemberRef* nodep) override {
        const AstNode* basep = nodep->fromp();
        while (const AstMemberRef* const selp = VN_CAST(basep, MemberRef)) basep = selp->fromp();
        const AstNodeVarRef* const baseRefp = VN_CAST(basep, NodeVarRef);
        if (!baseRefp) {
            iterateChildrenConst(nodep);
        } else if (nodep->access().isReadOrRW()) {
            m_reads.emplace_back(nodep, baseRefp->varp());
        }
    }
    // What only nested event or wait expressions read is not included
    void visit(AstSenTree*) override {}
    void visit(AstWait* nodep) override { iterateAndNextConstNull(nodep->stmtsp()); }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    explicit WidthCommitReadsVisitor(AstNode* stmtsp) { iterateAndNextConstNull(stmtsp); }

public:
    // Variables and members the statements read, other than of their own variables
    static std::vector<AstNodeExpr*> apply(AstNode* stmtsp) {
        // IEEE 1800-2023 9.4.2.2. Duplicates are left to V3Const.
        const WidthCommitReadsVisitor visitor{stmtsp};
        std::vector<AstNodeExpr*> readps;
        for (const auto& read : visitor.m_reads) {
            if (!visitor.m_locals.count(read.second)) readps.push_back(read.first);
        }
        return readps;
    }
};

//######################################################################
// Now that all widthing is complete,
// Copy all width() to widthMin().  V3Const expects this

class WidthCommitVisitor final : public VNVisitor {
    // NODE STATE
    //  AstVar::user1p           -> bool.  Processed
    //  AstVar::user2()          -> bool.  Port of an automatic subroutine, or of a production
    //                                     within one, or a reference argument
    //  AstNodeFTask::user2()    -> uint64_t. Non-zero if ever referenced (called)
    //  AstNew::user2()          -> uint64_t. Count of number of references, minus references in
    //  functions never called
    //  AstVar::user3p()         -> AstNodeFTask*. Subroutine declaring the variable
    //  AstNodeFTask::user3()    -> Suspend state: 0=unknown, 1=in progress, 2=does not suspend,
    //  3=suspends (has a timing control, directly or in a callee)
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;

    // STATE
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    AstNodeModule* m_modp = nullptr;  // Current module
    const char* m_contNbap = nullptr;  // In continuous- or non-blocking assignment, or trigger
    bool m_inNba = false;  // In a non-blocking assignment or event trigger
    bool m_contTarget = false;  // In the target of a procedural continuous assignment
    // In an assignment whose value is read after the enclosing subroutine returns
    bool m_contOutlivesCall = false;
    bool m_forceValue = false;  // In the value of a force, not its target
    bool m_contReads = false;  // Check read continuous automatic variables
    bool m_dynsizedelem = false;  // Under an element of a dynamically sized variable, not itself
    VMemberMap m_memberMap;  // Member names cached for fast lookup
    // Of each function and class walked from it by virtualRecurse, whether virtual
    std::unordered_map<std::pair<const AstClass*, const AstNodeFTask*>, bool, PairHash>
        m_classFuncsChecked;
    std::unordered_map<std::string, size_t> m_ftaskNameCounts;  // Functions of classes, by name
    // Of each function of a class, the nearest function of its name in the classes the class
    // extends, where virtualRecurse need not walk the classes between them; see nearestBases
    struct NearestBase final {
        AstNodeFTask* m_basep;  // Nearest function of the name in a class extended, or nullptr
        const AstClass* m_baseClassp;  // Its class
    };
    std::unordered_map<const AstNodeFTask*, NearestBase> m_nearestBases;
    size_t m_statVirtualSteps = 0;  // Functions and classes walked by virtualRecurse
    bool m_taskRefWarn = true;  // Allow task reference warnings, false under fork..join_none
    const AstAlways* m_alwaysCombp = nullptr;  // Current always_comb or always_latch
    bool m_inFinal = false;  // Under final procedure
    const AstAlways* m_alwaysFfp = nullptr;  // Current always_ff
    std::unordered_map<const AstNodeFTask*, bool> m_taskBlocks;  // If calling task may block
    bool m_underSel = false;  // Under a MemberRef handle or what a Sel reads, unless m_contReads
    bool m_underAlwaysEdged = false;  // Under always with sequential SenTree
    bool m_hierLifetimeErr = false;  // Reported a hierarchical reference to automatic variable
    std::vector<AstNew*> m_virtualNewsp;  // Instantiations of virtual classes
    std::vector<AstNodeFTask*> m_tasksp;  // All the tasks, we will check if they are ever called
    std::vector<std::pair<AstVar*, std::string>> m_portDefaultps;  // Defaulted ports, task names
    std::unordered_set<std::string> m_defaultedTaskNames;  // Tasks given defaults by dotted calls
    std::vector<AstAlways*> m_starAlwaysps;  // 'always @*' to check for calls that suspend
    uint32_t m_condControls = 0;  // Last AstSenItem::condControl given
    std::unordered_map<const AstVar*, uint32_t> m_clockingControls;  // Likewise, by clocking event
    const AstVar* m_clockingEventp = nullptr;  // Event of the current clocking block, or trigger
    std::unordered_set<const AstVar*> m_assertClockEventps;  // Of default and global clocking
    bool m_isAssertClock = false;  // Under default or global clocking, or its trigger

public:
    // METHODS
    VL_DEFINE_DEBUG_FUNCTIONS;

private:
    // METHODS
    void editDType(AstNode* nodep) {
        // Called by every visitor. Edit dtypes for this node, also check for some warnings
        nodep->dtypep(editOneDType(nodep->dtypep()));
        if (m_ftaskp && m_ftaskp->verilogFunction() && m_taskRefWarn && nodep->isTimingControl())
            nodep->v3warn(
                FUNCTIMECTL,
                "Functions cannot contain time-controlling statements (IEEE 1800-2023 13.4)\n"
                    << nodep->warnContextPrimary() << "\n"
                    << nodep->warnMore() << "... Suggest make caller 'function "
                    << m_ftaskp->prettyName() << "' a task\n"
                    << m_ftaskp->warnContextSecondary());
        // Forks V3LinkJump made for disable by name do not block
        const AstFork* const forkp = VN_CAST(nodep, Fork);
        const bool disableFork = forkp && forkp->forksp()->disableWrapper();
        if (m_alwaysCombp && m_taskRefWarn && nodep->isTimingControl() && !VN_IS(nodep, AssignDly)
            && !disableFork) {
            nodep->v3error("Blocking timing controls and fork-join are not legal under "
                           << m_alwaysCombp->keyword().ascii() << " (IEEE 1800-2023 9.2.2.2.2)\n"
                           << nodep->warnMore() << "... Suggest use a normal 'always'");
        }
        if (m_inFinal && m_taskRefWarn && nodep->isTimingControl() && !disableFork) {
            nodep->v3error("Timing controls and fork-join are not legal in final blocks"
                           " (IEEE 1800-2023 9.2.3)");
        }
        if (m_alwaysFfp && m_taskRefWarn) {
            if (VN_IS(nodep, Delay) || VN_IS(nodep, Wait)
                || (VN_IS(nodep, Assign) && nodep->isTimingControl())) {
                nodep->v3warn(NONSTD, "Blocking timing controls are not legal under always_ff"
                                      " (IEEE 1800-2023 9.2.2.4)\n"
                                          << nodep->warnMore()
                                          << "... Suggest use a normal 'always'");
            } else if (VN_IS(nodep, EventControl) && m_alwaysFfp->sentreep()) {
                nodep->v3warn(NONSTD, "Only one event control is legal under always_ff"
                                      " (IEEE 1800-2023 9.2.2.4)\n"
                                          << nodep->warnMore()
                                          << "... Suggest use a normal 'always'");
            }
        }
    }
    // Traverse the subtree in pre-order, skipping 'fork ... join_none' branches which run as
    // separate processes and do not suspend the parent, and nonblocking assignments, whose
    // intra-assignment timing controls do not either. Call 'visit' on each node; stop early
    // if it returns true. Returns true if any visit returned true.
    template <typename T_Callable>
    static bool foreachSkippingJoinNone(AstNode* nodep, T_Callable&& visit) {
        std::vector<AstNode*> worklist{nodep};
        while (!worklist.empty()) {
            AstNode* const np = worklist.back();
            worklist.pop_back();
            if (const AstFork* const forkp = VN_CAST(np, Fork)) {
                if (forkp->joinType().joinNone()) continue;  // Skip spawned branches
            }
            if (VN_IS(np, AssignDly)) continue;
            if (visit(np)) return true;
            for (AstNode* childp = np->op1p(); childp; childp = childp->nextp()) {
                worklist.push_back(childp);
            }
            for (AstNode* childp = np->op2p(); childp; childp = childp->nextp()) {
                worklist.push_back(childp);
            }
            for (AstNode* childp = np->op3p(); childp; childp = childp->nextp()) {
                worklist.push_back(childp);
            }
            for (AstNode* childp = np->op4p(); childp; childp = childp->nextp()) {
                worklist.push_back(childp);
            }
        }
        return false;
    }
    // Return true if the node's subtree has a timing control that suspends the process.
    // Constant 'wait' conditions are removed by V3Timing ('wait (1)' returns at once,
    // 'wait (0)' parks only its own process), so they do not suspend.
    static bool hasSuspendingControl(AstNode* nodep) {
        return foreachSkippingJoinNone(nodep, [](AstNode* const np) {
            if (!np->isTimingControl()) return false;
            // 'fork ... join'/'join_any' suspends the parent; 'join_none' is skipped above.
            if (AstWait* const waitp = VN_CAST(np, Wait)) {
                // Fold as V3Timing will, so e.g. 'wait (1 == 1)' is recognized as constant
                AstNodeExpr* const condp = V3Const::constifyEdit(waitp->condp());
                return !condp->isZero() && !condp->isTrue();
            }
            return true;
        });
    }
    // Return true if calling the task suspends, directly or through a callee. Memoized in
    // user3. A cycle back to an in-progress task contributes nothing; the outer evaluation
    // of that task keeps searching its other callees, so a suspending path is still found.
    // Only cache a 'does not suspend' result when no cycle was cut, as a cycle participant
    // may yet be found suspending by an outer evaluation.
    bool taskSuspends(AstNodeFTask* taskp, bool& cycledr) {
        if (taskp->user3() >= 2) return taskp->user3() == 3;
        if (taskp->user3() == 1) {  // Cycle; contribute nothing, don't cache the caller
            cycledr = true;
            return false;
        }
        taskp->user3(1);  // In progress
        bool cycled = false;
        bool suspends = hasSuspendingControl(taskp);
        if (!suspends) {
            foreachSkippingJoinNone(taskp, [&](AstNode* const np) {
                if (AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef)) {
                    AstNodeFTask* const calleep = refp->taskp();
                    if (calleep && !calleep->dpiImport() && taskSuspends(calleep, cycled)) {
                        suspends = true;
                        return true;
                    }
                }
                return false;
            });
        }
        if (suspends) {
            taskp->user3(3);
        } else if (!cycled) {
            taskp->user3(2);
        } else {
            taskp->user3(0);  // Uncertain due to cycle; recompute on next call
            cycledr = true;
        }
        return suspends;
    }
    bool taskSuspends(AstNodeFTask* taskp) {
        bool cycled = false;
        return taskSuspends(taskp, cycled);
    }
    // Mark each listed 'always @*' (one without a timing control of its own, which waits on its
    // inputs) ALWAYS_STAR, unless it calls a suspending task; that one stays a plain 'always',
    // which never waits on its inputs, so spins instead of suspending (#9373).
    void markStarAlways() {
        for (AstAlways* const alwaysp : m_starAlwaysps) {
            // A timing control in a called task; report the first suspending callee
            const AstNodeFTask* foundp = nullptr;
            foreachSkippingJoinNone(alwaysp, [&](AstNode* const np) {
                if (AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef)) {
                    AstNodeFTask* const calleep = refp->taskp();
                    if (calleep && !calleep->dpiImport() && taskSuspends(calleep)) {
                        foundp = calleep;
                        return true;
                    }
                }
                return false;
            });
            if (foundp) {
                alwaysp->v3warn(ALWNOWAIT,
                                "'always @*' calling task "
                                    << foundp->prettyNameQ()
                                    << " with a timing control never waits on its inputs, "
                                       "so it may loop without advancing time\n"
                                    << alwaysp->warnMore()
                                    << "... Suggest an explicit sensitivity list, "
                                       "e.g. 'always @(a or b)'\n"
                                    << foundp->warnContextSecondary());
                continue;
            }
            if (alwaysp->keyword() == VAlwaysKwd::ALWAYS) {
                alwaysp->keyword(VAlwaysKwd::ALWAYS_STAR);
            }
        }
    }
    AstNodeDType* editOneDType(AstNodeDType* nodep) {
        // See if the dtype/refDType can be converted to a standard one
        // This reduces the number of dtypes in the system, and since
        // dtypep() figures into sameTree() results in better optimizations
        if (!nodep) return nullptr;
        // Recurse to handle the data type, as may change the size etc of this type
        if (!nodep->user1()) iterate(nodep);
        // Look for duplicate
        if (AstBasicDType* const bdtypep = VN_CAST(nodep, BasicDType)) {
            AstBasicDType* const newp = nodep->findInsertSameDType(bdtypep);
            if (newp != bdtypep && debug() >= 9) {
                UINFO_PREFIX("dtype replacement ");
                nodep->dumpSmall(std::cout);
                std::cout << "  ---->  ";
                newp->dumpSmall(std::cout);
                std::cout << '\n';
            }
            return newp;
        }
        return nodep;
    }
    // Error on a hierarchical reference to an automatic subroutine variable
    void hierLifetimeCheck(AstNodeVarRef* nodep) {
        AstVar* const varp = nodep->varp();
        const AstNodeFTask* const ownerp = VN_AS(varp->user3p(), NodeFTask);
        // References from the declaring subroutine are not detected, as V3LinkDot resolves
        // a 'task.var' reference there the same as a plain 'var'
        if (!ownerp || ownerp == m_ftaskp) return;
        // V3Width puts temporaries of the expressions a covergroup samples in its sample()
        if (varp->isTemp()) return;
        // V3LinkParse marks formals automatic, but, other than references, they have their
        // subroutine's lifetime
        const VLifetime lifetime
            = varp->isIO() && !varp->isAnyRef() ? ownerp->lifetime() : varp->lifetime();
        if (!lifetime.isAutomatic()) return;
        nodep->v3error("Automatic variable " << varp->prettyNameQ()
                                             << " cannot be referenced hierarchically"
                                                " (IEEE 1800-2023 6.21, 13.3.1, 13.4.2).");
        m_hierLifetimeErr = true;
    }
    // Whether nodep reads a member through a handle held in a static variable that is not a
    // property of an object
    static bool readThroughStaticHandle(const AstNodeExpr* nodep) {
        const AstMemberRef* const refp = VN_CAST(nodep, MemberRef);
        if (!refp) return false;
        const AstNodeExpr* basep = refp->fromp();
        while (const AstMemberRef* const selp = VN_CAST(basep, MemberRef)) basep = selp->fromp();
        const AstNodeVarRef* const baseRefp = VN_CAST(basep, NodeVarRef);
        return baseRefp && baseRefp->varp()->lifetime().isStatic();
    }
    void varLifetimeCheck(AstNodeExpr* nodep, AstVar* varp) {
        // Skip if we are under a member select (lhs of a dot)
        // We don't care about lifetime of anything else than rhs of a dot
        if (!m_underSel && m_contNbap) {
            std::string varType;
            const AstNodeDType* const varDtp = varp->dtypep()->skipRefp();
            if (m_contOutlivesCall) {
                // Checked by outlivingRefCheck wherever the variable appears
            } else if (varp->isClassMember() && !varp->lifetime().isStatic()) {
                // Only an NBA may update a non-static class property; any may read one, but the
                // value of a procedural continuous assignment is evaluated outside the method,
                // which only a handle in a static variable reaches
                if (!m_inNba
                    && (nodep->isLValue() || m_contTarget || !readThroughStaticHandle(nodep)))
                    varType = "Class non-static";
            } else if (varp->lifetime().isAutomatic() && (!varp->isIO() || varp->user2())) {
                // V3LinkParse may also make ports of static subroutines automatic, so check user2.
                varType = "Automatic lifetime";
            }
            if (varType.empty() && varDtp->isDynamicallySized() && m_dynsizedelem)
                varType = "Dynamically-sized";
            if (!varType.empty()) {
                UINFO(1, "    Related var dtype: " << varDtp);
                nodep->v3error(varType << " variable not allowed in " << m_contNbap
                                       << " (IEEE 1800-2023 6.21): " << varp->prettyNameQ());
            }
        }
    }
    // Like varLifetimeCheck, for a member or element, which can be a dynamically-sized array too,
    // named by the given node
    void selLifetimeCheck(AstNodeExpr* nodep, const AstNode* namep) {
        if (m_underSel || !m_contNbap || !m_dynsizedelem) return;
        if (!nodep->isLValue() && !m_contReads) return;
        if (!nodep->dtypep()->skipRefp()->isDynamicallySized()) return;
        nodep->v3error("Dynamically-sized variable not allowed in "
                       << m_contNbap << " (IEEE 1800-2023 6.21): " << namep->prettyNameQ());
    }

    void deadCheckTasks() {
        for (AstNodeFTask* taskp : m_tasksp) {
            if (!taskp->user2()) {
                taskp->foreach([](AstNew* newp) { newp->user2Inc(-1); });
            }
        }
        for (AstNew* newp : m_virtualNewsp) {
            if (newp->user2() > 0)
                newp->v3error("Illegal to call 'new' using an abstract virtual class "
                              + AstNode::prettyNameQ(newp->classOrPackagep()->origName())
                              + " (IEEE 1800-2023 8.21)");
        }
    }

    void virtualRecurse(AstNodeFTask* nodep, const AstClass* classp, bool& isVirtualr) {
        // IEEE doesn't require virtual marking at derived classes' functions.
        // Propagate virtual marking from base class function upwards.
        // Walked with an explicit stack, as a chain of derived classes can be long. Each function
        // is walked from each class once, which m_classFuncsChecked tracks.
        // No base class has a function of the name if it is the only one, so need not be walked
        const bool onlyOne = m_ftaskNameCounts[nodep->name()] == 1;
        struct Frame final {
            AstNodeFTask* m_ftaskp;  // Function walked
            const AstClass* m_classp;  // Class walked
            const AstClassExtends* m_nextp;  // Next extends of the class to walk
            bool m_virtual;  // Whether virtual, so far
        };
        std::vector<Frame> stack;
        // Walk 'ftaskp' in 'cp', unless walked already, then returning whether it is virtual
        const auto enter = [&](AstNodeFTask* ftaskp, const AstClass* cp, bool virt) {
            const auto pair = m_classFuncsChecked.emplace(std::make_pair(cp, ftaskp), virt);
            if (!pair.second) return pair.first->second;
            ++m_statVirtualSteps;
            if (ftaskp->isVirtual()) virt = true;
            stack.push_back({ftaskp, cp, onlyOne ? nullptr : cp->extendsp(), virt});
            return false;
        };
        if (enter(nodep, classp, isVirtualr)) isVirtualr = true;
        while (!stack.empty()) {
            // Propagate value from extends/implements
            Frame& top = stack.back();  // Until enter() adds a frame
            if (const AstClassExtends* const extendsp = top.m_nextp) {
                top.m_nextp = VN_AS(extendsp->nextp(), ClassExtends);
                AstNodeFTask* const ftaskp = top.m_ftaskp;
                const AstClass* const eclassp = extendsp->classp();
                // The nearest function of the name in the classes extended, if found already
                if (!eclassp->isInterfaceClass()) {
                    const auto it = m_nearestBases.find(ftaskp);
                    if (it != m_nearestBases.end()) {
                        const NearestBase nearest = it->second;
                        if (nearest.m_basep
                            && enter(nearest.m_basep, nearest.m_baseClassp, false)) {
                            stack.back().m_virtual = true;
                        }
                        continue;
                    }
                }
                // A derived declaration must not make a nonvirtual ancestor virtual.
                if (AstNodeFTask* const fbasep
                    = VN_CAST(m_memberMap.findMember(eclassp, ftaskp->name()), NodeFTask)) {
                    if (fbasep != ftaskp) {
                        if (enter(fbasep, eclassp, false)) stack.back().m_virtual = true;
                        continue;
                    }
                }
                if (enter(ftaskp, eclassp, false)) stack.back().m_virtual = true;
                continue;
            }
            const Frame frame = stack.back();
            stack.pop_back();
            if (frame.m_virtual) {
                frame.m_ftaskp->isVirtual(true);
                // Update memoize map in case had a false when first created
                m_classFuncsChecked[std::make_pair(frame.m_classp, frame.m_ftaskp)] = true;
            }
            if (stack.empty()) {
                isVirtualr = frame.m_virtual;
            } else if (frame.m_virtual) {
                stack.back().m_virtual = true;
            }
        }
    }

    static std::vector<const AstVar*> ftaskPorts(const AstNodeFTask* nodep) {
        std::vector<const AstVar*> ports;
        for (const AstNode* const declp : nodep->declspList()) {
            const AstVar* const portp = VN_CAST(declp, Var);
            if (portp && portp->isIO() && !portp->isFuncReturn()) ports.push_back(portp);
        }
        return ports;
    }
    // Declared by the user, not created internally (e.g. randomize, interface forwarders)
    static bool isUserMethod(const AstNodeFTask* nodep) {
        return nodep->verilogTask() || nodep->verilogFunction();
    }
    static void overrideMismatch(const AstNode* errp, const AstNodeFTask* nodep,
                                 const AstNodeFTask* basep, const std::string& what) {
        errp->v3warn(PROTOTYPEMIS,
                     "Virtual method override "
                         << nodep->prettyNameQ() << ' ' << what << " (IEEE 1800-2023 8.20)\n"
                         << errp->warnContextPrimary() << '\n'
                         << basep->warnOther() << "... Location of overridden method\n"
                         << basep->warnContextSecondary());
    }
    // Check virtual method override 'nodep' has the signature of 'basep' it overrides
    static void overrideSigCheck(const AstNodeFTask* nodep, const AstNodeFTask* basep) {
        // Report only the first mismatch (IEEE 1800-2023 8.20). Argument names, which 8.20 also
        // requires to be identical, are not compared, to accept existing code that renames them.
        if (nodep->verilogTask() != basep->verilogTask()) {
            overrideMismatch(nodep, nodep, basep,
                             nodep->verilogTask()
                                 ? "is a task but overridden method is a function"
                                 : "is a function but overridden method is a task");
            return;
        }
        const AstNode* const fvarp = nodep->fvarp();
        const AstNode* const baseFvarp = basep->fvarp();
        // Class return types are not compared, as a derived class return type is also legal
        if (!fvarp != !baseFvarp
            || (fvarp && !fvarp->dtypep()->matchingDType(baseFvarp->dtypep())
                && !(VN_IS(fvarp->dtypep()->skipRefp(), ClassRefDType)
                     && VN_IS(baseFvarp->dtypep()->skipRefp(), ClassRefDType)))) {
            overrideMismatch(
                nodep, nodep, basep,
                "return data type " + (fvarp ? fvarp->dtypep()->prettyDTypeNameQ() : "'void'"s)
                    + " does not match overridden method's return data type "
                    + (baseFvarp ? baseFvarp->dtypep()->prettyDTypeNameQ() : "'void'"s));
            return;
        }
        const std::vector<const AstVar*> ports = ftaskPorts(nodep);
        const std::vector<const AstVar*> basePorts = ftaskPorts(basep);
        if (ports.size() != basePorts.size()) {
            overrideMismatch(nodep, nodep, basep,
                             "has " + std::to_string(ports.size())
                                 + " argument(s) but overridden method has "
                                 + std::to_string(basePorts.size()));
            return;
        }
        for (size_t i = 0; i < ports.size(); ++i) {
            const AstVar* const portp = ports[i];
            const AstVar* const basePortp = basePorts[i];
            if (portp->direction() != basePortp->direction()) {
                overrideMismatch(portp, nodep, basep,
                                 "argument " + portp->prettyNameQ() + " direction '"
                                     + portp->direction().verilogKwd()
                                     + "' does not match overridden method's direction '"
                                     + basePortp->direction().verilogKwd() + "'");
                return;
            }
            if (!portp->dtypep()->matchingDType(basePortp->dtypep())) {
                overrideMismatch(portp, nodep, basep,
                                 "argument " + portp->prettyNameQ() + " data type "
                                     + portp->dtypep()->prettyDTypeNameQ()
                                     + " does not match overridden method's data type "
                                     + basePortp->dtypep()->prettyDTypeNameQ());
                return;
            }
        }
    }
    // Check user method 'nodep' against the methods of its name 'classp' inherits. 'visited'
    // holds the classes already searched, as interface classes can inherit the same class
    // along many paths.
    void overrideCheck(const AstNodeFTask* nodep, const AstClass* classp,
                       std::set<const AstClass*>& visited) {
        // The nearest user method of the name in each class extended or implemented, if virtual
        // (after virtualRecurse).
        for (const AstClassExtends* extendsp = classp->extendsp(); extendsp;
             extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
            const AstClass* const eclassp = extendsp->classp();
            if (!visited.emplace(eclassp).second) continue;
            const AstNodeFTask* const basep
                = VN_CAST(m_memberMap.findMember(eclassp, nodep->name()), NodeFTask);
            if (basep && isUserMethod(basep)) {
                if (basep->isVirtual()) overrideSigCheck(nodep, basep);
            } else {
                overrideCheck(nodep, eclassp, visited);
            }
        }
    }

    // Find for each function of a class the nearest function of its name in the classes the class
    // extends, walking down each chain of classes (not interface classes) from its first class,
    // so each class is passed once, rather than by virtualRecurse once for each function walked
    // through it. Not where an interface class implemented by a class between them, or one it
    // extends, has a function of the name, as virtualRecurse walks those too.
    void nearestBases(AstNetlist* nodep) {
        // The classes extending each class, and the classes extending none
        std::unordered_map<const AstClass*, std::vector<AstClass*>> derivedps;
        std::vector<AstClass*> rootps;
        nodep->foreach([&](AstClass* classp) {
            if (classp->isInterfaceClass()) return;
            for (const AstClassExtends* cextp = classp->extendsp(); cextp;
                 cextp = VN_AS(cextp->nextp(), ClassExtends)) {
                if (!cextp->classp()->isInterfaceClass()) {
                    derivedps[cextp->classp()].push_back(classp);
                    return;
                }
            }
            rootps.push_back(classp);
        });
        // The function of the name in a class, as virtualRecurse finds it
        const auto memberFTask = [this](const AstClass* classp, const std::string& name) {
            return VN_CAST(m_memberMap.findMember(classp, name), NodeFTask);
        };
        // The names of functions of each interface class, or of interface classes it extends
        std::unordered_map<const AstClass*, std::set<std::string>> ifaceNames;
        const auto namesOf = [&](const AstClass* ifacep) -> const std::set<std::string>& {
            std::vector<std::pair<const AstClass*, const AstClassExtends*>> stack;
            if (ifaceNames.find(ifacep) == ifaceNames.end())
                stack.emplace_back(ifacep, ifacep->extendsp());
            while (!stack.empty()) {
                const AstClass* const classp = stack.back().first;
                if (const AstClassExtends* const cextp = stack.back().second) {
                    stack.back().second = VN_AS(cextp->nextp(), ClassExtends);
                    if (ifaceNames.find(cextp->classp()) == ifaceNames.end()) {
                        stack.emplace_back(cextp->classp(), cextp->classp()->extendsp());
                    }
                    continue;
                }
                stack.pop_back();
                // Reached again only through a cycle, which linking reports first
                UASSERT_OBJ(ifaceNames.find(classp) == ifaceNames.end(), classp,
                            "Interface class reached twice");
                std::set<std::string> names;
                for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                    if (VN_IS(itemp, NodeFTask) && memberFTask(classp, itemp->name())) {
                        names.insert(itemp->name());
                    }
                }
                for (const AstClassExtends* cextp = classp->extendsp(); cextp;
                     cextp = VN_AS(cextp->nextp(), ClassExtends)) {
                    const auto it = ifaceNames.find(cextp->classp());
                    if (it != ifaceNames.end()) names.insert(it->second.begin(), it->second.end());
                }
                ifaceNames.emplace(classp, std::move(names));
            }
            return ifaceNames.at(ifacep);
        };
        // Down each chain: the functions of each name in the classes on the path, each with the
        // number of interface classes having the name, implemented by classes on the path to it
        struct Declared final {
            AstNodeFTask* m_ftaskp;  // Function of the name
            const AstClass* m_classp;  // Its class
            size_t m_ifaces;  // Interface classes with the name on the path to it
        };
        std::unordered_map<std::string, std::vector<Declared>> declareds;
        std::unordered_map<std::string, size_t> ifaceCounts;  // On the path
        std::unordered_set<const AstClass*> walked;
        // The classes on the path, and the index of the next class extending each to walk
        std::vector<std::pair<AstClass*, size_t>> stack;
        const auto entering = [&](AstClass* classp) {
            if (!walked.insert(classp).second) return;
            for (AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                AstNodeFTask* const ftaskp = VN_CAST(itemp, NodeFTask);
                if (!ftaskp) continue;
                const auto cit = ifaceCounts.find(ftaskp->name());
                const size_t ifaces = cit == ifaceCounts.end() ? 0 : cit->second;
                const auto dit = declareds.find(ftaskp->name());
                if (dit != declareds.end() && !dit->second.empty()) {
                    const Declared& declared = dit->second.back();
                    if (ifaces == declared.m_ifaces) {
                        m_nearestBases.emplace(ftaskp,
                                               NearestBase{declared.m_ftaskp, declared.m_classp});
                    }
                } else if (ifaces == 0) {
                    m_nearestBases.emplace(ftaskp, NearestBase{nullptr, nullptr});
                }
            }
            for (const AstClassExtends* cextp = classp->extendsp(); cextp;
                 cextp = VN_AS(cextp->nextp(), ClassExtends)) {
                if (!cextp->classp()->isInterfaceClass()) continue;
                for (const std::string& name : namesOf(cextp->classp())) ++ifaceCounts[name];
            }
            std::set<std::string> names;
            for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                if (VN_IS(itemp, NodeFTask)) names.insert(itemp->name());
            }
            for (const std::string& name : names) {
                if (AstNodeFTask* const ftaskp = memberFTask(classp, name)) {
                    declareds[name].push_back({ftaskp, classp, ifaceCounts[name]});
                }
            }
            stack.emplace_back(classp, 0);
        };
        const auto leaving = [&](const AstClass* classp) {
            std::set<std::string> names;
            for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                if (VN_IS(itemp, NodeFTask)) names.insert(itemp->name());
            }
            for (const std::string& name : names) {
                if (memberFTask(classp, name)) declareds[name].pop_back();
            }
            for (const AstClassExtends* cextp = classp->extendsp(); cextp;
                 cextp = VN_AS(cextp->nextp(), ClassExtends)) {
                if (!cextp->classp()->isInterfaceClass()) continue;
                for (const std::string& name : namesOf(cextp->classp())) --ifaceCounts[name];
            }
        };
        for (AstClass* const rootp : rootps) {
            entering(rootp);
            while (!stack.empty()) {
                AstClass* const classp = stack.back().first;
                const size_t index = stack.back().second++;
                const auto it = derivedps.find(classp);
                if (it != derivedps.end() && index < it->second.size()) {
                    entering(it->second[index]);
                    continue;
                }
                stack.pop_back();
                leaving(classp);
            }
        }
    }

    void iterateNbaTimingControl(AstNode* controlp) {
        // The event control is evaluated by the update, so reads must obey the same rules
        VL_RESTORER(m_contNbap);
        VL_RESTORER(m_contReads);
        VL_RESTORER(m_inNba);
        // A #delay is not an event control, so reads there are not restricted
        if (!VN_IS(controlp, Delay)) {
            m_contNbap = "non-blocking timing control";
            m_contReads = true;
            m_inNba = true;
        }
        VL_RESTORER(m_alwaysCombp);
        m_alwaysCombp = nullptr;  // Timing control of a non-blocking update is legal
        VL_RESTORER(m_alwaysFfp);
        m_alwaysFfp = nullptr;  // Timing control of a non-blocking update is legal
        iterateAndNextNull(controlp);
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildren(nodep);
        editDType(nodep);
        if (AstClass* const classp = VN_CAST(nodep, Class)) {
            for (AstClassExtends* extendsp = classp->extendsp(); extendsp;
                 extendsp = extendsp->classp()->extendsp()) {
                const AstClass* const ebasep = extendsp->classp();
                if (ebasep->baseOverride().isFinal()) {
                    extendsp->v3error("Class " << nodep->prettyNameQ()
                                               << " is being extended from class marked ':final'"
                                                  " (IEEE 1800-2023 8.20)\n"
                                               << extendsp->warnContextPrimary() << "\n"
                                               << ebasep->warnOther()
                                               << "... Location of ':final' class being extended\n"
                                               << ebasep->warnContextSecondary());
                }
            }
        }
    }
    // Return true if the node's subtree has a fork, or calls a task that does
    static bool forks(AstNode* nodep, std::unordered_set<const AstNodeFTask*>& followedr) {
        return nodep->exists([&](AstNode* np) {
            if (VN_IS(np, Fork)) return true;
            const AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef);
            return refp && refp->taskp() && followedr.emplace(refp->taskp()).second
                   && forks(refp->taskp(), followedr);
        });
    }
    // Whether an 'always @*' body without a timing control of its own should wait on what it
    // reads, now, as V3Const may later fold some reads away, e.g. in '$time + 64'(y) * 0': one
    // reading the time, which V3Active keeps clocked, so it runs when a variable of its event
    // control changes, or one that forks, as a combinational process would run again for each
    // process it made; for another body a combinational process, which runs when what is left of
    // its reads changes, gives the same values. Not if it reads a value whose changes an event
    // control can't detect, e.g. a queue, which a combinational process reads (IEEE 1800-2023
    // 9.4.2.2)
    static bool waitsOnReads(AstAlways* nodep) {
        std::unordered_set<const AstNodeFTask*> followed;
        if (!nodep->exists([](const AstTime*) { return true; })
            && !nodep->exists([](const AstTimeD*) { return true; }) && !forks(nodep, followed)) {
            return false;
        }
        for (const AstNodeExpr* const readp : WidthCommitReadsVisitor::apply(nodep->stmtsp())) {
            if (!SenExprBuilder::isSupportedDType(readp->dtypep())) return false;
        }
        return true;
    }
    // Replace an '@*' by change events on what the statements read; false if they read nothing.
    bool makeImplicitSenses(AstSenTree* sentreep, AstNode* stmtsp) {
        AstSenItem* sensesp = nullptr;
        for (AstNodeExpr* const readp : WidthCommitReadsVisitor::apply(stmtsp)) {
            AstNodeExpr* const senp = readp->cloneTree(false);
            if (AstNodeVarRef* const refp = VN_CAST(senp, NodeVarRef)) {
                refp->access(VAccess::READ);
            } else {
                VN_AS(senp, MemberRef)->access(VAccess::READ);
            }
            // An event read waits for a trigger, as for an event control on an event
            const VEdgeType edgeType
                = senp->isEvent() ? VEdgeType::ET_EVENT : VEdgeType::ET_CHANGED;
            sensesp = AstNode::addNext(sensesp, new AstSenItem{readp->fileline(), edgeType, senp});
        }
        if (!sensesp) return false;
        pushDeletep(sentreep->sensesp()->unlinkFrBack());
        sentreep->addSensesp(sensesp);
        return true;
    }

    void visit(AstAlways* nodep) override {
        // As have not optimized SenTrees yet, an 'always .*' will be on first and only SenItem
        if (nodep->sentreep() && nodep->sentreep()->sensesp()
            && nodep->sentreep()->sensesp()->isComboStar()) {
            // Combinational without a timing control, else waiting on what it reads
            const bool timing
                = nodep->exists([](const AstNode* np) { return np->isTimingControl(); });
            const bool waits = timing || waitsOnReads(nodep);
            bool noReads;
            if (waits) {
                noReads = !makeImplicitSenses(nodep->sentreep(), nodep->stmtsp());
            } else {
                noReads = nodep->forall(
                    [&](const AstNodeVarRef* refp) { return !refp->access().isReadOrRW(); });
            }
            if (noReads) {
                nodep->v3warn(ALWNEVER, "'always @*' will never execute as expression list is "
                                        "empty (no variables read)\n"
                                            << nodep->warnMore()
                                            << (timing ? "... Suggest use an explicit "
                                                         "sensitivity list"
                                                       : "... Suggest use 'always_comb'"));
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            // Iterating removes the sensitivity, so keep that it was one
            nodep->comboStar(true);
            // One with a timing control of its own, or reading the time, waits on what it reads
            // (see above). Defer the check of the tasks it calls until all task bodies have been
            // visited.
            if (!waits) m_starAlwaysps.push_back(nodep);
        }
        VL_RESTORER(m_underAlwaysEdged);
        m_underAlwaysEdged
            = nodep->sentreep() && nodep->sentreep()->sensesp() && nodep->sentreep()->hasEdge();
        VL_RESTORER(m_alwaysCombp);
        m_alwaysCombp = nodep->keyword() == VAlwaysKwd::ALWAYS_COMB
                                || nodep->keyword() == VAlwaysKwd::ALWAYS_LATCH
                            ? nodep
                            : nullptr;
        VL_RESTORER(m_alwaysFfp);
        m_alwaysFfp = nodep->keyword() == VAlwaysKwd::ALWAYS_FF ? nodep : nullptr;
        // Iterate will delete ComboStar sentrees, so after above
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstNodeCoverOrAssert* nodep) override {
        VL_RESTORER(m_alwaysCombp);
        m_alwaysCombp = nullptr;  // Property delays are not procedural timing controls
        VL_RESTORER(m_alwaysFfp);
        m_alwaysFfp = nullptr;  // Property delays are not procedural timing controls
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstFinal* nodep) override {
        VL_RESTORER(m_inFinal);
        m_inFinal = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstFork* nodep) override {
        VL_RESTORER(m_taskRefWarn);
        // fork..join_any is allowed to call tasks, and UVM does this
        if (!nodep->isTimingControl()) m_taskRefWarn = false;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstEventControl* nodep) override {
        if (nodep->sentreep()->sensesp()->isComboStar()) {
            makeImplicitSenses(nodep->sentreep(), nodep->stmtsp());
        }
        iterateChildren(nodep);
        editDType(nodep);
    }
    // Identify the events with a condition to be evaluated for them alone (see AstSenItem).
    // Generate blocks are expanded here, and assertions not lowered to blocks sharing their clock.
    void setCondControls(AstSenTree* nodep) {
        // Not the clocks of assertions, as sequences and properties have been copied to each use,
        // so nor default and global clocking, and sampled value functions, which they also use
        if (m_isAssertClock || VN_IS(nodep->backp(), NodeExpr)) return;
        std::vector<AstSenItem*> itemps;
        for (AstSenItem* const itemp : nodep->sensespList()) {
            if (itemp->condp() && !SenExprBuilder::isRepeatableCond(itemp->condp())) {
                itemps.push_back(itemp);
            }
        }
        if (itemps.empty()) return;
        uint32_t control = m_condControls + 1;
        if (m_clockingEventp) {
            // A clocking block and the block triggering its event have the same ones
            const auto pair = m_clockingControls.emplace(m_clockingEventp, control);
            control = pair.first->second;
        }
        for (AstSenItem* const itemp : itemps) itemp->condControl(control++);
        m_condControls = std::max(m_condControls, control - 1);
    }
    void visit(AstClocking* nodep) override {
        VL_RESTORER(m_clockingEventp);
        VL_RESTORER(m_isAssertClock);
        m_clockingEventp = nodep->eventp();
        m_isAssertClock = nodep->isDefault() || nodep->isGlobal();
        if (m_isAssertClock) m_assertClockEventps.emplace(m_clockingEventp);
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstAlwaysObserved* nodep) override {
        VL_RESTORER(m_clockingEventp);
        VL_RESTORER(m_isAssertClock);
        if (const AstFireEvent* const firep = VN_CAST(nodep->stmtsp(), FireEvent)) {
            if (const AstVarRef* const refp = VN_CAST(firep->operandp(), VarRef)) {
                // Follows its clocking block
                m_clockingEventp = refp->varp();
                m_isAssertClock = m_assertClockEventps.count(m_clockingEventp);
            }
        }
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstSenTree* nodep) override {
        if (nodep->sensesp() && nodep->sensesp()->isComboStar()) {
            UASSERT_OBJ(!nodep->sensesp()->nextp(), nodep, "Shouldn't be senitems after .*");
            // Make look like standalone always
            // (Rest of code assumed this before .* existed)
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        iterateChildren(nodep);
        editDType(nodep);
        setCondControls(nodep);
    }
    void visit(AstAttrOf* nodep) override {
        switch (nodep->attrType()) {
        case VAttrType::FUNC_ARG_PROTO:  // FALLTHRU
        case VAttrType::FUNC_RETURN_PROTO:
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        default:;
        }
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstClassExtends* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process once
        // Extend arguments were converted to super.new arguments in V3LinkDot
        if (nodep->argsp()) pushDeletep(nodep->argsp()->unlinkFrBackWithNext());
        iterateChildren(nodep);
    }
    void visit(AstConst* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process once
        UASSERT_OBJ(nodep->dtypep(), nodep, "No dtype");
        iterate(nodep->dtypep());  // Do datatype first
        if (AstConst* const newp = V3WidthCommit::newIfConstCommitSize(nodep)) {
            nodep->replaceWith(newp);
            AstNode* const oldp = nodep;
            nodep = newp;
            // UINFOTREE(5, oldp, "", "fixConstSize_old");
            // UINFOTREE(5, newp, "", "_new");
            VL_DO_DANGLING(pushDeletep(oldp), oldp);
        }
        editDType(nodep);
    }
    void visit(AstCastWrap* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        UINFO(6, " Replace " << nodep << " w/ " << nodep->lhsp());
        AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
        // A cast to the other signedness around this one made only this one's type so
        if (nodep->dtypep()->skipRefToEnump()->isIntegralOrPacked()
            && lhsp->dtypep()->skipRefToEnump()->isIntegralOrPacked()
            && lhsp->width() == nodep->width() && lhsp->isSigned() != nodep->isSigned()) {
            lhsp->dtypeFrom(nodep);
        }
        nodep->replaceWith(lhsp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstConstraint* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        {
            const AstClass* const classp = VN_CAST(m_modp, Class);
            if (nodep->isKwdPure()
                && (!classp || (!classp->isInterfaceClass() && !classp->isVirtual()))) {
                nodep->v3error("Illegal to have 'pure constraint' in non-abstract class"
                               " (IEEE 1800-2023 18.5.2)");
            }
        }
    }
    void visit(AstNodeDType* nodep) override {
        // Note some specific dtypes have unique visitors
        visitIterateNodeDType(nodep);
    }
    void visit(AstNodeUOrStructDType* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process once
        visitIterateNodeDType(nodep);
    }
    void visit(AstParamTypeDType* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process once
        visitIterateNodeDType(nodep);
        // Move to type table as all dtype pointers must resolve there
        nodep->unlinkFrBack();  // Make non-child
        v3Global.rootp()->typeTablep()->addTypesp(nodep);
    }
    void visit(AstRefDType* nodep) override {
        visitIterateNodeDType(nodep);
        if (!nodep->typedefp()) return;  // Already checked and cleared
        V3Class::checkMemberAccess(nodep, nodep->typedefp(),
                                   VN_CAST(nodep->classOrPackagep(), Class),
                                   VN_CAST(m_modp, Class));
        nodep->typedefp(nullptr);  // No longer needed
    }
    void visitIterateNodeDType(AstNodeDType* nodep) {
        // Rather than use dtypeChg which may make new nodes, we edit in place,
        // as we don't need to preserve any widthMin's, and every dtype with the same width
        // gets an identical edit.
        if (nodep->user1SetOnce()) return;  // Process once
        nodep->widthMinFromWidth();
        // Too late to any unspecified sign to be anything but unsigned
        if (nodep->numeric().isNosign()) nodep->numeric(VSigning::UNSIGNED);
        iterateChildren(nodep);
        nodep->virtRefDTypep(editOneDType(nodep->virtRefDTypep()));
        nodep->virtRefDType2p(editOneDType(nodep->virtRefDType2p()));
    }
    void visit(AstNodeFTask* nodep) override {
        if (!nodep->taskPublic() && !nodep->dpiExport() && !nodep->dpiImport())
            m_tasksp.push_back(nodep);
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
        editDType(nodep);
        if (const AstClass* const classp = VN_CAST(m_modp, Class)) {
            bool isVirtual = false;
            virtualRecurse(nodep, classp, isVirtual /*ref*/);
            if (isUserMethod(nodep)) {
                std::set<const AstClass*> visited;
                overrideCheck(nodep, classp, visited);
            }
        }
        if (nodep->isStatic() && nodep->isVirtual())  // After propagated isVirtual
            nodep->v3error("Static methods cannot be virtual");
        {
            const AstClass* const classp = VN_CAST(m_modp, Class);
            if (nodep->classMethod() && nodep->pureVirtual() && classp
                && !classp->isInterfaceClass() && !classp->isVirtual()) {
                nodep->v3error(
                    "Illegal to have 'pure virtual' in non-virtual class (IEEE 1800-2023 8.21)");
            }
        }
        bool extended = false;
        if (const AstClass* const classp = VN_CAST(m_modp, Class)) {
            // Walk down inheritance
            for (AstClassExtends* extendsp = classp->extendsp(); extendsp;
                 extendsp = extendsp->classp()->extendsp()) {
                const AstClass* const eclassp = extendsp->classp();
                if (AstNodeFTask* const fbasep
                    = VN_CAST(m_memberMap.findMember(eclassp, nodep->name()), NodeFTask)) {
                    if (fbasep != nodep) {
                        extended = true;
                        if (nodep->baseOverride().isInitial()) {
                            nodep->v3error("Member "
                                           << nodep->prettyNameQ()
                                           << " is marked ':initial' but is being extended"
                                              " (IEEE 1800-2023 8.20)\n"
                                           << nodep->warnContextPrimary() << "\n"
                                           << fbasep->warnOther()
                                           << "... Location of declaration being extended\n"
                                           << fbasep->warnContextSecondary());
                        }
                        if (fbasep->baseOverride().isFinal()) {
                            nodep->v3error(
                                "Member "
                                << nodep->prettyNameQ()
                                << " is being extended from member marked ':final'"
                                   " (IEEE 1800-2023 8.20)\n"
                                << nodep->warnContextPrimary() << "\n"
                                << fbasep->warnOther()
                                << "... Location of ':final' declaration being extended\n"
                                << fbasep->warnContextSecondary());
                        }
                    }
                }
            }
        }
        if (!extended && nodep->baseOverride().isExtends()) {
            nodep->v3error("Member " << nodep->prettyNameQ()
                                     << " marked ':extends' but no base class function is"
                                        " being extend (IEEE 1800-2023 8.20)");
        }
    }
    void visit(AstNodeVarRef* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        V3Class::checkMemberAccess(nodep, nodep->varp(), VN_CAST(nodep->classOrPackagep(), Class),
                                   VN_CAST(m_modp, Class));
        outlivingRefCheck(nodep, nodep->varp(), m_underSel || nodep->access().isReadOnly());
        if (nodep->access().isWriteOrRW() || m_contReads) varLifetimeCheck(nodep, nodep->varp());
        hierLifetimeCheck(nodep);
        if (VN_IS(nodep, VarRef))
            nodep->name("");  // Clear to save memory; nodep->name() will work via nodep->varp()
    }
    void visit(AstAssign* nodep) override {
        iterateAndNextNull(nodep->rhsp());
        iterateAndNextNull(nodep->lhsp());
        {
            VL_RESTORER(m_alwaysCombp);
            m_alwaysCombp = nullptr;  // Report the assignment instead of its timing control
            VL_RESTORER(m_alwaysFfp);
            m_alwaysFfp = nullptr;  // Report the assignment instead of its timing control
            iterateAndNextNull(nodep->timingControlp());
        }
        editDType(nodep);
        // Lint
        if (m_underAlwaysEdged) {
            const bool ignore = nodep->lhsp()->forall([&](const AstVarRef* refp) {
                // Ignore reads (e.g.: index expressions)
                if (refp->access().isReadOnly()) return true;
                const AstVar* const varp = refp->varp();
                // Ignore ...
                return varp->isUsedLoopIdx()  // ... loop indices
                       || varp->isTemp()  // ... temporaries
                       || varp->fileline()->warnIsOff(V3ErrorCode::BLKSEQ);  // ... user said so
            });
            if (!ignore) {
                nodep->v3warn(BLKSEQ,
                              "Blocking assignment '=' in sequential logic process\n"
                                  << nodep->warnMore()  //
                                  << "... Suggest using delayed assignment '<='");
            }
        }
    }
    void visit(AstAssignCont* nodep) override {
        iterateAndNextNull(nodep->timingControlp());
        {
            VL_RESTORER(m_contNbap);
            VL_RESTORER(m_contReads);
            m_contNbap = "procedural continuous assignment";
            m_contReads = true;
            {
                VL_RESTORER(m_contTarget);
                m_contTarget = true;
                iterateAndNextNull(nodep->lhsp());
            }
            iterateAndNextNull(nodep->rhsp());
        }
        editDType(nodep);
    }
    void visit(AstAssignForce* nodep) override {
        {
            // A force keeps evaluating its value after the force statement, so after the
            // enclosing subroutine returns (IEEE 1800-2023 10.6.2)
            VL_RESTORER(m_contNbap);
            VL_RESTORER(m_contReads);
            VL_RESTORER(m_contOutlivesCall);
            VL_RESTORER(m_forceValue);
            m_contNbap = "procedural continuous assignment";
            m_contReads = true;
            m_contOutlivesCall = true;
            iterateAndNextNull(nodep->lhsp());
            m_forceValue = true;
            iterateAndNextNull(nodep->rhsp());
        }
        editDType(nodep);
    }
    void visit(AstAssignDly* nodep) override {
        iterateNbaTimingControl(nodep->timingControlp());
        iterateAndNextNull(nodep->rhsp());
        {
            VL_RESTORER(m_contNbap);
            VL_RESTORER(m_contReads);
            VL_RESTORER(m_inNba);
            m_contNbap = "non-blocking assignment";
            m_contReads = false;
            m_inNba = true;
            iterateAndNextNull(nodep->lhsp());
        }
        editDType(nodep);
    }
    void visit(AstAssignW* nodep) override {
        iterateAndNextNull(nodep->timingControlp());
        iterateAndNextNull(nodep->rhsp());
        {
            VL_RESTORER(m_contNbap);
            VL_RESTORER(m_contReads);
            m_contNbap = "continuous assignment";
            m_contReads = false;
            iterateAndNextNull(nodep->lhsp());
        }
        editDType(nodep);
    }
    void visit(AstFireEvent* nodep) override {
        iterateNbaTimingControl(nodep->timingControlp());
        VL_RESTORER(m_contNbap);
        VL_RESTORER(m_inNba);
        if (nodep->isDelayed()) {
            m_contNbap = "non-blocking event trigger";
            m_inNba = true;
        }
        iterateAndNextNull(nodep->operandp());
    }
    // Whether nodep reads an argument taskp was passed by reference
    static bool readsRefArg(const AstNode* nodep, const AstNodeFTask* taskp) {
        return nodep->exists([&](const AstNodeVarRef* refp) {
            if (!refp->varp()->isAnyRef()) return false;
            for (const AstNode* declp = taskp->declsp(); declp; declp = declp->nextp()) {
                if (declp == refp->varp()) return true;
            }
            return false;
        });
    }
    // The first $strobe of an argument by reference in the subroutine nodep calls, or those it
    // passes such an argument on to, if nodep passes one of callerp by reference; or nullptr
    static const AstDisplay* strobedRefp(const AstNodeFTaskRef* nodep, const AstNodeFTask* callerp,
                                         std::unordered_set<const AstNodeFTask*>& visited) {
        AstNodeFTask* const taskp = nodep->taskp();
        if (!taskp || !nodep->argsp() || !readsRefArg(nodep->argsp(), callerp)) return nullptr;
        bool passes = false;
        for (const auto& connect :
             V3Task::taskConnects(const_cast<AstNodeFTaskRef*>(nodep), taskp->declsp(), nullptr,
                                  /*makeChanges=*/false)) {
            const AstNodeExpr* const pinp = connect.second ? connect.second->exprp() : nullptr;
            if (pinp && connect.first->isAnyRef() && readsRefArg(pinp, callerp)) passes = true;
        }
        if (!passes || !visited.insert(taskp).second) return nullptr;
        const AstDisplay* foundp = nullptr;
        taskp->foreach([&](const AstDisplay* displayp) {
            if (!foundp && displayp->displayType() == VDisplayType::DT_STROBE
                && readsRefArg(displayp, taskp)) {
                foundp = displayp;
            }
        });
        taskp->foreach([&](const AstNodeFTaskRef* refp) {
            if (!foundp) foundp = strobedRefp(refp, taskp, visited);
        });
        return foundp;
    }
    void visit(AstNodeFTaskRef* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        if (m_ftaskp && m_ftaskp->lifetime().isStatic()) {
            std::unordered_set<const AstNodeFTask*> visited;
            if (const AstDisplay* const strobep = strobedRefp(nodep, m_ftaskp, visited)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: argument passed by reference to a static task or"
                              " function passed on to one that calls "
                                  << strobep->verilogKwd() << " with it\n"
                                  << nodep->warnContextPrimary() << '\n'
                                  << strobep->warnOther() << "... Location of the "
                                  << strobep->verilogKwd() << '\n'
                                  << strobep->warnContextSecondary());
            }
        }
        V3Class::checkMemberAccess(nodep, nodep->taskp(), VN_CAST(nodep->classOrPackagep(), Class),
                                   VN_CAST(m_modp, Class));
        if (nodep->taskp() && nodep->taskp()->verilogTask() && m_ftaskp
            && m_ftaskp->verilogFunction() && m_taskRefWarn) {
            nodep->v3warn(FUNCTIMECTL,
                          "Functions cannot invoke tasks (IEEE 1800-2023 13.4)\n"
                              << nodep->warnContextPrimary() << "\n"
                              << nodep->warnMore() << "... Suggest make caller 'function "
                              << m_ftaskp->prettyName() << "' a task\n"
                              << m_ftaskp->warnContextSecondary() << "\n"
                              << nodep->warnMore() << "... Or, suggest make called 'task "
                              << nodep->taskp()->prettyName() << "' a function void\n"
                              << nodep->taskp()->warnContextSecondary());
        }
        if ((m_alwaysCombp || m_inFinal) && m_taskRefWarn && VN_IS(nodep->taskp(), Task)
            && WidthTaskBlocksVisitor::blocks(m_taskBlocks, nodep->taskp())) {
            const std::string where = m_inFinal ? "in final blocks (IEEE 1800-2023 9.2.3)"
                                                : "under "s + m_alwaysCombp->keyword().ascii()
                                                      + " (IEEE 1800-2023 9.2.2.2.2)";
            nodep->v3error("Calling a task that blocks is not legal "
                           << where << "\n"
                           << nodep->warnContextPrimary() << "\n"
                           << nodep->taskp()->warnOther() << "... Location of blocking task\n"
                           << nodep->taskp()->warnContextSecondary());
        }
        if (nodep->taskp()) nodep->taskp()->user2(1);
        for (const AstArg* argp = nodep->argsp(); argp; argp = VN_AS(argp->nextp(), Arg)) {
            if (argp->defaulted()) m_defaultedTaskNames.insert(nodep->taskp()->name());
        }
        if (AstNew* const newp = VN_CAST(nodep, New)) {
            if (!VN_IS(newp->backp(), Assign)) return;
            if (AstClass* const classp = VN_CAST(newp->classOrPackagep(), Class)) {
                if (classp->isVirtual() || classp->isInterfaceClass()) {
                    m_virtualNewsp.push_back(newp);
                    newp->user2Inc();
                }
            }
        }
    }
    // In an assignment whose value is read after the enclosing subroutine returns, every
    // variable naming the target or the value must live as long, wherever it appears: the
    // value itself, the object of a member, or an index. A selected-from or object variable
    // is read whatever its access says.
    void outlivingRefCheck(AstNode* nodep, const AstVar* varp, bool isRead) {
        if (!m_contOutlivesCall) return;
        const char* varTypep = nullptr;
        const char* clausep = "6.21";
        if (varp->isClassMember()) {
            // A property lasts as long as its object, but only an NBA may update one
            if (!isRead && !varp->lifetime().isStatic()) varTypep = "Class non-static";
            // Named directly, a property belongs to the object of the enclosing method, which
            // the value, captured outside the class, cannot reach
            if (isRead && !varp->lifetime().isStatic() && m_forceValue
                && VN_IS(nodep, NodeVarRef)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: Force value read through a non-static class property");
                return;
            }
        } else if (varp->isFuncLocal() && (varp->isRef() || varp->isConstRef())) {
            // Refers to a variable of the caller, which may be automatic
            varTypep = "Reference argument";
            clausep = "13.5.2";
        } else if (varp->lifetime().isAutomatic()) {
            varTypep = "Automatic lifetime";
        }
        if (!varTypep) return;
        nodep->v3error(varTypep << " variable not allowed in " << m_contNbap << " (IEEE 1800-2023 "
                                << clausep << "): " << varp->prettyNameQ());
    }
    void visit(AstMemberRef* nodep) override {
        const int errors = V3Error::errorCount();
        {
            VL_RESTORER(m_underSel);
            m_underSel = true;
            iterateChildren(nodep);
        }
        editDType(nodep);
        if (m_ftaskp) nodep->inFTask(true);
        // V3Width reports these (see WidthVisitor::mailboxInternalCheck)
        UASSERT_OBJ(!nodep->varp() || !nodep->varp()->isInternal()
                        || !nodep->varp()->isHideLocal(),
                    nodep, "Internal member of std::mailbox or std::semaphore selected");
        if (AstClassRefDType* const classrefp = VN_CAST(nodep->fromp()->dtypep(), ClassRefDType)) {
            V3Class::checkMemberAccess(nodep, nodep->varp(), classrefp->classp(),
                                       VN_CAST(m_modp, Class));
        }  // else might be struct, etc
        // Once its object is reported, the member adds nothing
        if (V3Error::errorCount() == errors) {
            outlivingRefCheck(nodep, nodep->varp(), m_underSel || nodep->access().isReadOnly());
        }
        varLifetimeCheck(nodep, nodep->varp());
    }
    void visit(AstVar* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        // Ports precede the subroutine's own statements; hierarchical references to automatic
        // variables are illegal anyway.
        if (nodep->isIO() && m_ftaskp
            && (m_ftaskp->lifetime().isAutomatic() || nodep->isAnyRef())) {
            nodep->user2(true);
        }
        if (nodep->isFuncLocal() && nodep->direction() == VDirection::INPUT && nodep->valuep()) {
            // It's the default value of optional argument.
            // Such values are added to function calls in V3Width so can be removed, see below
            m_portDefaultps.emplace_back(nodep, m_ftaskp ? m_ftaskp->name() : "");
        }
        // V3Width replaced the references, so the value of '$' no longer matters
        if (nodep->isParam() && VN_IS(nodep->valuep(), Unbounded)) {
            pushDeletep(nodep->valuep()->unlinkFrBack());
            nodep->valuep(new AstConst{nodep->fileline(), 0});
        }
    }
    void visit(AstNodePreSel* nodep) override {  // LCOV_EXCL_LINE
        // This check could go anywhere after V3Param
        nodep->v3fatalSrc("Presels should have been removed before this point");
    }
    void visit(AstAssocSel* nodep) override {
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstDynArraySel* nodep) override {
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstQueueSel* nodep) override {
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstWildcardSel* nodep) override {
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstGetcN* nodep) override {
        // A character of a string, which is dynamically sized
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstGetcRefN* nodep) override {
        // A character of a string, which is dynamically sized
        VL_RESTORER(m_dynsizedelem);
        m_dynsizedelem = true;
        iterateChildren(nodep);
        editDType(nodep);
    }
    void visit(AstStructSel* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
        selLifetimeCheck(nodep, nodep);
    }
    void visit(AstArraySel* nodep) override {
        // An index with Z bits selects no element, as one with X bits does
        // (IEEE 1800-2023 7.4.5). V3Width reported it as written; it is made X, so V3Tristate
        // does not take it for a tristate value.
        if (AstConst* const constp = VN_CAST(nodep->bitp(), Const)) {
            if (constp->num().hasZ()) constp->num().setAllBitsX();
        }
        iterateAndNextNull(nodep->fromp());
        {
            // The index is read, like the index of a Sel
            VL_RESTORER(m_underSel);
            if (!m_contReads) m_underSel = true;
            iterateAndNextNull(nodep->bitp());
        }
        editDType(nodep);
        selLifetimeCheck(nodep, nodep->baseFromp(/* overMembers: */ false));
    }
    void visit(AstSel* nodep) override {
        // V3Width kept a constant position as written; later passes read it as an integer
        if (AstConst* const constp = nodep->narrowLsbConst()) {
            // V3Width reported a position beyond an integer, so do not report what replaces it
            if (!constp->num().fitsInUInt()) nodep->declRange(VNumRange{});
            VL_DO_DANGLING(pushDeletep(constp), constp);
        }
        {
            VL_RESTORER(m_underSel);
            if (!nodep->isLValue() && !m_contReads) m_underSel = true;
            iterateAndNextNull(nodep->fromp());
            if (!m_contReads) m_underSel = true;
            iterateAndNextNull(nodep->lsbp());
        }
        editDType(nodep);
    }
    void visit(AstClassOrPackageRef* nodep) override {
        // Reference must have been resolved, can delete these
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstNotFoundModule* nodep) override {
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstNode* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
    }

public:
    // CONSTRUCTORS
    explicit WidthCommitVisitor(AstNetlist* nodep) {
        {
            // Name classes and interfaces while they have their parameter types, as this visit
            // moves those to the type table, maybe from another module's types before their own,
            // with the scopes declaring them indexed, as a class may be named with others
            const VDTypeNameScopes scopes{nodep};
            nodep->foreach([](AstNodeModule* modp) {
                if (AstClass* const classp = VN_CAST(modp, Class)) {
                    classp->dtypeNameFreeze();
                } else if (AstIface* const ifacep = VN_CAST(modp, Iface)) {
                    ifacep->dtypeNameFreeze();
                }
            });
        }
        // Hierarchical references may precede the subroutine declaring the variable
        nodep->foreach([](AstNodeFTask* ftaskp) {
            ftaskp->foreach([ftaskp](AstVar* varp) { varp->user3p(ftaskp); });
        });
        // Were changing widthMin's, so the table is now somewhat trashed
        nodep->typeTablep()->clearCache();
        // Count the functions of classes by name, for virtualRecurse. Classes have no scopes
        // yet, so all their functions are members.
        nodep->foreach([this](const AstClass* classp) {
            for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                if (VN_IS(itemp, NodeFTask)) ++m_ftaskNameCounts[itemp->name()];
            }
        });
        nearestBases(nodep);
        iterate(nodep);
        // Later passes may delete the subroutine declaring a wrongly referenced variable
        if (m_hierLifetimeErr) V3Error::abortIfErrors();
        markStarAlways();
        deadCheckTasks();
        // A dotted call given a default may call a task of that name in another module in
        // each instance. Keep the defaults of such tasks for V3LinkDot to compare, see there.
        for (const auto& pair : m_portDefaultps) {
            if (m_defaultedTaskNames.count(pair.second)) continue;
            pushDeletep(pair.first->valuep()->unlinkFrBack());
        }
        // Don't want to AstTypeTable::repairCache, as all needed nodes
        // have been added back in; a repair would prevent dead nodes from
        // being detected
    }
    ~WidthCommitVisitor() override {
        V3Stats::addStat("WidthCommit, virtual functions walked", m_statVirtualSteps);
    }
};

//######################################################################
// Find the value the expression of each event control starts at, before time 0 (IEEE 1800-2023
// 9.4.2, 6.8). An expression that is constant whatever the variables in it are has that one.

class WidthCommitSenStartVisitor final {
    // STATE
    // The initial value of each static variable declared with a constant one
    std::unordered_map<const AstVar*, const AstConst*> m_initps;

    // METHODS
    // The value an initial value of a variable leaves in it, or nullptr if not known here
    AstConst* newStartp(const AstNodeVarRef* refp) const {
        AstVar* const varp = refp->varp();
        if (!varp) return nullptr;
        AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        if (varp->isParam() || varp->isClassMember() || varp->isFuncLocal()) return nullptr;
        if (!dtypep->isIntegralOrPacked() || dtypep->isEvent()) return nullptr;
        V3Number num{varp, dtypep->width(), 0};
        const auto it = m_initps.find(varp);
        if (it != m_initps.end()) {
            if (!it->second) return nullptr;
            num.opAssign(it->second->num());
        } else if (dtypep->isFourstate()) {
            num.setAllBitsX();
        }
        AstConst* const constp = new AstConst{refp->fileline(), num};
        constp->dtypeFrom(refp);
        return constp;
    }
    // The value of a parameter, which V3Const does not fold if of another module, else nullptr
    static AstConst* newParamp(const AstNodeVarRef* refp) {
        AstConst* const valuep = VN_CAST(refp->varp()->valuep(), Const);
        return valuep ? valuep->cloneTree(false) : nullptr;
    }
    // Fold a copy of the expression, with the variables replaced by what they start at if 'start'.
    // Returns a new constant, or nullptr if it doesn't fold to one.
    AstConst* newFoldedp(AstNodeExpr* exprp, bool start) const {
        // Has a parent, so the expression itself can be replaced
        AstSenItem* const copyp = new AstSenItem{exprp->fileline(), VEdgeType::ET_CHANGED,
                                                 exprp->cloneTreePure(false)};
        std::vector<AstNodeVarRef*> refps;
        copyp->foreach([&](AstNodeVarRef* refp) { refps.push_back(refp); });
        for (AstNodeVarRef* const refp : refps) {
            AstConst* const constp = refp->varp() && refp->varp()->isParam() ? newParamp(refp)
                                     : start                                 ? newStartp(refp)
                                                                             : nullptr;
            if (!constp) continue;
            refp->replaceWith(constp);
            VL_DO_DANGLING(refp->deleteTree(), refp);
        }
        // Some foldings need the operands others moved
        for (int i = 0; i < 2 && !VN_IS(copyp->sensp(), Const); ++i) {
            V3Const::constifyEdit(copyp->sensp());
        }
        AstConst* const constp = VN_CAST(copyp->sensp(), Const);
        if (constp) constp->unlinkFrBack();
        VL_DO_DANGLING(copyp->deleteTree(), copyp);
        return constp;
    }
    void findStart(AstSenItem* nodep) const {
        const VEdgeType edgeType = nodep->edgeType();
        if (edgeType != VEdgeType::ET_CHANGED && edgeType != VEdgeType::ET_POSEDGE
            && edgeType != VEdgeType::ET_NEGEDGE) {
            return;
        }
        AstNodeExpr* const sensp = nodep->sensp();
        if (!sensp->isPure()) return;
        if (AstConst* const constp = newFoldedp(sensp, false)) {
            // Constant whatever the variables in it are
            VL_DO_DANGLING(constp->deleteTree(), constp);
            nodep->neverOccurs(true);
            return;
        }
        if (!sensp->dtypep()->skipRefp()->isIntegralOrPacked()) return;
        if (AstConst* const constp = newFoldedp(sensp, true)) {
            const V3Number& num = constp->num();
            if (edgeType != VEdgeType::ET_CHANGED) {
                if (!num.bitIsXZ(0)) nodep->start(num.bitIs1(0));
            } else if (!num.isFourState() && num.mostSetBitP1() <= 64) {
                nodep->start(num.toUQuad());
            }
            VL_DO_DANGLING(constp->deleteTree(), constp);
        }
    }

public:
    // CONSTRUCTORS
    explicit WidthCommitSenStartVisitor(AstNetlist* nodep) {
        nodep->foreach([&](const AstInitialStatic* initp) {
            const AstAssign* const assp = VN_CAST(initp->stmtsp(), Assign);
            const AstVarRef* const refp = assp ? VN_CAST(assp->lhsp(), VarRef) : nullptr;
            if (refp) m_initps[refp->varp()] = VN_CAST(assp->rhsp(), Const);
        });
        nodep->foreach([&](AstSenItem* itemp) {
            if (itemp->sensp() && itemp->isClocked()) findStart(itemp);
        });
    }
};
//######################################################################
// V3WidthCommit class functions

void V3WidthCommit::widthCommit(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { WidthCommitVisitor{nodep}; }  // Destruct before checking
    WidthCommitSenStartVisitor{nodep};
    V3Global::dumpCheckGlobalTree("widthcommit", 0, dumpTreeEitherLevel() >= 6);
}
