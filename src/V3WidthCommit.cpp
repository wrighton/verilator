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
    //                                     within one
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
    // In an assignment whose value is read after the enclosing subroutine returns
    bool m_contOutlivesCall = false;
    bool m_forceValue = false;  // In the value of a force, not its target
    bool m_contReads = false;  // Check read continuous automatic variables
    bool m_dynsizedelem = false;  // Under an element of a dynamically sized variable, not itself
    VMemberMap m_memberMap;  // Member names cached for fast lookup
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
                nodep->v3error("Blocking timing controls are not legal under always_ff"
                               " (IEEE 1800-2023 9.2.2.4)\n"
                               << nodep->warnMore() << "... Suggest use a normal 'always'");
            } else if (VN_IS(nodep, EventControl) && m_alwaysFfp->sentreep()) {
                nodep->v3error("Only one event control is legal under always_ff"
                               " (IEEE 1800-2023 9.2.2.4)\n"
                               << nodep->warnMore() << "... Suggest use a normal 'always'");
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
        // V3LinkParse marks formals automatic, but they have their subroutine's lifetime
        const VLifetime lifetime = varp->isIO() ? ownerp->lifetime() : varp->lifetime();
        if (!lifetime.isAutomatic()) return;
        nodep->v3error("Automatic variable " << varp->prettyNameQ()
                                             << " cannot be referenced hierarchically"
                                                " (IEEE 1800-2023 6.21, 13.3.1, 13.4.2).");
        m_hierLifetimeErr = true;
    }
    void varLifetimeCheck(AstNode* nodep, AstVar* varp) {
        // Skip if we are under a member select (lhs of a dot)
        // We don't care about lifetime of anything else than rhs of a dot
        if (!m_underSel && m_contNbap) {
            std::string varType;
            const AstNodeDType* const varDtp = varp->dtypep()->skipRefp();
            if (m_contOutlivesCall) {
                // Checked by outlivingRefCheck wherever the variable appears
            } else if (varp->isClassMember() && !varp->lifetime().isStatic()) {
                // Only an NBA may update a non-static class property
                if (!m_inNba) varType = "Class non-static";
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
        static std::unordered_map<std::pair<const AstClass*, const AstNodeFTask*>, bool, PairHash>
            s_classFuncsChecked;  // Track what was recursed to avoid O(class*funcs^2)
        // IEEE doesn't require virtual marking at derived classes' functions.
        // Propagate virtual marking from base class function upwards.
        auto pair = s_classFuncsChecked.emplace(std::make_pair(classp, nodep), isVirtualr);
        if (!pair.second) {
            if (pair.first->second) isVirtualr = true;
            return;
        }
        //
        if (nodep->isVirtual()) isVirtualr = true;
        // Propagate value from extends/implements
        for (AstClassExtends* const extendsp : classp->extendspList()) {
            const AstClass* const eclassp = extendsp->classp();
            // A derived declaration must not make a nonvirtual ancestor virtual.
            bool baseVirtual = false;
            if (AstNodeFTask* const fbasep
                = VN_CAST(m_memberMap.findMember(eclassp, nodep->name()), NodeFTask)) {
                if (fbasep != nodep) {
                    virtualRecurse(fbasep, eclassp, baseVirtual);
                    isVirtualr |= baseVirtual;
                    continue;
                }
            }
            virtualRecurse(nodep, eclassp, baseVirtual);
            isVirtualr |= baseVirtual;
        }
        if (isVirtualr) {
            nodep->isVirtual(true);
            // Update memoize map in case had a false when first created
            s_classFuncsChecked[std::make_pair(classp, nodep)] = isVirtualr;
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
    // Whether an 'always @*' body without a timing control of its own should wait on what it
    // reads, now, as V3Const may later fold some reads away, e.g. in '$time + 64'(y) * 0': one
    // reading the time, which V3Active keeps clocked, so it runs when a variable of its event
    // control changes; for another body a combinational process, which runs when what is left of
    // its reads changes, gives the same values. Not if it reads a value whose changes an event
    // control can't detect, e.g. a queue, which a combinational process reads (IEEE 1800-2023
    // 9.4.2.2)
    static bool waitsOnReads(AstAlways* nodep) {
        if (!nodep->exists([](const AstTime*) { return true; })
            && !nodep->exists([](const AstTimeD*) { return true; })) {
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
        nodep->replaceWith(nodep->lhsp()->unlinkFrBack());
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
            iterateAndNextNull(nodep->lhsp());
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
    void visit(AstNodeFTaskRef* nodep) override {
        iterateChildren(nodep);
        editDType(nodep);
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
        if (nodep->isIO() && m_ftaskp && m_ftaskp->lifetime().isAutomatic()) nodep->user2(true);
        if (nodep->isFuncLocal() && nodep->direction() == VDirection::INPUT && nodep->valuep()) {
            // It's the default value of optional argument.
            // Such values are added to function calls in V3Width so can be removed, see below
            m_portDefaultps.emplace_back(nodep, m_ftaskp ? m_ftaskp->name() : "");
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
        // (IEEE 1800-2023 7.4.6). V3Width reported it as written; it is made X, so V3Tristate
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
    ~WidthCommitVisitor() override = default;
};

//######################################################################
// Mark each virtual method that an override with side effects can replace (overrideImpure),
// so a call that may run that override is impure (IEEE 1800-2023 8.20). This needs every
// override marked virtual, so runs after WidthCommitVisitor. A method is impure through an
// override when one of its overrides, or an override of those, is impure. A function is
// impure when it calls an impure function, or makes a virtual call to a method impure
// through an override. Both follow from the functions impure on their own, along the
// reversed call and override edges, so each edge is followed once.

class WidthCommitOverrideVisitor final : public VNVisitorConst {
    // NODE STATE
    //  AstNodeFTask::user1()    -> bool.  Known impure
    const VNUser1InUse m_inuser1;

    // TYPES
    using FTaskMap = std::unordered_map<const AstNodeFTask*, std::vector<AstNodeFTask*>>;

    // STATE
    AstClass* m_classp = nullptr;  // Current class
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    VMemberMap m_memberMap;  // Member names cached for fast lookup
    std::vector<AstNodeFTask*> m_ftasksp;  // All functions and tasks
    FTaskMap m_basesp;  // Nearest methods of base classes each method overrides
    FTaskMap m_callersp;  // Functions calling each function
    FTaskMap m_virtCallersp;  // Functions making a virtual call of each method
    std::vector<AstNodeFTask*> m_impurep;  // Functions newly known impure
    std::vector<AstNodeFTask*> m_overrideImpurep;  // Methods newly impure through an override

    // METHODS
    void addBases(AstNodeFTask* nodep, const AstClass* classp) {
        // Each extended or implemented class, or its nearest base, declaring the name
        for (const AstClassExtends* const extendsp : classp->extendspList()) {
            const AstClass* const eclassp = extendsp->classp();
            if (AstNodeFTask* const basep
                = VN_CAST(m_memberMap.findMember(eclassp, nodep->name()), NodeFTask)) {
                m_basesp[nodep].push_back(basep);
            } else {
                addBases(nodep, eclassp);
            }
        }
    }
    void markImpure(AstNodeFTask* nodep) {
        if (nodep->user1SetOnce()) return;
        m_impurep.push_back(nodep);
    }
    void markOverrideImpure(AstNodeFTask* nodep) {
        if (nodep->overrideImpure()) return;
        nodep->overrideImpure(true);
        m_overrideImpurep.push_back(nodep);
    }
    void propagate() {
        for (AstNodeFTask* const ftaskp : m_ftasksp) {
            if (!ftaskp->isPure()) markImpure(ftaskp);
        }
        while (!m_impurep.empty() || !m_overrideImpurep.empty()) {
            if (!m_impurep.empty()) {
                const AstNodeFTask* const ftaskp = m_impurep.back();
                m_impurep.pop_back();
                for (AstNodeFTask* const callerp : m_callersp[ftaskp]) markImpure(callerp);
                for (AstNodeFTask* const basep : m_basesp[ftaskp]) markOverrideImpure(basep);
            } else {
                const AstNodeFTask* const ftaskp = m_overrideImpurep.back();
                m_overrideImpurep.pop_back();
                for (AstNodeFTask* const callerp : m_virtCallersp[ftaskp]) markImpure(callerp);
                for (AstNodeFTask* const basep : m_basesp[ftaskp]) markOverrideImpure(basep);
            }
        }
    }

    // VISITORS
    void visit(AstClass* nodep) override {
        VL_RESTORER(m_classp);
        m_classp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        m_ftasksp.push_back(nodep);
        if (m_classp && nodep->isVirtual()) addBases(nodep, m_classp);
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (m_ftaskp && nodep->taskp()) {
            m_callersp[nodep->taskp()].push_back(m_ftaskp);
            if (nodep->taskp()->isVirtual() && !nodep->superReference()) {
                m_virtCallersp[nodep->taskp()].push_back(m_ftaskp);
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit WidthCommitOverrideVisitor(AstNetlist* nodep) {
        iterateConst(nodep);
        VIsCached::clearCacheTree();  // Purity before overrideImpure was set
        propagate();
        VIsCached::clearCacheTree();  // Purity before overrideImpure was set
    }
    ~WidthCommitOverrideVisitor() override = default;
};

//######################################################################
// V3WidthCommit class functions

void V3WidthCommit::widthCommit(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { WidthCommitVisitor{nodep}; }  // Destruct before checking
    { WidthCommitOverrideVisitor{nodep}; }
    V3Global::dumpCheckGlobalTree("widthcommit", 0, dumpTreeEitherLevel() >= 6);
}
