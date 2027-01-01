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
// V3Sched::schedule is the top level entry-point to the scheduling algorithm
// at a high level, the process is:
//
//  - Gather and classify all logic in the design based on what triggers its execution
//  - Schedule static, initial and final logic classes in source order
//  - Break combinational cycles by introducing hybrid logic
//  - Create 'settle' region that restores the combinational invariant
//  - Create 'rtmdcomb' region, computing the combinational logic only read by the RTMD
//  - Partition the clocked and combinational (including hybrid) logic into pre/act/nba.
//    All clocks (signals referenced in an AstSenTree) generated via a blocking assignment
//    (including combinationally generated signals) are computed within the act region.
//  - Replicate combinational logic
//  - Create input combinational logic region
//  - Create the pre/act/nba triggers
//  - Create the 'act' region evaluation function
//  - Create the 'nba' region evaluation function
//
// The loops iterating these regions are not generated. They live in the
// run-time (VerilatedEvalLoop), which invokes the region evaluation
// functions created here on the generated model.
//
// Details of the algorithm are described in the internals documentation docs/internals.rst
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Sched.h"

#include "V3CallTargets.h"
#include "V3Const.h"
#include "V3Control.h"
#include "V3EmitCBase.h"
#include "V3EmitV.h"
#include "V3Hasher.h"
#include "V3InstrCount.h"
#include "V3Order.h"
#include "V3SenExprBuilder.h"
#include "V3SenTree.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

namespace V3Sched {

namespace {

//============================================================================
// Utility functions

std::vector<const AstSenTree*>
getSenTreesUsedBy(const std::vector<const ProcessList*>& procListps) {
    const VNUser1InUse user1InUse;
    std::vector<const AstSenTree*> result;
    for (const ProcessList* const procListp : procListps) {
        for (const Process& process : *procListp) {
            AstSenTree* const senTreep = process.m_senTreep;
            if (senTreep->user1SetOnce()) continue;
            if (senTreep->hasClocked() || senTreep->hasHybrid()) result.push_back(senTreep);
        }
    }
    return result;
}

void addTriggerIndices(ProcessList& procList, const TriggerKit& trigKit, bool pre) {
    for (const Process& process : procList) {
        AstSenTree* const senTreep = process.m_senTreep;
        if (senTreep->hasCombo()) continue;
        procList.triggers(senTreep, trigKit.triggerIndices(senTreep, pre));
    }
}

// Sets of external triggers of variables. A variable selecting virtual interfaces is sensitive to
// all member triggers of all instances of the interface types it reaches, which may be many, as
// may be the variables that reach the same. So each distinct set is made only once.
class ExternalTriggerSets final {
    // TYPES
    // Triggers every one of which a set has: a shared set, or nullptr, some others, and those of
    // the members of some interface types
    using Key
        = std::tuple<const std::set<uint32_t>*, std::set<uint32_t>, std::set<const AstIface*>>;

    // STATE
    const VirtIfaceTriggers& m_virtIfaceTriggers;  // The VIF triggers
    const VirtIfaceTriggers::VscpTrigMap& m_vscpToTrig;  // Trigger of each interface member
    const VirtIfaceTriggers::IfaceTrigMap& m_ifaceToTrig;  // Triggers of each interface type
    std::map<Key, std::set<uint32_t>> m_sets;  // The sets made, only looked up by the key
    VDouble0 m_statTriggers;  // Statistic tracking, triggers in the sets

public:
    // CONSTRUCTOR
    ExternalTriggerSets(const VirtIfaceTriggers& virtIfaceTriggers,
                        const VirtIfaceTriggers::VscpTrigMap& vscpToTrig,
                        const VirtIfaceTriggers::IfaceTrigMap& ifaceToTrig)
        : m_virtIfaceTriggers{virtIfaceTriggers}
        , m_vscpToTrig{vscpToTrig}
        , m_ifaceToTrig{ifaceToTrig} {}
    ~ExternalTriggerSets() {
        V3Stats::addStatSum("Scheduling, external triggers in distinct sets", m_statTriggers);
    }
    VL_UNCOPYABLE(ExternalTriggerSets);

    // METHODS
    // The triggers in 'sharedp', if given, which must outlive this, and in 'others', and, if
    // given a VarScope, the VIF triggers that it should be sensitive to, if any. The same pointer
    // for the same combination, and nullptr if none.
    // Case 2 (non-virtual interface read): sensitive to that specific VarScope's trigger only
    // Case 3 (virtual interface read): also to all member triggers of the interface types it
    // reaches
    const std::set<uint32_t>* get(const AstVarScope* vscp, const std::set<uint32_t>* sharedp,
                                  std::set<uint32_t>&& others) {
        // Interface member -- sensitive to this VarScope's trigger. This includes a virtual
        // interface variable that is itself an interface member written through a virtual
        // interface.
        const auto ownIt = m_vscpToTrig.find(vscp);
        if (ownIt != m_vscpToTrig.end()) others.insert(ownIt->second);
        std::set<const AstIface*> ifaceps;
        if (vscp && vscp->varp()->isVirtIface()) {
            // Virtual interface variable -- sensitive to all member triggers of this interface
            // type, and of the interface types of its virtual interface members, e.g. for
            // 'vif.sub_vif.x'
            ifaceps = m_virtIfaceTriggers.reachableIfaces(
                VN_AS(vscp->varp()->dtypep()->skipRefp(), IfaceRefDType)->ifacep());
        }
        // Selects virtual interfaces read by combinational logic -- sensitive to all member
        // triggers of their interface types
        const auto rootIt = m_virtIfaceTriggers.m_combReadRoots.find(vscp);
        if (rootIt != m_virtIfaceTriggers.m_combReadRoots.end()) {
            ifaceps.insert(rootIt->second.begin(), rootIt->second.end());
        }
        // May add none if sensIfacep() is set but no VIF write targets this member
        if (others.empty() && ifaceps.empty()) return sharedp;
        const auto pair = m_sets.emplace(Key{sharedp, std::move(others), std::move(ifaceps)},
                                         std::set<uint32_t>{});
        std::set<uint32_t>& triggers = pair.first->second;
        if (pair.second) {
            const Key& key = pair.first->first;
            triggers = std::get<1>(key);
            if (sharedp) triggers.insert(sharedp->begin(), sharedp->end());
            for (const AstIface* const ifacep : std::get<2>(key)) {
                const auto it = m_ifaceToTrig.find(ifacep);
                if (it != m_ifaceToTrig.end()) {
                    triggers.insert(it->second.begin(), it->second.end());
                }
            }
            m_statTriggers += triggers.size();
        }
        return &triggers;
    }
};

//============================================================================
// Eval region builder

// Create the evaluation function of a scheduling region. The loops iterating
// the regions live in the run-time library (see VerilatedEvalLoop), which
// invokes this function once per iteration of the region's loop via a virtual
// method on the model (see V3EmitCModel). The function returns true if the
// region did any work, in which case the loop iterates again.
void createEvalRegion(
    AstNetlist* netlistp,  //
    VEval eval,  // The entry point of the current region
    // Index of the region's 'first iteration' extra trigger, if it has one, otherwise ignored
    uint32_t firstIterTrigger,
    const TriggerKit& trigKit,  // The trigger kit
    AstVarScope* trigp,  // The trigger vector - may be nullptr if no triggers
    AstNodeExpr* condp,  // Explicit condition to also run 'phaseWorkp' - may be nullptr
    AstNodeStmt* phasePrepp,  // Prep statements run before checking triggers
    AstNodeStmt* phaseWorkp  // The work to do if anything triggered
) {
    UASSERT(!eval.firstIteration() || trigp,
            "Region without triggers cannot need a first iteration flag");

    // All work is under a trigger or condition, so with neither the region has
    // nothing to evaluate, and what we create below reduces to a no-op function.

    const std::string tag = eval.tag();
    AstTopScope* const topScopep = netlistp->topScopep();
    FileLine* const flp = netlistp->fileline();

    // Populate the trigger dump entry point function
    if (trigp) {
        netlistp->dumpTriggersFuncp(eval)->addStmtsp(trigKit.newDumpCall(trigp, tag, false));
    }

    AstCFunc* const funcp = netlistp->evalFuncp(eval);

    // A flag is passed from the run-time eval loop if this is the first iteration of the
    // current loop
    if (eval.firstIteration()) {
        AstVarScope* const firstIterArgp = util::newArgument(funcp, netlistp->findBitDType(),
                                                             "firstIteration", VDirection::INPUT);

        // Set the region's 'first iteration' trigger straight from the argument
        funcp->addStmtsp(trigKit.newExtraTriggerAssignment(firstIterArgp, firstIterTrigger));

        // Only 'stl' also needs a module level flag, for design logic that reads
        // it directly (see V3Timing). Those reads can be anywhere in the design,
        // hence module level. Always created, even if nothing reads it.
        // TODO: get rid of this special case
        if (eval == VEval::STL) {
            AstVarScope* const firstIterp = netlistp->stlFirstIterationp();
            firstIterp->varp()->noReset(true);
            firstIterp->varp()->isInternal(true);
            funcp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, firstIterp, VAccess::WRITE},
                                           new AstVarRef{flp, firstIterArgp, VAccess::READ}});
        }
    }

    {
        // Add the preparatory statements
        funcp->addStmtsp(phasePrepp);

        // The execute flag
        AstVarScope* const executeFlagp = topScopep->createTemp("__V" + tag + "Execute", 1);
        executeFlagp->varp()->noReset(true);

        // If there is work in this region, execute it if any triggers fired
        if (phaseWorkp) {
            AstNodeExpr* const lhsp = new AstVarRef{flp, executeFlagp, VAccess::WRITE};
            // Execute if any triggers are fired, or the explicit condition holds
            AstNodeExpr* rhsp = condp;
            if (trigp) {
                AstNodeExpr* const anySetp = trigKit.newAnySetCall(trigp);
                rhsp = condp ? new AstLogOr{flp, anySetp, condp} : anySetp;
            }
            UASSERT_OBJ(rhsp, funcp, "Region with work needs triggers or a condition");
            funcp->addStmtsp(new AstAssign{flp, lhsp, rhsp});

            // Add the work
            AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, executeFlagp, VAccess::READ}};
            ifp->addThensp(phaseWorkp);
            funcp->addStmtsp(ifp);
        }

        // The function returns true iff it did run work
        AstNodeExpr* const retp
            = phaseWorkp
                  ? static_cast<AstNodeExpr*>(new AstVarRef{flp, executeFlagp, VAccess::READ})
                  : static_cast<AstNodeExpr*>(new AstConst{flp, AstConst::BitFalse{}});
        funcp->addStmtsp(new AstCReturn{flp, retp});
    }
}

//============================================================================
// Collect and classify all logic in the design

// Whether a process commits the Re-NBAs (see V3Delayed), post logic of the reactive region
bool isReNbaCommit(const AstNetlist* netlistp, const AstNodeProcedure* procp) {
    const AstAlwaysPost* const postp = VN_CAST(procp, AlwaysPost);
    const AstNbaCommit* const commitp = postp ? VN_CAST(postp->stmtsp(), NbaCommit) : nullptr;
    return commitp && commitp->queuep()->varScopep() == netlistp->reNbaQueuep();
}

LogicClasses gatherLogicClasses(AstNetlist* netlistp, const VirtIfaceReads& vifReads) {
    LogicClasses result;
    VNDeleter deleter;  // Deletes the AstActives once their processes are moved
    const util::SoleWriterMap soleWriters = util::computeSoleWriters(netlistp);
    util::LoopSteps loopSteps;
    size_t selfWritten = 0;  // Variables excluded from the sensitivity of their always_comb
    size_t searchSteps = 0;  // Nodes examined to find the logic, for complexity
    SenTreeFinder finder{netlistp};
    util::VirtIfaceSetVars virtIfaceSetVars;
    if (v3Global.hasVirtIfaces()) virtIfaceSetVars = util::virtIfaceSetVars(netlistp);

    util::foreachScope(netlistp, [&](AstScope* scopep) {
        for (AstNode* const blockp : scopep->blockspList()) {
            ++searchSteps;
            AstActive* const activep = VN_CAST(blockp, Active);
            if (!activep) continue;
            AstSenTree* const senTreep = activep->sentreep();
            ProcessList* logicClassp = nullptr;
            if (senTreep->hasStatic()) {
                UASSERT_OBJ(!senTreep->sensesp()->nextp(), activep,
                            "static initializer with additional sensitivities");
                logicClassp = &result.m_static;
            } else if (senTreep->hasInitial()) {
                UASSERT_OBJ(!senTreep->sensesp()->nextp(), activep,
                            "'initial' logic with additional sensitivities");
                logicClassp = &result.m_initial;
            } else if (senTreep->hasFinal()) {
                UASSERT_OBJ(!senTreep->sensesp()->nextp(), activep,
                            "'final' logic with additional sensitivities");
                logicClassp = &result.m_final;
            } else if (senTreep->hasCombo()) {
                UASSERT_OBJ(!senTreep->sensesp()->nextp(), activep,
                            "combinational logic with additional sensitivities");
                if (activep->isPostponed()) {
                    UASSERT_OBJ(!activep->procsp()->nextp(), activep,
                                "AlwaysPostponed must be alone under its active");
                    logicClassp = &result.m_postponed;
                } else {
                    logicClassp = &result.m_comb;
                }
            } else {
                UASSERT_OBJ(senTreep->hasClocked(), activep, "What else could it be?");
                if (VN_IS(activep->procsp(), AlwaysObserved)) {
                    logicClassp = &result.m_observed;
                } else if (VN_IS(activep->procsp(), AlwaysReactive)
                           || isReNbaCommit(netlistp, activep->procsp())) {
                    logicClassp = &result.m_reactive;
                } else {
                    logicClassp = &result.m_clocked;
                }
            }
            // Move the processes to their class, the AstActive is no longer needed
            while (AstNodeProcedure* const procp = activep->procsp()) {
                procp->unlinkFrBack();
                // Only combinational logic has implicit sensitivities
                std::unordered_set<const AstVarScope*> implicitSensitivities;
                util::ReadRangesList triggers;
                std::vector<AstNodeExpr*> handleps;  // See assignedThrough
                if (senTreep->hasCombo()) {
                    if (logicClassp == &result.m_comb) {
                        handleps = util::assignedThrough(procp, virtIfaceSetVars);
                    }
                    const size_t excludedBefore = selfWritten;
                    implicitSensitivities = util::computeImplicitSensitivities(
                        procp, soleWriters, selfWritten, triggers, &loopSteps, &vifReads);
                    const AstAlways* const alwaysp = VN_CAST(procp, Always);
                    if (alwaysp && alwaysp->comboStar() && selfWritten != excludedBefore) {
                        // An 'always @*' leaving out its pending reports waits for a change of
                        // what else it reads, not running at time zero (IEEE 1800-2023 9.4.2.2),
                        // as an 'always @' of those does, so make it so clocked logic
                        result.m_clocked.add(
                            {scopep,
                             util::changeSenTree(finder, procp, implicitSensitivities, triggers,
                                                 VEdgeType::ET_CHANGED, handleps),
                             procp,
                             {}});
                        continue;
                    }
                    if (alwaysp && alwaysp->userComb() && selfWritten != excludedBefore) {
                        // An always_comb reading what it writes runs once at time zero, and then
                        // once per change of what it is sensitive to (IEEE 1800-2023
                        // 9.2.2.2.2). Comb logic may run more often, as its result does not
                        // depend on that, but this one's does. So make it hybrid logic run by
                        // changes only, which also run once at time zero, when the 'act' region
                        // first runs; it is not settled in 'stl', which would run it again. One
                        // sensitive to nothing runs at time zero only.
                        if (implicitSensitivities.empty() && triggers.empty()
                            && handleps.empty()) {
                            result.m_initial.add({scopep, senTreep, procp, {}});
                        } else {
                            result.m_changed.add(
                                {scopep,
                                 util::changeSenTree(finder, procp, implicitSensitivities,
                                                     triggers, VEdgeType::ET_HYBRID, handleps),
                                 procp,
                                 {}});
                        }
                        continue;
                    }
                }
                // Logic run by changes of bits of variables it writes, or of the virtual
                // interfaces it assigns members through, is hybrid logic
                if ((!triggers.empty() || !handleps.empty()) && logicClassp == &result.m_comb) {
                    result.m_hybrid.add({scopep,
                                         util::changeSenTree(finder, procp, {}, triggers,
                                                             VEdgeType::ET_HYBRID, handleps),
                                         procp, std::move(implicitSensitivities)});
                    continue;
                }
                for (const auto& pair : triggers) implicitSensitivities.emplace(pair.first);
                // Logic without sensitivities runs once, with the rest of the model
                const bool rtmdComb = logicClassp == &result.m_comb && procp->rtmdOnlyComb()
                                      && !implicitSensitivities.empty();
                (rtmdComb ? result.m_rtmdComb : *logicClassp)
                    .add({scopep, senTreep, procp, std::move(implicitSensitivities)});
            }
            VL_DO_DANGLING(deleter.pushDeletep(activep->unlinkFrBack()), activep);
        }
    });

    util::findCalleeAccesses(netlistp, result);

    V3Stats::addStat("Scheduling, always_comb self-written sensitivities", selfWritten);
    V3Stats::addStat("Scheduling, steps through loops of always_comb left", loopSteps.m_left);
    V3Stats::addStat("Scheduling, always_comb with too many steps through loops",
                     loopSteps.m_exceeded);
    V3Stats::addStatSum("Scheduling, logic search steps", searchSteps);

    return result;
}

//============================================================================
// Simple ordering in source order

void orderSequentially(AstCFunc* funcp, ProcessList& procList) {
    // Create new subfunc for scope
    const auto createNewSubFuncp = [&](AstScope* const scopep, AstCFunc* const callerp) {
        const string subName{funcp->name() + "__" + scopep->nameDotless()};
        AstCFunc* const subFuncp = new AstCFunc{scopep->fileline(), subName, scopep};
        subFuncp->isLoose(true);
        subFuncp->isConst(false);
        subFuncp->declPrivate(true);
        subFuncp->slow(funcp->slow());
        scopep->addBlocksp(subFuncp);
        callerp->addStmtsp(util::callVoidFunc(subFuncp));
        return subFuncp;
    };
    const VNUser1InUse user1InUse;  // AstScope -> AstCFunc: the sub-function for the scope
    const VNUser2InUse user2InUse;  // AstScope -> int: sub-function counter used for names
    for (const Process& process : procList) {
        AstScope* const scopep = process.m_scopep;
        AstNodeProcedure* const procp = process.m_procp;
        // Create a sub-function per scope so we can V3Combine them later
        if (!scopep->user1p()) scopep->user1p(createNewSubFuncp(scopep, funcp));
        // Add statements to sub-function
        auto* subFuncp = VN_AS(scopep->user1p(), CFunc);
        if (AstNodeStmt* const bodyp = procp->stmtsp()) {
            bodyp->unlinkFrBackWithNext();
            // If the process is suspendable, we need a separate function (a coroutine)
            if (procp->isSuspendable()) {
                funcp->slow(false);
                subFuncp = createNewSubFuncp(scopep, funcp);
                subFuncp->name(subFuncp->name() + "__Vtiming__" + cvtToStr(scopep->user2Inc()));
                subFuncp->rtnType("VlCoroutine");
                const AstInitial* const initialp = VN_CAST(procp, Initial);
                if (initialp && initialp->inReactive()) subFuncp->isProgramInitial(true);
            } else if (procp->needsVlProcess() && VN_IS(procp, Initial)) {
                // An initial block seen as a std::process gets its own function too, not to be
                // one process with the others. Called from theirs, so all run in order.
                subFuncp->setNeedsVlProcess();
                subFuncp = createNewSubFuncp(scopep, subFuncp);
                subFuncp->name(subFuncp->name() + "__Vprocess__" + cvtToStr(scopep->user2Inc()));
                subFuncp->setNewVlProcess();
            }
            subFuncp->addStmtsp(bodyp);
            if (procp->needsVlProcess()) subFuncp->setNeedsVlProcess();
            // These hold a single process, so are complete here
            if (subFuncp != scopep->user1p()) util::splitCheck(subFuncp);
        }
    }
    // Split sub-functions once complete
    for (const Process& process : procList) {
        AstScope* const scopep = process.m_scopep;
        if (AstCFunc* const subFuncp = VN_AS(scopep->user1p(), CFunc)) {
            util::splitCheck(subFuncp);
            scopep->user1p(nullptr);
        }
    }
    procList.deleteProcesses();
}

//============================================================================
// Copies of the continuous drivers of kept ports (see V3Inst), and of the variables computed
// from kept ports, where the driver is the sole one and can be read at any time

class KeptPortDriversVisitor final : public VNVisitorConst {
    // NODE STATE
    //  AstVarScope::user1()  -> int.  Number of writes, while constructing

    // STATE
    // Continuous assignments of a whole variable from a plain value, in netlist order
    std::vector<std::pair<const AstVarScope*, AstNodeExpr*>> m_assigns;
    std::unordered_map<const AstVarScope*, AstNodeExpr*> m_drivers;  // Owned copies of drivers

    // METHODS
    // Whether the expression can be read before initial blocks have run: a pure function of
    // variables and constants of integral or packed types, so dereferences no object. This
    // includes selecting an element of an unpacked array, which is static storage.
    static bool isPlainValue(AstNodeExpr* exprp) {
        return !exprp->exists([](AstNode* nodep) {
            if (!nodep->isPure()) return true;
            if (!VN_IS(nodep, Const) && !VN_IS(nodep, VarRef) && !VN_IS(nodep, NodeUniop)
                && !VN_IS(nodep, NodeBiop) && !VN_IS(nodep, NodeTriop)) {
                return true;
            }
            return !nodep->dtypep()->skipRefp()->isIntegralOrPacked();
        });
    }

    // VISITORS
    void visit(AstAlways* nodep) override {
        if (nodep->keyword() == VAlwaysKwd::CONT_ASSIGN) {
            for (AstNodeStmt* const stmtp : nodep->stmtspList()) {
                AstAssignW* const assignp = VN_CAST(stmtp, AssignW);
                if (!assignp) continue;
                const AstVarRef* const lhsp = VN_CAST(assignp->lhsp(), VarRef);
                if (!lhsp || !isPlainValue(assignp->rhsp())) continue;
                m_assigns.emplace_back(lhsp->varScopep(), assignp->rhsp());
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (nodep->access().isWriteOrRW()) nodep->varScopep()->user1Inc();
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit KeptPortDriversVisitor(AstNetlist* netlistp) {
        const VNUser1InUse user1InUse;
        iterateConst(netlistp);
        // The variables with a sole driver, and the ones reading each of them
        std::unordered_set<const AstVarScope*> sole;
        for (const std::pair<const AstVarScope*, AstNodeExpr*>& assign : m_assigns) {
            if (assign.first->user1() == 1) sole.emplace(assign.first);
        }
        std::unordered_map<const AstVarScope*, std::vector<const AstVarScope*>> readers;
        std::vector<const AstVarScope*> pending;  // Used, readers not yet visited
        for (const std::pair<const AstVarScope*, AstNodeExpr*>& assign : m_assigns) {
            if (!sole.count(assign.first)) continue;
            assign.second->foreach([&](const AstVarRef* refp) {
                if (sole.count(refp->varScopep())) {
                    readers[refp->varScopep()].push_back(assign.first);
                }
            });
            if (assign.first->varp()->keepPort()) pending.push_back(assign.first);
        }
        // Used are the kept ports and what is computed from them
        std::unordered_set<const AstVarScope*> used{pending.begin(), pending.end()};
        while (!pending.empty()) {
            const AstVarScope* const vscp = pending.back();
            pending.pop_back();
            const auto it = readers.find(vscp);
            if (it == readers.end()) continue;
            for (const AstVarScope* const readerp : it->second) {
                if (used.emplace(readerp).second) pending.push_back(readerp);
            }
        }
        // Copied, as scheduling then moves and transforms the logic
        for (const std::pair<const AstVarScope*, AstNodeExpr*>& assign : m_assigns) {
            if (!used.count(assign.first)) continue;
            m_drivers.emplace(assign.first, assign.second->cloneTree(false));
        }
    }
    ~KeptPortDriversVisitor() override { clear(); }
    // Delete the copies, before the tree is checked for leaked nodes
    void clear() {
        for (std::pair<const AstVarScope* const, AstNodeExpr*>& driver : m_drivers) {
            VL_DO_DANGLING(driver.second->deleteTree(), driver.second);
        }
        m_drivers.clear();
    }
    const std::unordered_map<const AstVarScope*, AstNodeExpr*>& drivers() const {
        return m_drivers;
    }
};

//============================================================================
// Create simply ordered functions

// The primary input a static initializer statement assigns, if any
static const AstVar* primaryInputAssigned(const AstNode* stmtp) {
    const AstNodeAssign* const assignp = VN_CAST(stmtp, NodeAssign);
    if (!assignp) return nullptr;
    // Unpacked arrays are assigned by element
    const AstNode* lhsp = assignp->lhsp();
    while (const AstArraySel* const selp = VN_CAST(lhsp, ArraySel)) lhsp = selp->fromp();
    const AstVarRef* const refp = VN_CAST(lhsp, VarRef);
    const AstVar* const varp = refp ? refp->varp() : nullptr;
    return varp && varp->isPrimaryIO() && varp->isNonOutput() ? varp : nullptr;
}

// Move the default values of primary inputs (see V3Inst) from the static initializers into a
// function called when the model is constructed, so before the user writes them
void createCtorInit(AstNetlist* netlistp, LogicClasses& logicClasses) {
    AstCFunc* funcp = nullptr;
    ProcessList others;
    for (const Process& process : logicClasses.m_static) {
        AstNodeProcedure* const procp = process.m_procp;
        if (!VN_IS(procp, InitialStatic) || !primaryInputAssigned(procp->stmtsp())) {
            others.add(process);
            continue;
        }
        for (const AstNode* stmtp = procp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            UASSERT_OBJ(primaryInputAssigned(stmtp)
                            && VN_AS(stmtp, NodeAssign)->rhsp()->isConstantTree(),
                        stmtp, "Primary input default value should be a constant assignment");
        }
        if (!funcp) {
            AstScope* const scopeTopp = netlistp->topScopep()->scopep();
            funcp = new AstCFunc{netlistp->fileline(), "_ctor_primary_defaults", scopeTopp, ""};
            funcp->isStatic(false);
            funcp->isLoose(true);
            funcp->slow(true);
            funcp->isConst(false);
            funcp->declPrivate(true);
            // Called by the constructor, see V3CCtors
            funcp->entryPoint(true);
            scopeTopp->addBlocksp(funcp);
            netlistp->ctorInitp(funcp);
        }
        funcp->addStmtsp(procp->stmtsp()->unlinkFrBackWithNext());
        VL_DO_DANGLING(procp->deleteTree(), procp);
    }
    logicClasses.m_static = std::move(others);
}

AstCFunc* createStatic(AstNetlist* netlistp, LogicClasses& logicClasses) {
    AstCFunc* const funcp = netlistp->evalFuncp(VEval::STATIC);

    // Level-based module sorting can reorder packages so that an importing
    // package runs before the imported one.  Re-sort package entries by source
    // file position to restore compilation order (IEEE 1800-2023 26.3).
    ProcessList& procList = logicClasses.m_static;
    std::stable_sort(procList.begin(), procList.end(), [](const Process& a, const Process& b) {
        const AstNodeModule* const modAp = a.m_scopep->modp();
        const AstNodeModule* const modBp = b.m_scopep->modp();
        const bool isPkgA = VN_IS(modAp, Package);
        const bool isPkgB = VN_IS(modBp, Package);
        if (isPkgA != isPkgB) return isPkgA;  // Packages before non-packages
        if (isPkgA && isPkgB) {
            // Sort packages by source file position (compilation order)
            return modAp->fileline()->operatorCompare(*modBp->fileline()) < 0;
        }
        return false;  // Both non-package: preserve original order
    });

    orderSequentially(funcp, procList);
    return funcp;  // Not splitting yet as it is not final
}

void createInitial(AstNetlist* netlistp, LogicClasses& logicClasses) {
    AstCFunc* const funcp = netlistp->evalFuncp(VEval::INITIAL);
    orderSequentially(funcp, logicClasses.m_initial);
    util::splitCheck(funcp);
}

void createPostponed(AstNetlist* netlistp, LogicClasses& logicClasses) {
    AstCFunc* const funcp = netlistp->evalFuncp(VEval::POSTPONED);
    orderSequentially(funcp, logicClasses.m_postponed);
    util::splitCheck(funcp);
}

void createFinal(AstNetlist* netlistp, LogicClasses& logicClasses) {
    AstCFunc* const funcp = netlistp->evalFuncp(VEval::FINAL);
    orderSequentially(funcp, logicClasses.m_final);
    util::splitCheck(funcp);
}

//============================================================================
// Helper that creates virtual interface value-change triggers

void addVirtIfaceTriggerAssignments(AstNetlist* netlistp, AstCFunc* initFuncp,
                                    const VirtIfaceTriggers& virtIfaceTriggers,
                                    uint32_t firstIndex, const TriggerKit& trigKit) {
    if (trigKit.gating()) {
        std::vector<AstVarScope*> vscps;
        for (const auto& entry : virtIfaceTriggers.m_triggers) vscps.push_back(entry.m_vscp);
        trigKit.addGatedValueChangeTriggerAssignments(netlistp, initFuncp, vscps, firstIndex);
        return;
    }
    uint32_t index = firstIndex;
    for (const auto& entry : virtIfaceTriggers.m_triggers) {
        trigKit.addValueChangeTriggerAssignment(netlistp, initFuncp, entry.m_vscp, index);
        ++index;
    }
}

// Order the combinational logic to create the 'stl' region
void createSettle(AstNetlist* netlistp, AstCFunc* const initFuncp, SenExprBuilder& senExprBulider,
                  LogicClasses& logicClasses, const CovergroupRefBindings& cgRefBindings,
                  const VirtIfaceReads& vifReads) {
    // Clone, because ordering is destructive, but we still need them for the other regions
    ProcessList comb = logicClasses.m_comb.clone();
    ProcessList hybrid = logicClasses.m_hybrid.clone();

    // We have an extra trigger denoting this is the first iteration of the settle loop
    TriggerKit::ExtraTriggers extraTriggers;
    const uint32_t firstIterationTrigger = extraTriggers.allocate("first iteration");

    // Gather the relevant sensitivity expressions and create the trigger kit
    const auto& senTreeps = getSenTreesUsedBy({&comb, &hybrid});
    const TriggerKit trigKit = TriggerKit::create(netlistp, initFuncp, senExprBulider, {},
                                                  senTreeps, "stl", extraTriggers, true, false);
    util::splitCheck(trigKit.compBasep());

    // Add trigger indices (comb has none, so only do the hybrid)
    addTriggerIndices(hybrid, trigKit, false);

    // First trigger is for pure combinational triggers (first iteration)
    const uint32_t inputChanged = trigKit.extraTriggerIndex(firstIterationTrigger);

    // Create and the body function
    const std::set<uint32_t> inputChangedTriggers{inputChanged};
    AstCFunc* const stlFuncp
        = V3Order::order({&comb, &hybrid}, trigKit, trigKit.vscp(), cgRefBindings, vifReads, "stl",
                         false, true, [&](const AstVarScope*) { return &inputChangedTriggers; });
    util::splitCheck(stlFuncp);

    // Create the region evaluation function
    createEvalRegion(  //
        netlistp, VEval::STL, firstIterationTrigger, trigKit,
        // Use trigger
        trigKit.vscp(), nullptr,
        // Explicit condition
        // Prep statements: Compute the current 'stl' triggers
        [&trigKit] {
            AstNodeStmt* const stmtp = trigKit.newCompBaseCall();
            if (stmtp) stmtp->addNext(trigKit.newDumpCall(trigKit.vscp(), trigKit.name(), true));
            return stmtp;
        }(),
        // Work statements: Invoke the 'stl' function
        util::callVoidFunc(stlFuncp));
}

// Order the combinational logic computing values observable only via the RTMD.
void createRtmdcombRegion(AstNetlist* netlistp, LogicClasses& logicClasses,
                          const CovergroupRefBindings& cgRefBindings,
                          const VirtIfaceReads& vifReads) {
    AstCFunc* const bodyp = V3Order::orderUntriggered({&logicClasses.m_rtmdComb}, cgRefBindings,
                                                      vifReads, "rtmdcomb");
    util::splitCheck(bodyp);
    netlistp->evalFuncp(VEval::RTMDCOMB)->addStmtsp(util::callVoidFunc(bodyp));
}

// Skip the processes marked by markSkippable if nothing they read changed since they last ran
void applySkips(ProcessList& processes) {
    for (const Process& process : processes) {
        if (!process.m_skipp) continue;
        AstNodeProcedure* const procp = process.m_procp;
        FileLine* const flp = procp->fileline();
        AstNodeStmt* const bodyp = procp->stmtsp()->unlinkFrBackWithNext();
        const auto newRefp = [&](AstVarScope* vscp, const VAccess& access) {
            return new AstVarRef{flp, vscp, access};
        };
        AstNodeExpr* condp = new AstNot{flp, newRefp(process.m_skipp->m_ranp, VAccess::READ)};
        AstNodeStmt* stmtsp = util::setVar(process.m_skipp->m_ranp, 1);
        for (const auto& pair : process.m_skipp->m_prevps) {
            AstNodeExpr* changedp;
            if (VN_IS(pair.first->dtypep()->skipRefp(), UnpackArrayDType)) {
                changedp = new AstCMethodHard{flp, newRefp(pair.second, VAccess::READ),
                                              VCMethod::UNPACKED_NEQ,
                                              newRefp(pair.first, VAccess::READ)};
                changedp->dtypeSetBit();
            } else {
                changedp = new AstNeq{flp, newRefp(pair.first, VAccess::READ),
                                      newRefp(pair.second, VAccess::READ)};
            }
            condp = new AstLogOr{flp, condp, changedp};
            stmtsp->addNext(new AstAssign{flp, newRefp(pair.second, VAccess::WRITE),
                                          newRefp(pair.first, VAccess::READ)});
        }
        AstIf* const ifp = new AstIf{flp, condp, stmtsp};
        ifp->addThensp(bodyp);
        procp->addStmtsp(ifp);
    }
}

//============================================================================
// Order the replicated combinational logic to create the 'ico' region

// Change detection of the public read-write variables read by 'ico' logic, in place of the 'first
// iteration' trigger of their readers, with -fico-public-change-detect. A variable triggers if it
// differs from its value at the previous trigger computation, which catches any write in between,
// or if a flag set at the end of the previous evaluation records that it then differed from that
// value or from its value at the start of that evaluation, so a later write restoring either value
// is still seen. The value written by 'ico' logic, which its readers follow, counts as seen, and
// as the value at the start.
struct IcoPublicChangeDetect final {
    AstCFunc* m_updatep = nullptr;  // Takes the values after each trigger computation
    AstCFunc* m_seenp = nullptr;  // Takes the values written by 'ico' logic after it runs
    AstCFunc* m_endp = nullptr;  // Sets the flags at the end of an evaluation
    AstCFunc* m_startp = nullptr;  // Takes the values at the start of an evaluation
    AstCFunc* m_nowp = nullptr;  // Takes the time before each trigger computation
    AstVarScope* m_atStartp = nullptr;  // Set until the first trigger computation of an evaluation
    // The previous value of each public variable whose changes are detected, which logic writing
    // the variable outside the 'ico' region also takes, as the readers it feeds follow its writes
    std::unordered_map<const AstVarScope*, AstVarScope*> m_prevps;
    // The triggers of public variables, which logic emitted after logic that may call C++ code
    // does not use alone (see createIcoRegion)
    std::vector<AstSenTree*> m_publicSenTreeps;
    // The assertion control read each temporary replaces, read again directly after logic that
    // may call C++ code or change the controls (see icoAfterCppFirstIteration)
    std::unordered_map<const AstVarScope*, AstNodeExpr*> m_ctlReadps;
    // Whether the last run of the logic pushing to a deferred assertion value queue pushed, by
    // queue
    std::unordered_map<const AstVarScope*, AstVarScope*> m_pushedps;
    std::vector<AstVarScope*> m_pushedVscps;  // Those flags, in order of creation
    AstCFunc* m_icoFuncp = nullptr;  // The 'ico' logic, once ordered
};

// Whether the formatting may format a time (%t), or has a format only known at run time
bool icoFormatsTime(const AstSFormatF* fmtp) {
    if (fmtp->exprFormat()) return true;
    bool inPct = false;
    for (const char ch : fmtp->text()) {
        if (!inPct) {
            inPct = ch == '%';
        } else if (!std::isdigit(ch) && ch != '.' && ch != '-') {
            if (std::tolower(ch) == 't') return true;
            inPct = false;
        }
    }
    return false;
}

// Whether the node makes the result of logic depend on state that the change detection of the
// variables it reads does not see, so the result can differ between evaluations reading the same
// values. The first group is listed explicitly, as those nodes are pure for optimization
// (isPure()), which only means they have no side effect within one evaluation:
// - random numbers ($random, $urandom, $urandom_range, $dist_*, randomize), drawn from generator
//   state that each call advances;
// - the command line ($test$plusargs, $value$plusargs), which C++ code can extend, and
//   $get_initial_random_seed, which C++ code can change;
// - members of class objects read or written through a handle, also when formatted with the
//   object (%p), and static members of classes, which class methods and C++ code can change
//   without the scheduler seeing it;
// - formatting of the time (%t), which uses the $timeformat settings, unless only displayed,
//   while formatting an object (%p) is hidden state also when only displayed;
// - whether a named event was triggered (.triggered), which is cleared at the start of each
//   evaluation after the time slot it was triggered in.
// C++ expressions pure for optimization, such as the assertion controls, also read state that C++
// code can change; they are judged with the whole logic by icoLogicReadsHiddenState().
// The others are the nodes not pure in their own right rather than through a child, such as a
// call to C++ code (a DPI import not declared pure, $c) or to a function that is not inlined,
// file input and output ($fopen, $fgets, $fwrite, $fdisplay...) and $system, other than outputs
// to the user: a display to the standard output, $stop or $finish, and queueing the report of a
// deferred assertion, with the push and clear of the queue the scheduler does not consider
// written. The time is handled separately, by change detected temporaries. The kinds are listed,
// as no property of a node tells whether it reads state outside the variables of the design.
bool icoReadsHiddenState(AstNode* nodep) {
    if (VN_IS(nodep, Rand) || VN_IS(nodep, RandRNG) || VN_IS(nodep, URandomRange)
        || VN_IS(nodep, NodeDistBiop) || VN_IS(nodep, NodeDistTriop) || VN_IS(nodep, TestPlusArgs)
        || VN_IS(nodep, ValuePlusArgs) || VN_IS(nodep, GetInitialRandomSeed)) {
        return true;
    }
    if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
        // A member of a virtual interface instead has its own triggers
        if (VN_IS(refp->fromp()->dtypep()->skipRefp(), ClassRefDType)) return true;
    }
    if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
        if (refp->varp()->isClassMember()) return true;
    }
    if (const AstToStringN* const strp = VN_CAST(nodep, ToStringN)) {
        if (VN_IS(strp->lhsp()->dtypep()->skipRefp(), ClassRefDType)) return true;
    }
    if (const AstSFormatF* const fmtp = VN_CAST(nodep, SFormatF)) {
        const AstDisplay* const displayp = VN_CAST(fmtp->firstAbovep(), Display);
        if (icoFormatsTime(fmtp) && !(displayp && !displayp->filep())) return true;
    }
    if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
        if (callp->method() == VCMethod::EVENT_IS_TRIGGERED) return true;
    }
    if (nodep->isPure()) return false;
    for (AstNode* childp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
        for (; childp; childp = childp->nextp()) {
            if (!childp->isPure()) return false;
        }
    }
    if (const AstDisplay* const displayp = VN_CAST(nodep, Display)) {
        return displayp->filep() != nullptr;
    }
    if (VN_IS(nodep, Stop) || VN_IS(nodep, Finish)) return false;
    if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
        const AstVarRef* const refp = VN_CAST(callp->fromp(), VarRef);
        if (refp
            && (callp->method() == VCMethod::ARRAY_PUSH_BACK
                || callp->method() == VCMethod::DYN_CLEAR)) {
            const AstVar* const varp = refp->varp();
            return !(varp->ignoreSchedWrite() && !varp->processQueue()
                     && VN_IS(varp->dtypep()->skipRefp(), QueueDType));
        }
    }
    return true;
}

// Whether the variable is compiler state the scheduler does not consider written, such as the
// queue of deferred assertion reports
bool icoIsCompilerState(const AstVar* varp) {
    return varp->isInternal() && varp->ignoreSchedWrite();
}

// The queue of deferred assertion values, compiler state, that the node pushes to or clears, or
// with 'pop' also takes a value from, if it is such an operation (see icoReadsHiddenState())
AstVarScope* icoReportQueueOp(const AstNode* nodep, bool pop = false) {
    const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard);
    if (!callp) return nullptr;
    const VCMethod method = callp->method();
    if (method != VCMethod::ARRAY_PUSH_BACK && method != VCMethod::DYN_CLEAR
        && !(pop && method == VCMethod::ARRAY_POP_FRONT)) {
        return nullptr;
    }
    const AstVarRef* const refp = VN_CAST(callp->fromp(), VarRef);
    if (!refp) return nullptr;
    const AstVar* const varp = refp->varp();
    if (!icoIsCompilerState(varp) || varp->processQueue()
        || !VN_IS(varp->dtypep()->skipRefp(), QueueDType)) {
        return nullptr;
    }
    return refp->varScopep();
}

// Whether the node writes a variable that design logic can read, rather than compiler state or
// an event of the compiler that only starts reports (see findIcoReportEvents())
bool icoWritesVariable(const AstNode* nodep,
                       const std::unordered_set<const AstVar*>& reportEvents) {
    return nodep->exists([&](const AstNodeVarRef* refp) {
        const AstVar* const varp = refp->varp();
        return refp->access().isWriteOrRW() && !icoIsCompilerState(varp)
               && !reportEvents.count(varp);
    });
}

// Whether the node takes a value from compiler state, such as a value of a deferred assertion
// report taken from its queue
bool icoTakesCompilerState(const AstNode* nodep) {
    const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard);
    if (!callp || callp->method() != VCMethod::ARRAY_POP_FRONT) return false;
    const AstVarRef* const refp = VN_CAST(callp->fromp(), VarRef);
    return refp && icoIsCompilerState(refp->varp());
}

// The events of the compiler whose triggering only starts outputs to the user, such as the one
// flushing the queue of deferred assertion reports when every action of those assertions is a
// report: all the logic sensitive to the event writes no variable other than compiler state, does
// nothing hidden other than outputs and operating on compiler state, and only formats the values
// it takes from compiler state, as the impurity of taking them must not hide that of their user.
// The only such events are those V3Assert creates for deferred assertions.
std::unordered_set<const AstVar*> findIcoReportEvents(const LogicRegions& regions) {
    std::unordered_set<const AstVar*> eventps;
    std::unordered_set<const AstVar*> statefulps;
    const auto reportOnly = [](AstNode* logicp) {
        return !logicp->exists([](AstNode* nodep) {
            if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
                return refp->access().isWriteOrRW() && !icoIsCompilerState(refp->varp());
            }
            // A display to a file writes it whatever its operands are. Defensive: such a display
            // is also not pure in its own right, or takes a value checked below
            if (const AstDisplay* const displayp = VN_CAST(nodep, Display)) {
                if (displayp->filep()) return true;
            }
            if (!VN_IS(nodep, SFormatF) && !VN_IS(nodep, SFormatArg)) {
                for (AstNode* childp :
                     {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
                    for (; childp; childp = childp->nextp()) {
                        if (icoTakesCompilerState(childp)) return true;
                    }
                }
            }
            if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
                const AstVarRef* const refp = VN_CAST(callp->fromp(), VarRef);
                if (refp && icoIsCompilerState(refp->varp())) return false;
            }
            return icoReadsHiddenState(nodep);
        });
    };
    for (const ProcessList* const listp :
         {&regions.m_pre, &regions.m_act, &regions.m_nba, &regions.m_obs, &regions.m_react}) {
        for (const Process& process : *listp) {
            if (!process.m_senTreep) continue;
            process.m_senTreep->foreach([&](const AstVarRef* refp) {
                const AstVar* const varp = refp->varp();
                const AstBasicDType* const basicp = varp->basicp();
                if (!varp->isInternal() || !basicp || !basicp->isEvent()) return;
                eventps.emplace(varp);
                if (!reportOnly(process.m_procp)) statefulps.emplace(varp);
            });
        }
    }
    for (const AstVar* const varp : statefulps) eventps.erase(varp);
    return eventps;
}

// Whether the logic reads hidden state (see icoReadsHiddenState()). A C++ expression pure for
// optimization reads state that C++ code can change, such as the assertion controls, so is hidden
// state too, unless it only decides whether outputs to the user run: an assertion with only
// reports reports when its logic runs, as other outputs, while one with actions writing variables
// must see the controls in every evaluation. So are those in an If writing no variable, such as
// the $assertkill count a deferred assertion keeps in compiler state to drop its reports. Each If
// is walked for its writes, which is linear in the logic for each level of If nesting, and the
// logic of an input is small.
bool icoLogicReadsHiddenState(AstNode* logicp,
                              const std::unordered_set<const AstVar*>& reportEvents) {
    std::unordered_set<const AstCExpr*> outputCondps;
    logicp->foreach([&](const AstIf* ifp) {
        if (icoWritesVariable(ifp, reportEvents)) return;
        ifp->foreach([&](const AstCExpr* exprp) { outputCondps.emplace(exprp); });
    });
    return logicp->exists([&](AstNode* nodep) {
        if (const AstCExpr* const exprp = VN_CAST(nodep, CExpr)) {
            if (!outputCondps.count(exprp)) return true;
        }
        return icoReadsHiddenState(nodep);
    });
}

// Replace the reads of the time in the logic with temporaries taking it before each trigger
// computation, one per kind of read, so the logic reading the time runs when it advanced once
// they are change detected. Returns the temporaries.
std::vector<AstVarScope*> replaceIcoTimeReads(AstNetlist* netlistp, ProcessList& logic,
                                              IcoPublicChangeDetect& result) {
    FileLine* const flp = netlistp->fileline();
    // The kinds of reads are few ($time and $realtime in each time unit), so are searched
    std::vector<std::pair<const AstNodeExpr*, AstVarScope*>> nowVscps;
    for (Process& process : logic) {
        std::vector<AstNodeExpr*> timeps;
        process.m_procp->foreach([&](AstTime* timep) { timeps.push_back(timep); });
        process.m_procp->foreach([&](AstTimeD* timep) { timeps.push_back(timep); });
        for (AstNodeExpr* const timep : timeps) {
            const auto it = std::find_if(nowVscps.begin(), nowVscps.end(), [&](const auto& pair) {
                return timep->sameTree(pair.first);
            });
            AstVarScope* nowp = it == nowVscps.end() ? nullptr : it->second;
            if (!nowp) {
                if (!result.m_nowp) {
                    result.m_nowp = util::makeSubFunction(netlistp, "_ico_public_now", false);
                }
                nowp = netlistp->topScopep()->createTemp(
                    "__VicoPublicNow" + std::to_string(nowVscps.size()), timep->dtypep());
                AstNodeExpr* const valuep = timep->cloneTree(false);
                result.m_nowp->addStmtsp(
                    new AstAssign{flp, new AstVarRef{flp, nowp, VAccess::WRITE}, valuep});
                nowVscps.emplace_back(valuep, nowp);
            }
            timep->replaceWith(new AstVarRef{flp, nowp, VAccess::READ});
            VL_DO_DANGLING(timep->deleteTree(), timep);
            process.m_implicitSen.emplace(nowp);
        }
    }
    std::vector<AstVarScope*> vscps;
    for (const auto& pair : nowVscps) vscps.push_back(pair.second);
    return vscps;
}

// Whether 'ico' logic only computes values: assignments, control flow, and pure expressions
// reading no hidden state, so running it again on the same inputs only writes the values it
// wrote. Any other logic, such as an output to the user, an event trigger, an assertion, or a
// call to a function, keeps running at every evaluation, as without -fico-public-change-detect,
// so its effects repeat as they do then.
bool icoNodeOnlyComputes(AstNode* nodep, const std::unordered_set<const AstVar*>& reportEvents);
bool icoLogicOnlyComputes(AstNode* logicp, const std::unordered_set<const AstVar*>& reportEvents) {
    AstNode* offendingp = nullptr;
    logicp->exists([&](AstNode* nodep) {
        if (nodep == logicp) return false;
        if (!icoNodeOnlyComputes(nodep, reportEvents)) {
            offendingp = nodep;
            return true;
        }
        return false;
    });
    if (offendingp && v3Global.opt.stats()) {
        std::string kind = offendingp->typeName();
        if (const AstStmtExpr* const stmtp = VN_CAST(offendingp, StmtExpr)) {
            kind += std::string{"/"} + stmtp->exprp()->typeName();
            if (const AstCMethodHard* const callp = VN_CAST(stmtp->exprp(), CMethodHard)) {
                kind += std::string{"/"} + callp->method().ascii();
            }
        }
        // The start of the text of a C++ expression, up to a call
        if (const AstCExpr* const cexprp = VN_CAST(offendingp, CExpr)) {
            for (const AstNode* itemp = cexprp->nodesp(); itemp; itemp = itemp->nextp()) {
                if (const AstText* const textp = VN_CAST(itemp, Text)) {
                    kind += "/" + textp->text().substr(0, textp->text().find('('));
                    break;
                }
            }
        }
        V3Stats::addStatSum("Scheduling, 'ico' logic not only computing, first node: " + kind, 1);
    }
    return !offendingp;
}

// Whether the node does more than compute a value, so logic with it is not skipped (see
// icoLogicOnlyComputes())
bool icoNodeHasEffect(AstNode* nodep, const std::unordered_set<const AstVar*>& reportEvents) {
    // Starting the reports of deferred assertions, which only happens with their values
    // pushed to their queues
    if (const AstFireEvent* const firep = VN_CAST(nodep, FireEvent)) {
        const AstVarRef* const refp = VN_CAST(firep->operandp(), VarRef);
        return !(refp && reportEvents.count(refp->varp()));
    }
    // Values of deferred assertions pushed to and cleared from their queues, which are
    // handled by the triggers of their readers (see analyzeIcoPublic())
    if (const AstStmtExpr* const stmtp = VN_CAST(nodep, StmtExpr)) {
        if (icoReportQueueOp(stmtp->exprp())) return false;
        // A call to a DPI import declared pure, judged below
        return !VN_IS(stmtp->exprp(), NodeCCall);
    }
    if (icoReportQueueOp(nodep)) return false;
    // The assertion controls are change detected temporaries, other C++ expressions are not
    if (const AstCExpr* const cexprp = VN_CAST(nodep, CExpr)) return !cexprp->assertCtl();
    if (VN_IS(nodep, NodeStmt)) {
        return !(VN_IS(nodep, Assign) || VN_IS(nodep, AssignW) || VN_IS(nodep, If)
                 || VN_IS(nodep, Case) || VN_IS(nodep, Loop) || VN_IS(nodep, LoopTest)
                 || VN_IS(nodep, JumpBlock) || VN_IS(nodep, JumpGo) || VN_IS(nodep, Begin)
                 || VN_IS(nodep, Comment));
    }
    if (AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall)) {
        // Only a call to a DPI import declared pure, which depends only on its arguments
        // (IEEE 1800-2023 35.5.2). A function called may write variables it does not
        // show here.
        const AstCFunc* const funcp = callp->funcp();
        return !(funcp->dpiImportWrapper() && callp->isPure());
    }
    if (VN_IS(nodep, NodeExpr)) return !nodep->isPure() || icoReadsHiddenState(nodep);
    return false;
}

// Whether the node is allowed in logic that only computes
bool icoNodeOnlyComputes(AstNode* nodep, const std::unordered_set<const AstVar*>& reportEvents) {
    return !icoNodeHasEffect(nodep, reportEvents);
}

// The variables feeding logic whose result depends on hidden state: the ones it reads, and those
// the logic computing them reads. Also collects the variables read by the logic, in order, and
// those it writes.
std::unordered_set<const AstVarScope*> findIcoHiddenStateFed(
    const ProcessList& logic, const std::unordered_set<const AstVar*>& reportEvents,
    std::vector<AstVarScope*>& readVscps, std::unordered_set<const AstVarScope*>& writtenVscps) {
    size_t nNotOnlyComputes = 0;
    std::vector<size_t> readStarts;  // Where the reads of each process start in readVscps
    std::unordered_map<const AstVarScope*, std::vector<size_t>> writerIndices;
    std::unordered_set<const AstVarScope*> fedVscps;
    std::vector<const AstVarScope*> pendingVscps;
    for (const Process& process : logic) {
        const size_t index = readStarts.size();
        readStarts.push_back(readVscps.size());
        const bool readsHidden = icoLogicReadsHiddenState(process.m_procp, reportEvents);
        const bool notOnlyComputes
            = !readsHidden && !icoLogicOnlyComputes(process.m_procp, reportEvents);
        if (notOnlyComputes) ++nNotOnlyComputes;
        const bool hidden = readsHidden || notOnlyComputes;
        process.m_procp->foreach([&](const AstVarRef* refp) {
            AstVarScope* const vscp = refp->varScopep();
            if (refp->access().isWriteOrRW()) {
                writerIndices[vscp].push_back(index);
                writtenVscps.emplace(vscp);
            }
            if (refp->access().isReadOrRW()) {
                readVscps.push_back(vscp);
                if (hidden && fedVscps.emplace(vscp).second) pendingVscps.push_back(vscp);
            }
        });
    }
    readStarts.push_back(readVscps.size());
    V3Stats::addStat("Scheduling, 'ico' logic on first iteration: not only computing",
                     nNotOnlyComputes);
    // Walk back through the processes writing them. Each process and each variable is visited at
    // most once, so this is linear in the number of references.
    std::vector<bool> visited(readStarts.size(), false);
    while (!pendingVscps.empty()) {
        const AstVarScope* const vscp = pendingVscps.back();
        pendingVscps.pop_back();
        const auto it = writerIndices.find(vscp);
        if (it == writerIndices.end()) continue;
        for (const size_t index : it->second) {
            if (visited[index]) continue;
            visited[index] = true;
            for (size_t i = readStarts[index]; i < readStarts[index + 1]; ++i) {
                if (fedVscps.emplace(readVscps[i]).second) pendingVscps.push_back(readVscps[i]);
            }
        }
    }
    return fedVscps;
}

// What the change detection of the public variables needs to know about the logic
struct IcoPublicAnalysis final {
    // Temporaries replacing the reads of the time, then those of the assertion controls
    std::vector<AstVarScope*> m_nowVscps;
    size_t m_nCtls = 0;  // Temporaries replacing the reads of the assertion controls
    // Public variables written by the logic, whose changes also trigger their writers
    std::vector<AstVarScope*> m_outVscps;
    // A variable each writer of such a variable reads, standing for its change
    std::unordered_map<const AstVarScope*, AstVarScope*> m_outFlagps;
    std::vector<AstVarScope*> m_readVscps;  // Variables read by the logic, in order
    std::unordered_set<const AstVarScope*> m_writtenVscps;  // Variables written by the logic
    // Variables feeding logic whose result depends on hidden state
    std::unordered_set<const AstVarScope*> m_hiddenFedVscps;
    // A flag read by each piece of logic pushing deferred assertion values, and their queues
    std::vector<std::pair<AstVarScope*, std::vector<AstVarScope*>>> m_reportReaders;
};

// Whether the 'ico' region may detect the changes of top level input 'vscp' itself: not if the
// design writes it, as the 'previous value' would get out of sync, if forceable, as the actual
// value is not visible, nor for unpacked arrays or SystemC types, which lack the '!=' needed.
// With -fico-public-change-detect it does not either for an input feeding logic reading hidden
// state (see analyzeIcoPublic).
bool icoInputChangeDetectable(const AstVarScope* vscp) {
    const AstVar* const varp = vscp->varp();
    return v3Global.opt.fIcoChangeDetect().isTrue() && varp->isPrimaryInish()
           && !varp->icoMaybeWritten() && !varp->isForced()
           && !VN_IS(vscp->dtypep()->skipRefp(), UnpackArrayDType) && !varp->isSc();
}

// Whether the input change detection is only there for -fico-public-change-detect: with --vpi,
// it is otherwise off, and the logic reading the top level inputs runs at every evaluation
bool icoInputDetectForPublic() {
    return v3Global.opt.fIcoPublicChangeDetect() && v3Global.opt.vpi()
           && v3Global.opt.fIcoChangeDetect().isDefault();
}

// The variables written in functions, such as DPI exports, functions they call and class
// methods, directly or through a reference or output argument, rather than in the logic the
// scheduler orders. Visits each node once. Called before scheduling creates its own functions.
class SchedFuncWrittenVisitor final : public VNVisitorConst {
    std::unordered_set<const AstVar*>& m_varpsr;  // The variables written
    // Functions committing nonblocking assignments the scheduler orders, if not counted
    std::unordered_set<const AstCFunc*> m_commits;
    const bool m_withoutCommits;  // Not counting those, nor processes that suspend
    bool m_collect = false;  // Under a function, or the arguments of a call to one

    void visit(AstNbaEnqueue* nodep) override {
        if (!m_withoutCommits) iterateChildrenConst(nodep);
    }
    void visit(AstCFunc* nodep) override {
        // A process that suspends runs as a coroutine, which the scheduler resumes
        if (m_commits.count(nodep) || (m_withoutCommits && nodep->isCoroutine())) return;
        VL_RESTORER(m_collect);
        m_collect = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        VL_RESTORER(m_collect);
        // The outputs of a DPI import are results its caller assigns, as are all for the reuse
        // of a library, which follows the calls
        if (!nodep->funcp()->dpiImportWrapper() && !m_withoutCommits) m_collect = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstVarRef* nodep) override {
        if (m_collect && nodep->access().isWriteOrRW()) m_varpsr.emplace(nodep->varp());
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    SchedFuncWrittenVisitor(AstNetlist* netlistp, std::unordered_set<const AstVar*>& varps,
                            bool withoutCommits)
        : m_varpsr{varps}
        , m_withoutCommits{withoutCommits} {
        if (withoutCommits) {
            netlistp->foreach(
                [&](const AstNbaEnqueue* enqp) { m_commits.emplace(enqp->funcp()); });
        }
        iterateConst(netlistp);
    }
};
// With 'withoutCommits', not counting the commits of nonblocking assignments the scheduler orders
std::unordered_set<const AstVar*> collectFuncWrittenVarps(AstNetlist* netlistp,
                                                          bool withoutCommits = false) {
    std::unordered_set<const AstVar*> varps;
    SchedFuncWrittenVisitor{netlistp, varps, withoutCommits};
    return varps;
}

// Whether a variable is assumed written from outside the model only through the VPI, which
// increments VerilatedSyms::__Vm_vpiWriteEpoch: declared public_flat_rw (or by --public-flat-rw),
// not also public or public_flat (or by --public), which C++ code may write directly, not a top
// level port, not forceable, not written in a function ('funcWrittenVarps'), not sampled and not
// a SystemC type
bool vpiWriteOnlyPublic(const AstVar* varp,
                        const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    return v3Global.opt.vpiWriteInvalidation() && varp->isSigFlatRWPublic()
           && !varp->isSigCppPublic() && !v3Global.opt.allPublic() && !varp->isPrimaryIO()
           && !varp->isForced() && !varp->isForceable() && !varp->isWrittenByDpi()
           && !funcWrittenVarps.count(varp) && !varp->sampled() && !varp->isSc();
}

// Whether 'ico' logic does more than assign values computed by pure expressions or by DPI imports
// declared pure (IEEE 1800-2023 35.5.2), or reads state outside the variables of the design:
// random numbers and their seed, the command line, the time, class objects, the trigger state of
// an event, C++ expressions, formatting. The purity of each expression is checked once, at its
// root, so the walk is linear in the logic.
class IcoVpiEffectVisitor final : public VNVisitorConst {
    bool m_found = false;  // Found such a node
    bool m_inExpr = false;  // Under an expression whose purity was checked as a whole

    void visit(AstNodeCCall* nodep) override {
        if (!(nodep->funcp()->dpiImportWrapper() && nodep->funcp()->dpiPure())) {
            m_found = true;
            return;
        }
        // The arguments are checked by themselves
        VL_RESTORER(m_inExpr);
        m_inExpr = false;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeExpr* nodep) override {
        if (VN_IS(nodep, Time) || VN_IS(nodep, TimeD) || VN_IS(nodep, CExpr)
            || VN_IS(nodep, SFormatF) || VN_IS(nodep, TestPlusArgs) || VN_IS(nodep, ValuePlusArgs)
            || VN_IS(nodep, GetInitialRandomSeed) || nodep->isOutputter()
            || !nodep->isPredictOptimizable()) {
            m_found = true;
            return;
        }
        if (VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType)) m_found = true;
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            if (refp->varp()->isClassMember()) m_found = true;
        } else if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
            if (callp->method() == VCMethod::EVENT_IS_TRIGGERED) m_found = true;
        }
        if (!m_inExpr && !nodep->isPure()) m_found = true;
        if (m_found) return;
        VL_RESTORER(m_inExpr);
        m_inExpr = true;
        iterateChildrenConst(nodep);
    }
    // Statements other than these, such as $display, have an effect
    void visit(AstNode* nodep) override {
        if (VN_IS(nodep, NodeStmt)
            && !(VN_IS(nodep, Assign) || VN_IS(nodep, AssignW) || VN_IS(nodep, If)
                 || VN_IS(nodep, Loop) || VN_IS(nodep, LoopTest) || VN_IS(nodep, JumpBlock)
                 || VN_IS(nodep, JumpGo) || VN_IS(nodep, Begin) || VN_IS(nodep, StmtExpr)
                 || VN_IS(nodep, Comment))) {
            m_found = true;
        }
        if (!m_found) iterateChildrenConst(nodep);
    }

public:
    static bool found(AstNode* logicp) {
        IcoVpiEffectVisitor visitor;
        visitor.iterateChildrenConst(logicp);
        return visitor.m_found;
    }
};

bool icoVpiHidden(AstNode* logicp, const std::unordered_set<const AstVar*>& funcWrittenVarps);

// The variables feeding 'ico' logic icoVpiHidden judges so: the ones it reads, and those the logic
// computing them reads. Each process and each variable is visited at most once, so this is linear
// in the number of references.
std::unordered_set<const AstVarScope*>
findIcoVpiHiddenFed(const ProcessList& logic,
                    const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    std::vector<std::vector<const AstVarScope*>> reads;
    std::unordered_map<const AstVarScope*, std::vector<size_t>> writers;
    std::unordered_set<const AstVarScope*> fedVscps;
    std::vector<const AstVarScope*> pendingVscps;
    for (const Process& process : logic) {
        const size_t index = reads.size();
        reads.emplace_back();
        const bool hidden = icoVpiHidden(process.m_procp, funcWrittenVarps);
        process.m_procp->foreach([&](const AstVarRef* refp) {
            const AstVarScope* const vscp = refp->varScopep();
            if (refp->access().isWriteOrRW()) writers[vscp].push_back(index);
            if (refp->access().isReadOrRW()) {
                reads[index].push_back(vscp);
                if (hidden && fedVscps.emplace(vscp).second) pendingVscps.push_back(vscp);
            }
        });
    }
    std::vector<bool> visited(reads.size(), false);
    while (!pendingVscps.empty()) {
        const AstVarScope* const vscp = pendingVscps.back();
        pendingVscps.pop_back();
        for (const size_t index : writers[vscp]) {
            if (visited[index]) continue;
            visited[index] = true;
            for (const AstVarScope* const readp : reads[index]) {
                if (fedVscps.emplace(readp).second) pendingVscps.push_back(readp);
            }
        }
    }
    return fedVscps;
}

// Whether logic in the 'ico' region reading 'varp' gets the 'first iteration' trigger, so runs at
// every evaluation, unless the region detects its changes: a top level input, a public variable
// or a sampled one, as the 'ico' ordering in createIcoRegion falls back to
bool icoFirstIterationRead(const AstVar* varp) {
    return varp->isPrimaryInish() || varp->isSigUserRWPublic() || varp->sampled();
}

// The 'ico' logic that, without the option, runs at every evaluation through the public variables
// it reads, directly or through other 'ico' logic
std::unordered_set<const AstNodeProcedure*> findIcoPublicFed(const ProcessList& logic,
                                                             bool inputsToo) {
    std::unordered_set<const AstNodeProcedure*> publicFedps;
    std::unordered_map<const AstVarScope*, std::vector<AstNodeProcedure*>> readers;
    std::vector<const AstVarScope*> pendingVscps;
    std::unordered_set<const AstVarScope*> fedVscps;
    for (const Process& process : logic) {
        process.m_procp->foreach([&](const AstVarRef* refp) {
            if (!refp->access().isReadOrRW()) return;
            AstVarScope* const vscp = refp->varScopep();
            readers[vscp].push_back(process.m_procp);
            const AstVar* const varp = vscp->varp();
            const bool seed = (varp->isSigUserRWPublic() && !varp->isPrimaryIO())
                              || (inputsToo && icoInputChangeDetectable(vscp));
            if (seed && fedVscps.emplace(vscp).second) pendingVscps.push_back(vscp);
        });
    }
    while (!pendingVscps.empty()) {
        const AstVarScope* const vscp = pendingVscps.back();
        pendingVscps.pop_back();
        const auto it = readers.find(vscp);
        if (it == readers.end()) continue;
        for (AstNodeProcedure* const procp : it->second) {
            if (!publicFedps.emplace(procp).second) continue;
            procp->foreach([&](const AstVarRef* refp) {
                if (refp->access().isWriteOrRW() && fedVscps.emplace(refp->varScopep()).second) {
                    pendingVscps.push_back(refp->varScopep());
                }
            });
        }
    }
    return publicFedps;
}

// Replace the reads of the assertion controls in the logic running at every evaluation through
// public variables with temporaries taking them before each trigger computation, one per kind of
// read, so that logic runs when C++ code or logic outside the 'ico' region changed them once they
// are change detected. Returns the temporaries.
std::vector<AstVarScope*>
replaceIcoAssertCtlReads(AstNetlist* netlistp, ProcessList& logic,
                         const std::unordered_set<const AstNodeProcedure*>& publicFedps,
                         IcoPublicChangeDetect& result) {
    FileLine* const flp = netlistp->fileline();
    std::vector<std::pair<const AstNodeExpr*, AstVarScope*>> ctlVscps;
    // Index into 'ctlVscps' by hash, as scoped controls give a kind of read per scope
    std::unordered_multimap<V3Hash, size_t> hashIndex;
    for (Process& process : logic) {
        if (!publicFedps.count(process.m_procp)) continue;
        std::vector<AstCExpr*> readps;
        process.m_procp->foreach([&](AstCExpr* cexprp) {
            if (cexprp->assertCtl()) readps.push_back(cexprp);
        });
        for (AstCExpr* const readp : readps) {
            const V3Hash hash = V3Hasher::uncachedHash(readp);
            AstVarScope* ctlp = nullptr;
            const auto range = hashIndex.equal_range(hash);
            for (auto it = range.first; it != range.second && !ctlp; ++it) {
                if (readp->sameTree(ctlVscps[it->second].first))
                    ctlp = ctlVscps[it->second].second;
            }
            if (!ctlp) {
                if (!result.m_nowp) {
                    result.m_nowp = util::makeSubFunction(netlistp, "_ico_public_now", false);
                }
                ctlp = netlistp->topScopep()->createTemp(
                    "__VicoPublicCtl" + std::to_string(ctlVscps.size()), readp->dtypep());
                AstNodeExpr* const valuep = readp->cloneTree(false);
                result.m_nowp->addStmtsp(
                    new AstAssign{flp, new AstVarRef{flp, ctlp, VAccess::WRITE}, valuep});
                hashIndex.emplace(hash, ctlVscps.size());
                ctlVscps.emplace_back(valuep, ctlp);
                result.m_ctlReadps.emplace(ctlp, readp->cloneTree(false));
            }
            readp->replaceWith(new AstVarRef{flp, ctlp, VAccess::READ});
            VL_DO_DANGLING(readp->deleteTree(), readp);
            process.m_implicitSen.emplace(ctlp);
        }
    }
    std::vector<AstVarScope*> vscps;
    for (const auto& pair : ctlVscps) vscps.push_back(pair.second);
    return vscps;
}

// Replace the reads of the time in the logic, and find the variables feeding hidden state reads,
// which the change detection of the top level inputs also leaves out
IcoPublicAnalysis analyzeIcoPublic(AstNetlist* netlistp, ProcessList& logic,
                                   const LogicRegions& regions, IcoPublicChangeDetect& result) {
    IcoPublicAnalysis analysis;
    analysis.m_nowVscps = replaceIcoTimeReads(netlistp, logic, result);
    // The input change detection only there for the option makes the logic reading the top
    // level inputs skipped too, which without it runs at every evaluation like the logic
    // reading the public variables
    const std::unordered_set<const AstNodeProcedure*> publicFedps
        = findIcoPublicFed(logic, icoInputDetectForPublic());
    const std::vector<AstVarScope*> ctlVscps
        = replaceIcoAssertCtlReads(netlistp, logic, publicFedps, result);
    analysis.m_nowVscps.insert(analysis.m_nowVscps.end(), ctlVscps.begin(), ctlVscps.end());
    analysis.m_nCtls = ctlVscps.size();
    V3Stats::addStat("Scheduling, 'ico' assertion control reads change detected", ctlVscps.size());
    analysis.m_hiddenFedVscps = findIcoHiddenStateFed(
        logic, findIcoReportEvents(regions), analysis.m_readVscps, analysis.m_writtenVscps);
    FileLine* const flp = netlistp->fileline();
    AstTopScope* const topScopep = netlistp->topScopep();
    const auto addFlagRead = [&](Process& process, AstVarScope* flagp) {
        AstNode* const stmtsp = process.m_procp->stmtsp();
        UASSERT_OBJ(stmtsp, process.m_procp, "'ico' logic without a body");
        stmtsp->addHereThisAsNext(
            new AstIf{flp, new AstVarRef{flp, flagp, VAccess::READ}, nullptr});
        process.m_implicitSen.emplace(flagp);
    };
    // A public variable written by the logic may also be written by C++ code, which the logic
    // overwrites when it runs. Each writer reads a flag standing for its change, so it is
    // triggered by it (see createIcoRegion), without a cycle through the variable itself. Only
    // the logic that runs at every evaluation without the option: other logic does not overwrite
    // them then either.
    V3UniqueNames flagNames{"__VicoPublicOut"};
    // The logic pushing deferred assertion values reads a flag standing for whether its last run,
    // in any region, pushed, or values are pending, so it runs again as without the option
    V3UniqueNames reportNames{"__VicoPublicReport"};
    std::unordered_map<const AstVarScope*, const AstNodeProcedure*> queueOwners;
    for (Process& process : logic) {
        if (!publicFedps.count(process.m_procp)) continue;
        // In order of first write, for stable output
        std::vector<AstVarScope*> outps;
        std::vector<AstVarScope*> queueps;
        std::unordered_set<const AstVarScope*> seen;
        process.m_procp->foreach([&](const AstNode* nodep) {
            if (AstVarScope* const queuep = icoReportQueueOp(nodep)) {
                if (seen.emplace(queuep).second) queueps.push_back(queuep);
                return;
            }
            const AstVarRef* const refp = VN_CAST(nodep, VarRef);
            if (!refp || !refp->access().isWriteOrRW()) return;
            AstVarScope* const vscp = refp->varScopep();
            const AstVar* const varp = vscp->varp();
            if (!varp->isSigUserRWPublic() || varp->isPrimaryIO()) return;
            if (seen.emplace(vscp).second) outps.push_back(vscp);
        });
        for (AstVarScope* const vscp : outps) {
            AstVarScope*& flagpr = analysis.m_outFlagps[vscp];
            if (!flagpr) {
                flagpr = topScopep->createTemp(flagNames.get(vscp->varp()->name()), 1);
                analysis.m_outVscps.push_back(vscp);
            }
            addFlagRead(process, flagpr);
        }
        if (!queueps.empty()) {
            for (const AstVarScope* const queuep : queueps) {
                const auto pair = queueOwners.emplace(queuep, process.m_procp);
                UASSERT_OBJ(pair.first->second == process.m_procp, queuep,
                            "Deferred assertion value queue written by more than one process");
            }
            AstVarScope* const flagp = topScopep->createTemp(reportNames.get(""), 1);
            addFlagRead(process, flagp);
            analysis.m_reportReaders.emplace_back(flagp, queueps);
        }
    }
    return analysis;
}

// Create the functions and the flag of the change detection of public variables, if not yet
void icoPublicMakeFuncs(AstNetlist* netlistp, IcoPublicChangeDetect& result) {
    if (result.m_atStartp) return;
    result.m_endp = util::makeSubFunction(netlistp, "_ico_public_end", false);
    result.m_startp = util::makeSubFunction(netlistp, "_ico_public_start", false);
    result.m_atStartp = netlistp->topScopep()->createTemp("__VicoPublicAtStart", 1);
    if (!result.m_updatep) {
        result.m_updatep = util::makeSubFunction(netlistp, "_ico_public_update", false);
    }
}

// Create the trigger of each piece of logic pushing deferred assertion values (see
// analyzeIcoPublic())
void createIcoReportTriggers(AstNetlist* netlistp, const IcoPublicAnalysis& analysis,
                             std::unordered_map<const AstVarScope*, AstSenTree*>& var2changedp,
                             std::vector<AstSenTree*>& senTreeps, IcoPublicChangeDetect& result) {
    FileLine* const flp = netlistp->fileline();
    AstTopScope* const topScopep = netlistp->topScopep();
    const auto newRead
        = [flp](AstVarScope* vscp) { return new AstVarRef{flp, vscp, VAccess::READ}; };
    // The logic pushing deferred assertion values runs again if its last run, in any region,
    // pushed, or values are pending, as without the option. Otherwise it would not push now.
    // Unique, keeping the name of the first queue of each name
    V3UniqueNames pushedNames{"__VicoPublicPushed", false};
    for (const auto& pair : analysis.m_reportReaders) {
        icoPublicMakeFuncs(netlistp, result);
        AstNodeExpr* pendingp = nullptr;
        for (AstVarScope* const queuep : pair.second) {
            AstVarScope*& pushedpr = result.m_pushedps[queuep];
            if (!pushedpr) {
                // The queues of a module not inlined share their name in all its scopes
                pushedpr = topScopep->createTemp(
                    pushedNames.get("__VicoPublicPushed_" + queuep->varp()->name()), 1);
                pushedpr->varp()->noReset(true);
                result.m_pushedVscps.push_back(pushedpr);
            }
            AstCMethodHard* const sizep
                = new AstCMethodHard{flp, newRead(queuep), VCMethod::DYN_SIZE};
            sizep->dtypeSetUInt32();
            AstNeq* const nonEmptyp = new AstNeq{flp, sizep, new AstConst{flp, 0}};
            AstLogOr* const thisp = new AstLogOr{flp, newRead(pushedpr), nonEmptyp};
            thisp->dtypeSetBit();
            if (pendingp) {
                pendingp = new AstLogOr{flp, pendingp, thisp};
                pendingp->dtypeSetBit();
            } else {
                pendingp = thisp;
            }
        }
        AstNodeExpr* const changedp = new AstLogAnd{flp, newRead(result.m_atStartp), pendingp};
        changedp->dtypeSetBit();
        AstSenTree* const senTreep
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, changedp}};
        senTreeps.push_back(senTreep);
        var2changedp.emplace(pair.first, senTreep);
    }
    V3Stats::addStat("Scheduling, 'ico' deferred assertion value queues",
                     result.m_pushedps.size());
}

void createIcoPublicChangeDetect(AstNetlist* netlistp, const IcoPublicAnalysis& analysis,
                                 std::unordered_map<const AstVarScope*, AstSenTree*>& var2changedp,
                                 std::vector<AstSenTree*>& senTreeps,
                                 IcoPublicChangeDetect& result) {
    FileLine* const flp = netlistp->fileline();
    AstTopScope* const topScopep = netlistp->topScopep();
    const auto newRead
        = [flp](AstVarScope* vscp) { return new AstVarRef{flp, vscp, VAccess::READ}; };
    const auto newSet = [flp](AstVarScope* vscp, AstNodeExpr* valuep) {
        return new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, valuep};
    };
    const std::vector<AstVarScope*>& nowVscps = analysis.m_nowVscps;
    const std::vector<AstVarScope*>& readVscps = analysis.m_readVscps;
    const std::unordered_set<const AstVarScope*>& writtenVscps = analysis.m_writtenVscps;
    const std::unordered_set<const AstVarScope*>& hiddenFedVscps = analysis.m_hiddenFedVscps;

    V3UniqueNames prevNames{"__VicoPublicPrev"};
    V3UniqueNames startNames{"__VicoPublicStart"};
    V3UniqueNames writtenNames{"__VicoPublicWritten"};
    size_t nPublic = 0;
    size_t nOutputs = 0;
    std::unordered_set<const AstVarScope*> hiddenVscps;
    std::vector<AstNodeExpr*> internalChangedps;  // Changes of the variables 'ico' logic writes
    std::vector<const AstVarScope*> internalVscps;  // Those variables
    // The time temporaries, which only change between evaluations, and the public variables
    std::vector<AstVarScope*> candidateVscps = nowVscps;
    candidateVscps.insert(candidateVscps.end(), readVscps.begin(), readVscps.end());
    // Public variables written by 'ico' logic: C++ code writing one makes its writers run, as
    // they otherwise do at every evaluation, overwriting it
    const size_t nInputCandidates = candidateVscps.size();
    candidateVscps.insert(candidateVscps.end(), analysis.m_outVscps.begin(),
                          analysis.m_outVscps.end());
    // A change triggers only at the first trigger computation of an evaluation, where the
    // readers run at every evaluation without this option. A change after it, within the
    // evaluation, is seen at the next one, through 'written'.

    for (size_t i = 0; i < candidateVscps.size(); ++i) {
        AstVarScope* const vscp = candidateVscps[i];
        const AstVar* const varp = vscp->varp();
        const bool isNow = i < nowVscps.size();
        if (!isNow) {
            // Not top level ports, which are left to the input change detection, as it handles
            // the ones that can be compared, nor forced variables, as for the inputs
            if (!varp->isSigUserRWPublic() || varp->isPrimaryIO() || varp->isForced()) continue;
            if (!vscp->dtypep()->skipRefp()->isIntegralOrPacked()) continue;
            // Its readers keep the 'first iteration' trigger if it feeds logic whose result
            // depends on hidden state
            if (hiddenFedVscps.count(vscp)) {
                hiddenVscps.emplace(vscp);
                continue;
            }
        }
        const auto pair = var2changedp.emplace(vscp, nullptr);
        if (!pair.second) continue;
        icoPublicMakeFuncs(netlistp, result);
        AstVarScope* const prevp
            = topScopep->createTemp(prevNames.get(varp->name()), vscp->dtypep());
        result.m_updatep->addStmtsp(newSet(prevp, newRead(vscp)));
        AstNodeExpr* changedp = new AstNeq{flp, newRead(vscp), newRead(prevp)};
        if (!isNow) {
            ++nPublic;
            if (i >= nInputCandidates) ++nOutputs;
            result.m_prevps.emplace(vscp, prevp);
            AstVarScope* const startp
                = topScopep->createTemp(startNames.get(varp->name()), vscp->dtypep());
            AstVarScope* const writtenp = topScopep->createTemp(writtenNames.get(varp->name()), 1);
            result.m_updatep->addStmtsp(newSet(writtenp, new AstConst{flp, AstConst::BitFalse{}}));
            result.m_startp->addStmtsp(newSet(startp, newRead(vscp)));
            if (writtenVscps.count(vscp)) {
                if (!result.m_seenp) {
                    result.m_seenp = util::makeSubFunction(netlistp, "_ico_public_seen", false);
                }
                result.m_seenp->addStmtsp(newSet(prevp, newRead(vscp)));
                result.m_seenp->addStmtsp(newSet(startp, newRead(vscp)));
            }
            result.m_endp->addStmtsp(
                newSet(writtenp, new AstOr{flp, new AstNeq{flp, newRead(vscp), newRead(prevp)},
                                           new AstNeq{flp, newRead(vscp), newRead(startp)}}));
            changedp = new AstOr{flp, changedp, newRead(writtenp)};
        }
        // A variable 'ico' logic writes shares one trigger with all such variables: its readers
        // also follow its writers, whose domains they include, so each having its own trigger
        // only grows the domains along chains of such logic
        if (!isNow && writtenVscps.count(vscp)) {
            internalChangedps.push_back(changedp);
            internalVscps.push_back(vscp);
            continue;
        }
        changedp = new AstLogAnd{flp, newRead(result.m_atStartp), changedp};
        changedp->dtypeSetBit();
        pair.first->second
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, changedp}};
        senTreeps.push_back(pair.first->second);
        if (!isNow) result.m_publicSenTreeps.push_back(pair.first->second);
    }
    if (!internalChangedps.empty()) {
        // Whether any of them changed is taken before each trigger computation, one statement
        // per variable, so neither the trigger expression nor any statement grows with them
        AstVarScope* const anyp = topScopep->createTemp("__VicoPublicInternalChanged", 1);
        if (!result.m_nowp) {
            result.m_nowp = util::makeSubFunction(netlistp, "_ico_public_now", false);
        }
        result.m_nowp->addStmtsp(newSet(anyp, new AstConst{flp, AstConst::BitFalse{}}));
        for (AstNodeExpr* const itemp : internalChangedps) {
            AstOr* const orp = new AstOr{flp, newRead(anyp), itemp};
            orp->dtypeSetBit();
            result.m_nowp->addStmtsp(newSet(anyp, orp));
        }
        AstNodeExpr* const changedp
            = new AstLogAnd{flp, newRead(result.m_atStartp), newRead(anyp)};
        changedp->dtypeSetBit();
        AstSenTree* const senTreep
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, changedp}};
        senTreeps.push_back(senTreep);
        result.m_publicSenTreeps.push_back(senTreep);
        for (const AstVarScope* const vscp : internalVscps) var2changedp[vscp] = senTreep;
    }
    V3Stats::addStat(
        "Scheduling, 'ico' public variables written by 'ico' logic, sharing a trigger",
        internalVscps.size());
    createIcoReportTriggers(netlistp, analysis, var2changedp, senTreeps, result);

    if (result.m_atStartp) {
        result.m_startp->addStmtsp(
            newSet(result.m_atStartp, new AstConst{flp, AstConst::BitFalse{}}));
        result.m_updatep->addStmtsp(
            new AstIf{flp, newRead(result.m_atStartp), util::callVoidFunc(result.m_startp)});
        result.m_endp->addStmtsp(
            newSet(result.m_atStartp, new AstConst{flp, AstConst::BitTrue{}}));
    }
    V3Stats::addStat("Scheduling, 'ico' public variable change detects", nPublic);
    V3Stats::addStat("Scheduling, 'ico' public outputs change detected", nOutputs);
    V3Stats::addStat("Scheduling, 'ico' time reads change detected",
                     nowVscps.size() - analysis.m_nCtls);
    V3Stats::addStat("Scheduling, 'ico' public variables feeding hidden state reads",
                     hiddenVscps.size());
}

// Whether the function may call C++ code, which may write public variables within an evaluation:
// any node not pure in its own right other than an assignment
bool icoMayCallCpp(AstCFunc* funcp) {
    return funcp->exists([](AstNode* nodep) {
        if (nodep->isPure() || VN_IS(nodep, NodeAssign) || VN_IS(nodep, NodeVarRef)) {
            return false;
        }
        // Operating on the queues of deferred assertion values calls no C++ code of the user
        if (icoReportQueueOp(nodep, true)) return false;
        if (const AstStmtExpr* const stmtp = VN_CAST(nodep, StmtExpr)) {
            if (icoReportQueueOp(stmtp->exprp(), true)) return false;
        }
        // A node impure only through an impure child is judged at that child: scan the children
        // in every operand slot, whatever kind of node this is
        for (AstNode* childp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (; childp; childp = childp->nextp()) {
                if (!childp->isPure()) return false;
            }
        }
        return true;
    });
}

// The 'ico' logic emitted after logic that may call C++ code reads, without this option, a public
// variable that C++ code wrote in the first iteration of the same evaluation. So once such logic
// is called, the logic triggered by changes of public variables also runs in the first iteration,
// as without this option, rather than only when a change is detected.
void icoAfterCppFirstIteration(AstCFunc* icoFuncp, const TriggerKit& trigKit,
                               const IcoPublicChangeDetect& publicChangeDetect,
                               uint32_t firstIterTrigger) {
    std::unordered_set<uint32_t> publicTriggers;
    for (AstSenTree* const senTreep : publicChangeDetect.m_publicSenTreeps) {
        publicTriggers.emplace(trigKit.senItem2TrigIdx(senTreep->sensesp()));
    }
    size_t nAfter = 0;
    bool afterCpp = false;
    std::unordered_set<AstCFunc*> restoredps;  // Functions reading the controls directly again
    for (AstNode* nodep = icoFuncp->stmtsp(); nodep; nodep = nodep->nextp()) {
        AstIf* const ifp = VN_CAST(nodep, If);
        if (!ifp) continue;
        AstTriggered* const trigp = VN_CAST(ifp->condp(), Triggered);
        if (!trigp) continue;
        if (!afterCpp) {
            ifp->foreach([&](const AstCCall* callp) {
                if (icoMayCallCpp(callp->funcp())) afterCpp = true;
            });
        }
        if (!afterCpp) continue;
        // The assertion controls are read directly, as an earlier C++ call may change them: in
        // the logic and in all the functions it calls, directly or not
        if (!publicChangeDetect.m_ctlReadps.empty()) {
            std::vector<AstVarRef*> refps;
            const auto noteRefs = [&](AstNode* nodep) {
                nodep->foreach([&](AstVarRef* refp) {
                    if (publicChangeDetect.m_ctlReadps.count(refp->varScopep())) {
                        refps.push_back(refp);
                    }
                });
            };
            noteRefs(ifp);
            std::vector<AstCFunc*> funcps;
            const auto noteCalls = [&](AstNode* nodep) {
                nodep->foreach([&](AstNodeCCall* callp) {
                    if (restoredps.emplace(callp->funcp()).second) {
                        funcps.push_back(callp->funcp());
                    }
                });
            };
            noteCalls(ifp);
            for (size_t i = 0; i < funcps.size(); ++i) {
                noteRefs(funcps[i]);
                noteCalls(funcps[i]);
            }
            for (AstVarRef* const refp : refps) {
                refp->replaceWith(
                    publicChangeDetect.m_ctlReadps.at(refp->varScopep())->cloneTree(false));
                VL_DO_DANGLING(refp->deleteTree(), refp);
            }
        }
        const std::vector<uint32_t>& indices = trigp->indices();
        const bool isPublic = std::any_of(indices.begin(), indices.end(),
                                          [&](uint32_t i) { return publicTriggers.count(i); });
        if (!isPublic) continue;
        if (std::find(indices.begin(), indices.end(), firstIterTrigger) != indices.end()) continue;
        std::vector<uint32_t> newIndices = indices;
        newIndices.push_back(firstIterTrigger);
        std::sort(newIndices.begin(), newIndices.end());
        trigp->replaceWith(
            new AstTriggered{trigp->fileline(), trigp->trigRefp()->varScopep(), newIndices});
        VL_DO_DANGLING(trigp->deleteTree(), trigp);
        ++nAfter;
    }
    V3Stats::addStat("Scheduling, 'ico' public readers on first iteration: after C++ calls",
                     nAfter);
}

// What logic outside the 'ico' region maintains for its change detection of public variables
struct IcoPublicFollow final {
    // The previous value of each public variable whose changes are detected
    std::unordered_map<const AstVarScope*, AstVarScope*> m_prevps;
    // Whether the last push or clear of each deferred assertion value queue pushed
    std::unordered_map<const AstVarScope*, AstVarScope*> m_pushedps;
    AstCFunc* m_icoFuncp = nullptr;  // The 'ico' logic, once ordered
};

IcoPublicFollow createIcoRegion(AstNetlist* netlistp, AstCFunc* const initFuncp,
                                SenExprBuilder& senExprBuilder, ProcessList& logic,
                                const LogicRegions& regions,
                                const VirtIfaceTriggers& virtIfaceTriggers,
                                const CovergroupRefBindings& cgRefBindings,
                                const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    // SystemC only: Any top level inputs feeding a combinational logic must be marked,
    // so we can make them sc_sensitive
    if (v3Global.opt.systemC()) {
        for (const Process& process : logic) {
            util::foreachLogicAccess(process.m_procp, [](AstVarScope* vscp, VAccess access) {
                if (access.isWriteOnly()) return;
                if (vscp->scopep()->isTop() && vscp->varp()->isNonOutput()) {
                    vscp->varp()->scSensitive(true);
                }
            });
        }
    }

    // We have some extra trigger denoting external conditions
    AstVarScope* const dpiExportTriggerVscp = netlistp->dpiExportTriggerp();

    TriggerKit::ExtraTriggers extraTriggers;
    const uint32_t firstIterationTrigger = extraTriggers.allocate("first iteration");
    const uint32_t dpiExportTriggerIndex = dpiExportTriggerVscp
                                               ? extraTriggers.allocate("DPI export trigger")
                                               : std::numeric_limits<uint32_t>::max();
    const uint32_t firstVifTriggerIndex = extraTriggers.size();
    for (const auto& entry : virtIfaceTriggers.m_triggers) {
        extraTriggers.allocate("virtual interface member: " + entry.m_ifaceps.front()->name() + "."
                               + entry.m_memberp->name());
    }

    // Create the input change detect SenTrees.
    // If there is a lot of combinationallogic hanging of the top level inputs, we can save
    // a lot of work by only evaluating it if an input has actually changed. This in
    // paticular helps hierarchical models partitioned across combinaitonal boundaries.
    // The change detect itself should be fairly cheap otherwise so alway do it.
    // For correctness, don't create a change detect for top level inputs also written
    // by the design, as the change detect 'previous value' would get out of sync.
    // Also omit a SenTree for types that don't have the required '!=' operator.
    // Any signal that does not have an explicit change detect trigger will fall back to
    // using the 'first iteration' trigger, same as if this optimization was disabled.
    std::unordered_map<const AstVarScope*, AstSenTree*> inp2changedp;
    std::vector<AstSenTree*> icoChangeSenTreeps;
    IcoPublicChangeDetect publicChangeDetect;
    IcoPublicAnalysis publicAnalysis;
    const bool publicDetect
        = v3Global.opt.fIcoChangeDetect().isTrue() && v3Global.opt.fIcoPublicChangeDetect();
    const bool vpiWriteInvalidation = v3Global.opt.vpiWriteInvalidation();
    std::unordered_set<const AstVarScope*> vpiHiddenFedVscps;
    AstVarScope* vpiEpochVscp = nullptr;
    AstSenTree* vpiEpochSenTreep = nullptr;
    if (publicDetect) {
        publicAnalysis = analyzeIcoPublic(netlistp, logic, regions, publicChangeDetect);
    } else if (vpiWriteInvalidation) {
        vpiHiddenFedVscps = findIcoVpiHiddenFed(logic, funcWrittenVarps);
        std::unordered_set<const AstVarScope*> epochVscps;
        for (const Process& process : logic) {
            process.m_procp->foreach([&](const AstVarRef* refp) {
                const AstVarScope* const vscp = refp->varScopep();
                if (refp->access().isReadOrRW()
                    && vpiWriteOnlyPublic(vscp->varp(), funcWrittenVarps)
                    && !vpiHiddenFedVscps.count(vscp)) {
                    epochVscps.emplace(vscp);
                }
            });
        }
        if (!epochVscps.empty()) {
            FileLine* const flp = netlistp->fileline();
            vpiEpochVscp = netlistp->topScopep()->createTemp("__VvpiWriteEpoch", 64);
            vpiEpochSenTreep = new AstSenTree{
                flp, new AstSenItem{flp, VEdgeType::ET_CHANGED,
                                    new AstVarRef{flp, vpiEpochVscp, VAccess::READ}}};
            icoChangeSenTreeps.push_back(vpiEpochSenTreep);
        }
        V3Stats::addStat("Scheduling, 'ico' VPI write epoch variables", epochVscps.size());
    }
    size_t nHiddenInputs = 0;
    const bool inputDetectForPublic = publicDetect && icoInputDetectForPublic();
    if (v3Global.opt.fIcoChangeDetect().isTrue()) {
        FileLine* const flp = netlistp->fileline();
        AstScope* const scopep = netlistp->topScopep()->scopep();
        for (AstVarScope* const vscp : scopep->varspList()) {
            // Only for top level ports, assume outputs don't change externally
            if (!icoInputChangeDetectable(vscp)) continue;
            // An input feeding logic that does more than compute values, which without the
            // option runs at every evaluation, keeps it running at every evaluation when the
            // input change detection is only there for the option. Otherwise the logic runs when
            // the input changes, as without the option.
            if (publicAnalysis.m_hiddenFedVscps.count(vscp)) {
                ++nHiddenInputs;
                if (inputDetectForPublic) continue;
            }
            // Create a sen tree triggered when this input changes
            AstSenTree*& senTreepr = inp2changedp[vscp];
            UASSERT_OBJ(!senTreepr, vscp, "Duplicate input change detect trigger");
            AstVarRef* const refp = new AstVarRef{flp, vscp, VAccess::READ};
            AstSenItem* const senItemp = new AstSenItem{flp, VEdgeType::ET_CHANGED, refp};
            senTreepr = new AstSenTree{flp, senItemp};
            icoChangeSenTreeps.push_back(senTreepr);
        }
    }
    V3Stats::addStat("Scheduling, 'ico' change detect triggers", icoChangeSenTreeps.size());

    if (publicDetect) {
        V3Stats::addStat("Scheduling, 'ico' inputs feeding hidden state reads", nHiddenInputs);
        createIcoPublicChangeDetect(netlistp, publicAnalysis, inp2changedp, icoChangeSenTreeps,
                                    publicChangeDetect);
    }

    // Gather the relevant sensitivity expressions and create the trigger kit
    std::vector<const AstSenTree*> senTreeps = getSenTreesUsedBy({&logic});
    senTreeps.insert(senTreeps.end(), icoChangeSenTreeps.begin(), icoChangeSenTreeps.end());
    const TriggerKit trigKit = TriggerKit::create(netlistp, initFuncp, senExprBuilder, {},
                                                  senTreeps, "ico", extraTriggers, false, false);
    std::ignore = senExprBuilder.getAndClearResults();

    if (dpiExportTriggerVscp) {
        trigKit.addExtraTriggerAssignment(dpiExportTriggerVscp, dpiExportTriggerIndex);
    }
    if (vpiEpochVscp) {
        FileLine* const flp = netlistp->fileline();
        AstAssign* const loadEpochp
            = new AstAssign{flp, new AstVarRef{flp, vpiEpochVscp, VAccess::WRITE},
                            new AstCExpr{flp, "vlSymsp->__Vm_vpiWriteEpoch", 64}};
        AstNode* const firstp = trigKit.compBasep()->stmtsp();
        UASSERT_OBJ(firstp, trigKit.compBasep(), "No trigger computation for the write count");
        firstp->addHereThisAsNext(loadEpochp);
    }
    if (AstCFunc* const updatep = publicChangeDetect.m_updatep) {
        util::splitCheck(updatep);
        if (publicChangeDetect.m_seenp) util::splitCheck(publicChangeDetect.m_seenp);
        if (AstCFunc* const nowp = publicChangeDetect.m_nowp) {
            util::splitCheck(nowp);
            trigKit.compBasep()->stmtsp()->addHereThisAsNext(util::callVoidFunc(nowp));
        }
        trigKit.compBasep()->addStmtsp(util::callVoidFunc(updatep));
        if (AstCFunc* const endp = publicChangeDetect.m_endp) {
            util::splitCheck(endp);
            util::splitCheck(publicChangeDetect.m_startp);
            initFuncp->addStmtsp(util::setVar(publicChangeDetect.m_atStartp, 1));
            // The first evaluation runs the logic pushing deferred assertion values
            for (AstVarScope* const pushedp : publicChangeDetect.m_pushedVscps) {
                initFuncp->addStmtsp(util::setVar(pushedp, 1));
            }
            netlistp->evalFuncp(VEval::POSTPONED)->addStmtsp(util::callVoidFunc(endp));
        }
    }
    addVirtIfaceTriggerAssignments(netlistp, initFuncp, virtIfaceTriggers, firstVifTriggerIndex,
                                   trigKit);
    util::splitCheck(trigKit.compBasep());

    // Add trigger indices
    addTriggerIndices(logic, trigKit, false);

    // The 'first iteration' trigger for top level inputs
    const uint32_t firstIterTrigger = trigKit.extraTriggerIndex(firstIterationTrigger);

    const auto& vifVscpToTrigIco
        = virtIfaceTriggers.makeVscpToTrigMap(trigKit, firstVifTriggerIndex);
    const auto& vifIfaceToTrigIco
        = virtIfaceTriggers.makeIfaceToTrigMap(trigKit, firstVifTriggerIndex);

    std::unordered_map<const AstVarScope*, const AstVarScope*> outFlag2varp;
    for (const auto& pair : publicAnalysis.m_outFlagps)
        outFlag2varp.emplace(pair.second, pair.first);

    ExternalTriggerSets externalTriggerSets{virtIfaceTriggers, vifVscpToTrigIco,
                                            vifIfaceToTrigIco};
    // The external triggers of a variable
    const auto icoTriggers = [&](const AstVarScope* vscp) -> const std::set<uint32_t>* {
        std::set<uint32_t> triggers;
        AstVar* const varp = vscp->varp();
        // The flag standing for the change of a public variable 'ico' logic writes
        const auto flagIt = outFlag2varp.find(vscp);
        if (flagIt != outFlag2varp.end()) {
            const auto outIt = inp2changedp.find(flagIt->second);
            if (outIt != inp2changedp.end()) {
                triggers.insert(trigKit.senItem2TrigIdx(outIt->second->sensesp()));
            } else {
                triggers.insert(firstIterTrigger);
            }
            return externalTriggerSets.get(nullptr, nullptr, std::move(triggers));
        }
        // If it has an explicit change detect trigger, use that,
        // otherwise fall back to using the 'first iteration' trigger
        auto it = inp2changedp.find(vscp);
        if (it != inp2changedp.end()) {
            triggers.insert(trigKit.senItem2TrigIdx(it->second->sensesp()));
        } else if (vpiEpochSenTreep && vpiWriteOnlyPublic(varp, funcWrittenVarps)
                   && !vpiHiddenFedVscps.count(vscp)) {
            triggers.insert(trigKit.senItem2TrigIdx(vpiEpochSenTreep->sensesp()));
        } else if (varp->isPrimaryInish() || varp->isSigUserRWPublic() || varp->sampled()) {
            triggers.insert(firstIterTrigger);
        }
        // Add other triggers
        if (varp->isWrittenByDpi())
            triggers.insert(trigKit.extraTriggerIndex(dpiExportTriggerIndex));
        return externalTriggerSets.get(vscp, nullptr, std::move(triggers));
    };

    applySkips(logic);

    // Create and Order the body function
    AstCFunc* const icoFuncp
        = V3Order::order({&logic}, trigKit, trigKit.vscp(), cgRefBindings,
                         virtIfaceTriggers.m_reads, "ico", false, false, icoTriggers);
    if (publicDetect && icoFuncp) {
        icoAfterCppFirstIteration(icoFuncp, trigKit, publicChangeDetect, firstIterTrigger);
    }
    publicChangeDetect.m_icoFuncp = icoFuncp;
    util::splitCheck(icoFuncp);

    // Create the region evaluation function
    createEvalRegion(  //
        netlistp, VEval::ICO, firstIterationTrigger, trigKit,
        // Use trigger
        trigKit.vscp(), nullptr,
        // Prep statements: Compute the current 'ico' triggers
        [&trigKit] {
            AstNodeStmt* const stmtp = trigKit.newCompBaseCall();
            if (stmtp) stmtp->addNext(trigKit.newDumpCall(trigKit.vscp(), trigKit.name(), true));
            return stmtp;
        }(),
        // Work statements: Invoke the 'ico' function
        AstNode::addNextNull(util::callVoidFunc(icoFuncp),
                             publicChangeDetect.m_seenp
                                 ? util::callVoidFunc(publicChangeDetect.m_seenp)
                                 : nullptr));

    // Release temporary input change detect SenTrees
    for (AstSenTree* const senTreep : icoChangeSenTreeps)
        VL_DO_DANGLING(senTreep->deleteTree(), senTreep);
    icoChangeSenTreeps.clear();
    for (const auto& pair : publicChangeDetect.m_ctlReadps) {
        VL_DO_DANGLING(pair.second->deleteTree(), pair.second);
    }
    return {std::move(publicChangeDetect.m_prevps), std::move(publicChangeDetect.m_pushedps),
            publicChangeDetect.m_icoFuncp};
}

// With -fico-public-change-detect, logic outside the 'ico' region writing a public variable whose
// changes are detected takes its value as the previous one, as the readers it feeds there follow
// the write. A later change by C++ code within the evaluation then still differs from it, so is
// seen at the next evaluation, as without this option. This is added to the functions the
// regions call once ordered, so ordering does not see these reads: after each assignment writing
// the variable, including the commit of an NBA, and in the caller after a call to a DPI export,
// whose body C++ code may also call.
void icoPublicFollowWrites(const std::vector<AstCFunc*>& rootps, const IcoPublicFollow& follow) {
    const std::unordered_map<const AstVarScope*, AstVarScope*>& prevps = follow.m_prevps;
    const std::unordered_map<const AstVarScope*, AstVarScope*>& pushedps = follow.m_pushedps;
    if (prevps.empty() && pushedps.empty()) return;
    std::unordered_set<AstCFunc*> visited;
    std::vector<AstCFunc*> pending;
    for (AstCFunc* const funcp : rootps) {
        if (funcp && visited.emplace(funcp).second) pending.push_back(funcp);
    }
    size_t nFollows = 0;
    while (!pending.empty()) {
        AstCFunc* const funcp = pending.back();
        pending.pop_back();
        std::vector<std::pair<AstNodeStmt*, AstVarScope*>> follows;
        // Whether a deferred assertion value queue was pushed to, after each push or clear
        std::vector<std::pair<AstNodeStmt*, AstNodeStmt*>> marks;
        funcp->foreach([&](AstStmtExpr* stmtp) {
            AstVarScope* const queuep = icoReportQueueOp(stmtp->exprp());
            if (!queuep) return;
            const auto it = pushedps.find(queuep);
            if (it == pushedps.end()) return;
            const bool push
                = VN_AS(stmtp->exprp(), CMethodHard)->method() == VCMethod::ARRAY_PUSH_BACK;
            marks.emplace_back(stmtp, util::setVar(it->second, push ? 1 : 0));
        });
        for (const auto& pair : marks) pair.first->addNextHere(pair.second);
        funcp->foreach([&](AstNodeStmt* stmtp) {
            std::vector<AstVarScope*> written;
            const auto note = [&](AstVarScope* vscp) {
                if (prevps.count(vscp)
                    && std::find(written.begin(), written.end(), vscp) == written.end()) {
                    written.push_back(vscp);
                }
            };
            if (const AstNodeAssign* const assignp = VN_CAST(stmtp, NodeAssign)) {
                if (VN_IS(assignp, AssignDly)) return;
                assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                    if (refp->access().isWriteOrRW()) note(refp->varScopep());
                });
            } else if (!VN_IS(stmtp, StmtExpr)) {
                return;
            }
            stmtp->foreach([&](AstNodeCCall* callp) {
                AstCFunc* const calleep = callp->funcp();
                if (!calleep->dpiExportImpl()) return;
                calleep->foreach([&](const AstNodeVarRef* refp) {
                    if (refp->access().isWriteOrRW()) note(refp->varScopep());
                });
            });
            for (AstVarScope* const vscp : written) follows.emplace_back(stmtp, vscp);
        });
        // The functions called, including the MTasks of an execution graph, other than DPI
        // exports, which C++ code may also call
        funcp->foreach([&](AstNodeCCall* callp) {
            AstCFunc* const calleep = callp->funcp();
            if (!calleep->dpiExportImpl() && visited.emplace(calleep).second) {
                pending.push_back(calleep);
            }
        });
        for (const auto& pair : follows) {
            FileLine* const flp = pair.first->fileline();
            pair.first->addNextHere(
                new AstAssign{flp, new AstVarRef{flp, prevps.at(pair.second), VAccess::WRITE},
                              new AstVarRef{flp, pair.second, VAccess::READ}});
            ++nFollows;
        }
    }
    V3Stats::addStat("Scheduling, 'ico' public variable writes followed", nFollows);
}

//============================================================================
// EvalKit groups items that have to be passed to createEval() for a given eval region

struct EvalKit final {
    // The AstVarScope representing the region's trigger vector
    AstVarScope* const m_vscp = nullptr;
    // The AstCFunc that evaluates the region's logic
    AstCFunc* const m_funcp = nullptr;
    // Is this kit used/required?
    bool empty() const { return !m_funcp; }
};

//============================================================================
// With -fdispatch-skip, skip runs of trigger tests that all test words without set triggers

namespace {

// Tests grouped under one test of the summary, at each of the two levels
static constexpr size_t DISPATCH_GROUP = 16;
// Fewest words of a trigger vector for its tests to be grouped: testing a few words directly is
// as cheap as testing their summary
static constexpr size_t DISPATCH_MIN_WORDS = 4;

//============================================================================
// Check that nothing writes the trigger vectors tested under summaries, other than the given
// functions, which compute the triggers before the region body runs

class DispatchSkipWritesVisitor final : public VNVisitorConst {
    // STATE
    // Summaries, by vector
    const std::unordered_map<const AstVarScope*, AstVarScope*>& m_sumVscps;
    const std::unordered_set<const AstCFunc*>& m_trigFuncps;  // Functions computing triggers

    // VISITORS
    void visit(AstCFunc* nodep) override {
        if (m_trigFuncps.count(nodep)) return;
        iterateChildrenConst(nodep);
    }
    void visit(AstVarRef* nodep) override {
        UASSERT_OBJ(!(nodep->access().isWriteOrRW() && m_sumVscps.count(nodep->varScopep())),
                    nodep, "Trigger vector written while dispatching on it");
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    DispatchSkipWritesVisitor(AstNetlist* netlistp,
                              const std::unordered_map<const AstVarScope*, AstVarScope*>& sumVscps,
                              const std::unordered_set<const AstCFunc*>& trigFuncps)
        : m_sumVscps{sumVscps}
        , m_trigFuncps{trigFuncps} {
        iterateConst(netlistp);
    }
};

class DispatchSkip final {
    // TYPES
    // Indices of trigger words, ordered so the code testing them is stable
    using Words = std::set<uint32_t>;
    // The groups made, with the vector their tests test and the words they test
    using Groups = std::unordered_map<const AstIf*, std::pair<AstVarScope*, Words>>;

    // STATE
    AstNetlist* const m_netlistp;  // The netlist, for its top scope
    FileLine* const m_flp;  // Location of the nodes created
    // The summary of each trigger vector tested, in order of first use: bit 'j' of its word 'k'
    // is set if word '64 * k + j' of the vector has a set trigger
    std::vector<std::pair<AstVarScope*, AstVarScope*>> m_sums;
    std::unordered_map<const AstVarScope*, AstVarScope*> m_sumVscps;  // Summaries, by vector
    size_t m_nGroups = 0;  // Groups of tests
    size_t m_nOuter = 0;  // Groups of groups
    size_t m_nTests = 0;  // Tests in groups
    size_t m_nMaskWords = 0;  // Summary words tested by the groups

    // METHODS
    static size_t nWords(const AstVarScope* vscp) {
        return VN_AS(vscp->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
    }

    AstVarScope* sumVscp(AstVarScope* trigVscp) {
        AstVarScope*& sumVscpr = m_sumVscps[trigVscp];
        if (!sumVscpr) {
            const int nSum = static_cast<int>((nWords(trigVscp) + VL_QUADSIZE - 1) / VL_QUADSIZE);
            AstUnpackArrayDType* const dtypep = new AstUnpackArrayDType{
                m_flp, m_netlistp->findBitDType(VL_QUADSIZE, VL_QUADSIZE, VSigning::UNSIGNED),
                new AstRange{m_flp, nSum - 1, 0}};
            m_netlistp->typeTablep()->addTypesp(dtypep);
            sumVscpr = m_netlistp->topScopep()->createTemp(
                "__VdispatchSum_" + trigVscp->varp()->name(), dtypep);
            m_sums.emplace_back(trigVscp, sumVscpr);
        }
        return sumVscpr;
    }

    AstConst* newQuad(uint64_t value) const {
        AstConst* const constp = new AstConst{m_flp, AstConst::Unsized64{}, 0};
        constp->num().setQuad(value);
        return constp;
    }

    // Whether any of 'words' of the vector has a set trigger, from its summary
    AstNodeExpr* newAnySet(AstVarScope* trigVscp, const Words& words) {
        AstVarScope* const sump = sumVscp(trigVscp);
        // Ordered by summary word, so the code is stable
        std::map<uint32_t, uint64_t> masks;
        for (const uint32_t word : words) {
            masks[word / VL_QUADSIZE] |= 1ULL << (word % VL_QUADSIZE);
        }
        AstNodeExpr* resultp = nullptr;
        for (const auto& pair : masks) {
            AstAnd* const andp
                = new AstAnd{m_flp,
                             new AstArraySel{m_flp, new AstVarRef{m_flp, sump, VAccess::READ},
                                             static_cast<int>(pair.first)},
                             newQuad(pair.second)};
            AstNeq* const neqp = new AstNeq{m_flp, andp, newQuad(0)};
            if (resultp) {
                resultp = new AstLogOr{m_flp, resultp, neqp};
                resultp->dtypeSetBit();
            } else {
                resultp = neqp;
            }
            ++m_nMaskWords;
        }
        return resultp;
    }

    // The vector a trigger test emitted by the ordering tests, and the words it tests, or
    // nullptr if the statement is not such a test, or its vector is too small to group
    AstVarScope* testWords(AstNode* nodep, Words& words) {
        AstIf* const ifp = VN_CAST(nodep, If);
        if (!ifp || ifp->elsesp()) return nullptr;
        AstTriggered* const trigp = VN_CAST(ifp->condp(), Triggered);
        if (!trigp) return nullptr;
        AstVarScope* const trigVscp = trigp->trigRefp()->varScopep();
        if (nWords(trigVscp) < DISPATCH_MIN_WORDS) return nullptr;
        for (const uint32_t index : trigp->indices()) words.emplace(index / VL_QUADSIZE);
        UASSERT_OBJ(!words.empty(), trigp, "Trigger test without triggers");
        return trigVscp;
    }

    // Group runs of consecutive statements with known trigger words, 'DISPATCH_GROUP' at a time,
    // under a test of the summary. 'wordsOf' gives the words a statement tests and its vector,
    // or nullptr if it is not to be grouped.
    Groups group(AstCFunc* funcp, const std::function<AstVarScope*(AstNode*, Words&)>& wordsOf,
                 size_t& nGrouped) {
        Groups groups;
        std::vector<AstNodeStmt*> run;
        AstVarScope* runVscp = nullptr;
        Words runWords;
        const auto flush = [&]() {
            if (run.size() >= 2) {
                AstIf* const ifp = new AstIf{m_flp, newAnySet(runVscp, runWords)};
                run.front()->addHereThisAsNext(ifp);
                for (AstNodeStmt* const stmtp : run) { ifp->addThensp(stmtp->unlinkFrBack()); }
                groups.emplace(ifp, std::make_pair(runVscp, runWords));
                nGrouped += run.size();
            }
            run.clear();
            runVscp = nullptr;
            runWords.clear();
        };
        for (AstNode *nodep = funcp->stmtsp(), *nextp; nodep; nodep = nextp) {
            nextp = nodep->nextp();
            Words words;
            AstVarScope* const vscp = wordsOf(nodep, words);
            if (!vscp || (runVscp && vscp != runVscp)) flush();
            if (!vscp) continue;
            run.push_back(VN_AS(nodep, NodeStmt));
            runVscp = vscp;
            runWords.insert(words.begin(), words.end());
            if (run.size() == DISPATCH_GROUP) flush();
        }
        flush();
        return groups;
    }

    void process(AstCFunc* funcp) {
        // First level: the trigger tests the ordering emitted
        const Groups groups = group(
            funcp, [this](AstNode* nodep, Words& words) { return testWords(nodep, words); },
            m_nTests);
        m_nGroups += groups.size();
        // Second level: the groups
        size_t nGroupsGrouped = 0;
        const Groups outers = group(
            funcp,
            [&](AstNode* nodep, Words& words) -> AstVarScope* {
                const AstIf* const ifp = VN_CAST(nodep, If);
                const auto it = ifp ? groups.find(ifp) : groups.end();
                if (it == groups.end()) return nullptr;
                words = it->second.second;
                return it->second.first;
            },
            nGroupsGrouped);
        m_nOuter += outers.size();
        // A group testing the same words as the group of groups it is in needs no test of its own
        for (const auto& outer : outers) {
            std::vector<AstIf*> samps;
            for (AstNode* nodep = outer.first->thensp(); nodep; nodep = nodep->nextp()) {
                AstIf* const ifp = VN_AS(nodep, If);
                if (groups.at(ifp).second == outer.second.second) samps.push_back(ifp);
            }
            for (AstIf* const ifp : samps) {
                ifp->replaceWith(ifp->thensp()->unlinkFrBackWithNext());
                VL_DO_DANGLING(ifp->deleteTree(), ifp);
            }
        }
    }

    // Statements computing the summary of each vector tested
    AstNodeStmt* newSummaries() {
        AstNodeStmt* stmtsp = nullptr;
        for (const auto& pair : m_sums) {
            AstVarScope* const trigVscp = pair.first;
            const size_t n = nWords(trigVscp);
            for (size_t k = 0; k * VL_QUADSIZE < n; ++k) {
                AstNodeExpr* valuep = nullptr;
                for (size_t j = 0; j < VL_QUADSIZE && k * VL_QUADSIZE + j < n; ++j) {
                    AstNeq* const setp = new AstNeq{
                        m_flp,
                        new AstArraySel{m_flp, new AstVarRef{m_flp, trigVscp, VAccess::READ},
                                        static_cast<int>(k * VL_QUADSIZE + j)},
                        newQuad(0)};
                    AstConst* const bitp = newQuad(1ULL << j);
                    AstCond* const condp = new AstCond{m_flp, setp, bitp, newQuad(0)};
                    condp->dtypeFrom(bitp);
                    if (valuep) {
                        valuep = new AstOr{m_flp, valuep, condp};
                        valuep->dtypeFrom(bitp);
                    } else {
                        valuep = condp;
                    }
                }
                stmtsp = AstNode::addNext(
                    stmtsp,
                    new AstAssign{
                        m_flp,
                        new AstArraySel{m_flp, new AstVarRef{m_flp, pair.second, VAccess::WRITE},
                                        static_cast<int>(k)},
                        valuep});
            }
        }
        return stmtsp;
    }

    // The functions computing the triggers, which write the vectors before the body runs, and
    // the functions they call, directly or through the pool as parallel chunks
    static std::unordered_set<const AstCFunc*> trigFuncs(const TriggerKit& trigKit) {
        std::vector<AstCFunc*> funcps;
        for (AstCFunc* const funcp : {trigKit.compBasep(), trigKit.compExtp()}) {
            if (funcp) funcps.push_back(funcp);
        }
        std::unordered_set<const AstCFunc*> seen{funcps.begin(), funcps.end()};
        const auto add = [&](AstCFunc* funcp) {
            if (seen.emplace(funcp).second) funcps.push_back(funcp);
        };
        for (size_t i = 0; i < funcps.size(); ++i) {
            funcps[i]->foreach([&](AstNodeCCall* callp) { add(callp->funcp()); });
            funcps[i]->foreach([&](AstAddrOfCFunc* refp) { add(refp->funcp()); });
        }
        return seen;
    }

public:
    DispatchSkip(AstNetlist* netlistp, AstCFunc* bodyp, const std::string& name,
                 const TriggerKit& trigKit)
        : m_netlistp{netlistp}
        , m_flp{bodyp->fileline()} {
        // The body and the functions it calls, directly or not: the parts it is split into, the
        // MTasks of an execution graph, and the logic, in which nothing is grouped
        std::vector<AstCFunc*> funcps{bodyp};
        std::unordered_set<const AstCFunc*> seen{bodyp};
        for (size_t i = 0; i < funcps.size(); ++i) {
            funcps[i]->foreach([&](AstNodeCCall* callp) {
                if (seen.emplace(callp->funcp()).second) funcps.push_back(callp->funcp());
            });
        }
        for (AstCFunc* const funcp : funcps) process(funcp);
        // The summaries are taken at each entry of the body, after the last write of the
        // vectors by the trigger computation. Nothing else writes them: not the body or what it
        // calls, nor any function that may run while it runs other than through a call, such as
        // a DPI export called by C++ code, or a resumed coroutine.
        std::unordered_set<const AstCFunc*> trigFuncps = trigFuncs(trigKit);
        for (const AstCFunc* const funcp : funcps) trigFuncps.erase(funcp);
        DispatchSkipWritesVisitor{netlistp, m_sumVscps, trigFuncps};
        if (AstNodeStmt* const sumsp = newSummaries()) {
            if (bodyp->stmtsp()) {
                bodyp->stmtsp()->addHereThisAsNext(sumsp);
            } else {
                bodyp->addStmtsp(sumsp);
            }
        }
        V3Stats::addStat("Scheduling, dispatch skip, '" + name + "' tests grouped", m_nTests);
        V3Stats::addStat("Scheduling, dispatch skip, '" + name + "' groups", m_nGroups);
        V3Stats::addStat("Scheduling, dispatch skip, '" + name + "' groups of groups", m_nOuter);
        V3Stats::addStat("Scheduling, dispatch skip, '" + name + "' summary words tested",
                         m_nMaskWords);
    }
};

void dispatchSkip(AstNetlist* netlistp, AstCFunc* bodyp, const std::string& name,
                  const TriggerKit& trigKit) {
    if (!v3Global.opt.fDispatchSkip() || !bodyp) return;
    DispatchSkip{netlistp, bodyp, name, trigKit};
}

}  // namespace

//============================================================================
// Create the evaluation function of each region of a time step

// The triggers of the reactive region
struct ReactTriggers final {
    std::set<uint32_t> m_logic;  // Of logic, triggering a next pass of the reactive region set
    std::set<uint32_t> m_reNbaCommit;  // Of the commit of the Re-NBAs
};

void createEval(AstNetlist* netlistp,  //
                const TriggerKit& trigKit,  //
                const EvalKit& actKit,  //
                const EvalKit& nbaKit,  //
                const EvalKit& obsKit,  //
                const EvalKit& reactKit,  //
                const ReactTriggers& reactTriggers,  //
                TimingKit& timingKit,  //
                AstVarScope* reactResumedVscp  // Set when program threads resumed, if any
) {
    FileLine* const flp = netlistp->fileline();

    // Grab the delay scheduler variable, if any
    AstVarScope* const delaySchedVscp = TimingKit::getDelayScheduler(netlistp);

    // 'createResume' consumes the contents that 'createReady' needs, so do the right order
    AstCCall* const timingReadyp = timingKit.createReady(trigKit.vscp());
    AstCCall* const timingResumep = timingKit.createResume(trigKit.vscp());

    // Create the 'act' region
    createEvalRegion(  //
        netlistp, VEval::ACT, 0, trigKit,
        // Use trigger
        actKit.m_vscp, nullptr,
        // Prep statements
        [&]() {
            // Compute the current 'act' triggers - the NBA triggers are the latched value
            AstNodeStmt* stmtsp = trigKit.newCompBaseCall();
            AstNodeStmt* const dumpp
                = stmtsp ? trigKit.newDumpCall(trigKit.vscp(), trigKit.name(), true) : nullptr;
            // Mark as ready for triggered awaits
            if (timingReadyp) stmtsp = AstNode::addNext(stmtsp, timingReadyp->makeStmt());
            if (AstVarScope* const vscAccp = trigKit.vscAccp()) {
                stmtsp = AstNode::addNext(stmtsp, trigKit.newOrIntoCall(actKit.m_vscp, vscAccp));
            }
            stmtsp = AstNode::addNext(stmtsp, trigKit.newCompExtCall(nbaKit.m_vscp));
            stmtsp = AstNode::addNext(stmtsp, dumpp);
            // Latch the 'act' triggers under the 'nba' triggers
            stmtsp = AstNode::addNext(stmtsp, trigKit.newOrIntoCall(nbaKit.m_vscp, actKit.m_vscp));
            //
            return stmtsp;
        }(),
        // Work statements
        [&]() {
            AstNodeStmt* workp = nullptr;
            if (AstVarScope* const actAccp = trigKit.vscAccp()) {
                AstCMethodHard* const cCallp = new AstCMethodHard{
                    flp, new AstVarRef{flp, actAccp, VAccess::WRITE}, VCMethod::UNPACKED_FILL,
                    new AstConst{flp, AstConst::Unsized64{}, 0}};
                cCallp->dtypeSetVoid();
                workp = AstNode::addNext(workp, cCallp->makeStmt());
            }
            // Resume triggered timing schedulers
            if (timingResumep) workp = AstNode::addNext(workp, timingResumep->makeStmt());
            // Invoke the 'act' function
            workp = AstNode::addNext(workp, util::callVoidFunc(actKit.m_funcp));
            //
            return workp;
        }());

    // Create the 'inact' region
    createEvalRegion(  //
        netlistp, VEval::INACT, 0, trigKit,
        // Use explicit condition
        nullptr,
        [&]() -> AstNodeExpr* {
            if (!delaySchedVscp) return nullptr;
            // Run if any zero delays are pending
            AstNodeExpr* const callp
                = new AstCMethodHard{flp, new AstVarRef{flp, delaySchedVscp, VAccess::READ},
                                     VCMethod::SCHED_AWAITING_ZERO_DELAY};
            callp->dtypeSetBit();
            return callp;
        }(),
        // Prep statements
        nullptr,
        // Work statements
        [&]() -> AstNodeStmt* {
            if (!delaySchedVscp) {
                // Nothing to do if there are no delays at all in the design
                return nullptr;
            } else if (v3Global.usesZeroDelay()) {
                // Resume processes watiting for #0 delay
                AstCMethodHard* const callp = new AstCMethodHard{
                    flp, new AstVarRef{flp, delaySchedVscp, VAccess::READWRITE},
                    VCMethod::SCHED_RESUME_ZERO_DELAY};
                callp->dtypeSetVoid();
                AstVarScope* const dirtyp = timingKit.m_zeroDelayDirtyp;
                if (!dirtyp) return callp->makeStmt();
                // If they wrote what logic reads, fire the delay scheduler's triggers for the
                // next 'act' iteration, as resuming the delay scheduler there does
                AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, dirtyp, VAccess::READ}};
                for (const uint32_t index : timingKit.m_delayTriggers) {
                    const auto accp = [&](VAccess access) {
                        return new AstArraySel{flp, new AstVarRef{flp, trigKit.vscAccp(), access},
                                               new AstConst{flp, AstConst::Unsized64{},
                                                            index / TriggerKit::WORD_SIZE}};
                    };
                    ifp->addThensp(new AstAssign{
                        flp, accp(VAccess::WRITE),
                        new AstOr{flp, accp(VAccess::READ),
                                  new AstConst{flp, AstConst::Unsized64{},
                                               1ULL << (index % TriggerKit::WORD_SIZE)}}});
                }
                AstNodeStmt* const stmtsp = util::setVar(dirtyp, 0);
                stmtsp->addNext(callp->makeStmt());
                stmtsp->addNext(ifp);
                return stmtsp;
            } else {
                // Assumption was that the design doesn't use #0 delays.
                // Die at run-time if it does.
                AstCStmt* const stmtp = new AstCStmt{flp};
                const FileLine* const locp = netlistp->topModulep()->fileline();
                const std::string& file = VIdProtect::protect(locp->filename());
                const std::string& line = std::to_string(locp->lineno());
                stmtp->add("VL_FATAL_MT(\"" + V3OutFormatter::quoteNameControls(file) + "\", "
                           + line
                           + ", \"\", \"ZERODLY: Design Verilated with '--no-sched-zero-delay', "
                           + "but #0 delay executed at runtime\");");
                return stmtp;
            }
        }());

    // The processes resumed after zero delays set the flag, unseen by V3Life
    if (timingKit.m_zeroDelayDirtyp) netlistp->evalFuncp(VEval::INACT)->noLife(true);

    // Create the 'nba' region
    createEvalRegion(  //
        netlistp, VEval::NBA, 0, trigKit,
        // Use trigger
        nbaKit.m_vscp, nullptr,
        // Prep statements
        nullptr,
        // Work statements
        [&]() {
            AstNodeStmt* workp = nullptr;
            // Latch the 'nba' trigger flags under the following region's trigger flags
            if (!obsKit.empty()) {
                workp = trigKit.newOrIntoCall(obsKit.m_vscp, nbaKit.m_vscp);
            } else if (!reactKit.empty()) {
                workp = trigKit.newOrIntoCall(reactKit.m_vscp, nbaKit.m_vscp);
            }
            // Invoke the 'nba' function
            workp = AstNode::addNext(workp, util::callVoidFunc(nbaKit.m_funcp));
            // Clear the 'nba' triggers
            workp = AstNode::addNext(workp, trigKit.newClearCall(nbaKit.m_vscp));
            //
            return workp;
        }());

    // Create the 'obs' region
    createEvalRegion(  //
        netlistp, VEval::OBS, 0, trigKit,
        // Use trigger
        obsKit.m_vscp, nullptr,
        // Prep statements
        nullptr,
        // Work statements
        [&]() -> AstNodeStmt* {
            if (obsKit.empty()) return nullptr;
            AstNodeStmt* workp = nullptr;
            // Latch the Observed trigger flags under the Reactive trigger flags
            if (!reactKit.empty()) {
                workp = trigKit.newOrIntoCall(reactKit.m_vscp, obsKit.m_vscp);
            }
            // Invoke the 'obs' function
            workp = AstNode::addNext(workp, util::callVoidFunc(obsKit.m_funcp));
            // Clear the 'obs' triggers
            workp = AstNode::addNext(workp, trigKit.newClearCall(obsKit.m_vscp));
            //
            return workp;
        }());

    // Create the 'react' region. The reactive region set iterates until empty before the active
    // region set resumes (IEEE 1800-2023 4.5). It also runs if program threads are pending.
    // Program threads ready in the Reactive region, or pending in the Re-Inactive region after a
    // #0, in the delay scheduler, if the design has programs
    const auto newProgramsp = [&](VCMethod method) -> AstNodeExpr* {
        if (!reactResumedVscp) return nullptr;
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, delaySchedVscp, VAccess::READ}, method};
        callp->dtypeSetBit();
        return callp;
    };
    AstNodeExpr* pendingProgramsp = nullptr;
    if (reactResumedVscp) {
        pendingProgramsp = new AstLogOr{flp, newProgramsp(VCMethod::SCHED_AWAITING_REACTIVE),
                                        newProgramsp(VCMethod::SCHED_AWAITING_RE_INACTIVE)};
    }
    // Promote program threads pending in the Re-Inactive region to the Reactive region, once no
    // work is ready in the Reactive region, if the design has programs
    const auto newPromotep = [&]() -> AstNodeStmt* {
        if (!reactResumedVscp) return nullptr;
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, delaySchedVscp, VAccess::READWRITE},
                                 VCMethod::SCHED_PROMOTE_RE_INACTIVE};
        callp->dtypeSetVoid();
        return callp->makeStmt();
    };
    // Without 'react' logic, the work ready in the Reactive region is of program threads
    const auto newPromoteIfIdlep = [&]() -> AstNodeStmt* {
        if (!reactResumedVscp) return nullptr;
        return new AstIf{flp, new AstLogNot{flp, newProgramsp(VCMethod::SCHED_AWAITING_REACTIVE)},
                         newPromotep()};
    };
    // Resume pending program threads, noting if any
    const auto newResumeReactivep = [&]() -> AstNodeStmt* {
        if (!reactResumedVscp) return nullptr;
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, delaySchedVscp, VAccess::READWRITE},
                                 VCMethod::SCHED_RESUME_REACTIVE};
        callp->dtypeSetBit();
        return new AstAssign{flp, new AstVarRef{flp, reactResumedVscp, VAccess::WRITE}, callp};
    };
    // Compute the triggers of what the pass changed, accumulated for 'act', as the reactive
    // region set iterates before 'act' runs again
    const auto newAccumulatep = [&]() -> AstNodeStmt* {
        AstNodeStmt* stmtsp = trigKit.newCompBaseCall();
        if (timingReadyp) {
            stmtsp = AstNode::addNext(stmtsp, timingReadyp->cloneTree(false)->makeStmt());
        }
        return AstNode::addNext(stmtsp, trigKit.newOrIntoCall(trigKit.vscAccp(), trigKit.vscp()));
    };
    AstVarScope* const inReactivep = netlistp->inReactivep();
    // The schedulers of processes continuing in the reactive region set (see V3Timing): those
    // waiting for the Re-Inactive region in the previous pass first, then those resumed
    // outside the reactive region set
    std::vector<AstVarScope*> contSchedps;
    for (AstVarScope* const schedp : {netlistp->reInactSchedp(), netlistp->reactSchedp()}) {
        if (schedp) contSchedps.push_back(schedp);
    }
    const auto newSchedCallp = [&](AstVarScope* schedp, VCMethod method) {
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, schedp, VAccess::READWRITE}, method};
        if (method == VCMethod::SCHED_EMPTY) {
            callp->dtypeSetBit();
        } else {
            callp->dtypeSetVoid();
            AstCExpr* const descp = new AstCExpr{flp, "\"reactive region set\""};
            descp->dtypeSetString();
            callp->addPinsp(descp);
        }
        return callp;
    };
    // An await readied a process waiting in the reactive region set, see V3SchedTrigger
    if (!timingKit.m_reactSchedps.empty()) {
        timingKit.m_reactReadyp = netlistp->topScopep()->createTemp("__VreactReady", 1);
    }
    AstVarScope* const reactReadyp = timingKit.m_reactReadyp;
    // Whether processes continue in the reactive region set, by 'schedps' or readied
    const auto newPendingp = [&](const std::vector<AstVarScope*>& schedps) -> AstNodeExpr* {
        AstNodeExpr* condp
            = reactReadyp ? new AstVarRef{flp, reactReadyp, VAccess::READ} : nullptr;
        for (AstVarScope* const schedp : schedps) {
            AstNodeExpr* const pendingp
                = new AstLogNot{flp, newSchedCallp(schedp, VCMethod::SCHED_EMPTY)};
            condp = condp ? new AstLogOr{flp, condp, pendingp} : pendingp;
        }
        return condp;
    };
    const auto newContinuationsp = [&]() { return newPendingp(contSchedps); };
    // Latch the triggers in 'indices' as the 'react' triggers
    const auto newLatchp = [&](const std::set<uint32_t>& indices) {
        std::map<uint32_t, uint64_t> wordMasks;
        for (const uint32_t index : indices) {
            wordMasks[index / TriggerKit::WORD_SIZE] |= 1ULL << (index % TriggerKit::WORD_SIZE);
        }
        AstNodeStmt* stmtsp = nullptr;
        for (const auto& wordMask : wordMasks) {
            const auto wordp = [&](AstVarScope* vscp, VAccess access) {
                return new AstArraySel{flp, new AstVarRef{flp, vscp, access},
                                       new AstConst{flp, AstConst::Unsized64{}, wordMask.first}};
            };
            AstNodeExpr* const valuep
                = new AstOr{flp, wordp(reactKit.m_vscp, VAccess::READ),
                            new AstAnd{flp, wordp(trigKit.vscp(), VAccess::READ),
                                       new AstConst{flp, AstConst::Unsized64{}, wordMask.second}}};
            stmtsp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                stmtsp, new AstAssign{flp, wordp(reactKit.m_vscp, VAccess::WRITE), valuep});
        }
        return stmtsp;
    };
    // The Re-NBA commit: its trigger fires once per enqueuing into an empty queue, so it is noted
    // as pending until the reactive region set has no other work; then the commit is armed for
    // the next pass. A commit trigger reaching the 'react' region otherwise, e.g. through the
    // 'act' accumulator, is dropped.
    const std::set<uint32_t>& commitTriggers = reactTriggers.m_reNbaCommit;
    AstVarScope* pendingp = nullptr;
    AstVarScope* armedp = nullptr;
    std::map<uint32_t, uint64_t> commitMasks;
    if (!reactKit.empty() && !commitTriggers.empty()) {
        pendingp = netlistp->topScopep()->createTemp("__VreNbaPending", 1);
        armedp = netlistp->topScopep()->createTemp("__VreNbaArmed", 1);
        for (const uint32_t index : commitTriggers) {
            commitMasks[index / TriggerKit::WORD_SIZE] |= 1ULL << (index % TriggerKit::WORD_SIZE);
        }
    }
    const auto commitWordp = [&](uint32_t word, VAccess access) {
        return new AstArraySel{flp, new AstVarRef{flp, reactKit.m_vscp, access},
                               new AstConst{flp, AstConst::Unsized64{}, word}};
    };
    const bool useCond = !reactKit.empty() && (!contSchedps.empty() || reactReadyp);
    createEvalRegion(  //
        netlistp, VEval::REACT, 0, trigKit,
        // Use trigger, or with continuing processes, an explicit condition
        useCond ? nullptr : reactKit.m_vscp,
        // Also run if program threads are pending in the delay scheduler
        [&]() -> AstNodeExpr* {
            AstNodeExpr* condp = nullptr;
            if (useCond) {
                condp = new AstLogOr{flp, trigKit.newAnySetCall(reactKit.m_vscp),
                                     newContinuationsp()};
            }
            if (!pendingProgramsp) return condp;
            return condp ? new AstLogOr{flp, condp, pendingProgramsp} : pendingProgramsp;
        }(),
        // Prep statements
        nullptr,
        // Work statements
        [&]() -> AstNodeStmt* {
            if (reactKit.empty()) {
                // Only pending program threads to resume, if any
                AstNodeStmt* const resumep = newResumeReactivep();
                if (!resumep) return nullptr;
                AstIf* const ifp = new AstIf{
                    flp, new AstVarRef{flp, reactResumedVscp, VAccess::READ}, newAccumulatep()};
                AstNodeStmt* workp = newPromoteIfIdlep();
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(workp, resumep);
                return AstNode::addNext<AstNodeStmt, AstNodeStmt>(workp, ifp);
            }
            // Note reactive logic runs, for V3Delayed and V3Timing
            AstNodeStmt* workp = nullptr;
            if (armedp) {
                AstIf* const ifp = new AstIf{
                    flp, new AstLogNot{flp, new AstVarRef{flp, armedp, VAccess::READ}}};
                for (const auto& wordMask : commitMasks) {
                    ifp->addThensp(new AstAssign{
                        flp, commitWordp(wordMask.first, VAccess::WRITE),
                        new AstAnd{flp, commitWordp(wordMask.first, VAccess::READ),
                                   new AstConst{flp, AstConst::Unsized64{}, ~wordMask.second}}});
                }
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(workp, ifp);
                workp = AstNode::addNext(workp, util::setVar(armedp, 0));
            }
            if (inReactivep) workp = AstNode::addNext(workp, util::setVar(inReactivep, 1));
            // Resume the processes continuing in the Reactive region: those resumed outside the
            // reactive region set, and those triggered, waiting in it. Only once there are none,
            // nor Reactive logic to run, those waiting for the Re-Inactive region
            // (IEEE 1800-2023 4.5).
            AstNodeStmt* reactivep = reactReadyp ? util::setVar(reactReadyp, 0) : nullptr;
            AstVarScope* const reactSchedp = netlistp->reactSchedp();
            if (reactSchedp) {
                reactivep = AstNode::addNext(
                    reactivep,
                    newSchedCallp(reactSchedp, VCMethod::SCHED_MOVE_TO_RESUME_QUEUE)->makeStmt());
                reactivep = AstNode::addNext(
                    reactivep, newSchedCallp(reactSchedp, VCMethod::SCHED_RESUME)->makeStmt());
            }
            reactivep = AstNode::addNext(reactivep, timingKit.m_reactResumesp);
            // Whether work is ready in the Reactive region: 'react' triggers, processes of the
            // reactive region set continuing in it, or program threads. Until there is none,
            // the events of the Re-Inactive region, and the program threads pending after a #0,
            // wait, then are promoted together
            const auto newReactiveReadyp = [&]() {
                AstNodeExpr* condp = trigKit.newAnySetCall(reactKit.m_vscp);
                std::vector<AstVarScope*> reactSchedps;
                if (reactSchedp) reactSchedps.push_back(reactSchedp);
                if (AstNodeExpr* const pendingp = newPendingp(reactSchedps)) {
                    condp = new AstLogOr{flp, condp, pendingp};
                }
                if (AstNodeExpr* const readyp = newProgramsp(VCMethod::SCHED_AWAITING_REACTIVE)) {
                    condp = new AstLogOr{flp, condp, readyp};
                }
                return condp;
            };
            if (AstVarScope* const reInactp = netlistp->reInactSchedp()) {
                AstIf* const ifp = new AstIf{flp, newReactiveReadyp(), reactivep};
                if (AstNodeStmt* const promotep = newPromotep()) ifp->addElsesp(promotep);
                ifp->addElsesp(
                    newSchedCallp(reInactp, VCMethod::SCHED_MOVE_TO_RESUME_QUEUE)->makeStmt());
                ifp->addElsesp(newSchedCallp(reInactp, VCMethod::SCHED_RESUME)->makeStmt());
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(workp, ifp);
            } else {
                if (AstNodeStmt* const promotep = newPromotep()) {
                    workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                        workp, new AstIf{flp, new AstLogNot{flp, newReactiveReadyp()}, promotep});
                }
                if (reactivep) workp = AstNode::addNext(workp, reactivep);
            }
            // Invoke the 'react' function
            workp = AstNode::addNext(workp, util::callVoidFunc(reactKit.m_funcp));
            if (inReactivep) workp = AstNode::addNext(workp, util::setVar(inReactivep, 0));
            // Clear the 'react' triggers
            workp = AstNode::addNext(workp, trigKit.newClearCall(reactKit.m_vscp));
            // Resume pending program threads, noting if any
            workp = AstNode::addNext(workp, newResumeReactivep());
            // Compute the triggers of what the pass changed: those of reactive logic trigger
            // the next pass, all are accumulated for 'act'
            workp = AstNode::addNext(workp, newAccumulatep());
            // But not the Re-NBA commit trigger, which 'act' has no use for. The other triggers
            // of 'react' logic reach the 'react' region again through 'act', which reactive
            // logic tolerates: an action runner or a scheduler with nothing pending does nothing
            for (const auto& wordMask : commitMasks) {
                const auto accp = [&](VAccess access) {
                    return new AstArraySel{
                        flp, new AstVarRef{flp, trigKit.vscAccp(), access},
                        new AstConst{flp, AstConst::Unsized64{}, wordMask.first}};
                };
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                    workp, new AstAssign{flp, accp(VAccess::WRITE),
                                         new AstAnd{flp, accp(VAccess::READ),
                                                    new AstConst{flp, AstConst::Unsized64{},
                                                                 ~wordMask.second}}});
            }
            std::set<uint32_t> logicTriggers = reactTriggers.m_logic;
            const std::set<uint32_t>& timingTriggers = timingKit.m_reactTriggers;
            logicTriggers.insert(timingTriggers.begin(), timingTriggers.end());
            workp = AstNode::addNext(workp, newLatchp(logicTriggers));
            // The Re-NBA region runs once the Reactive and Re-Inactive regions are empty
            // (IEEE 1800-2023 4.4.2.8, 4.5)
            if (pendingp) {
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                    workp,
                    new AstAssign{flp, new AstVarRef{flp, pendingp, VAccess::WRITE},
                                  new AstLogOr{flp, new AstVarRef{flp, pendingp, VAccess::READ},
                                               new AstTriggered{flp,
                                                                trigKit.vscp(),
                                                                {commitTriggers.begin(),
                                                                 commitTriggers.end()}}}});
                AstNodeExpr* condp
                    = new AstLogAnd{flp, new AstVarRef{flp, pendingp, VAccess::READ},
                                    new AstLogNot{flp, trigKit.newAnySetCall(reactKit.m_vscp)}};
                if (AstNodeExpr* const contp = newContinuationsp()) {
                    condp = new AstLogAnd{flp, condp, new AstLogNot{flp, contp}};
                }
                // Nor while program threads are pending
                if (pendingProgramsp) {
                    condp = new AstLogAnd{flp, condp,
                                          new AstLogNot{flp, pendingProgramsp->cloneTree(false)}};
                }
                AstIf* const ifp = new AstIf{flp, condp, util::setVar(pendingp, 0)};
                ifp->addThensp(util::setVar(armedp, 1));
                for (const auto& wordMask : commitMasks) {
                    ifp->addThensp(new AstAssign{
                        flp, commitWordp(wordMask.first, VAccess::WRITE),
                        new AstOr{flp, commitWordp(wordMask.first, VAccess::READ),
                                  new AstConst{flp, AstConst::Unsized64{}, wordMask.second}}});
                }
                workp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(workp, ifp);
            }
            return workp;
        }());
    // The flag is read through calls V3Life may not follow, e.g. virtual ones
    if (inReactivep) netlistp->evalFuncp(VEval::REACT)->noLife(true);
}

// Return the variables that may change other than by an input the wrapper of a library passes,
// as written in functions (which any logic may call), through a virtual interface, or by logic
// with delays or event controls, or run in a region of its own. Runs before scheduling makes
// functions of logic. Initializers and other initial blocks need not count: the wrapper publishes
// the values at time zero from its first clock update.
std::unordered_set<const AstVar*> regOutTaints(const LogicClasses& logicClasses,
                                               const VirtIfaceTriggers& virtIfaceTriggers) {
    std::unordered_set<const AstVar*> taints;
    const auto addWrites = [&](const AstNode* nodep) {
        nodep->foreach([&](const AstVarRef* refp) {
            if (refp->access().isWriteOrRW()) taints.emplace(refp->varp());
        });
    };
    for (const Process& process : logicClasses.m_initial) {
        if (process.m_procp->isSuspendable()) addWrites(process.m_procp);
    }
    for (const ProcessList* const listp : {&logicClasses.m_final, &logicClasses.m_postponed,
                                           &logicClasses.m_observed, &logicClasses.m_reactive}) {
        for (const Process& process : *listp) addWrites(process.m_procp);
    }
    v3Global.rootp()->foreach([&](const AstCFunc* funcp) { addWrites(funcp); });
    for (const VirtIfaceTriggers::TriggerEntry& entry : virtIfaceTriggers.m_triggers) {
        taints.emplace(entry.m_vscp->varp());
    }
    return taints;
}

// Whether an expression of logic run at every evaluation may give another value or have another
// effect each time: a random number, a file read, user C code, a call through DPI. Following the
// calls into the called functions, but not into what a display or an assertion reports, which has
// no effect on the outputs.
class LibUnrepeatableVisitor final : public VNVisitorConst {
    const std::unordered_set<const AstVarScope*>& m_affecting;  // Variables affecting outputs
    std::unordered_set<const AstCFunc*> m_visited;  // Functions already followed
    bool m_found = false;  // Found one
    bool m_toReport = false;  // Under a value only reports take

    // An operator not pure only through an operand, judged by its operands
    static bool operatorOfOperands(const AstNodeExpr* nodep) {
        return VN_IS(nodep, Cond) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeUniop)
               || VN_IS(nodep, Sel) || VN_IS(nodep, ArraySel) || VN_IS(nodep, Concat);
    }

    void visit(AstDisplay*) override {}
    void visit(AstStop*) override {}
    void visit(AstFinish*) override {}
    void visit(AstNodeCCall* nodep) override {
        if (m_found) return;
        iterateChildrenConst(nodep);
        AstCFunc* const funcp = nodep->funcp();
        if (funcp->dpiImportWrapper() || funcp->dpiExportDispatcher()) {
            m_found = true;
        } else if (m_visited.emplace(funcp).second) {
            iterateChildrenConst(funcp);
        }
    }
    // A statement calling a method of a variable that affects no output, such as a queue of
    // deferred assertion reports, changes nothing the outputs depend on, nor do the values it
    // takes, unless taking them has an effect
    void visit(AstStmtExpr* nodep) override {
        if (m_found) return;
        const AstCMethodHard* const methodp = VN_CAST(nodep->exprp(), CMethodHard);
        const AstVarRef* const refp = methodp ? VN_CAST(methodp->fromp(), VarRef) : nullptr;
        if (refp && !m_affecting.count(refp->varScopep())) {
            VL_RESTORER(m_toReport);
            m_toReport = true;
            iterateAndNextConstNull(methodp->pinsp());
            return;
        }
        iterateChildrenConst(nodep);
    }
    // Statements in an expression that only assign compiler temporaries read after them
    void visit(AstExprStmt* nodep) override {
        if (m_found) return;
        for (AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            const AstAssign* const assignp = VN_CAST(stmtp, Assign);
            const AstVarRef* const lhsp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
            if (!lhsp || lhsp->varp()->varType() != VVarType::XTEMP) {
                m_found = true;
                return;
            }
            iterateConst(assignp->rhsp());
            if (m_found) return;
        }
        iterateConst(nodep->resultp());
    }
    void visit(AstNodeExpr* nodep) override {
        if (m_found) return;
        if (!nodep->isPure() && nodep->isPredictOptimizable() && operatorOfOperands(nodep)) {
            iterateChildrenConst(nodep);
            return;
        }
        // Reports may take the time of the evaluation, which changes nothing
        const bool reportTime = m_toReport && (VN_IS(nodep, Time) || VN_IS(nodep, TimeD));
        if (!nodep->isPure() || (!reportTime && !nodep->isPredictOptimizable())) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        if (!m_found) iterateChildrenConst(nodep);
    }

    explicit LibUnrepeatableVisitor(const std::unordered_set<const AstVarScope*>& affecting)
        : m_affecting{affecting} {}

public:
    static bool found(AstNode* nodep, const std::unordered_set<const AstVarScope*>& affecting) {
        LibUnrepeatableVisitor visitor{affecting};
        visitor.iterateConst(nodep);
        return visitor.m_found;
    }
};

// Whether logic has an effect other than writing variables, or computes something differently
// each time: any node not pure, an outputter (a display, an assertion action, the end of the
// simulation, a file write), an expression not predictable from its operands (a file read, a
// random number, the time, user C code, or a function call, whatever the function does), or a
// statement other than plain assignments and control flow (an event trigger, which wakes
// processes without changing a value, a compound assignment, a force or release, a disable, a
// wait, process control), or a write into a class object, whose state outlives the evaluation
// outside the variables of the library
class LibEffectVisitor final : public VNVisitorConst {
    std::unordered_set<const AstCFunc*> m_visited;  // Functions already followed
    bool m_found = false;  // Found one

    static bool plainStmt(const AstNode* nodep) {
        return VN_IS(nodep, Assign) || VN_IS(nodep, AssignW) || VN_IS(nodep, AssignDly)
               || VN_IS(nodep, If) || VN_IS(nodep, Case) || VN_IS(nodep, Loop)
               || VN_IS(nodep, LoopTest) || VN_IS(nodep, JumpBlock) || VN_IS(nodep, JumpGo)
               || VN_IS(nodep, Break) || VN_IS(nodep, Continue) || VN_IS(nodep, Begin)
               || VN_IS(nodep, StmtExpr) || VN_IS(nodep, Comment) || VN_IS(nodep, Return)
               || VN_IS(nodep, CReturn);
    }
    // Whether an assignment writes a member of a class object, whose state is not in variables
    static bool classWrite(const AstNode* nodep) {
        const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign);
        return assignp && assignp->lhsp()->exists([](const AstMemberRef* selp) {
            return VN_IS(selp->fromp()->dtypep()->skipRefp(), ClassRefDType);
        });
    }
    // A statement calling a function is judged by the call
    void visit(AstStmtExpr* nodep) override {
        if (m_found) return;
        if (VN_IS(nodep->exprp(), NodeCCall)) {
            iterateChildrenConst(nodep);
            return;
        }
        visit(static_cast<AstNode*>(nodep));
    }
    // A call of a function is an effect only through what the function does, unless the function
    // is foreign, may suspend, or is a method of a class object
    void visit(AstNodeCCall* nodep) override {
        if (m_found) return;
        AstCFunc* const funcp = nodep->funcp();
        if (funcp->dpiImportWrapper() || funcp->dpiExportDispatcher() || funcp->dpiExportImpl()
            || funcp->isCoroutine() || VN_IS(nodep, CMethodCall)
            || (funcp->scopep() && VN_IS(funcp->scopep()->modp(), Class))) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
        if (m_visited.emplace(funcp).second) iterateChildrenConst(funcp);
    }
    // Statements in an expression that only assign compiler temporaries read after them, as an
    // index computed once for its check and its use
    void visit(AstExprStmt* nodep) override {
        if (m_found) return;
        for (AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            const AstAssign* const assignp = VN_CAST(stmtp, Assign);
            const AstVarRef* const lhsp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
            if (!lhsp || lhsp->varp()->varType() != VVarType::XTEMP) {
                m_found = true;
                return;
            }
            iterateConst(assignp->rhsp());
            if (m_found) return;
        }
        iterateConst(nodep->resultp());
    }
    // Reading the controls of assertions, which only reports depend on, outputs nothing
    void visit(AstCExpr* nodep) override {
        if (m_found) return;
        if (!nodep->assertCtl()) visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstNode* nodep) override {
        if (m_found) return;
        const AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr);
        // An operator not pure only through an operand is judged by its operands
        if (exprp && !nodep->isPure() && exprp->isPredictOptimizable()
            && (VN_IS(nodep, Cond) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeUniop)
                || VN_IS(nodep, Sel) || VN_IS(nodep, ArraySel) || VN_IS(nodep, Concat))) {
            iterateChildrenConst(nodep);
            return;
        }
        if (!nodep->isPure() || nodep->isOutputter() || (exprp && !exprp->isPredictOptimizable())
            || (VN_IS(nodep, NodeStmt) && !plainStmt(nodep)) || classWrite(nodep)) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
    }

public:
    static bool found(AstNode* nodep) {
        LibEffectVisitor visitor;
        visitor.iterateConst(nodep);
        return visitor.m_found;
    }
};

// The variables logic may read before writing them in the same evaluation, so whose values it
// keeps from its previous evaluation: in statement order, a read not preceded by an
// unconditional write of the whole variable, by a blocking assignment of the logic itself, not
// in a branch or loop
class LibLiveInVisitor final : public VNVisitorConst {
    std::unordered_set<const AstVarScope*> m_written;  // Written unconditionally so far
    std::unordered_set<const AstVarScope*>& m_liveInr;  // Read before written
    int m_condDepth = 0;  // Under a branch or loop
    const bool m_callWrites;  // Writes by reference, such as of a call's result, also count
    bool m_inLhs = false;  // Under the target of an assignment not writing the whole variable

    void visit(AstVarRef* nodep) override {
        if (nodep->access().isReadOrRW() && !m_written.count(nodep->varScopep())) {
            m_liveInr.emplace(nodep->varScopep());
        } else if (m_callWrites && !m_inLhs && nodep->access().isWriteOnly() && m_condDepth == 0) {
            m_written.emplace(nodep->varScopep());
        }
    }
    void visit(AstNodeAssign* nodep) override {
        iterateConst(nodep->rhsp());
        AstVarRef* const refp = VN_CAST(nodep->lhsp(), VarRef);
        if (refp && m_condDepth == 0 && VN_IS(nodep, Assign)) {
            m_written.emplace(refp->varScopep());
        } else {
            // Its indices, and a read of the variable by a partial write
            VL_RESTORER(m_inLhs);
            m_inLhs = true;
            iterateConst(nodep->lhsp());
        }
    }
    void visit(AstIf* nodep) override { conditional(nodep); }
    void visit(AstCase* nodep) override { conditional(nodep); }
    void visit(AstLoop* nodep) override { conditional(nodep); }
    void visit(AstJumpBlock* nodep) override { conditional(nodep); }
    void visit(AstSenTree*) override {}  // Sensitivities are not reads of the evaluation
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }
    void conditional(AstNode* nodep) {
        ++m_condDepth;
        iterateChildrenConst(nodep);
        --m_condDepth;
    }

public:
    LibLiveInVisitor(AstNode* nodep, std::unordered_set<const AstVarScope*>& liveInr,
                     bool callWrites = false)
        : m_liveInr{liveInr}
        , m_callWrites{callWrites} {
        iterateConst(nodep);
    }
};

// Whether 'ico' logic may give a different result, or have another effect, when it runs again
// with the same values of the variables it reads, so runs at every evaluation, as without the
// option: it has an effect or reads hidden state (see IcoVpiEffectVisitor); it reads a variable
// it wrote in an earlier run; it reads a variable written in a function ('funcWrittenVarps'),
// which may change between evaluations; or it writes a public read-write variable C++ code may
// write (a deposit), which is not a top level port. A write through the VPI into a variable only
// the VPI writes runs this logic again anyway.
bool icoVpiHidden(AstNode* logicp, const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    if (IcoVpiEffectVisitor::found(logicp)) return true;
    std::unordered_set<const AstVarScope*> writes;
    bool writesPublic = false;
    bool readsFuncWritten = false;
    logicp->foreach([&](const AstVarRef* refp) {
        const AstVar* const varp = refp->varp();
        if (refp->access().isReadOrRW() && funcWrittenVarps.count(varp)) readsFuncWritten = true;
        if (!refp->access().isWriteOrRW()) return;
        writes.emplace(refp->varScopep());
        if (varp->isSigUserRWPublic() && !varp->isPrimaryIO()
            && !vpiWriteOnlyPublic(varp, funcWrittenVarps)) {
            writesPublic = true;
        }
    });
    if (writesPublic || readsFuncWritten) return true;
    std::unordered_set<const AstVarScope*> liveIn;
    LibLiveInVisitor{logicp, liveIn, true};
    return std::any_of(writes.begin(), writes.end(),
                       [&](const AstVarScope* vscp) { return liveIn.count(vscp) > 0; });
}

// Whether a library evaluated again with the inputs it had at its previous evaluation, without
// an update of its clocks between, gives the same outputs, so the combinational update of its
// wrapper may reuse its results for unchanged inputs. Only the logic that may affect an output
// counts, so not assertions and what they report. Such logic may change its outputs otherwise if
// it runs without a change of its inputs, if it computes something differently each time, like
// a random number or a file read, or through functions called through DPI. A write through the
// VPI runs the update of the clocks, whose newer results the wrapper then selects.
// Whether everything logic affecting a library's outputs reads, the functions it calls included,
// is something the evaluation reusing its results would see change: a port, or a variable of the
// block every writer of which the scheduler sees, compiler state, constants, the arguments and
// automatic locals of a function called, through nodes named here. Anything else, as a member of
// a class object, a variable written in a function or through the VPI, a forced variable, the
// time, a random number, user C code or a foreign function, refuses the reuse.
class LibReadAllowVisitor final : public VNVisitorConst {
    const std::unordered_set<const AstVar*>& m_funcWrittenVarps;  // Written in functions
    // Functions already followed, with the contexts they were followed in, as what a report
    // may read another call may not
    std::unordered_map<const AstCFunc*, uint8_t> m_visited;
    std::string m_reason;  // Why not, if not
    bool m_inFunc = false;  // In the body of a function followed
    bool m_inReport = false;  // Under a report, whose message may take the time
    bool m_inReportCond = false;  // Under the condition of a branch
    bool m_assertCtlOk = false;  // Under the condition of a branch that only reports

    void refuse(const std::string& reason) {
        if (m_reason.empty()) m_reason = reason;
    }
    // Whether statements only report: displays, stops and finishes, and what the compiler keeps
    // for reports, in branches of their own. A jump, a return or a call may decide more.
    static bool reportsOnly(const AstNode* stmtsp) {
        for (const AstNode* nodep = stmtsp; nodep; nodep = nodep->nextp()) {
            if (VN_IS(nodep, Display) || VN_IS(nodep, Stop) || VN_IS(nodep, Finish)
                || VN_IS(nodep, Comment)) {
                continue;
            }
            if (const AstIf* const ifp = VN_CAST(nodep, If)) {
                if (reportsOnly(ifp->thensp()) && reportsOnly(ifp->elsesp())) continue;
                return false;
            }
            if (const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign)) {
                const AstVarRef* const refp = VN_CAST(assignp->lhsp(), VarRef);
                if (refp && refp->varp()->ignoreSchedWrite()) continue;
                return false;
            }
            if (const AstFireEvent* const firep = VN_CAST(nodep, FireEvent)) {
                const AstVarRef* const refp = VN_CAST(firep->operandp(), VarRef);
                if (refp && refp->varp()->isInternal()) continue;
                return false;
            }
            const AstStmtExpr* const stmtp = VN_CAST(nodep, StmtExpr);
            const AstCMethodHard* const callp
                = stmtp ? VN_CAST(stmtp->exprp(), CMethodHard) : nullptr;
            const AstVarRef* const fromp = callp ? VN_CAST(callp->fromp(), VarRef) : nullptr;
            if (fromp && fromp->varp()->ignoreSchedWrite()) continue;
            return false;
        }
        return true;
    }
    // A variable whose value the evaluation sees change
    bool namedVar(const AstVar* varp) const {
        // An automatic variable of a function, as its arguments and result
        if (varp->isFuncLocal()) return !varp->lifetime().isStatic();
        if (icoIsCompilerState(varp) || varp->varType() == VVarType::XTEMP) return true;
        if (varp->isClassMember()) return false;
        // C++ code may write one declared for it directly, which the evaluation does not see
        if (varp->isSigCppPublic()) return false;
        if (varp->isSigUserRWPublic() || varp->isForceable()) {
            if (v3Global.opt.allPublic() || varp->isWrittenByDpi()) return false;
            // A write through the VPI drops the results kept for reuse (see V3ProtectLib), so a
            // variable only that writes, deposits or forces is named
            if (!v3Global.opt.vpi() || !v3Global.opt.vpiWriteInvalidation()) return false;
        }
        if (m_funcWrittenVarps.count(varp)) return false;
        const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
        while (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = adtypep->subDTypep()->skipRefp();
        }
        return dtypep->isIntegralOrPacked() && !dtypep->isEvent();
    }

    void visit(AstVarRef* nodep) override {
        if (!m_reason.empty()) return;
        if (nodep->access().isReadOrRW() && !namedVar(nodep->varp())) {
            refuse(nodep->varp()->isClassMember() ? "reads a member of a class object"
                   : nodep->varp()->isSigUserRWPublic() || nodep->varp()->isSigCppPublic()
                           || nodep->varp()->isForceable()
                       ? "reads a variable C code may write"
                   : m_funcWrittenVarps.count(nodep->varp())
                       ? "reads a variable written in a function"
                       : "reads a variable of a type not named");
        }
    }
    // A function called is followed, unless foreign, suspending or a method of a class object
    void visit(AstNodeCCall* nodep) override {
        if (!m_reason.empty()) return;
        AstCFunc* const funcp = nodep->funcp();
        if (funcp->dpiImportWrapper() || funcp->dpiExportDispatcher() || funcp->dpiExportImpl()) {
            refuse("calls a foreign function");
            return;
        }
        if (funcp->isCoroutine()) {
            refuse("calls a function that may suspend");
            return;
        }
        if (VN_IS(nodep, CMethodCall)
            || (funcp->scopep() && VN_IS(funcp->scopep()->modp(), Class))) {
            refuse("calls a method of a class object");
            return;
        }
        iterateChildrenConst(nodep);
        const uint8_t context
            = (m_inReport ? 1 : 0) | (m_inReportCond ? 2 : 0) | (m_assertCtlOk ? 4 : 0);
        uint8_t& visited = m_visited[funcp];
        if (!(visited & (1U << context))) {
            visited |= 1U << context;
            VL_RESTORER(m_inFunc);
            m_inFunc = true;
            iterateChildrenConst(funcp);
        }
    }
    // A method of compiler state, as the queue of deferred reports or what a process waits on
    void visit(AstCMethodHard* nodep) override {
        if (!m_reason.empty()) return;
        const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
        const AstBasicDType* const basicp = refp ? refp->varp()->basicp() : nullptr;
        if (!refp
            || !(refp->varp()->isInternal() || refp->varp()->ignoreSchedWrite()
                 || refp->varp()->isTemp() || (basicp && basicp->isTriggerScheduler()))) {
            refuse("calls a method not of compiler state");
            return;
        }
        // Its arguments may hold C code the compiler made, as names, or a report
        VL_RESTORER(m_inReportCond);
        VL_RESTORER(m_inReport);
        m_inReportCond = true;
        m_inReport = true;
        iterateAndNextConstNull(nodep->pinsp());
    }
    // The condition of a branch may read what the compiler checks in C code, as the assertion
    // controls, which decide only whether reports run
    void visit(AstIf* nodep) override {
        if (!m_reason.empty()) return;
        {
            VL_RESTORER(m_inReportCond);
            VL_RESTORER(m_assertCtlOk);
            m_inReportCond = true;
            // The controls of assertions may decide reports, and what the compiler keeps for
            // them, which outputs do not depend on
            m_assertCtlOk = reportsOnly(nodep->thensp()) && reportsOnly(nodep->elsesp());
            iterateConst(nodep->condp());
        }
        iterateAndNextConstNull(nodep->thensp());
        iterateAndNextConstNull(nodep->elsesp());
    }
    // The commit of nonblocking assignments the compiler queued writes what they wrote
    void visit(AstNbaCommit*) override {}
    // An event of the compiler that only starts reports (see findIcoReportEvents)
    void visit(AstFireEvent* nodep) override {
        if (!m_reason.empty()) return;
        const AstVarRef* const refp = VN_CAST(nodep->operandp(), VarRef);
        if (!refp || !refp->varp()->isInternal()) refuse("triggers an event");
    }
    // A nonblocking assignment the queue of the compiler commits: its values are read now
    void visit(AstNbaEnqueue* nodep) override {
        if (!m_reason.empty()) return;
        if (nodep->delayp()) {
            refuse("delays a nonblocking assignment");
            return;
        }
        iterateAndNextConstNull(nodep->argsp());
    }
    // The test of a loop may read C code the compiler made, as whether the simulation ends
    void visit(AstLoopTest* nodep) override {
        if (!m_reason.empty()) return;
        VL_RESTORER(m_inReportCond);
        m_inReportCond = true;
        iterateChildrenConst(nodep);
    }
    // What the compiler keeps for reports may hold the controls of assertions too
    void visit(AstNodeAssign* nodep) override {
        if (!m_reason.empty()) return;
        const AstVarRef* const refp = VN_CAST(nodep->lhsp(), VarRef);
        VL_RESTORER(m_assertCtlOk);
        if (refp && refp->varp()->ignoreSchedWrite()) m_assertCtlOk = true;
        visit(static_cast<AstNode*>(nodep));
    }
    // The controls of assertions change outside the evaluation, by assertion control tasks of any
    // model of the context, so logic affecting the outputs may read them only to decide reports
    void visit(AstCExpr* nodep) override {
        if (!m_reason.empty()) return;
        if (nodep->assertCtl() && !m_assertCtlOk) {
            refuse("reads the controls of assertions");
            return;
        }
        visit(static_cast<AstNode*>(nodep));
    }
    // Reports may take the time
    void visit(AstDisplay* nodep) override {
        if (!m_reason.empty()) return;
        VL_RESTORER(m_inReport);
        m_inReport = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        if (!m_reason.empty()) return;
        // Named statements and expressions, pure and predictable from what they read
        const bool named
            = VN_IS(nodep, NodeProcedure) || VN_IS(nodep, NodeAssign) || VN_IS(nodep, If)
              || VN_IS(nodep, Loop) || VN_IS(nodep, LoopTest) || VN_IS(nodep, StmtExpr)
              || VN_IS(nodep, CReturn) || VN_IS(nodep, JumpBlock) || VN_IS(nodep, JumpGo)
              || VN_IS(nodep, CLocalScope) || VN_IS(nodep, Comment) || VN_IS(nodep, Stop)
              || VN_IS(nodep, Finish) || VN_IS(nodep, CFunc) || VN_IS(nodep, Var)
              || VN_IS(nodep, SenTree) || VN_IS(nodep, SenItem) || VN_IS(nodep, CAwait)
              || VN_IS(nodep, ExprStmt) || VN_IS(nodep, Const) || VN_IS(nodep, NodeBiop)
              || VN_IS(nodep, NodeUniop) || VN_IS(nodep, NodeTriop) || VN_IS(nodep, Cond)
              || VN_IS(nodep, ArraySel) || VN_IS(nodep, Concat) || VN_IS(nodep, Replicate)
              || VN_IS(nodep, CCast) || VN_IS(nodep, MatchMasked) || VN_IS(nodep, ConsArray)
              || VN_IS(nodep, ConsArrayItem)
              // The arguments do not change during a run
              || VN_IS(nodep, TestPlusArgs)
              // The initial value of a variable; one random at each evaluation, as with
              // --x-initial unique, is one of the values an unknown may take
              || VN_IS(nodep, CReset)
              || (m_inReport
                  && (VN_IS(nodep, SFormatF) || VN_IS(nodep, SFormatArg) || VN_IS(nodep, ScopeName)
                      || VN_IS(nodep, Time) || VN_IS(nodep, TimeD)))
              || (VN_IS(nodep, CExpr) && (m_inReportCond || nodep->isPure()))
              || VN_IS(nodep, Text);
        if (const AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr)) {
            if (!m_inReport && !(m_inReportCond && VN_IS(nodep, CExpr))
                && !exprp->isPredictOptimizable() && !VN_IS(nodep, ExprStmt)
                && !VN_IS(nodep, TestPlusArgs)) {
                refuse("reads a value not predictable from its operands");
                return;
            }
        }
        if (!named) {
            refuse(std::string{"reads through a node not named: "} + nodep->typeName());
            return;
        }
        iterateChildrenConst(nodep);
    }

    LibReadAllowVisitor(AstNode* nodep, const std::unordered_set<const AstVar*>& funcWrittenVarps)
        : m_funcWrittenVarps{funcWrittenVarps} {
        iterateConst(nodep);
    }

public:
    // Why logic reads something not named, if it does
    static std::string reason(AstNode* nodep,
                              const std::unordered_set<const AstVar*>& funcWrittenVarps) {
        return LibReadAllowVisitor{nodep, funcWrittenVarps}.m_reason;
    }
};

// The sensitivities a process that suspends waits on, through the tasks it calls too
class LibWaitSensesVisitor final : public VNVisitorConst {
    std::unordered_set<const AstCFunc*> m_visited;  // Functions already followed
    std::vector<AstSenTree*>& m_sensesr;  // Sensitivities found

    void visit(AstCAwait* nodep) override {
        if (AstSenTree* const sentreep = nodep->sentreep()) m_sensesr.push_back(sentreep);
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        if (m_visited.emplace(nodep->funcp()).second) iterateChildrenConst(nodep->funcp());
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    LibWaitSensesVisitor(AstNode* nodep, std::vector<AstSenTree*>& sensesr)
        : m_sensesr{sensesr} {
        iterateConst(nodep);
    }
};

// The values a position may have, from the widths of what it is computed from, its constants, and
// the conditions it is evaluated under, as those V3Unknown makes for an index out of range
class LibPositionRange final {
public:
    struct Range final {
        uint64_t m_lo;  // The least value
        uint64_t m_hi;  // The largest value
    };

private:
    struct Limit final {
        const AstNodeExpr* m_exprp;  // This expression
        uint64_t m_max;  // is known to have at most this value
    };
    std::vector<Limit> m_limits;  // What is known where the position is evaluated

    static uint64_t maxOf(int width) {
        return width < 64 ? (uint64_t{1} << width) - 1 : std::numeric_limits<uint64_t>::max();
    }
    // Note what holds if 'condp' is true
    void assume(const AstNodeExpr* condp) {
        const AstGte* const gtep = VN_CAST(condp, Gte);
        const AstConst* const constp = gtep ? VN_CAST(gtep->lhsp(), Const) : nullptr;
        if (!constp || constp->isWide() || constp->num().isFourState()) return;
        m_limits.push_back({gtep->rhsp(), constp->toUQuad()});
    }
    Range evaluate(const AstNodeExpr* nodep) {
        const uint64_t max = maxOf(nodep->width());
        uint64_t limit = max;
        for (const Limit& known : m_limits) {
            if (nodep->sameTree(known.m_exprp)) limit = std::min(limit, known.m_max);
        }
        const auto atMost = [&](Range range) -> Range {
            return {std::min(range.m_lo, limit), std::min(range.m_hi, limit)};
        };
        if (nodep->isWide()) return {0, max};
        if (const AstConst* const constp = VN_CAST(nodep, Const)) {
            if (constp->num().isFourState()) return atMost({0, max});
            return {constp->toUQuad(), constp->toUQuad()};
        }
        if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
            return atMost(evaluate(extendp->lhsp()));
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            // The low bits of a value that fits in them
            if (!VN_IS(selp->lsbp(), Const) || !selp->lsbp()->isZero()) return atMost({0, max});
            const Range range = evaluate(selp->fromp());
            return atMost(range.m_hi <= max ? range : Range{0, max});
        }
        if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            const size_t known = m_limits.size();
            assume(condp->condp());
            const Range thenRange = evaluate(condp->thenp());
            m_limits.resize(known);
            const Range elseRange = evaluate(condp->elsep());
            // A branch giving more than the value is known to have was not taken
            if (elseRange.m_lo > limit) return atMost(thenRange);
            if (thenRange.m_lo > limit) return atMost(elseRange);
            return atMost({std::min(thenRange.m_lo, elseRange.m_lo),
                           std::max(thenRange.m_hi, elseRange.m_hi)});
        }
        if (VN_IS(nodep, Add) || VN_IS(nodep, Mul)) {
            const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
            const Range lhs = evaluate(biopp->lhsp());
            const Range rhs = evaluate(biopp->rhsp());
            // Not if it may wrap around
            if (VN_IS(nodep, Add)) {
                if (lhs.m_hi <= max && rhs.m_hi <= max - lhs.m_hi) {
                    return atMost({lhs.m_lo + rhs.m_lo, lhs.m_hi + rhs.m_hi});
                }
            } else if (!lhs.m_hi || rhs.m_hi <= max / lhs.m_hi) {
                return atMost({lhs.m_lo * rhs.m_lo, lhs.m_hi * rhs.m_hi});
            }
        }
        return atMost({0, max});
    }

    // Note the conditions 'nodep' is evaluated under, whose variables nothing in between writes:
    // those of expressions, and that of a statement alone. Returns whether it may be evaluated.
    bool enter(const AstNode* nodep) {
        std::vector<std::pair<const AstNodeExpr*, bool>> conditions;  // And whether each holds
        for (const AstNode* abovep = nodep->backp(); abovep; abovep = nodep->backp()) {
            if (abovep->nextp() == nodep) {  // An earlier statement or argument
                if (VN_IS(nodep, NodeStmt)) break;
            } else if (const AstCond* const condp = VN_CAST(abovep, Cond)) {
                if (condp->condp() != nodep) {
                    conditions.emplace_back(condp->condp(), condp->thenp() == nodep);
                }
            } else if (const AstIf* const ifp = VN_CAST(abovep, If)) {
                if (ifp->thensp() == nodep && !nodep->nextp() && VN_IS(nodep, NodeAssign)) {
                    conditions.emplace_back(ifp->condp(), true);
                }
                break;
            } else if (VN_IS(nodep, NodeStmt)) {
                break;
            }
            nodep = abovep;
        }
        for (auto it = conditions.rbegin(); it != conditions.rend(); ++it) {  // Outermost first
            if (it->second) {
                assume(it->first);
                continue;
            }
            const AstGte* const gtep = VN_CAST(it->first, Gte);
            const AstConst* const constp = gtep ? VN_CAST(gtep->lhsp(), Const) : nullptr;
            if (!constp || constp->isWide() || constp->num().isFourState()) continue;
            if (!gtep->rhsp()->isWide() && evaluate(gtep->rhsp()).m_hi <= constp->toUQuad()) {
                return false;  // It always holds
            }
        }
        return true;
    }

public:
    // Whether an expression may be evaluated, that is, is not in a branch never taken
    static bool reachable(const AstNodeExpr* nodep) { return LibPositionRange{}.enter(nodep); }
    // The values of the position of a select
    static Range of(const AstSel* selp) {
        LibPositionRange self;
        self.enter(selp);
        return self.evaluate(selp->lsbp());
    }
};
// The bits a reference may access, as util::accessedBits, but no more of a packed variable than
// a select at a varying position can reach, as within a member that is an array
static util::BitRange libAccessedBits(const AstVarRef* refp, bool* exactp = nullptr) {
    bool exact = true;
    const util::BitRange bits = util::accessedBits(refp, &exact);
    // Not all of them if a further select takes some of what the first one does
    int sels = 0;
    for (const AstNode* nodep = refp;;) {
        const AstNode* const abovep = nodep->backp();
        const AstSel* const selp = VN_CAST(abovep, Sel);
        const AstNodeSel* const nselp = VN_CAST(abovep, NodeSel);
        const AstStructSel* const sselp = VN_CAST(abovep, StructSel);
        if (!((selp && selp->fromp() == nodep) || (nselp && nselp->fromp() == nodep)
              || (sselp && sselp->fromp() == nodep))) {
            break;
        }
        if (sels) exact = false;
        if (selp) ++sels;
        nodep = abovep;
    }
    if (exactp) *exactp = exact;
    const AstSel* const selp = VN_CAST(refp->backp(), Sel);
    if (exact || !selp || selp->fromp() != refp) return bits;
    if (!refp->varScopep()->dtypep()->skipRefp()->isIntegralOrPacked()) return bits;
    const LibPositionRange::Range lsbs = LibPositionRange::of(selp);
    const uint64_t end = static_cast<uint64_t>(bits.second);
    if (lsbs.m_lo >= end) return bits;
    const int lo = std::max(bits.first, static_cast<int>(lsbs.m_lo));
    const int hi = static_cast<int>(
        std::min(end, std::min(lsbs.m_hi, end) + static_cast<uint64_t>(selp->widthConst())));
    return lo < hi ? util::BitRange{lo, hi} : bits;
}

// Why a process may wait for something the evaluation would not see change, or an empty string
static std::string libWaitReason(AstNodeProcedure* procp,
                                 const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    std::vector<AstSenTree*> senses;
    LibWaitSensesVisitor{procp, senses};
    for (AstSenTree* const sentreep : senses) {
        const std::string reason = LibReadAllowVisitor::reason(sentreep, funcWrittenVarps);
        if (!reason.empty()) return "a wait " + reason;
    }
    return "";
}
// The same for all processes: one waiting for that may only resume in the next evaluation
static std::string libWaitReason(const LogicClasses& logicClasses,
                                 const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    for (const ProcessList* const listp :
         {&logicClasses.m_initial, &logicClasses.m_comb, &logicClasses.m_clocked,
          &logicClasses.m_hybrid, &logicClasses.m_changed, &logicClasses.m_postponed,
          &logicClasses.m_observed, &logicClasses.m_reactive}) {
        for (const Process& process : *listp) {
            const std::string reason = libWaitReason(process.m_procp, funcWrittenVarps);
            if (!reason.empty()) return reason;
        }
    }
    return "";
}

// Call back on each read of a process, in the order of its statements, that may be of a value it
// did not write itself before in the same run, with the bits of these: a write counts for the
// reads after it, but one in a branch or loop only for those there. A function called is seen
// once, as if called first. Reads in assertion action blocks of an always_comb or always_latch
// are left out, as these do not make it sensitive to what they read (IEEE 1800-2023 9.2.2.2.1).
class LibOutsideReadVisitor final : public VNVisitorConst {
public:
    using ReadFunc = std::function<void(const AstVarScope* vscp, const util::BitRange& bits)>;

private:
    // STATE
    const std::unordered_set<const AstVarScope*>& m_ignorer;  // Variables not of interest
    const ReadFunc m_f;  // Called for each such read
    std::unordered_map<const AstVarScope*, util::BitRanges> m_written;  // What it wrote so far
    std::vector<std::pair<const AstVarScope*, util::BitRanges>> m_undo;  // Those before a write
    std::unordered_set<const AstCFunc*> m_calledps;  // Functions seen
    bool m_inCallee = false;  // Under a called function
    bool m_inTarget = false;  // Under the target of a blocking assignment
    const bool m_actionReads;  // Reads in assertion action blocks are the process's, too

    // METHODS
    // Iterate with what is written there not counting for later reads
    template <typename T_Callable>
    void scoped(T_Callable&& f) {
        const size_t before = m_undo.size();
        f();
        while (m_undo.size() > before) {
            m_written[m_undo.back().first] = std::move(m_undo.back().second);
            m_undo.pop_back();
        }
    }

    // VISITORS
    void visit(AstVarRef* nodep) override {
        const AstVarScope* const vscp = nodep->varScopep();
        // Variables declared in a called function are not the process's (as foreachLogicAccess)
        if (m_inCallee && nodep->varp()->isFuncLocal()) return;
        if (nodep->varp()->ignoreSchedWrite() || m_ignorer.count(vscp)) return;
        bool exact = true;
        const util::BitRange bits = libAccessedBits(nodep, &exact);
        if (nodep->access().isReadOrRW()) {
            if (nodep->inAssertAction() && !m_actionReads) return;
            // Nothing uses the value of one that only orders the process
            if (VN_IS(nodep->backp(), StmtExpr)) return;
            if (!LibPositionRange::reachable(nodep)) return;
            const auto it = m_written.find(vscp);
            if (it == m_written.end()) {
                m_f(vscp, bits);
            } else {
                for (const util::BitRange& part : it->second.uncovered(bits)) m_f(vscp, part);
            }
        } else if (exact && m_inTarget) {
            util::BitRanges& written = m_written[vscp];
            m_undo.emplace_back(vscp, written);
            written.add(bits);
        }
    }
    void visit(AstNodeAssign* nodep) override {
        // The value first, which may read what this writes
        iterateConst(nodep->rhsp());
        VL_RESTORER(m_inTarget);
        m_inTarget = VN_IS(nodep, Assign);
        iterateConst(nodep->lhsp());
    }
    void visit(AstIf* nodep) override {
        iterateConst(nodep->condp());
        scoped([&]() { iterateAndNextConstNull(nodep->thensp()); });
        scoped([&]() { iterateAndNextConstNull(nodep->elsesp()); });
    }
    void visit(AstNodeCCall* nodep) override {
        scoped([&]() { iterateChildrenConst(nodep); });
        // Whatever it calls, also a task or method, whose reads do not run the process
        AstCFunc* const funcp = nodep->funcp();
        if (nodep->inAssertAction() && !m_actionReads) return;
        if (!m_calledps.emplace(funcp).second) return;
        VL_RESTORER(m_inCallee);
        VL_RESTORER(m_inTarget);
        m_inCallee = true;
        m_inTarget = false;
        std::unordered_map<const AstVarScope*, util::BitRanges> written;
        written.swap(m_written);
        scoped([&]() { iterateChildrenConst(funcp); });
        written.swap(m_written);
    }
    void visit(AstSenTree*) override {}  // Sensitivities are not reads of the run
    // What an expression writes may depend on its other operands, as may what is in any other
    // statement holding statements
    void visit(AstNodeExpr* nodep) override {
        if (VN_IS(nodep, Sel) || VN_IS(nodep, NodeSel) || VN_IS(nodep, StructSel)) {
            iterateChildrenConst(nodep);
            return;
        }
        VL_RESTORER(m_inTarget);
        // The parts of a concatenation are targets, too
        if (!VN_IS(nodep, Concat)) m_inTarget = false;
        if (m_inTarget) {
            iterateChildrenConst(nodep);
        } else {
            scoped([&]() { iterateChildrenConst(nodep); });
        }
    }
    void visit(AstNode* nodep) override {
        scoped([&]() { iterateChildrenConst(nodep); });
    }

public:
    LibOutsideReadVisitor(const AstNodeProcedure* procp,
                          const std::unordered_set<const AstVarScope*>& ignore, ReadFunc f)
        : m_ignorer{ignore}
        , m_f{std::move(f)}
        , m_actionReads{!VN_IS(procp, Always) || !VN_AS(procp, Always)->userComb()} {
        iterateAndNextConstNull(procp->stmtsp());
    }
};

// What is known of the writes of variables, from before any logic moves out of its process: each
// write in the netlist is noted first, and then what a process of a known kind does is claimed.
// The rest is by something not known to run anything, as code calling a function from outside.
class LibWriteFacts final {
    // STATE
    std::unordered_map<const AstVarRef*, const AstVarScope*> m_unclaimed;  // Writes not claimed
    std::unordered_map<const AstVarScope*, util::BitRanges> m_unknown;  // Bits of these
    std::unordered_map<const AstVarScope*, util::BitRanges> m_waiting;  // Bits processes write
                                                                        // that wait
    std::vector<const AstNodeProcedure*> m_procps;  // Processes with claims that must remain
    std::vector<const AstNodeProcedure*> m_waitingps;  // Processes that wait

    // METHODS
    // Call 'f' with each node of 'rootp' and of all it calls, in no order
    template <typename T_Callable>
    static void foreachReached(const AstNode* rootp, T_Callable&& f) {
        std::unordered_set<const AstCFunc*> followed;
        std::vector<const AstNode*> todo{rootp};
        while (!todo.empty()) {
            const AstNode* const nodep = todo.back();
            todo.pop_back();
            nodep->foreach([&](const AstNode* subp) {
                f(subp);
                const AstNodeCCall* const callp = VN_CAST(subp, NodeCCall);
                if (callp && followed.emplace(callp->funcp()).second) {
                    todo.push_back(callp->funcp());
                }
            });
        }
    }
    // Claim all writes of 'nodep', and of all it calls, as of a process that waits
    void claimWaiting(const AstNode* nodep) {
        foreachReached(nodep, [&](const AstNode* subp) {
            const AstVarRef* const refp = VN_CAST(subp, VarRef);
            if (!refp || !refp->access().isWriteOrRW()) return;
            m_waiting[refp->varScopep()].add(libAccessedBits(refp));
            m_unclaimed.erase(refp);
        });
    }
    // Do not take the writes of a process to run what is sensitive to them if it has a 'wait' for
    // what another process that waits writes: whatever any process resumes for, one in a 'wait'
    // goes on once its condition holds, so also if that was just made so in the same resumption,
    // without what it waits for having changed as far as the scheduler has seen
    void distrustWaits() {
        std::unordered_map<const AstVarScope*, std::unordered_set<const AstNodeProcedure*>>
            writers;
        for (const AstNodeProcedure* const procp : m_waitingps) {
            foreachReached(procp, [&](const AstNode* nodep) {
                const AstVarRef* const refp = VN_CAST(nodep, VarRef);
                if (refp && refp->access().isWriteOrRW()) {
                    writers[refp->varScopep()].emplace(procp);
                }
            });
        }
        for (const AstNodeProcedure* const procp : m_waitingps) {
            bool forks = false;  // So another process may be a part of this one
            std::vector<const AstSenTree*> senses;  // Of its 'wait' statements
            foreachReached(procp, [&](const AstNode* nodep) {
                if (VN_IS(nodep, Fork)) forks = true;
                const AstCAwait* const awaitp = VN_CAST(nodep, CAwait);
                const AstCMethodHard* const callp
                    = awaitp ? VN_CAST(awaitp->exprp(), CMethodHard) : nullptr;
                if (!callp || !awaitp->sentreep()) return;
                if (callp->method() != VCMethod::SCHED_TRIGGER) return;
                // Resumed with any other (see VlTriggerScheduler::trigger())
                const AstConst* const readyp = VN_CAST(callp->pinsp(), Const);
                if (!readyp || !readyp->isZero()) senses.push_back(awaitp->sentreep());
            });
            const bool distrust
                = std::any_of(senses.begin(), senses.end(), [&](const AstSenTree* sentreep) {
                      return sentreep->exists([&](const AstVarRef* refp) {
                          const auto it = writers.find(refp->varScopep());
                          return it != writers.end()
                                 && (forks || it->second.size() > 1 || !it->second.count(procp));
                      });
                  });
            if (!distrust) continue;
            foreachReached(procp, [&](const AstNode* nodep) {
                const AstVarRef* const refp = VN_CAST(nodep, VarRef);
                if (refp && refp->access().isWriteOrRW()) {
                    m_unknown[refp->varScopep()].add({0, std::numeric_limits<int>::max()});
                }
            });
        }
    }
    void claim(const ProcessList& processes, bool once) {
        for (const Process& process : processes) {
            bool waits = process.m_procp->isSuspendable();
            foreachReached(process.m_procp, [&](const AstNode* nodep) {
                const AstCFunc* const funcp = VN_CAST(nodep, CFunc);
                if (VN_IS(nodep, Fork) || VN_IS(nodep, CAwait) || (funcp && funcp->isCoroutine()))
                    waits = true;
            });
            if (waits) {
                claimWaiting(process.m_procp);
                m_waitingps.push_back(process.m_procp);
                continue;
            }
            util::foreachLogicRef(process.m_procp, [&](const AstVarRef* refp, VAccess access) {
                if (access.isWriteOrRW()) m_unclaimed.erase(refp);
            });
            if (!once) m_procps.push_back(process.m_procp);
        }
    }

public:
    // Note all writes, while all logic is in the netlist
    explicit LibWriteFacts(const AstNetlist* netlistp) {
        netlistp->foreach([&](const AstVarRef* refp) {
            if (!refp->access().isWriteOrRW()) return;
            if (!refp->varScopep() || refp->varp()->ignoreSchedWrite()) return;
            m_unclaimed.emplace(refp, refp->varScopep());
        });
        // The functions committing nonblocking assignments are called by the scheduler, which
        // knows what they write, but not with other writes of the process
        netlistp->foreach([&](const AstNbaEnqueue* enqueuep) { claimWaiting(enqueuep->funcp()); });
    }
    // Claim those of the processes, before any is taken apart
    void claim(const LogicClasses& logicClasses) {
        // What is set once, before any other process runs, does not change
        claim(logicClasses.m_static, true);
        claim(logicClasses.m_initial, true);
        for (const ProcessList* const listp :
             {&logicClasses.m_comb, &logicClasses.m_hybrid, &logicClasses.m_changed,
              &logicClasses.m_clocked, &logicClasses.m_postponed, &logicClasses.m_observed,
              &logicClasses.m_reactive}) {
            claim(*listp, false);
        }
        for (const auto& pair : m_unclaimed) {
            // The whole variable, as these need not be in a statement
            m_unknown[pair.second].add({0, std::numeric_limits<int>::max()});
        }
        m_unclaimed.clear();
        distrustWaits();
    }
    // Whether something not known may write the variable
    bool unknown(const AstVarScope* vscp) const { return m_unknown.count(vscp); }
    // Whether a process that waits may write any of the bits
    bool waiting(const AstVarScope* vscp, const util::BitRanges& bits) const {
        const auto it = m_waiting.find(vscp);
        return it != m_waiting.end() && it->second.intersects(bits);
    }
    // Whether all processes with claims are among the given ones, so none was replaced
    bool remain(const std::vector<const Process*>& processps) const {
        std::unordered_set<const AstNodeProcedure*> procps;
        for (const Process* const processp : processps) procps.emplace(processp->m_procp);
        return std::all_of(m_procps.begin(), m_procps.end(),
                           [&](const AstNodeProcedure* procp) { return procps.count(procp) > 0; });
    }
};

// The bits whose changes run a process: those the items of its sensitivity list are of
static std::unordered_map<const AstVarScope*, util::BitRanges>
libChangeBits(const Process& process) {
    std::unordered_map<const AstVarScope*, util::BitRanges> result;
    for (const AstSenItem* itemp = process.m_senTreep->sensesp(); itemp;
         itemp = VN_AS(itemp->nextp(), SenItem)) {
        if (itemp->edgeType() != VEdgeType::ET_CHANGED
            && itemp->edgeType() != VEdgeType::ET_HYBRID) {
            continue;
        }
        const AstNodeExpr* basep = itemp->sensp();
        while (true) {
            if (const AstSel* const selp = VN_CAST(basep, Sel)) {
                basep = selp->fromp();
            } else if (const AstNodeSel* const selp = VN_CAST(basep, NodeSel)) {
                basep = selp->fromp();
            } else {
                break;
            }
        }
        const AstVarRef* const refp = VN_CAST(basep, VarRef);
        if (!refp) continue;
        bool exact = true;
        const util::BitRange bits = libAccessedBits(refp, &exact);
        if (exact) result[refp->varScopep()].add(bits);
    }
    return result;
}

// Whether combinational logic may read what another process writes without being run by it, so
// that only the runs of an evaluation reusing results, or skipping, would leave out give it the
// new value, and why, or an empty string. Asks what runs each process, its implicit sensitivities
// and, of hybrid logic, the changes of its sensitivities, rather than assuming that what it reads
// does: it may read a part of a variable after writing another at a position not known, or only
// be ordered after a writer (see util::computeImplicitSensitivities). A fact missing is a reason,
// too. 'onlyps' has the processes to judge, or is nullptr for all.
std::string libReadsNotRunBy(const LogicClasses& logicClasses, const LibWriteFacts& facts,
                             const std::unordered_set<const AstNodeProcedure*>* onlyps) {
    static const char* const REASON = "reads what does not run it";
    static const char* const REASON_UNKNOWN = "reads what may be written unseen";
    struct Read final {
        size_t m_index;  // The process, in 'processps'
        const AstVarScope* m_vscp;  // The variable
        util::BitRanges m_bits;  // Those of its bits no change of which runs the process
    };
    std::vector<const Process*> processps;
    std::vector<Read> reads;
    std::unordered_set<const AstVarScope*> readVscps;  // Those of 'reads'
    for (const ProcessList* const listp :
         {&logicClasses.m_comb, &logicClasses.m_hybrid, &logicClasses.m_changed,
          &logicClasses.m_clocked, &logicClasses.m_postponed, &logicClasses.m_observed,
          &logicClasses.m_reactive}) {
        const bool sensitive = listp == &logicClasses.m_comb || listp == &logicClasses.m_hybrid
                               || listp == &logicClasses.m_changed;
        for (const Process& process : *listp) {
            const size_t index = processps.size();
            processps.push_back(&process);
            if (!sensitive || (onlyps && !onlyps->count(process.m_procp))) continue;
            // The triggered state of an event ends with the time step, which runs nothing
            bool endsByTime = false;
            util::foreachLogicActionRef(
                process.m_procp, [&](const AstVarRef* refp, VAccess, bool inAction) {
                    const AstCMethodHard* const callp = VN_CAST(refp->backp(), CMethodHard);
                    if (!inAction && callp && callp->method() == VCMethod::EVENT_IS_TRIGGERED) {
                        endsByTime = true;
                    }
                });
            if (endsByTime) return REASON;
            const std::unordered_map<const AstVarScope*, util::BitRanges> changes
                = libChangeBits(process);
            std::vector<const AstVarScope*> order;
            std::unordered_map<const AstVarScope*, util::BitRanges> readBits;
            LibOutsideReadVisitor{process.m_procp, process.m_implicitSen,
                                  [&](const AstVarScope* vscp, const util::BitRange& bits) {
                                      util::BitRanges& ranges = readBits[vscp];
                                      if (ranges.empty()) order.push_back(vscp);
                                      ranges.add(bits);
                                  }};
            for (const AstVarScope* const vscp : process.m_implicitSen) {
                if (facts.unknown(vscp)) return REASON_UNKNOWN;
            }
            for (const AstVarScope* const vscp : order) {
                if (facts.unknown(vscp)) return REASON_UNKNOWN;
                util::BitRanges bits = readBits[vscp];
                const auto it = changes.find(vscp);
                if (it != changes.end()) {
                    util::BitRanges others;
                    for (const util::BitRange& range : bits.ranges()) {
                        for (const util::BitRange& part : it->second.uncovered(range)) {
                            others.add(part);
                        }
                    }
                    bits = std::move(others);
                }
                if (bits.empty()) continue;
                readVscps.emplace(vscp);
                reads.push_back({index, vscp, std::move(bits)});
            }
        }
    }
    if (!facts.remain(processps)) return REASON_UNKNOWN;
    if (reads.empty()) return "";
    // A process that waits may write this at another time than what else would run the reader
    for (const Read& read : reads) {
        if (facts.waiting(read.m_vscp, read.m_bits)) return REASON;
    }
    const auto soleWriter = [&](size_t index) {
        const AstAlways* const alwaysp = VN_CAST(processps[index]->m_procp, Always);
        return alwaysp
               && (alwaysp->keyword() == VAlwaysKwd::ALWAYS_COMB
                   || alwaysp->keyword() == VAlwaysKwd::ALWAYS_LATCH);
    };
    // The processes writing each of these variables, with the bits they may write
    struct Write final {
        size_t m_index;  // The process, in 'processps'
        util::BitRange m_bits;  // The bits
        bool m_exact;  // It writes all of these
    };
    std::unordered_map<const AstVarScope*, std::vector<Write>> writers;
    for (size_t index = 0; index < processps.size(); ++index) {
        util::foreachLogicRef(processps[index]->m_procp,
                              [&](const AstVarRef* refp, VAccess access) {
                                  if (!access.isWriteOrRW()) return;
                                  const AstVarScope* const vscp = refp->varScopep();
                                  if (!readVscps.count(vscp)) return;
                                  bool exact = true;
                                  const util::BitRange bits = libAccessedBits(refp, &exact);
                                  writers[vscp].push_back({index, bits, exact});
                              });
    }
    std::unordered_map<size_t, std::unordered_set<const AstVarScope*>> written;
    for (const Read& read : reads) {
        const auto it = writers.find(read.m_vscp);
        if (it == writers.end()) continue;
        const std::unordered_set<const AstVarScope*>& implicitSen
            = processps[read.m_index]->m_implicitSen;
        for (const Write& write : it->second) {
            if (write.m_index == read.m_index) continue;
            util::BitRanges bits;
            bits.add(write.m_bits);
            // What a process writes at a position not known is not what another writes, if either
            // is an always_comb or always_latch (IEEE 1800-2023 9.2.2.2)
            if (!write.m_exact) {
                util::BitRanges others;
                for (const Write& other : it->second) {
                    if (other.m_index != write.m_index && other.m_exact
                        && (soleWriter(write.m_index) || soleWriter(other.m_index))) {
                        others.add(other.m_bits);
                    }
                }
                bits = util::BitRanges{};
                for (const util::BitRange& part : others.uncovered(write.m_bits)) bits.add(part);
            }
            if (!bits.intersects(read.m_bits)) continue;
            // Combinational logic runs after each process writing anything it is sensitive to
            const auto result
                = written.emplace(write.m_index, std::unordered_set<const AstVarScope*>{});
            if (result.second) {
                util::foreachLogicAccess(processps[write.m_index]->m_procp,
                                         [&](const AstVarScope* vscp, VAccess access) {
                                             if (access.isWriteOrRW()
                                                 && !vscp->varp()->ignoreSchedWrite()) {
                                                 result.first->second.emplace(vscp);
                                             }
                                         });
            }
            const std::unordered_set<const AstVarScope*>& writes = result.first->second;
            if (std::none_of(implicitSen.begin(), implicitSen.end(),
                             [&](const AstVarScope* vscp) { return writes.count(vscp) > 0; })) {
                return REASON;
            }
        }
    }
    return "";
}

// 'affectingpsr' is set to the processes that may affect an output
bool libComboCacheable(const LogicClasses& logicClasses,
                       const VirtIfaceTriggers& virtIfaceTriggers,
                       const std::unordered_set<const AstVar*>& funcWrittenVarps,
                       const std::unordered_set<const AstVar*>& libFuncWrittenVarps,
                       std::unordered_set<const AstNodeProcedure*>& affectingpsr) {
    const auto notCacheable = [](const char* reasonp) {
        V3Stats::addStat(
            std::string{"Scheduling, library combinational results not reused, "} + reasonp, 1);
        return false;
    };
    if (!virtIfaceTriggers.m_triggers.empty()) return notCacheable("virtual interfaces");
    // The wrapper's import passes the ports, which V3Task can only reuse the results for if
    // integral, packed, or arrays of these, and not inout (see V3Task's dpiCacheableArgs)
    for (const AstVarScope* vscp = v3Global.rootp()->topScopep()->scopep()->varsp(); vscp;
         vscp = VN_AS(vscp->nextp(), VarScope)) {
        const AstVar* const varp = vscp->varp();
        if (!varp->isPrimaryIO()) continue;
        const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
        while (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = adtypep->subDTypep()->skipRefp();
        }
        if (varp->isInout() || !dtypep->isIntegralOrPacked()) {
            return notCacheable("ports not passed as integral values");
        }
    }
    if (v3Global.rootp()->exists([](const AstCFunc* funcp) { return funcp->dpiExportImpl(); })) {
        return notCacheable("DPI exports");
    }
    // The variables that may affect an output, through the logic writing them
    struct Logic final {
        AstNodeProcedure* m_procp;  // The process
        AstSenTree* m_senTreep;  // Its sensitivities
        const ProcessList* m_listp;  // Its class
        std::vector<const AstVarScope*> m_reads;  // What it reads, its sensitivities included
        std::vector<const AstVarScope*> m_writes;  // What it writes
    };
    std::vector<Logic> logics;
    std::unordered_map<const AstVarScope*, std::vector<size_t>> writers;
    for (const ProcessList* const listp :
         {&logicClasses.m_static, &logicClasses.m_initial, &logicClasses.m_comb,
          &logicClasses.m_clocked, &logicClasses.m_hybrid, &logicClasses.m_changed,
          &logicClasses.m_postponed, &logicClasses.m_observed, &logicClasses.m_reactive}) {
        for (const Process& process : *listp) {
            const size_t index = logics.size();
            logics.push_back({process.m_procp, process.m_senTreep, listp, {}, {}});
            Logic& logic = logics.back();
            process.m_senTreep->foreach(
                [&](const AstVarRef* refp) { logic.m_reads.push_back(refp->varScopep()); });
            // Its accesses, and those of the functions it calls, other than of their own
            // variables
            std::unordered_set<const AstCFunc*> followed;
            std::vector<const AstNode*> todo{process.m_procp};
            while (!todo.empty()) {
                const AstNode* const nodep = todo.back();
                todo.pop_back();
                const bool inFunc = VN_IS(nodep, CFunc);
                nodep->foreach([&](const AstNode* subp) {
                    if (const AstVarRef* const refp = VN_CAST(subp, VarRef)) {
                        if (inFunc && refp->varp()->isFuncLocal()) return;
                        if (refp->access().isWriteOrRW()) {
                            writers[refp->varScopep()].push_back(index);
                            logic.m_writes.push_back(refp->varScopep());
                        }
                        // Compiler state, as the queue of deferred assertion reports, is no
                        // data of the outputs
                        if (refp->access().isReadOrRW() && !icoIsCompilerState(refp->varp()))
                            logic.m_reads.push_back(refp->varScopep());
                    } else if (const AstNodeCCall* const callp = VN_CAST(subp, NodeCCall)) {
                        if (followed.emplace(callp->funcp()).second) {
                            todo.push_back(callp->funcp());
                        }
                    }
                });
            }
        }
    }
    std::unordered_set<const AstVarScope*> affecting;
    std::vector<const AstVarScope*> queue;
    v3Global.rootp()->topScopep()->scopep()->foreach([&](const AstVarScope* vscp) {
        if (vscp->varp()->isPrimaryIO() && vscp->varp()->isWritable()) {
            if (affecting.emplace(vscp).second) queue.push_back(vscp);
        }
    });
    std::vector<bool> affects(logics.size(), false);
    while (!queue.empty()) {
        const AstVarScope* const vscp = queue.back();
        queue.pop_back();
        const auto it = writers.find(vscp);
        if (it == writers.end()) continue;
        for (const size_t index : it->second) {
            if (affects[index]) continue;
            affects[index] = true;
            for (const AstVarScope* const readp : logics[index].m_reads) {
                if (affecting.emplace(readp).second) queue.push_back(readp);
            }
        }
    }
    for (size_t index = 0; index < logics.size(); ++index) {
        if (affects[index]) affectingpsr.emplace(logics[index].m_procp);
    }
    // A process waiting only on events it reads resumes on a change of what it waits on: in the
    // update that changes it, which is not reused, or in a clock update, whose results replace
    // those of a reused call. Delays, waits on dynamic triggers and forks resume otherwise.
    const AstNetlist* const netlistp = v3Global.rootp();
    const bool hasDynamicWaits
        = netlistp->delaySchedulerp() || netlistp->exists([](const AstVar* varp) {
              const AstBasicDType* const basicp = varp->basicp();
              return basicp && (basicp->isDynamicTriggerScheduler() || basicp->isForkSync());
          });
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!affects[index]) continue;
        const Logic& logic = logics[index];
        if (logic.m_listp == &logicClasses.m_postponed || logic.m_listp == &logicClasses.m_observed
            || logic.m_listp == &logicClasses.m_reactive) {
            return notCacheable("observed, reactive or postponed logic");
        }
        if (logic.m_procp->isSuspendable() && hasDynamicWaits) {
            return notCacheable("suspendable logic");
        }
        if ((logic.m_listp == &logicClasses.m_comb || logic.m_listp == &logicClasses.m_hybrid)
            && LibUnrepeatableVisitor::found(logic.m_procp, affecting)) {
            return notCacheable("unrepeatable combinational logic");
        }
    }
    // Only logic a combinational update may run reads values a reused call would not see: not
    // what runs once at the start, nor what only edges of top level inputs wake, which are the
    // clocks only the clock updates pass, and which no call is reused for. Nor a process that
    // suspends without delays: it resumes only on a change of what it waits on, which a reused
    // call, with the inputs of the previous one, does not bring, unless what it waits on changes
    // without the evaluation seeing it, so that is judged.
    const auto runsInCombo = [&](const Logic& logic) {
        if (logic.m_procp->isSuspendable()) return false;
        if (logic.m_listp == &logicClasses.m_initial || logic.m_listp == &logicClasses.m_static) {
            return false;
        }
        if (!logic.m_senTreep || !logic.m_senTreep->sensesp()) return true;
        for (const AstSenItem* itemp = logic.m_senTreep->sensesp(); itemp;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            const AstVarRef* const refp = VN_CAST(itemp->sensp(), VarRef);
            if (!itemp->edgeType().anEdge() || !refp || !refp->varp()->isPrimaryInish()) {
                return true;
            }
        }
        return false;
    };
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!affects[index] || !logics[index].m_procp->isSuspendable()) continue;
        const std::string waitReason = libWaitReason(logics[index].m_procp, libFuncWrittenVarps);
        if (!waitReason.empty()) return notCacheable(waitReason.c_str());
    }
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!affects[index] || !runsInCombo(logics[index])) continue;
        for (AstNode* const nodep : {static_cast<AstNode*>(logics[index].m_procp),
                                     static_cast<AstNode*>(logics[index].m_senTreep)}) {
            const std::string readReason = LibReadAllowVisitor::reason(nodep, libFuncWrittenVarps);
            if (!readReason.empty()) return notCacheable(readReason.c_str());
        }
    }
    // Combinational logic the 'ico' region runs at every evaluation (see icoFirstIterationRead and
    // icoInputChangeDetectable), and that reading what it writes, may not have effects other than
    // writing variables (see LibEffectVisitor), nor affect the outputs if reading a sampled
    // variable, which may differ at the next evaluation. With -fico-public-change-detect, any
    // top level input may feed logic reading hidden state, so has no change detection. Such logic
    // may keep state: a reused call has the inputs of the previous one and the same data epoch,
    // so the run it skips is one only the boundary of the library adds, as logic run directly
    // runs when what it reads changes.
    std::unordered_map<const AstVarScope*, std::vector<size_t>> combReaders;
    std::unordered_map<const AstVarScope*, std::vector<size_t>> combWriters;
    for (size_t index = 0; index < logics.size(); ++index) {
        const Logic& logic = logics[index];
        if (logic.m_listp != &logicClasses.m_comb && logic.m_listp != &logicClasses.m_hybrid) {
            continue;
        }
        for (const AstVarScope* const vscp : logic.m_reads) combReaders[vscp].push_back(index);
        for (const AstVarScope* const vscp : logic.m_writes) combWriters[vscp].push_back(index);
    }
    // Under -fvpi-write-invalidation, the readers of a variable only the VPI writes run when the
    // VPI wrote, unless it feeds logic the 'ico' region keeps running at every evaluation (see
    // findIcoVpiHiddenFed); this marks a superset of those, from all combinational logic.
    std::unordered_set<const AstVarScope*> vpiEffectFed;
    if (v3Global.opt.vpiWriteInvalidation()) {
        std::vector<const AstVarScope*> effQueue;
        for (size_t index = 0; index < logics.size(); ++index) {
            const Logic& logic = logics[index];
            if (logic.m_listp != &logicClasses.m_comb && logic.m_listp != &logicClasses.m_hybrid) {
                continue;
            }
            if (!LibEffectVisitor::found(logic.m_procp)
                && !icoVpiHidden(logic.m_procp, funcWrittenVarps)) {
                continue;
            }
            for (const AstVarScope* const vscp : logic.m_reads) {
                if (vpiEffectFed.emplace(vscp).second) effQueue.push_back(vscp);
            }
        }
        std::vector<bool> effVisited(logics.size(), false);
        while (!effQueue.empty()) {
            const AstVarScope* const vscp = effQueue.back();
            effQueue.pop_back();
            const auto it = combWriters.find(vscp);
            if (it == combWriters.end()) continue;
            for (const size_t widx : it->second) {
                if (effVisited[widx]) continue;
                effVisited[widx] = true;
                for (const AstVarScope* const rp : logics[widx].m_reads) {
                    if (vpiEffectFed.emplace(rp).second) effQueue.push_back(rp);
                }
            }
        }
    }
    const bool publicDetect
        = v3Global.opt.fIcoChangeDetect().isTrue() && v3Global.opt.fIcoPublicChangeDetect();
    const auto everyEvalRead = [&](const AstVarScope* vscp) {
        const AstVar* const varp = vscp->varp();
        if (!icoFirstIterationRead(varp)) return false;
        if (vpiWriteOnlyPublic(varp, funcWrittenVarps) && !vpiEffectFed.count(vscp)) {
            return false;
        }
        if (varp->isSigUserRWPublic() || varp->sampled()) return true;
        return publicDetect || !icoInputChangeDetectable(vscp);
    };
    std::vector<bool> everyEval(logics.size(), false);
    std::vector<bool> sampledRead(logics.size(), false);
    std::vector<size_t> evalQueue;
    for (size_t index = 0; index < logics.size(); ++index) {
        if (logics[index].m_listp != &logicClasses.m_comb
            && logics[index].m_listp != &logicClasses.m_hybrid) {
            continue;
        }
        for (const AstVarScope* const vscp : logics[index].m_reads) {
            if (!everyEvalRead(vscp)) continue;
            if (vscp->varp()->sampled()) sampledRead[index] = true;
            if (!everyEval[index]) {
                everyEval[index] = true;
                evalQueue.push_back(index);
            }
        }
    }
    while (!evalQueue.empty()) {
        const size_t index = evalQueue.back();
        evalQueue.pop_back();
        for (const AstVarScope* const vscp : logics[index].m_writes) {
            const auto it = combReaders.find(vscp);
            if (it == combReaders.end()) continue;
            for (const size_t readerIndex : it->second) {
                bool requeue = !everyEval[readerIndex];
                everyEval[readerIndex] = true;
                if (sampledRead[index] && !sampledRead[readerIndex]) {
                    sampledRead[readerIndex] = true;
                    requeue = true;
                }
                if (requeue) evalQueue.push_back(readerIndex);
            }
        }
    }
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!everyEval[index]) continue;
        if (sampledRead[index] && affects[index]) {
            return notCacheable("logic run at every evaluation reading sampled values");
        }
        if (LibEffectVisitor::found(logics[index].m_procp)) {
            return notCacheable("logic run at every evaluation with effects");
        }
    }
    return true;
}

// Without -fhier-reuse: which results may be reused, judged by fewer kinds of logic, and without
// what the reuse with that option relies on. To be removed with the option.
namespace WithoutHierReuse {

class LibUnrepeatableVisitor final : public VNVisitorConst {
    std::unordered_set<const AstCFunc*> m_visited;  // Functions already followed
    bool m_found = false;  // Found one

    void visit(AstDisplay*) override {}
    void visit(AstStop*) override {}
    void visit(AstFinish*) override {}
    void visit(AstNodeCCall* nodep) override {
        if (m_found) return;
        iterateChildrenConst(nodep);
        AstCFunc* const funcp = nodep->funcp();
        if (funcp->dpiImportWrapper() || funcp->dpiExportDispatcher()) {
            m_found = true;
        } else if (m_visited.emplace(funcp).second) {
            iterateChildrenConst(funcp);
        }
    }
    void visit(AstNodeExpr* nodep) override {
        if (m_found) return;
        if (!nodep->isPure() || !nodep->isPredictOptimizable()) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        if (!m_found) iterateChildrenConst(nodep);
    }

public:
    static bool found(AstNode* nodep) {
        LibUnrepeatableVisitor visitor;
        visitor.iterateConst(nodep);
        return visitor.m_found;
    }
};

class LibEffectVisitor final : public VNVisitorConst {
    bool m_found = false;  // Found one

    static bool plainStmt(const AstNode* nodep) {
        return VN_IS(nodep, Assign) || VN_IS(nodep, AssignW) || VN_IS(nodep, AssignDly)
               || VN_IS(nodep, If) || VN_IS(nodep, Case) || VN_IS(nodep, Loop)
               || VN_IS(nodep, LoopTest) || VN_IS(nodep, JumpBlock) || VN_IS(nodep, JumpGo)
               || VN_IS(nodep, Break) || VN_IS(nodep, Continue) || VN_IS(nodep, Begin)
               || VN_IS(nodep, StmtExpr) || VN_IS(nodep, Comment) || VN_IS(nodep, Return)
               || VN_IS(nodep, CReturn);
    }
    // Whether an assignment writes a member of a class object, whose state is not in variables
    static bool classWrite(const AstNode* nodep) {
        const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign);
        return assignp && assignp->lhsp()->exists([](const AstMemberRef* selp) {
            return VN_IS(selp->fromp()->dtypep()->skipRefp(), ClassRefDType);
        });
    }
    void visit(AstNode* nodep) override {
        if (m_found) return;
        const AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr);
        if (!nodep->isPure() || nodep->isOutputter() || (exprp && !exprp->isPredictOptimizable())
            || (VN_IS(nodep, NodeStmt) && !plainStmt(nodep)) || classWrite(nodep)) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
    }

public:
    static bool found(AstNode* nodep) {
        LibEffectVisitor visitor;
        visitor.iterateConst(nodep);
        return visitor.m_found;
    }
};

bool libComboCacheable(const LogicClasses& logicClasses,
                       const VirtIfaceTriggers& virtIfaceTriggers,
                       const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    const auto notCacheable = [](const char* reasonp) {
        V3Stats::addStat(
            std::string{"Scheduling, library combinational results not reused, "} + reasonp, 1);
        return false;
    };
    if (!virtIfaceTriggers.m_triggers.empty()) return notCacheable("virtual interfaces");
    // The wrapper's import passes the ports, which V3Task can only reuse the results for if
    // integral, packed, or arrays of these, and not inout (see V3Task's dpiCacheableArgs)
    for (const AstVarScope* vscp = v3Global.rootp()->topScopep()->scopep()->varsp(); vscp;
         vscp = VN_AS(vscp->nextp(), VarScope)) {
        const AstVar* const varp = vscp->varp();
        if (!varp->isPrimaryIO()) continue;
        const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
        while (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = adtypep->subDTypep()->skipRefp();
        }
        if (varp->isInout() || !dtypep->isIntegralOrPacked()) {
            return notCacheable("ports not passed as integral values");
        }
    }
    if (v3Global.rootp()->exists([](const AstCFunc* funcp) { return funcp->dpiExportImpl(); })) {
        return notCacheable("DPI exports");
    }
    // The variables that may affect an output, through the logic writing them
    struct Logic final {
        AstNodeProcedure* m_procp;  // The process
        const ProcessList* m_listp;  // Its class
        std::vector<const AstVarScope*> m_reads;  // What it reads, its sensitivities included
        std::vector<const AstVarScope*> m_writes;  // What it writes
    };
    std::vector<Logic> logics;
    std::unordered_map<const AstVarScope*, std::vector<size_t>> writers;
    for (const ProcessList* const listp :
         {&logicClasses.m_static, &logicClasses.m_initial, &logicClasses.m_comb,
          &logicClasses.m_clocked, &logicClasses.m_hybrid, &logicClasses.m_postponed,
          &logicClasses.m_observed, &logicClasses.m_reactive}) {
        for (const Process& process : *listp) {
            const size_t index = logics.size();
            logics.push_back({process.m_procp, listp, {}, {}});
            Logic& logic = logics.back();
            process.m_senTreep->foreach(
                [&](const AstVarRef* refp) { logic.m_reads.push_back(refp->varScopep()); });
            // Its accesses, and those of the functions it calls, other than of their own
            // variables
            std::unordered_set<const AstCFunc*> followed;
            std::vector<const AstNode*> todo{process.m_procp};
            while (!todo.empty()) {
                const AstNode* const nodep = todo.back();
                todo.pop_back();
                const bool inFunc = VN_IS(nodep, CFunc);
                nodep->foreach([&](const AstNode* subp) {
                    if (const AstVarRef* const refp = VN_CAST(subp, VarRef)) {
                        if (inFunc && refp->varp()->isFuncLocal()) return;
                        if (refp->access().isWriteOrRW()) {
                            writers[refp->varScopep()].push_back(index);
                            logic.m_writes.push_back(refp->varScopep());
                        }
                        if (refp->access().isReadOrRW())
                            logic.m_reads.push_back(refp->varScopep());
                    } else if (const AstNodeCCall* const callp = VN_CAST(subp, NodeCCall)) {
                        if (followed.emplace(callp->funcp()).second) {
                            todo.push_back(callp->funcp());
                        }
                    }
                });
            }
        }
    }
    std::unordered_set<const AstVarScope*> affecting;
    std::vector<const AstVarScope*> queue;
    v3Global.rootp()->topScopep()->scopep()->foreach([&](const AstVarScope* vscp) {
        if (vscp->varp()->isPrimaryIO() && vscp->varp()->isWritable()) {
            if (affecting.emplace(vscp).second) queue.push_back(vscp);
        }
    });
    std::vector<bool> affects(logics.size(), false);
    while (!queue.empty()) {
        const AstVarScope* const vscp = queue.back();
        queue.pop_back();
        const auto it = writers.find(vscp);
        if (it == writers.end()) continue;
        for (const size_t index : it->second) {
            if (affects[index]) continue;
            affects[index] = true;
            for (const AstVarScope* const readp : logics[index].m_reads) {
                if (affecting.emplace(readp).second) queue.push_back(readp);
            }
        }
    }
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!affects[index]) continue;
        const Logic& logic = logics[index];
        if (logic.m_listp == &logicClasses.m_postponed || logic.m_listp == &logicClasses.m_observed
            || logic.m_listp == &logicClasses.m_reactive) {
            return notCacheable("observed, reactive or postponed logic");
        }
        if (logic.m_procp->isSuspendable()) return notCacheable("suspendable logic");
        if ((logic.m_listp == &logicClasses.m_comb || logic.m_listp == &logicClasses.m_hybrid)
            && LibUnrepeatableVisitor::found(logic.m_procp)) {
            return notCacheable("unrepeatable combinational logic");
        }
    }
    // Combinational logic the 'ico' region runs at every evaluation (see icoFirstIterationRead and
    // icoInputChangeDetectable), and that reading what it writes, may not have effects other than
    // writing variables (see LibEffectVisitor), nor affect the outputs if reading a sampled
    // variable, which may differ at the next evaluation. With -fico-public-change-detect, any
    // top level input may feed logic reading hidden state, so has no change detection.
    std::unordered_map<const AstVarScope*, std::vector<size_t>> combReaders;
    std::unordered_map<const AstVarScope*, std::vector<size_t>> combWriters;
    for (size_t index = 0; index < logics.size(); ++index) {
        const Logic& logic = logics[index];
        if (logic.m_listp != &logicClasses.m_comb && logic.m_listp != &logicClasses.m_hybrid) {
            continue;
        }
        for (const AstVarScope* const vscp : logic.m_reads) combReaders[vscp].push_back(index);
        for (const AstVarScope* const vscp : logic.m_writes) combWriters[vscp].push_back(index);
    }
    // Under -fvpi-write-invalidation, the readers of a variable only the VPI writes run when the
    // VPI wrote, unless it feeds logic the 'ico' region keeps running at every evaluation (see
    // findIcoVpiHiddenFed); this marks a superset of those, from all combinational logic.
    std::unordered_set<const AstVarScope*> vpiEffectFed;
    if (v3Global.opt.vpiWriteInvalidation()) {
        std::vector<const AstVarScope*> effQueue;
        for (size_t index = 0; index < logics.size(); ++index) {
            const Logic& logic = logics[index];
            if (logic.m_listp != &logicClasses.m_comb && logic.m_listp != &logicClasses.m_hybrid) {
                continue;
            }
            if (!LibEffectVisitor::found(logic.m_procp)
                && !icoVpiHidden(logic.m_procp, funcWrittenVarps)) {
                continue;
            }
            for (const AstVarScope* const vscp : logic.m_reads) {
                if (vpiEffectFed.emplace(vscp).second) effQueue.push_back(vscp);
            }
        }
        std::vector<bool> effVisited(logics.size(), false);
        while (!effQueue.empty()) {
            const AstVarScope* const vscp = effQueue.back();
            effQueue.pop_back();
            const auto it = combWriters.find(vscp);
            if (it == combWriters.end()) continue;
            for (const size_t widx : it->second) {
                if (effVisited[widx]) continue;
                effVisited[widx] = true;
                for (const AstVarScope* const rp : logics[widx].m_reads) {
                    if (vpiEffectFed.emplace(rp).second) effQueue.push_back(rp);
                }
            }
        }
    }
    const bool publicDetect
        = v3Global.opt.fIcoChangeDetect().isTrue() && v3Global.opt.fIcoPublicChangeDetect();
    const auto everyEvalRead = [&](const AstVarScope* vscp) {
        const AstVar* const varp = vscp->varp();
        if (!icoFirstIterationRead(varp)) return false;
        if (vpiWriteOnlyPublic(varp, funcWrittenVarps) && !vpiEffectFed.count(vscp)) {
            return false;
        }
        if (varp->isSigUserRWPublic() || varp->sampled()) return true;
        return publicDetect || !icoInputChangeDetectable(vscp);
    };
    std::vector<bool> everyEval(logics.size(), false);
    std::vector<bool> sampledRead(logics.size(), false);
    std::vector<size_t> evalQueue;
    for (size_t index = 0; index < logics.size(); ++index) {
        if (logics[index].m_listp != &logicClasses.m_comb
            && logics[index].m_listp != &logicClasses.m_hybrid) {
            continue;
        }
        for (const AstVarScope* const vscp : logics[index].m_reads) {
            if (!everyEvalRead(vscp)) continue;
            if (vscp->varp()->sampled()) sampledRead[index] = true;
            if (!everyEval[index]) {
                everyEval[index] = true;
                evalQueue.push_back(index);
            }
        }
    }
    while (!evalQueue.empty()) {
        const size_t index = evalQueue.back();
        evalQueue.pop_back();
        for (const AstVarScope* const vscp : logics[index].m_writes) {
            const auto it = combReaders.find(vscp);
            if (it == combReaders.end()) continue;
            for (const size_t readerIndex : it->second) {
                bool requeue = !everyEval[readerIndex];
                everyEval[readerIndex] = true;
                if (sampledRead[index] && !sampledRead[readerIndex]) {
                    sampledRead[readerIndex] = true;
                    requeue = true;
                }
                if (requeue) evalQueue.push_back(readerIndex);
            }
        }
    }
    for (size_t index = 0; index < logics.size(); ++index) {
        if (!everyEval[index]) continue;
        if (sampledRead[index] && affects[index]) {
            return notCacheable("logic run at every evaluation reading sampled values");
        }
        if (LibEffectVisitor::found(logics[index].m_procp)) {
            return notCacheable("logic run at every evaluation with effects");
        }
        std::unordered_set<const AstVarScope*> liveIn;
        LibLiveInVisitor{logics[index].m_procp, liveIn};
        for (const AstVarScope* const vscp : logics[index].m_writes) {
            if (liveIn.count(vscp)) {
                UINFO(4, "Library keeps state in " << vscp);
                return notCacheable("logic run at every evaluation keeping state");
            }
        }
    }
    return true;
}

}  // namespace WithoutHierReuse

// With -fhier-reuse and --threads, check that no other thread may write an input of a library
// while its combinational update runs. The wrapper reads an input passed by reference again when
// it keeps the results for reuse, so would keep them for another value than they are of. Writes
// through a virtual interface, or by a DPI export, are not ordered with what reads the variable.
void checkLibInputs(const LogicClasses& logicClasses, const VirtIfaceTriggers& virtIfaceTriggers) {
    size_t nChecked = 0;  // Reads of variables passed by reference
    for (const ProcessList* const listp : {&logicClasses.m_comb, &logicClasses.m_hybrid}) {
        for (const Process& process : *listp) {
            const AstCFunc* updatep = nullptr;  // The combinational update it calls
            // The ports of the library the variables are passed for
            std::unordered_map<const AstVarScope*, const AstVar*> ports;
            process.m_procp->foreach([&](const AstNodeCCall* callp) {
                const AstCFunc* const funcp = callp->funcp();
                if (funcp->dpiImportWrapper() && funcp->dpiCache() && funcp->scopep()
                    && funcp->scopep()->modp()->verilatorLib()) {
                    updatep = funcp;
                    const AstNode* portp = funcp->argsp();
                    for (const AstNode* argp = callp->argsp(); argp && portp;
                         argp = argp->nextp(), portp = portp->nextp()) {
                        argp->foreach([&](const AstVarRef* refp) {
                            ports.emplace(refp->varScopep(), VN_AS(portp, Var));
                        });
                    }
                }
            });
            if (!updatep) continue;
            process.m_procp->foreach([&](const AstVarRef* refp) {
                const AstNodeDType* const dtypep = refp->dtypep()->skipRefp();
                if (refp->access().isWriteOnly()) return;
                if (dtypep->isIntegralOrPacked() && !dtypep->isWide()) return;  // By value
                ++nChecked;
                if (!refp->varp()->isWrittenByDpi()
                    && !virtIfaceTriggers.m_triggerIndices.count(refp->varScopep())) {
                    return;
                }
                const AstCell* const cellp = updatep->scopep()->aboveCellp();
                const AstNode* const nodep = cellp ? static_cast<const AstNode*>(cellp) : refp;
                const auto it = ports.find(refp->varScopep());
                const AstVar* const portp = it == ports.end() ? refp->varp() : it->second;
                nodep->v3error("Hierarchical block or library instance "
                               << updatep->scopep()->prettyNameQ() << " has input "
                               << portp->prettyNameQ()
                               << " that another thread could change while it is read, as "
                               << refp->varp()->prettyNameQ()
                               << (dtypep->isIntegralOrPacked() ? ", wider than 64 bits,"
                                                                : ", an unpacked array,")
                               << " is written "
                               << (refp->varp()->isWrittenByDpi() ? "by a DPI export"
                                                                  : "through a virtual interface")
                               << "; unsupported by -fhier-reuse\n"
                               << nodep->warnMore()
                               << "... Suggest using --threads 1, or removing -fhier-reuse");
            });
        }
    }
    V3Stats::addStat("Scheduling, library inputs checked for unordered writes", nChecked);
}

// Mark the 1-bit top level inputs read only as the clock of rising edges. The wrapper of a library
// updates the library at their falling edges without passing its inputs or taking its outputs.
void markPrimaryPosedges(AstNetlist* netlistp) {
    std::unordered_set<const AstVarRef*> posedgeRefps;
    netlistp->foreach([&](const AstSenItem* itemp) {
        if (itemp->edgeType() != VEdgeType::ET_POSEDGE) return;
        if (const AstVarRef* const refp = VN_CAST(itemp->sensp(), VarRef)) {
            posedgeRefps.emplace(refp);
        }
    });
    std::unordered_set<AstVar*> posedgeVarps;
    std::unordered_set<const AstVar*> otherVarps;
    netlistp->foreach([&](const AstVarRef* refp) {
        if (!refp->varp()->isPrimaryInish()) return;
        if (posedgeRefps.count(refp)) {
            posedgeVarps.emplace(refp->varp());
        } else {
            otherVarps.emplace(refp->varp());
        }
    });
    size_t posedges = 0;
    for (AstVar* const varp : posedgeVarps) {
        if (varp->width() != 1 || otherVarps.count(varp)) continue;
        varp->setPrimaryPosedge();
        ++posedges;
    }
    V3Stats::addStat("Scheduling, library clocks of rising edges alone", posedges);
}

// Mark the top level outputs the combinational update of the wrapper of a library cannot change,
// which it then takes from its clock update alone. That update passes the inputs other than the
// clocks, so taint spreads from those and from the variables of regOutTaints() through the logic
// of the 'pre', 'act' and 'nba' regions: through logic other than sensitive to edges alone to what
// it writes, to all it writes if it calls a function or reads a class member, and through logic
// sensitive to edges alone from the variables of its events, or from any class member in them. The
// outputs not tainted are marked. So are the outputs no clocked logic, function or variable of
// regOutTaints() reaches through combinational logic: functions of the inputs alone, which the
// wrapper takes from its latest update.
void markPrimaryRegOuts(const LogicRegions& logicRegions,
                        const std::unordered_set<const AstVar*>& taints) {
    using Readers = std::unordered_map<const AstVar*, std::vector<const AstNode*>>;
    Readers readers;  // Logic by the variables that may change what it writes
    Readers combReaders;  // Combinational logic by the variables it reads
    std::unordered_map<const AstNode*, std::vector<const AstVar*>> written;
    std::unordered_set<const AstVar*> tainted{taints};
    std::unordered_set<const AstVar*> stateful{taints};  // Not functions of the inputs alone
    for (const ProcessList* const listp :
         {&logicRegions.m_pre, &logicRegions.m_act, &logicRegions.m_nba}) {
        for (const Process& process : *listp) {
            const AstNode* const procp = process.m_procp;
            const AstSenTree* const senTreep = process.m_senTreep;
            bool edgesOnly = true;
            for (const AstSenItem* const itemp : senTreep->sensespList()) {
                if (!itemp->edgeType().anEdge()) edgesOnly = false;
            }
            const bool comb = senTreep->hasCombo() || senTreep->hasHybrid();
            const bool calls = procp->exists([](const AstNode* nodep) {
                return VN_IS(nodep, NodeCCall) || VN_IS(nodep, MemberRef);
            });
            const bool hidden
                = (!edgesOnly && calls) || senTreep->exists([](const AstNode* nodep) {
                      return VN_IS(nodep, MemberRef);
                  });
            senTreep->foreach(
                [&](const AstVarRef* refp) { readers[refp->varp()].push_back(procp); });
            procp->foreach([&](const AstVarRef* refp) {
                if (refp->access().isWriteOrRW()) {
                    written[procp].push_back(refp->varp());
                    if (hidden) tainted.emplace(refp->varp());
                    if (!comb || calls) stateful.emplace(refp->varp());
                }
                if (refp->access().isReadOrRW()) {
                    if (!edgesOnly) readers[refp->varp()].push_back(procp);
                    if (comb) combReaders[refp->varp()].push_back(procp);
                }
            });
        }
    }
    v3Global.rootp()->foreach([&](const AstVar* varp) {
        if (varp->isPrimaryInish() && !varp->isPrimaryClock()) tainted.emplace(varp);
    });
    // Spread taint to what the logic reading a tainted variable writes, visiting each variable
    // and each logic once
    const auto spread
        = [&](const Readers& readersOf, std::unordered_set<const AstVar*>& taintedr) {
              std::vector<const AstVar*> queue{taintedr.begin(), taintedr.end()};
              std::unordered_set<const AstNode*> visited;
              while (!queue.empty()) {
                  const AstVar* const varp = queue.back();
                  queue.pop_back();
                  const auto it = readersOf.find(varp);
                  if (it == readersOf.end()) continue;
                  for (const AstNode* const procp : it->second) {
                      if (!visited.emplace(procp).second) continue;
                      for (const AstVar* const writtenp : written[procp]) {
                          if (taintedr.emplace(writtenp).second) queue.push_back(writtenp);
                      }
                  }
              }
          };
    spread(readers, tainted);
    spread(combReaders, stateful);
    // What a clock input reaches through combinational logic, which the wrapper passes to its
    // clock update alone
    std::unordered_set<const AstVar*> clocked;
    v3Global.rootp()->foreach([&](const AstVar* varp) {
        if (varp->isPrimaryInish() && varp->isPrimaryClock()) clocked.emplace(varp);
    });
    spread(combReaders, clocked);
    size_t regOuts = 0;
    size_t combOuts = 0;
    size_t dataOuts = 0;
    v3Global.rootp()->foreach([&](AstVar* varp) {
        if (!varp->isPrimaryIO() || !varp->isWritable()) return;
        if (!tainted.count(varp)) {
            varp->setPrimaryRegOut();
            ++regOuts;
        }
        if (!stateful.count(varp)) {
            varp->setPrimaryCombOut();
            ++combOuts;
            if (!clocked.count(varp)) {
                varp->setPrimaryDataOut();
                ++dataOuts;
            }
        }
    });
    V3Stats::addStat("Scheduling, library outputs from the clock update alone", regOuts);
    V3Stats::addStat("Scheduling, library outputs of the inputs alone", combOuts);
    V3Stats::addStat("Scheduling, library outputs of the data inputs alone", dataOuts);
}

}  // namespace

//============================================================================
// Helper that builds virtual interface trigger sentrees

std::set<const AstIface*> VirtIfaceTriggers::reachableIfaces(const AstIface* ifacep) const {
    std::set<const AstIface*> result{ifacep};
    std::vector<const AstIface*> worklist{ifacep};
    while (!worklist.empty()) {
        const auto it = m_memberIfaces.find(worklist.back());
        worklist.pop_back();
        if (it == m_memberIfaces.end()) continue;
        for (const AstIface* const memberIfacep : it->second) {
            if (result.insert(memberIfacep).second) worklist.push_back(memberIfacep);
        }
    }
    return result;
}

VirtIfaceTriggers::VscpTrigMap VirtIfaceTriggers::makeVscpToTrigMap(const TriggerKit& trigKit,
                                                                    uint32_t firstIndex) const {
    VscpTrigMap map;
    uint32_t index = firstIndex;
    for (const auto& entry : m_triggers) {
        map.emplace(entry.m_vscp, trigKit.extraTriggerIndex(index));
        ++index;
    }
    return map;
}

VirtIfaceTriggers::IfaceTrigMap VirtIfaceTriggers::makeIfaceToTrigMap(const TriggerKit& trigKit,
                                                                      uint32_t firstIndex) const {
    IfaceTrigMap map;
    uint32_t index = firstIndex;
    for (const auto& entry : m_triggers) {
        for (const AstIface* const ifacep : entry.m_ifaceps) {
            map[ifacep].push_back(trigKit.extraTriggerIndex(index));
        }
        ++index;
    }
    return map;
}

// Whether the code reads something other than variables: calls, user C code, class members,
// sampled values, the time, a random number, or other expressions not pure
static bool libReadsOtherState(AstNode* nodep) {
    return nodep->exists([](AstNode* np) {
        if (VN_IS(np, NodeCCall) || VN_IS(np, CAwait) || VN_IS(np, CExprUser)
            || VN_IS(np, CStmtUser) || VN_IS(np, MemberRef) || VN_IS(np, Sampled)) {
            return true;
        }
        AstNodeExpr* const exprp = VN_CAST(np, NodeExpr);
        return exprp && (!exprp->isPure() || !exprp->isPredictOptimizable());
    });
}

// Return the variables of a library that change only when the given ones change, in the same
// evaluation step: those, and the variables written only by combinational logic reading such
// variables alone, such as a clock gated by an input, with a latch of it or not. One written by
// any other logic, such as by a nonblocking assignment, in a function, or by suspendable code,
// is not, nor what depends on it, nor what logic reading anything else writes: class members,
// the time, a random number, or other expressions not pure.
static std::unordered_set<const AstVarScope*>
libDerived(const LogicClasses& logicClasses, const TimingKit& timingKit,
           const std::unordered_set<const AstVarScope*>& sources) {
    std::unordered_set<const AstVarScope*> derived;
    // For each combinational process, how many variables it reads are not known to be derived;
    // and for each variable, how many processes writing it are not known to read only such
    std::unordered_map<const AstNode*, size_t> pendingReads;
    std::unordered_map<const AstVarScope*, size_t> pendingWriters;
    std::unordered_map<const AstVarScope*, std::vector<const AstNode*>> readers;
    std::unordered_map<const AstNode*, std::vector<const AstVarScope*>> writes;
    std::unordered_set<const AstVarScope*> excluded;  // Written by other logic
    const auto excludeWrites = [&](const AstNode* nodep) {
        nodep->foreach([&](const AstNodeVarRef* refp) {
            if (refp->access().isWriteOrRW()) excluded.emplace(refp->varScopep());
        });
    };
    for (const ProcessList* const listp :
         {&logicClasses.m_initial, &logicClasses.m_final, &logicClasses.m_clocked,
          &logicClasses.m_hybrid, &logicClasses.m_changed, &logicClasses.m_postponed,
          &logicClasses.m_observed, &logicClasses.m_reactive, &timingKit.m_procList}) {
        for (const Process& process : *listp) excludeWrites(process.m_procp);
    }
    for (const SuspendableCode& code : timingKit.m_suspendables) {
        excluded.insert(code.m_writes.begin(), code.m_writes.end());
    }
    v3Global.rootp()->foreach([&](const AstCFunc* funcp) { excludeWrites(funcp); });
    for (const Process& process : logicClasses.m_comb) {
        AstNode* const procp = process.m_procp;
        if (libReadsOtherState(procp)) {
            excludeWrites(procp);
            continue;
        }
        std::unordered_set<const AstVarScope*> reads;
        procp->foreach([&](const AstNodeVarRef* refp) {
            AstVarScope* const vscp = refp->varScopep();
            if (refp->access().isReadOrRW()) reads.emplace(vscp);
            if (refp->access().isWriteOrRW()) writes[procp].push_back(vscp);
        });
        for (const AstVarScope* const vscp : writes[procp]) ++pendingWriters[vscp];
        pendingReads[procp] = reads.size();
        for (const AstVarScope* const vscp : reads) readers[vscp].push_back(procp);
    }
    std::vector<const AstVarScope*> work;
    const auto addDerived = [&](const AstVarScope* vscp) {
        if (derived.emplace(vscp).second) work.push_back(vscp);
    };
    for (const AstVarScope* const vscp : sources) addDerived(vscp);
    // Processes reading nothing write constants, which change only at time zero
    const auto processReady = [&](const AstNode* procp) {
        for (const AstVarScope* const vscp : writes[procp]) {
            if (!--pendingWriters[vscp] && !excluded.count(vscp)) addDerived(vscp);
        }
    };
    for (const auto& pair : pendingReads) {
        if (!pair.second) processReady(pair.first);
    }
    while (!work.empty()) {
        const AstVarScope* const vscp = work.back();
        work.pop_back();
        const auto it = readers.find(vscp);
        if (it == readers.end()) continue;
        for (const AstNode* const procp : it->second) {
            if (!--pendingReads[procp]) processReady(procp);
        }
    }
    return derived;
}

// Return the variables of a library that only nonblocking assignments write, besides their
// initial values: these change only in its NBA region, after what its inputs trigger
static std::unordered_set<const AstVarScope*>
libNbaWritten(AstNetlist* netlistp, const LogicClasses& logicClasses, const TimingKit& timingKit) {
    std::unordered_set<const AstNodeVarRef*> nbaRefps;
    const auto addRefs = [&](AstNode* nodep) {
        nodep->foreach([&](const AstNodeVarRef* refp) { nbaRefps.emplace(refp); });
    };
    std::vector<AstNode*> codeps;
    for (const ProcessList* const listp :
         {&logicClasses.m_static, &logicClasses.m_initial, &logicClasses.m_final,
          &logicClasses.m_comb, &logicClasses.m_clocked, &logicClasses.m_hybrid,
          &logicClasses.m_changed, &logicClasses.m_postponed, &logicClasses.m_observed,
          &logicClasses.m_reactive, &timingKit.m_procList}) {
        for (const Process& process : *listp) codeps.push_back(process.m_procp);
    }
    netlistp->foreach([&](AstCFunc* funcp) { codeps.push_back(funcp); });
    for (AstNode* const codep : codeps) {
        if (VN_IS(codep, AlwaysPost) || VN_IS(codep, InitialStatic)) addRefs(codep);
        codep->foreach([&](AstAssignDly* assignp) { addRefs(assignp->lhsp()); });
        codep->foreach([&](AstNbaEnqueue* enqp) { addRefs(enqp->funcp()); });
    }
    std::unordered_set<const AstVarScope*> nbaWritten;
    std::unordered_set<const AstVarScope*> otherWritten;
    for (AstNode* const codep : codeps) {
        codep->foreach([&](const AstNodeVarRef* refp) {
            if (!refp->access().isWriteOrRW()) return;
            (nbaRefps.count(refp) ? nbaWritten : otherWritten).emplace(refp->varScopep());
        });
    }
    for (const SuspendableCode& code : timingKit.m_suspendables) {
        otherWritten.insert(code.m_writes.begin(), code.m_writes.end());
    }
    for (const AstVarScope* const vscp : otherWritten) nbaWritten.erase(vscp);
    return nbaWritten;
}

// Return the variables of the wrappers of libraries inside a library that only their initial
// procedures without timing controls write, besides their initial values
static std::unordered_set<const AstVarScope*>
libWrapperInitWritten(AstNetlist* netlistp, const LogicClasses& logicClasses,
                      const TimingKit& timingKit) {
    std::unordered_set<const AstVarScope*> initWritten;
    std::unordered_set<const AstVarScope*> otherWritten;
    const auto addWrites = [&](AstNode* nodep, std::unordered_set<const AstVarScope*>& vscps) {
        nodep->foreach([&](const AstNodeVarRef* refp) {
            if (refp->access().isWriteOrRW()) vscps.emplace(refp->varScopep());
        });
    };
    for (const Process& process : logicClasses.m_initial) {
        AstNodeProcedure* const procp = process.m_procp;
        addWrites(procp, procp->isSuspendable() ? otherWritten : initWritten);
    }
    for (const ProcessList* const listp :
         {&logicClasses.m_final, &logicClasses.m_comb, &logicClasses.m_clocked,
          &logicClasses.m_hybrid, &logicClasses.m_changed, &logicClasses.m_postponed,
          &logicClasses.m_observed, &logicClasses.m_reactive, &timingKit.m_procList}) {
        for (const Process& process : *listp) addWrites(process.m_procp, otherWritten);
    }
    netlistp->foreach([&](AstCFunc* funcp) { addWrites(funcp, otherWritten); });
    for (const SuspendableCode& code : timingKit.m_suspendables) {
        otherWritten.insert(code.m_writes.begin(), code.m_writes.end());
    }
    for (auto it = initWritten.begin(); it != initWritten.end();) {
        if (otherWritten.count(*it) || !(*it)->scopep()->modp()->verilatorLib()) {
            it = initWritten.erase(it);
        } else {
            ++it;
        }
    }
    return initWritten;
}

// Summarize runtime effects of a library's eval-time processes so callers'
// zero-delay partitioning can keep pure hierarchical children in 'nba' while
// preserving ordering for runtime I/O, user C/DPI, exports, $finish/$stop, or VPI.
// Eval runs no VPI callbacks, but user C code of the caller may access the library's
// public variables through the VPI, so those are recorded, also without --vpi, as a
// caller with --vpi can still access them. An evaluation runs all regions of the library at
// once, so where a $finish or $stop runs decides whether it ends the time step before the
// 'inact' region of the caller (IEEE 1800-2023 4.4.2): that of a clocked process sensitive only
// to inputs, or to combinational functions of them (see libDerived), runs first, and is
// recorded as ending the time step; that of a process sensitive only to what the library's own
// nonblocking assignments write runs after its NBA region, so after that region, and is
// recorded as a late effect; and the rest, which may run before or after it, keep the effects
// unknown. What the 'obs', 'react' and postponed regions do, such as assertion failure actions,
// runs after it, and is recorded as a late effect if it has any effect or writes a variable:
// pinning the library before that region would move it there too. Side effects are recorded
// only for code that may run before that region, as late ones are ordered by being late.
static uint8_t libEvalEffects(AstNetlist* netlistp, const LogicClasses& logicClasses,
                              const TimingKit& timingKit) {
    if (netlistp->exists([](const AstCFunc* fp) { return fp->dpiExportImpl(); })) return 0;
    // Changing the assertion controls changes them for other libraries too
    const auto changesAssertCtl = [](AstNode* nodep) {
        return nodep->exists(
            [](const AstCStmt* cstmtp) { return cstmtp->stmtType() == VCStmtType::ASSERT_CTL; });
    };
    if (netlistp->exists([&](AstCFunc* funcp) { return changesAssertCtl(funcp); })) return 0;
    for (const ProcessList* const listp :
         {&logicClasses.m_static, &logicClasses.m_initial, &logicClasses.m_final,
          &logicClasses.m_comb, &logicClasses.m_clocked, &logicClasses.m_hybrid,
          &logicClasses.m_changed, &logicClasses.m_postponed, &logicClasses.m_observed,
          &logicClasses.m_reactive, &timingKit.m_procList}) {
        for (const Process& process : *listp) {
            if (changesAssertCtl(process.m_procp)) return 0;
        }
    }

    const std::unique_ptr<V3CallTargets> callTargetsp = V3CallTargets::build();
    bool sideEffect = false;
    bool foreign = false;
    bool contextDpi = false;
    // Public constants, such as the hash of a library inside, cannot be changed or observed
    // changing
    bool isPublic = netlistp->exists([](const AstVar* varp) {
        return !varp->isParam() && (varp->isSigUserRdPublic() || varp->isSigUserRWPublic());
    });
    bool endsTimeStep = false;
    bool late = false;  // Has effects, or writes variables, after the caller's 'inact' region
    bool assertCtl = false;  // Reads the assertion controls before that region
    bool unknown = false;
    // When code runs relative to the 'inact' region of the caller: before it, after it, after
    // it in the library's NBA region or what that triggers, whose writes are ordered as those of
    // code running either way, or either, with the functions scanned for each
    enum When : uint8_t { EARLY, LATE, POST_NBA, EITHER, _WHEN_END };
    std::array<std::unordered_set<const AstCFunc*>, _WHEN_END> visited;
    // Record ending the time step, or another side effect, by code running at the given time
    const auto addEnds = [&](When when) {
        if (when == EARLY) endsTimeStep = true;
        if (when == LATE || when == POST_NBA) late = true;
        if (when == EITHER) unknown = true;
    };
    const auto addSideEffect = [&](When when) {
        if (when == LATE) {
            late = true;
        } else {
            sideEffect = true;
        }
    };
    // Reading the assertion controls in code that runs only on one side of that region is
    // ordered only against changing them
    const auto addAssertCtl = [&](When when) {
        if (when == LATE) {
            late = true;
        } else if (when == EITHER) {
            sideEffect = true;
        } else {
            assertCtl = true;
        }
    };
    std::function<void(AstNode*, When)> scan = [&](AstNode* nodep, When when) {
        if (unknown) return;
        nodep->foreach([&](AstNode* np) {
            if (unknown) return;
            if (const AstNodeCCall* const callp = VN_CAST(np, NodeCCall)) {
                for (AstCFunc* const funcp : callTargetsp->getTargets(callp)) {
                    if (funcp->dpiImportWrapper()) {
                        const AstNodeModule* const modp
                            = funcp->scopep() ? funcp->scopep()->modp() : nullptr;
                        bool calleeSideEffect = false;
                        bool calleeEnds = false;
                        bool calleeAssertCtl = false;
                        if (!util::addDpiImportEffects(funcp, calleeSideEffect, foreign,
                                                       contextDpi, isPublic, calleeEnds, late,
                                                       calleeAssertCtl)) {
                            if (modp && modp->verilatorLib()) {
                                unknown = true;
                                return;
                            }
                        }
                        if (calleeSideEffect) addSideEffect(when);
                        if (calleeAssertCtl) addAssertCtl(when);
                        if (calleeEnds) addEnds(when);
                        continue;
                    }
                    if (visited[when].emplace(funcp).second) scan(funcp, when);
                }
            } else if (VN_IS(np, CExpr) && VN_AS(np, CExpr)->assertCtl()) {
                addAssertCtl(when);
            } else if (util::accessesRuntimeState(np)) {
                // Noting a pending assertion action only schedules what the 'react' region runs.
                // A $finish or $stop after the 'inact' region is ordered by being late; other
                // effects after the library's NBA region are ordered as those running either way.
                const AstCStmt* const cstmtp = VN_CAST(np, CStmt);
                const bool note = cstmtp && cstmtp->stmtType() == VCStmtType::ASSERT_ACTION_NOTE;
                const bool ends = VN_IS(np, Finish) || VN_IS(np, Stop);
                if (ends) addEnds(when);
                if (note) {
                    addSideEffect(LATE);
                } else if (!ends || (when != LATE && when != POST_NBA)) {
                    addSideEffect(when);
                }
                if (VN_IS(np, CExprUser) || VN_IS(np, CStmtUser)) foreign = true;
            } else if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                if (when == LATE && refp->access().isWriteOrRW()) late = true;
            }
        });
    };
    // Whether a clocked process is sensitive only to the given variables, through expressions
    // reading nothing else
    std::unordered_set<const AstVarScope*> inputs;
    netlistp->foreach([&](const AstVarScope* vscp) {
        if (vscp->varp()->isPrimaryIO() && vscp->varp()->isReadOnly()) inputs.emplace(vscp);
    });
    // The wrapper of a library inside evaluates it on a change of a variable its initial
    // procedure sets, at time zero, in the Active region
    for (const AstVarScope* const vscp :
         libWrapperInitWritten(netlistp, logicClasses, timingKit)) {
        inputs.emplace(vscp);
    }
    const std::unordered_set<const AstVarScope*> inputDerived
        = libDerived(logicClasses, timingKit, inputs);
    const std::unordered_set<const AstVarScope*> nbaDerived
        = libDerived(logicClasses, timingKit, libNbaWritten(netlistp, logicClasses, timingKit));
    const auto triggeredBy
        = [&](const Process& process, const std::unordered_set<const AstVarScope*>& vscps) {
              bool any = false;
              for (const AstSenItem* itemp = process.m_senTreep->sensesp(); itemp;
                   itemp = VN_AS(itemp->nextp(), SenItem)) {
                  if (!itemp->sensp() || libReadsOtherState(itemp->sensp())) return false;
                  const bool only = itemp->sensp()->forall([&](const AstNodeVarRef* refp) {
                      any = true;
                      return vscps.count(refp->varScopep()) != 0;
                  });
                  if (!only) return false;
              }
              return any;
          };
    // A process sensitive only to inputs runs only when the caller changes them, before what the
    // library's own nonblocking assignments trigger, which runs after
    for (const Process& process : logicClasses.m_clocked) {
        scan(process.m_procp, triggeredBy(process, inputDerived) ? EARLY
                              : triggeredBy(process, nbaDerived) ? POST_NBA
                                                                 : EITHER);
    }
    // Combinational logic runs only when variables it reads change, so likewise by what those
    // derive from
    const auto readsOnly
        = [&](AstNode* procp, const std::unordered_set<const AstVarScope*>& vscps) {
              bool any = false;
              const bool only = procp->forall([&](const AstNodeVarRef* refp) {
                  if (!refp->access().isReadOrRW()) return true;
                  any = true;
                  return vscps.count(refp->varScopep()) != 0;
              });
              return any && only;
          };
    for (const Process& process : logicClasses.m_comb) {
        AstNode* const procp = process.m_procp;
        scan(procp, readsOnly(procp, inputDerived) ? EARLY
                    : readsOnly(procp, nbaDerived) ? POST_NBA
                                                   : EITHER);
    }
    for (const ProcessList* const listp :
         {&logicClasses.m_hybrid, &logicClasses.m_changed, &timingKit.m_procList}) {
        for (const Process& process : *listp) scan(process.m_procp, EITHER);
    }
    for (const Process& process : logicClasses.m_initial) {
        if (process.m_procp->isSuspendable()) scan(process.m_procp, EITHER);
    }
    netlistp->foreach([&](AstCFunc* funcp) {
        if (funcp->isCoroutine() && visited[EITHER].emplace(funcp).second) scan(funcp, EITHER);
    });
    for (const ProcessList* const listp :
         {&logicClasses.m_observed, &logicClasses.m_reactive, &logicClasses.m_postponed}) {
        for (const Process& process : *listp) scan(process.m_procp, LATE);
    }
    if (unknown) return 0;
    uint8_t eff = V3Control::LIB_EFFECT_KNOWN;
    if (sideEffect) eff |= V3Control::LIB_EFFECT_SIDE_EFFECT;
    if (foreign) eff |= V3Control::LIB_EFFECT_FOREIGN;
    if (contextDpi) eff |= V3Control::LIB_EFFECT_CONTEXT_DPI;
    if (isPublic) eff |= V3Control::LIB_EFFECT_PUBLIC;
    if (endsTimeStep) eff |= V3Control::LIB_EFFECT_ENDS_TIME_STEP;
    if (late) eff |= V3Control::LIB_EFFECT_LATE;
    if (assertCtl) eff |= V3Control::LIB_EFFECT_ASSERT_CTL;
    return eff;
}

//============================================================================
// Top level entry-point to scheduling

bool util::addDpiImportEffects(const AstCFunc* funcp, bool& sideEffect, bool& foreign,
                               bool& contextDpi, bool& isPublic, bool& endsTimeStep, bool& late,
                               bool& assertCtl) {
    const AstNodeModule* const modp = funcp->scopep() ? funcp->scopep()->modp() : nullptr;
    const bool isEvalEntry
        = modp && modp->verilatorLib() && V3Control::getProfileData(funcp->cname()) != 0;
    const uint8_t eff = isEvalEntry ? V3Control::getVerilatorLibEffects(modp) : 0;
    if (eff & V3Control::LIB_EFFECT_KNOWN) {
        if (eff & V3Control::LIB_EFFECT_SIDE_EFFECT) sideEffect = true;
        if (eff & V3Control::LIB_EFFECT_FOREIGN) foreign = true;
        if ((eff & V3Control::LIB_EFFECT_CONTEXT_DPI) || funcp->dpiContext()) contextDpi = true;
        if (eff & V3Control::LIB_EFFECT_PUBLIC) isPublic = true;
        if (eff & V3Control::LIB_EFFECT_ENDS_TIME_STEP) endsTimeStep = true;
        if (eff & V3Control::LIB_EFFECT_LATE) late = true;
        if (eff & V3Control::LIB_EFFECT_ASSERT_CTL) assertCtl = true;
        return true;
    }
    sideEffect = true;
    foreign = true;
    if (funcp->dpiContext()) contextDpi = true;
    return false;
}

// Whether repeating the evaluation of a subtree with unchanged inputs could have a
// different result or effect: impure or output-producing nodes, formatting (which
// reads the global time format), class members, publicly writable variables (except reads in
// the input logic of a hierarchical block of those only the VPI writes from outside, whose
// writes have the block evaluated again), sampled variables (which each evaluation samples
// again), and always-true sensitivities. Two
// sensitivities of the scheduler's own state are false whenever an evaluation returns, as the
// evaluation runs what they trigger and nothing else sets them: a rising note of a pending
// assertion action (V3Assert), and the commit trigger of the queue of nonblocking assignments
// (V3Delayed).
class LibComboGuardUnsafeVisitor final : public VNVisitorConst {
    bool m_unsafe = false;  // Found a node that makes the subtree unsafe

    // Variables written in functions, given only for input logic
    const std::unordered_set<const AstVar*>* const m_funcWrittenp;
    void visit(AstNodeVarRef* nodep) override {
        if (nodep->varp()->sampled()) m_unsafe = true;
        if (!nodep->varp()->isSigUserRWPublic()) return;
        // Restrict the exception to reads in a hierarchical child's input logic.
        if (!m_funcWrittenp || !v3Global.opt.hierChild() || !nodep->access().isReadOnly()
            || !vpiWriteOnlyPublic(nodep->varp(), *m_funcWrittenp))
            m_unsafe = true;
    }
    void visit(AstMemberRef*) override { m_unsafe = true; }
    void visit(AstSFormatF*) override { m_unsafe = true; }
    // A copy of an object is a new object at each evaluation
    void visit(AstNewCopy*) override { m_unsafe = true; }
    void visit(AstSenItem* nodep) override {
        if (!nodep->condp() && nodep->edgeType() == VEdgeType::ET_POSEDGE) {
            const AstCExpr* const cexprp = VN_CAST(nodep->sensp(), CExpr);
            if (cexprp && cexprp->assertActionPending()) return;
        }
        if (!nodep->condp() && nodep->edgeType() == VEdgeType::ET_TRUE) {
            const AstCMethodHard* const methodp = VN_CAST(nodep->sensp(), CMethodHard);
            const AstVarRef* const refp = methodp ? VN_CAST(methodp->fromp(), VarRef) : nullptr;
            if (refp && methodp->method() == VCMethod::NBA_GENERIC_QUEUE_COMMIT_TRIGGER
                && refp->varScopep() == v3Global.rootp()->nbaQueuep()) {
                return;
            }
        }
        // An always-true sensitivity fires whenever its condition holds, not on a change
        if (nodep->edgeType() == VEdgeType::ET_TRUE) {
            m_unsafe = true;
            return;
        }
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstNode* nodep) override {
        if (nodep->isOutputter() || !nodep->isPure() || !nodep->isPredictOptimizable()) {
            m_unsafe = true;
            return;
        }
        iterateChildrenConst(nodep);
    }

    explicit LibComboGuardUnsafeVisitor(const AstNode* nodep,
                                        const std::unordered_set<const AstVar*>* funcWrittenp
                                        = nullptr)
        : m_funcWrittenp{funcWrittenp} {
        iterateConst(const_cast<AstNode*>(nodep));
    }

public:
    static bool found(const AstNode* nodep) { return LibComboGuardUnsafeVisitor{nodep}.m_unsafe; }
    static bool foundIco(const AstNode* nodep, const std::unordered_set<const AstVar*>& writes) {
        return LibComboGuardUnsafeVisitor{nodep, &writes}.m_unsafe;
    }
};

// Whether a combinational process writes each element of a variable (each bit of a packed
// variable, or each element of an unpacked array of packed values) before any read of that
// element, so the variable holds no state from an earlier evaluation. Only constant selects in
// straight-line code, one counted loop that writes every element of an array, and a fold into
// the two low bits of a packed variable that a constant writes first, where the process reads
// no other bit, are proven.
class LibElementProof final {
    static constexpr int MAX_ELEMS = 256;
    const AstVarScope* const m_targetp;  // Variable proven
    const AstUnpackArrayDType* const m_arrayp;  // Its unpacked array type, nullptr if packed
    const int m_size;  // Elements of the array, or bits of the packed variable

    static bool isRef(const AstNode* nodep, const AstVarScope* vscp) {
        const AstVarRef* const refp = VN_CAST(nodep, VarRef);
        return refp && refp->varScopep() == vscp;
    }
    static bool number(const AstNode* nodep, int value) {
        const AstConst* const cp = VN_CAST(nodep, Const);
        return cp && cp->width() <= 32 && !cp->num().isFourState()
               && cp->toUInt() == static_cast<uint32_t>(value);
    }
    // Only a direct single-bit select or a complete unpacked element.
    const AstNodeExpr* indexp(const AstVarRef* refp) const {
        if (m_arrayp) {
            const AstArraySel* const selp = VN_CAST(refp->backp(), ArraySel);
            return selp && selp->fromp() == refp ? selp->bitp() : nullptr;
        }
        const AstSel* const selp = VN_CAST(refp->backp(), Sel);
        return selp && selp->fromp() == refp && selp->widthConst() == 1 ? selp->lsbp() : nullptr;
    }
    // A literal counter from 0 through N-1, N a power of two. Only the low
    // log2(N) bits of the counter can index the array. No body mutation of i.
    bool loopProof(const AstAssign* initp, const AstLoop* loopp) const {
        if (!m_arrayp || !initp || loopp->nextp() || loopp->contsp() || (m_size & (m_size - 1))) {
            return false;
        }
        const AstVarRef* const ip = VN_CAST(initp->lhsp(), VarRef);
        if (!ip || ip->width() != 32 || ip->varScopep() == m_targetp || !initp->rhsp()->isZero()) {
            return false;
        }
        const AstVarScope* const ivp = ip->varScopep();
        const AstLoopTest* const testp = VN_CAST(loopp->stmtsp(), LoopTest);
        if (!testp || testp->loopp() != loopp) return false;
        const AstGtS* const cmp = VN_CAST(testp->condp(), GtS);
        if (!cmp || !number(cmp->lhsp(), m_size) || !isRef(cmp->rhsp(), ivp)) return false;
        const AstNode* const firstp = testp->nextp();
        const AstNode* seedp = firstp;
        if (const AstIf* const ifp = VN_CAST(firstp, If)) {
            const AstGte* const boundp = VN_CAST(ifp->condp(), Gte);
            if (!ifp->isBoundsCheck() || ifp->elsesp() || !boundp
                || !number(boundp->lhsp(), m_size - 1) || !isRef(boundp->rhsp(), ivp)
                || !ifp->thensp() || ifp->thensp()->nextp())
                return false;
            seedp = ifp->thensp();
        }
        const AstAssign* const assignp = VN_CAST(seedp, Assign);
        if (!assignp) return false;
        const AstArraySel* const lhs = VN_CAST(assignp->lhsp(), ArraySel);
        if (!lhs || !isRef(lhs->fromp(), m_targetp)) return false;
        const AstSel* const idxp = VN_CAST(lhs->bitp(), Sel);
        if (!idxp || !isRef(idxp->fromp(), ivp) || !idxp->lsbp()->isZero()
            || idxp->widthConst() <= 0 || idxp->widthConst() > 8
            || (1 << idxp->widthConst()) != m_size)
            return false;
        const AstNode* tailp = firstp;
        while (tailp->nextp()) tailp = tailp->nextp();
        const AstAssign* const incp = VN_CAST(tailp, Assign);
        if (!incp || !isRef(incp->lhsp(), ivp)) return false;
        const AstAdd* const addp = VN_CAST(incp->rhsp(), Add);
        if (!addp || !addp->lhsp()->isOne() || !isRef(addp->rhsp(), ivp)) return false;
        for (const AstNode* sp = firstp; sp != tailp; sp = sp->nextp()) {
            if (sp->exists([&](const AstVarRef* refp) {
                    if (refp->varScopep() == ivp) return refp->access().isWriteOrRW();
                    if (refp->varScopep() != m_targetp) return false;
                    if (sp == firstp && refp != lhs->fromp()) return true;
                    const AstNodeExpr* const selp = indexp(refp);
                    return !selp || !selp->sameTree(idxp);
                }))
                return false;
        }
        return true;
    }
    // A packed reduction seeds the low two bits before the loop. Only that slice is
    // defined, not the enclosing object. Match the bounds check and truncated i % 2
    // index; no other dynamic subscript or read of the enclosing object qualifies.
    bool packedFold(const AstAssign* seedp) const {
        if (m_arrayp || m_size <= 2 || !seedp || !VN_IS(seedp->rhsp(), Const)) return false;
        const AstSel* const slice = VN_CAST(seedp->lhsp(), Sel);
        if (!slice || slice->widthConst() != 2 || !number(slice->lsbp(), 0)
            || !isRef(slice->fromp(), m_targetp))
            return false;
        const AstAssign* const initp = VN_CAST(seedp->nextp(), Assign);
        if (!initp || !number(initp->rhsp(), 0)) return false;
        const AstVarRef* const ip = VN_CAST(initp->lhsp(), VarRef);
        if (!ip || ip->width() != 32 || !ip->varScopep() || ip->varScopep() == m_targetp) {
            return false;
        }
        const AstVarScope* const ivp = ip->varScopep();
        const AstLoop* const loopp = VN_CAST(initp->nextp(), Loop);
        if (!loopp || loopp->nextp() || loopp->contsp()) return false;
        const AstLoopTest* const testp = VN_CAST(loopp->stmtsp(), LoopTest);
        if (!testp || testp->loopp() != loopp) return false;
        const AstGtS* const cmp = VN_CAST(testp->condp(), GtS);
        if (!cmp || !VN_IS(cmp->lhsp(), Const) || !isRef(cmp->rhsp(), ivp)) return false;
        const AstIf* const ifp = VN_CAST(testp->nextp(), If);
        if (!ifp || !ifp->isBoundsCheck() || ifp->elsesp()) return false;
        const AstGte* const boundp = VN_CAST(ifp->condp(), Gte);
        if (!boundp || !number(boundp->lhsp(), 1)) return false;
        const AstModDivS* const modp = VN_CAST(boundp->rhsp(), ModDivS);
        if (!modp || !isRef(modp->lhsp(), ivp) || !number(modp->rhsp(), 2)) return false;
        const AstAssign* const stepp = VN_CAST(ifp->nextp(), Assign);
        if (!stepp || stepp->nextp() || !isRef(stepp->lhsp(), ivp)) return false;
        const AstAdd* const addp = VN_CAST(stepp->rhsp(), Add);
        if (!addp || !number(addp->lhsp(), 1) || !isRef(addp->rhsp(), ivp)) return false;
        const AstAssign* const foldp = VN_CAST(ifp->thensp(), Assign);
        if (!foldp || foldp->nextp() || !VN_IS(foldp->rhsp(), Xor)) return false;
        const AstSel* const dstp = VN_CAST(foldp->lhsp(), Sel);
        if (!dstp || dstp->widthConst() != 1 || !isRef(dstp->fromp(), m_targetp)) return false;
        const AstExtend* const extp = VN_CAST(dstp->lsbp(), Extend);
        if (!extp) return false;
        const AstSel* const idxp = VN_CAST(extp->lhsp(), Sel);
        if (!idxp || idxp->widthConst() != 1 || !number(idxp->lsbp(), 0)
            || !idxp->fromp()->sameTree(modp))
            return false;
        // Check every reference, including any embedded in an index or the other XOR
        // operand. Keep the previous-value proof independent of external effects.
        unsigned reads = 0;
        const bool unsafe = foldp->rhsp()->exists([&](const AstNode* np) {
            if (VN_IS(np, NodeStmt) || VN_IS(np, CMethodHard) || VN_IS(np, CExpr)
                || VN_IS(np, MemberRef))
                return true;
            const AstVarRef* const refp = VN_CAST(np, VarRef);
            if (!refp) return false;
            if (!refp->access().isReadOnly()) return true;
            if (refp->varScopep() != m_targetp) return false;
            const AstSel* const readp = VN_CAST(refp->backp(), Sel);
            if (!readp || readp->fromp() != refp || readp->widthConst() != 2
                || !number(readp->lsbp(), 0))
                return true;
            const AstExtend* const padp = VN_CAST(readp->backp(), Extend);
            if (!padp) return true;
            const AstSel* const bitp = VN_CAST(padp->backp(), Sel);
            if (!bitp || bitp->fromp() != padp || bitp->widthConst() != 1) return true;
            const AstSel* const indexp = VN_CAST(bitp->lsbp(), Sel);
            if (!indexp || indexp->widthConst() != 1 || !number(indexp->lsbp(), 0)) return true;
            const AstExtendS* const signp = VN_CAST(indexp->fromp(), ExtendS);
            if (!signp || !signp->lhsp()->sameTree(modp)) return true;
            ++reads;
            return false;
        });
        return !unsafe && reads == 1;
    }
    bool check(const AstAlways* always) const {
        if (!always || !always->userComb() || m_size <= 1 || m_size > MAX_ELEMS) return false;
        if (m_arrayp ? !m_arrayp->subDTypep()->skipRefp()->isIntegralOrPacked()
                     : !m_targetp->dtypep()->skipRefp()->isIntegralOrPacked())
            return false;
        const AstNode* const firstp = always->stmtsp();
        if (!firstp || always->exists([](const AstNode* np) {
                return VN_IS(np, JumpGo) || VN_IS(np, JumpBlock) || VN_IS(np, NodeCCall)
                       || VN_IS(np, CAwait) || VN_IS(np, Fork) || VN_IS(np, AssignDly);
            }))
            return false;
        if (packedFold(VN_CAST(firstp, Assign))) return true;
        if (const AstLoop* const loopp = VN_CAST(firstp->nextp(), Loop)) {
            if (loopp->exists([&](const AstNode* np) {
                    return (VN_IS(np, Loop) && np != loopp)
                           || (VN_IS(np, LoopTest) && np != loopp->stmtsp());
                }))
                return false;
            return loopProof(VN_CAST(firstp, Assign), loopp);
        }
        std::array<bool, MAX_ELEMS> written{};
        for (const AstNode* sp = firstp; sp; sp = sp->nextp()) {
            if (sp->exists([](const AstLoop*) { return true; })) return false;
            const AstAssign* const assignp = VN_CAST(sp, Assign);
            int write = -1;
            if (sp->exists([&](const AstVarRef* refp) {
                    if (refp->varScopep() != m_targetp) return false;
                    const AstConst* const index = VN_CAST(indexp(refp), Const);
                    if (!index || index->width() > 32 || index->num().isFourState()
                        || index->toUInt() >= static_cast<uint32_t>(m_size))
                        return true;
                    const int i = index->toUInt();
                    if (refp->access().isReadOrRW() && !written[i]) return true;
                    if (assignp && assignp->lhsp() == refp->backp()
                        && refp->access().isWriteOnly()) {
                        write = i;
                    }
                    return false;
                }))
                return false;
            if (write >= 0) written[write] = true;
        }
        return true;
    }

public:
    explicit LibElementProof(const AstVarScope* vscp)
        : m_targetp{vscp}
        , m_arrayp{VN_CAST(vscp->dtypep()->skipRefp(), UnpackArrayDType)}
        , m_size{m_arrayp ? m_arrayp->elementsConst() : vscp->width()} {}
    bool proved(const AstNode* procp) const { return check(VN_CAST(procp, Always)); }
};

// A variable assigned as a whole in one if arm need not be live on entry. Accept only
// a single blocking definition with all reads later in that arm or its descendants.
// Scan a process once on its first overlap, independently of the element proof budget.
class LibArmDefVisitor final : public VNVisitorConst {
    enum class State : uint8_t { ACTIVE, DONE, INVALID };
    const std::unordered_set<const AstVar*>& m_funcWrittenr;  // Variables functions write
    std::unordered_map<const AstVarScope*, State> m_state;  // Definition state of each variable
    std::vector<const AstVarScope*> m_active;  // Definitions in the enclosing branches
    bool m_inArm = false;  // Under a branch of an if
    bool m_checked = false;  // The process was scanned
    bool m_supported = true;  // The process has only supported statements

    void arm(AstNodeStmt* stmtsp) {
        VL_RESTORER(m_inArm);
        m_inArm = true;
        const size_t depth = m_active.size();
        iterateAndNextConstNull(stmtsp);
        // Pop only this arm's definitions, retaining those from enclosing arms.
        while (m_active.size() > depth) {
            State& state = m_state.at(m_active.back());
            if (state == State::ACTIVE) state = State::DONE;
            m_active.pop_back();
        }
    }
    void visit(AstIf* nodep) override {
        if (nodep->controlVarp() || nodep->isAssertPassGate()) {
            m_supported = false;
            return;
        }
        iterateConst(nodep->condp());
        arm(nodep->thensp());
        arm(nodep->elsesp());
    }
    void visit(AstVarRef* nodep) override {
        // Outside the defining assignment only a dominated read is allowed. This
        // includes index expressions and disqualifies writes through part-selects.
        State& state = m_state.emplace(nodep->varScopep(), State::INVALID).first->second;
        if (state != State::ACTIVE || !nodep->access().isReadOnly()) state = State::INVALID;
    }
    void visit(AstAssign* nodep) override {
        if (nodep->timingControlp()) {
            m_supported = false;
            return;
        }
        iterateConst(nodep->rhsp());
        const AstVarRef* const refp = VN_CAST(nodep->lhsp(), VarRef);
        if (!m_inArm || !refp || !refp->access().isWriteOnly()) {
            iterateConst(nodep->lhsp());
            return;
        }
        const AstVarScope* const vscp = refp->varScopep();
        const auto result = m_state.emplace(vscp, State::ACTIVE);
        if (result.second) {
            m_active.push_back(vscp);
        } else {
            result.first->second = State::INVALID;
        }
    }
    void visit(AstNode* nodep) override {
        // Only expressions with no control transfers or hidden writes. Unknown
        // statements, loops, calls, delays, and nonblocking assignments fail closed.
        if (!(VN_IS(nodep, Const) || VN_IS(nodep, Sel) || VN_IS(nodep, Extend)
              || VN_IS(nodep, Concat) || VN_IS(nodep, Cond) || VN_IS(nodep, Add)
              || VN_IS(nodep, Sub) || VN_IS(nodep, Mul) || VN_IS(nodep, And) || VN_IS(nodep, Or)
              || VN_IS(nodep, Xor) || VN_IS(nodep, Not) || VN_IS(nodep, RedOr)
              || VN_IS(nodep, ShiftL) || VN_IS(nodep, ShiftR) || VN_IS(nodep, Eq)
              || VN_IS(nodep, Neq) || VN_IS(nodep, Gt) || VN_IS(nodep, Gte) || VN_IS(nodep, Lt))) {
            m_supported = false;
            return;
        }
        iterateChildrenConst(nodep);
    }

public:
    explicit LibArmDefVisitor(const std::unordered_set<const AstVar*>& funcWrittenVarps)
        : m_funcWrittenr{funcWrittenVarps} {}
    bool proved(AstNode* procp, const AstVarScope* vscp) {
        if (!m_checked) {
            m_checked = true;
            AstAlways* const alwaysp = VN_CAST(procp, Always);
            m_supported = alwaysp && alwaysp->userComb();
            if (m_supported) iterateAndNextConstNull(alwaysp->stmtsp());
        }
        if (!m_supported || !vscp) return false;
        const auto it = m_state.find(vscp);
        if (it == m_state.end() || it->second != State::DONE) return false;
        const AstVar* const varp = vscp->varp();
        return vscp->dtypep()->skipRefp()->isIntegralOrPacked() && !varp->isIO()
               && !varp->isClassMember() && !varp->isIndirect() && !varp->isSc()
               && !varp->isSigPublic() && !varp->isSigCppPublic() && !varp->isVpiVisible()
               && !varp->isSigUserRWPublic() && !varp->isForced() && !varp->sampled()
               && !varp->isWrittenByDpi() && !m_funcWrittenr.count(varp);
    }
};

// Whether a process reads a variable it also writes before an unconditional write to
// it, so repeating its evaluation with unchanged inputs could change its result
static bool libComboHasSelfState(AstNode* procp,
                                 const std::unordered_set<const AstVar*>& funcWrittenVarps) {
    std::unordered_set<const AstVarScope*> liveIn;
    LibLiveInVisitor{procp, liveIn};
    LibArmDefVisitor arms{funcWrittenVarps};
    size_t budget = 4;  // Proofs per process, bounding the cost
    return procp->exists([&](const AstVarRef* refp) {
        if (!refp->access().isWriteOrRW() || !liveIn.erase(refp->varScopep())) return false;
        if (arms.proved(procp, refp->varScopep())) {
            V3Stats::addStat("Scheduling, library proven ICO branch definition", 1);
            return false;
        }
        if (!budget || !LibElementProof{refp->varScopep()}.proved(procp)) return true;
        --budget;
        V3Stats::addStat("Scheduling, library proven ICO element", 1);
        return false;
    });
}

// Whether an input port is integral or packed, or an unpacked array of those, with
// at most MAX_WORDS words of storage, so a byte comparison detects any change
// Skipping large combinational processes while what they read is unchanged

// Whether the process only computes variables from other variables, so gives the same results if
// run again with those unchanged. If so, returns the variables it reads and writes.
bool onlyComputesVariables(AstNodeProcedure* procp, std::vector<AstVarScope*>& reads,
                           std::vector<AstVarScope*>& writes) {
    if (procp->isSuspendable() || procp->needsVlProcess()) return false;
    std::unordered_set<const AstVarScope*> seenReads;
    std::unordered_set<const AstVarScope*> seenWrites;
    return procp->forall([&](AstNode* nodep) {
        if (nodep == procp) return true;
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            AstVarScope* const vscp = refp->varScopep();
            if (vscp->varp()->ignoreSchedWrite()) return false;
            if (refp->access().isReadOrRW() && seenReads.emplace(vscp).second) {
                reads.push_back(vscp);
            }
            if (refp->access().isWriteOrRW() && seenWrites.emplace(vscp).second) {
                writes.push_back(vscp);
            }
            return true;
        }
        if (VN_IS(nodep, NodeStmt)) {
            return VN_IS(nodep, Assign) || VN_IS(nodep, AssignW) || VN_IS(nodep, If)
                   || VN_IS(nodep, Loop) || VN_IS(nodep, LoopTest) || VN_IS(nodep, JumpBlock)
                   || VN_IS(nodep, JumpGo) || VN_IS(nodep, StmtExpr) || VN_IS(nodep, Comment);
        }
        // Not pure as it holds statements, but those are considered as such
        if (VN_IS(nodep, ExprStmt)) return true;
        // Only expressions known to compute their value from their operands. Others may also use
        // state that is not in the variables referenced, such as members of objects, variables
        // of called functions, the time, assertion controls, or variables of C++ code.
        if (VN_IS(nodep, NodeExpr)) {
            const bool computes
                = VN_IS(nodep, Const) || VN_IS(nodep, CReset) || VN_IS(nodep, NodeUniop)
                  || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop) || VN_IS(nodep, NodeQuadop)
                  || VN_IS(nodep, StructSel) || VN_IS(nodep, ConsArray) || VN_IS(nodep, ConsStruct)
                  || VN_IS(nodep, MatchMasked) || VN_IS(nodep, CvtArrayToArray)
                  || VN_IS(nodep, CvtArrayToPacked) || VN_IS(nodep, CvtPackedToArray)
                  || VN_IS(nodep, CvtUnpackToUnpack);
            if (!computes) return false;
        }
        return !icoReadsHiddenState(nodep);
    });
}

// Whether only processes may write the variable, so not C++ code, a 'force', or a write through
// a virtual interface or a class handle
bool onlyWrittenByProcesses(const AstVar* varp) {
    return !varp->isSigUserRWPublic() && !varp->isWrittenByDpi() && !varp->isPrimaryInish()
           && !varp->sensIfacep() && !varp->isVirtIface() && !varp->isForced()
           && !varp->isClassMember() && !varp->isWrittenBySuspendable();
}

// Find large combinational processes to skip while the variables they read are unchanged, as
// their results still hold then. A process runs on a change of anything in its fan-in, though
// often what it reads itself stays the same, for example if that selects among many values.
void markSkippable(AstNetlist* netlistp, LogicClasses& logicClasses) {
    constexpr uint64_t MIN_COST = 2000;  // Of a process worth considering
    constexpr uint64_t MIN_COST_PER_WORD = 40;  // Per word it reads, to compare and to copy
    struct Candidate final {
        Process& m_process;  // The process
        std::vector<AstVarScope*> m_inputs;  // Variables read, other than those it writes
        std::vector<AstVarScope*> m_writes;  // Variables written
    };
    std::vector<Candidate> candidates;
    std::map<std::string, size_t> kept;  // Number of large processes not skipped, by reason
    util::LoopSteps loopSteps;  // To run through loops, see util::keepOnlyWrittenFirst
    for (Process& process : logicClasses.m_comb) {
        Candidate candidate{process, {}, {}};
        std::vector<AstVarScope*> reads;
        if (!onlyComputesVariables(process.m_procp, reads, candidate.m_writes)) continue;
        const uint64_t cost = V3InstrCount::count(process.m_procp, false);
        if (cost < MIN_COST) continue;
        const std::unordered_set<const AstVarScope*> writes{candidate.m_writes.begin(),
                                                            candidate.m_writes.end()};
        std::unordered_set<const AstVarScope*> writtenFirst;  // Results it also reads
        uint64_t words = 0;
        bool packed = true;
        for (AstVarScope* const vscp : reads) {
            if (writes.count(vscp)) {
                writtenFirst.emplace(vscp);
            } else {
                const int width = util::flatWidth(vscp->dtypep());
                if (!width) packed = false;
                words += VL_WORDS_I(width);
                candidate.m_inputs.push_back(vscp);
            }
        }
        const size_t nReadResults = writtenFirst.size();
        if (!packed) {
            ++kept["reads unpacked types"];
        } else if (cost < MIN_COST_PER_WORD * words) {
            ++kept["reads much for its cost"];
        } else if (!std::all_of(writes.begin(), writes.end(), [](const AstVarScope* vscp) {
                       return onlyWrittenByProcesses(vscp->varp());
                   })) {
            ++kept["results written other than by processes"];
        } else if (util::keepOnlyWrittenFirst(process.m_procp, writtenFirst, loopSteps),
                   writtenFirst.size() != nReadResults) {
            // Its results depend on what they were
            ++kept["may read a result before writing it"];
        } else {
            candidates.push_back(std::move(candidate));
        }
    }
    size_t nSkipped = 0;
    if (!candidates.empty()) {
        // The only process writing each result, or nullptr if there are others
        std::unordered_map<const AstVarScope*, const AstNode*> writerps;
        for (const Candidate& candidate : candidates) {
            for (const AstVarScope* const vscp : candidate.m_writes) {
                const auto pair = writerps.emplace(vscp, candidate.m_process.m_procp);
                if (!pair.second) pair.first->second = nullptr;
            }
        }
        const auto addWriter = [&](const AstNode* writerp) {
            writerp->foreach([&](const AstVarRef* refp) {
                if (!refp->access().isWriteOrRW()) return;
                const auto it = writerps.find(refp->varScopep());
                if (it != writerps.end() && it->second != writerp) it->second = nullptr;
            });
        };
        for (const ProcessList* const listp :
             {&logicClasses.m_comb, &logicClasses.m_clocked, &logicClasses.m_hybrid,
              &logicClasses.m_changed, &logicClasses.m_postponed, &logicClasses.m_observed,
              &logicClasses.m_reactive, &logicClasses.m_rtmdComb}) {
            for (const Process& process : *listp) addWriter(process.m_procp);
        }
        netlistp->foreach([&](const AstCFunc* funcp) { addWriter(funcp); });
        // Create the variables
        V3UniqueNames ranNames{"__VskipRan"};
        V3UniqueNames prevNames{"__VskipPrev"};
        AstTopScope* const topScopep = netlistp->topScopep();
        for (const Candidate& candidate : candidates) {
            if (!std::all_of(candidate.m_writes.begin(), candidate.m_writes.end(),
                             [&](const AstVarScope* vscp) { return writerps.at(vscp); })) {
                ++kept["results also written elsewhere"];
                continue;
            }
            const auto skipp = std::make_shared<UnchangedSkip>();
            skipp->m_ranp = topScopep->createTemp(ranNames.get(""), 1);
            for (AstVarScope* const vscp : candidate.m_inputs) {
                skipp->m_prevps.emplace_back(
                    vscp,
                    topScopep->createTemp(prevNames.get(vscp->varp()->name()), vscp->dtypep()));
            }
            candidate.m_process.m_skipp = skipp;
            ++nSkipped;
        }
    }
    V3Stats::addStat("Scheduling, large combinational processes skipped if unchanged", nSkipped);
    for (const auto& pair : kept) {
        V3Stats::addStat("Scheduling, large combinational processes always run, " + pair.first,
                         pair.second);
    }
}

//============================================================================

static bool libComboGuardablePort(const AstNodeDType* dtypep) {
    static constexpr uint64_t MAX_WORDS = 1024;
    uint64_t elements = 1;
    dtypep = dtypep->skipRefp();
    while (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
        elements *= adtypep->elementsConst();
        dtypep = adtypep->subDTypep()->skipRefp();
    }
    return dtypep->isIntegralOrPacked() && elements * dtypep->widthWords() <= MAX_WORDS;
}

// Whether a type is or holds a named event, whose triggered state each evaluation updates.
// A packed type holds none. The members of nested types may share types many levels deep,
// so each type is looked at once.
static bool libComboHoldsEvent(const AstNodeDType* dtypep,
                               std::unordered_map<const AstNodeDType*, bool>& holds) {
    dtypep = dtypep->skipRefp();
    if (const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType)) return basicp->isEvent();
    if (dtypep->isIntegralOrPacked()) return false;
    const auto pair = holds.emplace(dtypep, false);
    if (!pair.second) return pair.first->second;
    bool result = false;
    if (const AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
        for (const AstMemberDType* itemp = sdtypep->membersp(); itemp && !result;
             itemp = VN_AS(itemp->nextp(), MemberDType)) {
            result = libComboHoldsEvent(itemp->subDTypep(), holds);
        }
    } else if (dtypep->subDTypep()) {
        result = libComboHoldsEvent(dtypep->subDTypep(), holds);
    }
    holds[dtypep] = result;
    return result;
}

// The variable an event expression names, if it is a plain reference
static const AstVar* libComboEventVarp(const AstNode* nodep) {
    const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef);
    return refp ? refp->varp() : nullptr;
}

// Whether the design, as elaborated, has a named event. The parser notes one in any file
// it reads, which in a hierarchical block may be in another block's module. The events of the
// compiler that only start reports (see findIcoReportEvents()) do not count.
static bool libComboHasEvents(AstNetlist* netlistp,
                              const std::unordered_set<const AstVar*>& reportEventps) {
    std::unordered_map<const AstNodeDType*, bool> holds;
    return netlistp->exists([&](const AstVar* varp) {
        return !reportEventps.count(varp) && libComboHoldsEvent(varp->dtypep(), holds);
    }) || netlistp->exists([](const AstFireEvent*) { return true; })
           || netlistp->exists([&](const AstSenItem* itemp) {
                  return itemp->edgeType() == VEdgeType::ET_EVENT
                         && !reportEventps.count(libComboEventVarp(itemp->sensp()));
              });
}

// Whether a library's combinational wrapper can skip handle->eval() when all
// data inputs are unchanged since the previous evaluation. Skipped when
// libComboCache already caches combo_update on the caller side.
static bool libComboGuardable(AstNetlist* netlistp, const LogicClasses& logicClasses,
                              const LogicRegions& logicRegions, const LogicReplicas& logicReplicas,
                              const TimingKit& timingKit,
                              const std::unordered_set<const AstVar*>& funcWrittenVarps,
                              const std::unordered_set<const AstVar*>& libFuncWrittenVarps) {
    if (v3Global.libComboCache() || v3Global.opt.savable() || v3Global.opt.profExec()
        || v3Global.opt.trace() || v3Global.opt.coverage() || netlistp->delaySchedulerp()
        || !logicClasses.m_postponed.empty()) {
        return false;
    }
    if (v3Global.hasEvents() && libComboHasEvents(netlistp, findIcoReportEvents(logicRegions))) {
        return false;
    }
    // Without delays, a suspended process resumes only on a change of a sensitivity expression,
    // unless a dynamic trigger scheduler evaluates it at every evaluation. A fork join is kept
    // out conservatively.
    if (v3Global.usesTiming() && netlistp->exists([](const AstVar* varp) {
            const AstBasicDType* const basicp = varp->basicp();
            return basicp && (basicp->isDynamicTriggerScheduler() || basicp->isForkSync());
        })) {
        return false;
    }
    // A function called from outside an evaluation, through DPI or as public, may change the
    // state between evaluations, or enqueue a nonblocking assignment
    if (netlistp->exists(
            [](const AstCFunc* fp) { return fp->dpiExportImpl() || fp->funcPublic(); })) {
        return false;
    }
    // The scheduled logic, which is out of the netlist here, reads sampled variables after an
    // evaluation samples them. Other code, such as final blocks or public functions, may read
    // them without an evaluation sampling them first.
    if (netlistp->exists([](const AstNodeVarRef* refp) {
            return refp->access().isReadOrRW() && refp->varp()->sampled();
        })) {
        return false;
    }
    for (const AstVarScope* const vscp : netlistp->topScopep()->scopep()->varspList()) {
        const AstVar* const varp = vscp->varp();
        if (!varp->isPrimaryIO() || !varp->isNonOutput()) continue;
        if (varp->libInoutId() || !libComboGuardablePort(varp->dtypep())) return false;
    }
    const std::vector<const AstSenTree*> senTreeps
        = getSenTreesUsedBy({&logicRegions.m_pre, &logicRegions.m_act, &logicRegions.m_nba,
                             &logicRegions.m_obs, &logicRegions.m_react, &timingKit.m_procList});
    // What the combinational update runs may read only what it would see change, as for the reuse
    // of its results by the caller (see LibReadAllowVisitor)
    for (const Process& process : logicReplicas.m_ico) {
        if (!v3Global.opt.fHierReuse()) break;
        for (AstNode* const nodep :
             {static_cast<AstNode*>(process.m_procp), static_cast<AstNode*>(process.m_senTreep)}) {
            if (!nodep) continue;
            const std::string readReason = LibReadAllowVisitor::reason(nodep, libFuncWrittenVarps);
            if (readReason.empty()) continue;
            V3Stats::addStat("Scheduling, library combo eval guard refused, " + readReason, 1);
            return false;
        }
    }
    return std::none_of(senTreeps.begin(), senTreeps.end(), LibComboGuardUnsafeVisitor::found)
           && std::none_of(
               logicReplicas.m_ico.begin(), logicReplicas.m_ico.end(), [&](const Process& proc) {
                   return LibComboGuardUnsafeVisitor::foundIco(proc.m_procp, funcWrittenVarps)
                          || libComboHasSelfState(proc.m_procp, funcWrittenVarps);
               });
}

void schedule(AstNetlist* netlistp) {
    const auto addSizeStat = [](const string& name, const ProcessList& procList) {
        uint64_t size = 0;
        for (const Process& process : procList) size += process.m_procp->nodeCount();
        V3Stats::addStat("Scheduling, " + name, size);
    };

    // Before any logic is moved out of the netlist
    if (!v3Global.opt.libCreate().empty()) markPrimaryPosedges(netlistp);

    // Step 2: Prepare external domains for timing and virtual interfaces
    // Create extra triggers for virtual interfaces
    const auto& virtIfaceTriggers = makeVirtIfaceTriggers(netlistp);
    // Resolve what covergroup reference formal arguments are bound to, which is visible here
    // but not from V3Order, where the reads through them must be modeled
    const CovergroupRefBindings& cgRefBindings = makeCovergroupRefBindings(netlistp);
    // Prepare timing-related logic and external domains
    TimingKit timingKit = prepareTiming(netlistp);

    // Find the kept port connections while all logic is still in the netlist
    KeptPortDriversVisitor keptPortDrivers{netlistp};
    // And what may write variables other than the statements of the netlist
    TriggerGatingWrites gatingWrites{netlistp};

    // Step 3: Gather and classify all logic in the design
    // We pass around a single SenExprBuilder instance, as we only need one set of 'prev' variables
    // for edge/change detection in sensitivity expressions, which this keeps track of.
    AstTopScope* const topScopep = netlistp->topScopep();
    AstScope* const scopeTopp = topScopep->scopep();
    SenExprBuilder senExprBuilder{scopeTopp, "__Vtrigprevexpr", &keptPortDrivers.drivers()};
    // Before gathering unlinks the processes, which the latches go in
    if (v3Global.hasEvents()) latchEventIffs(netlistp, senExprBuilder);

    const std::unordered_set<const AstVar*> funcWrittenVarps
        = v3Global.opt.vpiWriteInvalidation() ? collectFuncWrittenVarps(netlistp)
                                              : std::unordered_set<const AstVar*>{};
    // Every variable written in a function, whatever the options, for what a library's reuse
    // may read; before gathering unlinks the processes, which enqueue the commits it skips
    const bool libReuse = !v3Global.opt.libCreate().empty() && v3Global.opt.fHierReuse();
    const std::unordered_set<const AstVar*> libFuncWrittenVarps
        = libReuse ? collectFuncWrittenVarps(netlistp, true) : std::unordered_set<const AstVar*>{};
    std::unique_ptr<LibWriteFacts> libWriteFactsp;
    if (libReuse) libWriteFactsp.reset(new LibWriteFacts{netlistp});
    LogicClasses logicClasses = gatherLogicClasses(netlistp, virtIfaceTriggers.m_reads);
    if (v3Global.opt.fHierReuse() && v3Global.opt.threads() > 1) {
        checkLibInputs(logicClasses, virtIfaceTriggers);
    }
    std::unordered_set<const AstVar*> libRegOutTaints;
    std::unordered_set<const AstNodeProcedure*> libAffectingps;  // Processes affecting an output
    if (!v3Global.opt.libCreate().empty()) {
        libRegOutTaints = regOutTaints(logicClasses, virtIfaceTriggers);
        v3Global.libComboCache(
            libReuse ? libComboCacheable(logicClasses, virtIfaceTriggers, funcWrittenVarps,
                                         libFuncWrittenVarps, libAffectingps)
                     : WithoutHierReuse::libComboCacheable(logicClasses, virtIfaceTriggers,
                                                           funcWrittenVarps));
        v3Global.libEvalEffects(libEvalEffects(netlistp, logicClasses, timingKit));
    }

    if (v3Global.opt.stats()) {
        V3Stats::statsStage("sched-gather");
        addSizeStat("size of class: static", logicClasses.m_static);
        addSizeStat("size of class: initial", logicClasses.m_initial);
        addSizeStat("size of class: final", logicClasses.m_final);
    }

    // Before any process is taken apart
    std::string libWaits;  // Why the library may not skip evaluations with the same inputs
    if (libWriteFactsp) {
        libWriteFactsp->claim(logicClasses);
        libWaits = libWaitReason(logicClasses, libFuncWrittenVarps);
    }

    // Step 4: Schedule static, initial and final logic classes in source order
    createCtorInit(netlistp, logicClasses);
    AstCFunc* const staticp = createStatic(netlistp, logicClasses);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-static");

    createInitial(netlistp, logicClasses);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-initial");

    createFinal(netlistp, logicClasses);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-final");

    // Step 5: Break combinational cycles by introducing hybrid logic
    breakCycles(netlistp, logicClasses, virtIfaceTriggers);
    // Now what runs each process is final
    bool libGuardable = true;  // Whether the library may skip evaluations with the same inputs
    if (libReuse) {
        if (v3Global.libComboCache()) {
            const std::string reason
                = libReadsNotRunBy(logicClasses, *libWriteFactsp, &libAffectingps);
            if (!reason.empty()) {
                v3Global.libComboCache(false);
                V3Stats::addStat("Scheduling, library combinational results not reused, " + reason,
                                 1);
            }
        }
        if (!v3Global.libComboCache()) {
            const std::string reason
                = libWaits.empty() ? libReadsNotRunBy(logicClasses, *libWriteFactsp, nullptr)
                                   : libWaits;
            if (!reason.empty()) {
                libGuardable = false;
                V3Stats::addStat("Scheduling, library combo eval guard refused, " + reason, 1);
            }
        }
    }
    if (v3Global.opt.stats()) {
        addSizeStat("size of class: clocked", logicClasses.m_clocked);
        addSizeStat("size of class: combinational", logicClasses.m_comb);
        addSizeStat("size of class: hybrid", logicClasses.m_hybrid);
        addSizeStat("size of class: rtmd combinational", logicClasses.m_rtmdComb);
        V3Stats::statsStage("sched-break-cycles");
    }

    // Step 5b: Find the combinational logic to skip while what it reads is unchanged
    if (v3Global.opt.fSkipUnchanged()) markSkippable(netlistp, logicClasses);

    // Step 6: Create 'settle' region that restores the combinational invariant
    createSettle(netlistp, staticp, senExprBuilder, logicClasses, cgRefBindings,
                 virtIfaceTriggers.m_reads);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-settle");
    for (Process& process : logicClasses.m_changed) logicClasses.m_hybrid.add(std::move(process));
    logicClasses.m_changed = ProcessList{};

    // Step 6b: Create 'rtmdcomb' region computing the combinational logic only read by the RTMD
    createRtmdcombRegion(netlistp, logicClasses, cgRefBindings, virtIfaceTriggers.m_reads);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-rtmdcomb");

    // Step 7: Partition the clocked and combinational (including hybrid) logic into pre/act/nba.
    // All clocks (signals referenced in an AstSenTree) generated via a blocking assignment
    // (including combinationally generated signals) are computed within the act region.
    LogicRegions logicRegions = partition(logicClasses, timingKit.m_suspendables);
    if (!v3Global.opt.libCreate().empty()) markPrimaryRegOuts(logicRegions, libRegOutTaints);
    if (v3Global.opt.stats()) {
        addSizeStat("size of region: Active Pre", logicRegions.m_pre);
        addSizeStat("size of region: Active", logicRegions.m_act);
        addSizeStat("size of region: NBA", logicRegions.m_nba);
        addSizeStat("size of region: Observed", logicRegions.m_obs);
        addSizeStat("size of region: Reactive", logicRegions.m_react);
        V3Stats::statsStage("sched-partition");
    }

    // Step 8: Replicate combinational logic
    LogicReplicas logicReplicas = replicateLogic(logicRegions);
    if (v3Global.opt.stats()) {
        addSizeStat("size of replicated logic: Input", logicReplicas.m_ico);
        addSizeStat("size of replicated logic: Active", logicReplicas.m_act);
        addSizeStat("size of replicated logic: NBA", logicReplicas.m_nba);
        addSizeStat("size of replicated logic: Observed", logicReplicas.m_obs);
        addSizeStat("size of replicated logic: Reactive", logicReplicas.m_react);
        V3Stats::statsStage("sched-replicate");
    }

    if (!v3Global.opt.libCreate().empty()
        && libComboGuardable(netlistp, logicClasses, logicRegions, logicReplicas, timingKit,
                             funcWrittenVarps, libFuncWrittenVarps)
        && libGuardable) {
        v3Global.libComboGuard(true);
        V3Stats::addStat("Scheduling, library combo eval guard enabled", 1);
    }

    // Step 8b: Apply this, after the analysis above of what the logic reads. For the input
    // combinational logic, this is after the further analysis when creating it.
    for (ProcessList* const listp :
         {&logicRegions.m_pre, &logicRegions.m_act, &logicRegions.m_nba, &logicRegions.m_obs,
          &logicRegions.m_react, &logicReplicas.m_act, &logicReplicas.m_nba, &logicReplicas.m_obs,
          &logicReplicas.m_react}) {
        applySkips(*listp);
    }

    // Step 9: Create the input combinational logic
    const IcoPublicFollow icoPublicFollow
        = createIcoRegion(netlistp, staticp, senExprBuilder, logicReplicas.m_ico, logicRegions,
                          virtIfaceTriggers, cgRefBindings, funcWrittenVarps);

    if (v3Global.opt.stats()) V3Stats::statsStage("sched-create-ico");

    // Step 10: Create the triggers
    AstVarScope* const dpiExportTriggerVscp = netlistp->dpiExportTriggerp();
    netlistp->dpiExportTriggerp(nullptr);  // Finished with this here

    // We may have an extra trigger for variable updated in DPI exports
    TriggerKit::ExtraTriggers extraTriggers;
    const uint32_t dpiExportTriggerIndex = dpiExportTriggerVscp
                                               ? extraTriggers.allocate("DPI export trigger")
                                               : std::numeric_limits<uint32_t>::max();
    // Program threads resumed in the 'react' region write variables after the triggers they
    // awaited fired in 'act', so their writes need an extra trigger
    AstVarScope* const reactResumedVscp
        = v3Global.usesReactiveTiming() ? topScopep->createTemp("__VreactResumed", 1) : nullptr;
    const uint32_t reactResumedTriggerIndex
        = reactResumedVscp ? extraTriggers.allocate("program threads resumed")
                           : std::numeric_limits<uint32_t>::max();
    const uint32_t firstVifTriggerIndex = extraTriggers.size();
    for (const auto& entry : virtIfaceTriggers.m_triggers) {
        extraTriggers.allocate("virtual interface member: " + entry.m_ifaceps.front()->name() + "."
                               + entry.m_memberp->name());
    }

    const auto& preTreeps = getSenTreesUsedBy({&logicRegions.m_pre});
    const auto& senTreeps = getSenTreesUsedBy({&logicRegions.m_act,  //
                                               &logicRegions.m_nba,  //
                                               &logicRegions.m_obs,  //
                                               &logicRegions.m_react,  //
                                               &timingKit.m_procList});
    // The trigger accumulator also carries triggers computed in the 'react' region to 'act'
    const TriggerKit trigKit = TriggerKit::create(
        netlistp, staticp, senExprBuilder, preTreeps, senTreeps, "act", extraTriggers, false,
        v3Global.usesTiming() || !logicRegions.m_react.empty(), &gatingWrites);

    // Add post updates from the timing kit
    if (timingKit.m_postUpdatesp) trigKit.compBasep()->addStmtsp(timingKit.m_postUpdatesp);

    if (dpiExportTriggerVscp) {
        trigKit.addExtraTriggerAssignment(dpiExportTriggerVscp, dpiExportTriggerIndex);
    }
    if (reactResumedVscp) {
        trigKit.addExtraTriggerAssignment(reactResumedVscp, reactResumedTriggerIndex);
    }
    addVirtIfaceTriggerAssignments(netlistp, staticp, virtIfaceTriggers, firstVifTriggerIndex,
                                   trigKit);
    util::splitCheck(trigKit.compBasep());
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-create-triggers");

    // Note: Experiments so far show that running the Act (or Ico) regions on
    // multiple threads is always a net loss, so only use multi-threading for
    // NBA for now. This can be revised if evidence is available that it would
    // be beneficial

    // Step 11: Create the 'act' region evaluation function

    // Add the trigger indices of the input logic
    addTriggerIndices(logicRegions.m_pre, trigKit, true);
    addTriggerIndices(logicRegions.m_act, trigKit, false);
    addTriggerIndices(logicReplicas.m_act, trigKit, false);
    addTriggerIndices(timingKit.m_procList, trigKit, false);

    // External triggers of variables. Trigger indices are the same in all regions, so share.
    const ExternalTriggers timingTriggers = timingKit.externalTriggerIndices(trigKit);
    const auto& vifVscpToTrig = virtIfaceTriggers.makeVscpToTrigMap(trigKit, firstVifTriggerIndex);
    const auto& vifIfaceToTrig
        = virtIfaceTriggers.makeIfaceToTrigMap(trigKit, firstVifTriggerIndex);
    // The timing triggers of a variable with its other external triggers. Many variables share the
    // same, often large, timing triggers.
    ExternalTriggerSets externalTriggerSets{virtIfaceTriggers, vifVscpToTrig, vifIfaceToTrig};
    const V3Order::ExternalTriggersProvider externalTriggers
        = [&](const AstVarScope* vscp) -> const std::set<uint32_t>* {
        const auto it = timingTriggers.m_triggersps.find(vscp);
        const std::set<uint32_t>* const timingp
            = it != timingTriggers.m_triggersps.end() ? it->second : nullptr;
        std::set<uint32_t> others;
        if (vscp->varp()->isWrittenByDpi()) {
            others.insert(trigKit.extraTriggerIndex(dpiExportTriggerIndex));
        }
        if (reactResumedVscp && vscp->varp()->isWrittenBySuspendable()) {
            others.insert(trigKit.extraTriggerIndex(reactResumedTriggerIndex));
        }
        return externalTriggerSets.get(vscp, timingp, std::move(others));
    };

    AstCFunc* const actFuncp = V3Order::order(
        {&logicRegions.m_pre, &logicRegions.m_act, &logicReplicas.m_act}, trigKit, trigKit.vscp(),
        cgRefBindings, virtIfaceTriggers.m_reads, "act", false, false, externalTriggers);
    AstVarScope* nbaTrigVscp = nullptr;
    if (trigKit.hasPreTreeTriggers()) {
        nbaTrigVscp = trigKit.newTrigVec("nba");
        trigKit.lowerPreTreeTriggers(actFuncp, nbaTrigVscp);
    }
    util::splitCheck(actFuncp);
    dispatchSkip(netlistp, actFuncp, "act", trigKit);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-create-act");

    const EvalKit actKit{trigKit.vscp(), actFuncp};

    // Orders a region's logic and creates the region eval function
    const auto order = [&](const std::string& name,
                           const std::vector<V3Sched::ProcessList*>& logic) -> EvalKit {
        UINFO(2, "Scheduling " << name << " #logic = " << logic.size());
        AstVarScope* const trigVscp
            = nbaTrigVscp && name == "nba" ? nbaTrigVscp : trigKit.newTrigVec(name);
        // Add the trigger indices of the input logic
        for (ProcessList* procListp : logic) addTriggerIndices(*procListp, trigKit, false);

        AstCFunc* const funcp = V3Order::order(
            logic, trigKit, trigVscp, cgRefBindings, virtIfaceTriggers.m_reads, name,
            name == "nba" && v3Global.opt.mtasks(), false, externalTriggers);

        return {trigVscp, funcp};
    };

    // Step 12: Create the 'nba' region evaluation function
    const EvalKit nbaKit = order("nba", {&logicRegions.m_nba, &logicReplicas.m_nba});
    util::splitCheck(nbaKit.m_funcp);
    dispatchSkip(netlistp, nbaKit.m_funcp, "nba", trigKit);
    if (v3Global.opt.stats()) V3Stats::statsStage("sched-create-nba");

    // Orders a region's logic and creates the region eval function (only if there is any logic in
    // the region)
    const auto orderIfNonEmpty
        = [&](const std::string& name, const std::vector<ProcessList*>& logic) -> EvalKit {
        if (logic[0]->empty())
            return {};  // if region is empty, replica is supposed to be empty as well
        const auto& kit = order(name, logic);
        if (v3Global.opt.stats()) V3Stats::statsStage("sched-create-" + name);
        return kit;
    };

    // Step 13: Create the 'obs' region evaluation function
    const EvalKit obsKit = orderIfNonEmpty("obs", {&logicRegions.m_obs, &logicReplicas.m_obs});

    // Step 14: Create the 'react' region evaluation function
    ReactTriggers reactTriggers;
    for (const Process& process : logicRegions.m_react) {
        // Observed deferred reports mature in the Observed region first (IEEE 1800-2023 16.4.1)
        const AstAlwaysReactive* const reactp = VN_CAST(process.m_procp, AlwaysReactive);
        if (reactp && reactp->deferredReports()) continue;
        const std::set<uint32_t>& indices = trigKit.triggerIndices(process.m_senTreep, false);
        std::set<uint32_t>& setr = isReNbaCommit(netlistp, process.m_procp)
                                       ? reactTriggers.m_reNbaCommit
                                       : reactTriggers.m_logic;
        setr.insert(indices.begin(), indices.end());
    }
    const EvalKit reactKit
        = orderIfNonEmpty("react", {&logicRegions.m_react, &logicReplicas.m_react});

    // The writes outside the 'ico' region of public variables whose changes it detects
    icoPublicFollowWrites({icoPublicFollow.m_icoFuncp, actKit.m_funcp, nbaKit.m_funcp,
                           obsKit.m_funcp, reactKit.m_funcp},
                          icoPublicFollow);

    // Step 15: Create the 'postponed' region evaluation function
    createPostponed(netlistp, logicClasses);

    // Step 16: Populate the eval entry point function of each region of a time step
    createEval(netlistp, trigKit, actKit, nbaKit, obsKit, reactKit, reactTriggers, timingKit,
               reactResumedVscp);

    // Step 17: Add neccessary evaluation before awaits
    beforeTrigVisitor(netlistp, senExprBuilder, trigKit, timingKit);
    // With trigger gating, mark the gated triggers reading the variables written
    trigKit.addGatingMarks(netlistp);
    if (v3Global.opt.stats()) {
        V3Stats::addStat("Scheduling, trigger initializers from kept port connections",
                         senExprBuilder.keptPortInits());
    }
    // All trigger initializers are built, so the copies of the drivers are no longer needed
    keptPortDrivers.clear();

    // Step 18: Clean up
    netlistp->clearStlFirstIterationp();
    netlistp->nbaQueuep(nullptr);  // Finished with this here
    netlistp->reNbaQueuep(nullptr);
    netlistp->inReactivep(nullptr);
    netlistp->reactSchedp(nullptr);
    netlistp->reInactSchedp(nullptr);
    if (AstSenTree* const senTreesp = topScopep->senTreesp()) {
        VL_DO_DANGLING(senTreesp->unlinkFrBackWithNext()->deleteTree(), senTreesp);
    }

    if (v3Global.opt.stats()) {
        // A sample() call resolved to the union over its covergroup's constructions reads more
        // than it can, which orders it against more logic than necessary
        V3Stats::addStat("Scheduling, covergroup ref sample calls, per instance",
                         cgRefBindings.numExactCalls());
        V3Stats::addStat("Scheduling, covergroup ref sample calls, per type",
                         cgRefBindings.numUnionCalls());
    }

    // Haven't split static initializer yet
    util::splitCheck(staticp);

    // Record eval stats
    netlistp->addEvalStats("sched");

    // Dump
    V3Global::dumpCheckGlobalTree("sched", 0, dumpTreeEitherLevel() >= 3);
}

}  // namespace V3Sched
