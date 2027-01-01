// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Collect and print statistics
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2005-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
//  Pre steps:
//      Attach clocks to each assertion
//      Transform clocking blocks into imperative logic
//      Resolve clockvar references and lower explicitly clocked sampled functions
//      in event expressions, lowering nested clocked functions before their outermost one
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3AssertPre.h"

#include "V3Assert.h"
#include "V3Const.h"
#include "V3LinkLValue.h"
#include "V3Timing.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Clocking blocks of clocking items

class AssertPreClockingVisitor final : public VNVisitorConst {
    // Captures the clocking block of each clocking item before AssertPreVisitor, which needs it
    // at synchronous drives, often visited before the clocking block, e.g. in a parent module
    // NODE STATE
    // AstClockingItem::user3p()  // AstClocking*. Clocking block of the item, user3 claimed by
    //                            //               AssertPreVisitor

    // VISITORS
    void visit(AstNetlist* nodep) override { iterateAndNextConstNull(nodep->modulesp()); }
    void visit(AstNodeModule* nodep) override { iterateAndNextConstNull(nodep->stmtsp()); }
    void visit(AstGenBlock* nodep) override { iterateAndNextConstNull(nodep->itemsp()); }
    void visit(AstClocking* nodep) override {
        for (AstNode* const itemp : nodep->itemspList()) {
            if (AstClockingItem* const citemp = VN_CAST(itemp, ClockingItem)) {
                citemp->user3p(nodep);
            }
        }
    }
    // Clocking blocks are only in modules and their generate blocks
    void visit(AstNode*) override {}

public:
    // CONSTRUCTORS
    explicit AssertPreClockingVisitor(AstNetlist* nodep) { iterateConst(nodep); }
    ~AssertPreClockingVisitor() override = default;
};

//######################################################################
// Explicit-clocked sampled functions in event expressions

class AssertPreClockedSamplesVisitor final : public VNVisitorConst {
    std::vector<AstNodeExpr*>& m_nodes;  // Disjoint outermost functions carrying clocks

    void visitSample(AstNodeExpr* const nodep, const AstSenTree* const sentreep) {
        if (sentreep) {
            m_nodes.emplace_back(nodep);
        } else {
            // Unclocked functions retain their clock policy; still find clocked descendants.
            iterateChildrenConst(nodep);
        }
    }
    void visit(AstFell* const nodep) override { visitSample(nodep, nodep->sentreep()); }
    void visit(AstRose* const nodep) override { visitSample(nodep, nodep->sentreep()); }
    void visit(AstStable* const nodep) override { visitSample(nodep, nodep->sentreep()); }
    void visit(AstNode* const nodep) override { iterateChildrenConst(nodep); }

    AssertPreClockedSamplesVisitor(AstNode* const nodep, std::vector<AstNodeExpr*>& nodes)
        : m_nodes{nodes} {
        // Prune selected subtrees; their children are collected before the root is lowered.
        iterateChildrenConst(nodep);
    }

public:
    static void apply(AstNode* const nodep, std::vector<AstNodeExpr*>& nodes) {
        AssertPreClockedSamplesVisitor{nodep, nodes};
    }
};

//######################################################################
// Sampled reads of checker procedures

class AssertPreCheckerReadsVisitor final : public VNVisitorConst {
    // Collects the reads of variables sampled in an always_ff of a checker: all, except of the
    // variables of its event control, of automatic variables, whose sampled value is their
    // current value, and in concurrent assertions and sampled value functions, which sample by
    // their own rules (IEEE 1800-2023 16.5.1, 17.5)
    // STATE
    std::unordered_set<const AstVar*> m_eventVarps;  // Variables of the event control
    std::vector<AstNodeVarRef*> m_refps;  // Reads found

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        const AstVar* const varp = nodep->varp();
        if (nodep->access().isReadOnly() && !varp->lifetime().isAutomatic()
            && !m_eventVarps.count(varp)) {
            m_refps.push_back(nodep);
        }
    }
    void visit(AstSenTree* nodep) override {
        // Its variables are read with their current values, also in the statements
        nodep->foreach([&](const AstNodeVarRef* refp) { m_eventVarps.emplace(refp->varp()); });
    }
    void visit(AstSampled*) override {}
    void visit(AstPast*) override {}
    void visit(AstNodeCoverOrAssert* nodep) override {
        if (nodep->immediate()) iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    explicit AssertPreCheckerReadsVisitor(const AstAlways* alwaysp) {
        iterateAndNextConstNull(alwaysp->sentreep());
        iterateAndNextConstNull(alwaysp->stmtsp());
    }

public:
    ~AssertPreCheckerReadsVisitor() override = default;
    // The sampled reads of the statements of the always_ff
    static std::vector<AstNodeVarRef*> reads(const AstAlways* alwaysp) {
        return AssertPreCheckerReadsVisitor{alwaysp}.m_refps;
    }
};

//######################################################################
// Assert class functions

class AssertPreVisitor final : public VNVisitor {
    // Removes clocks and other pre-optimizations
    // We're not parsing the tree, or anything more complicated.
private:
    // TYPES
    struct SynchDrive final {
        AstClockingItem* itemp;  // Clocking item of the driven clockvar
        AstNodeExpr* refp;  // Reference to the driven clockvar
        AstNodeExpr* targetp;  // Outermost selection of the clockvar on the LHS, or refp
    };

    // NODE STATE
    // AstClockingItem::user1p()         // AstVar*.      Lifted variable; non-null after rename
    // AstVar::user1p()                  // AstClockingItem*. Association retained after lift
    // AstNodeVarRef::user1()            // bool.         Clockvar reference normalized, or
    //                                   //               generated final reference
    // AstNodeAssign::user1()            // bool.         Generated assignment exempt from
    //                                   //               clockvar drive rewriting
    // AstFalling/Fell/Future/Rising/Rose/Stable/Steady::user1()
    //                                   // bool.         Entered the ordinary handler once
    // AstClockingItem::user2p()         // AstVar*.      Drives of output clockvar (see
    //                                   //               getCreateDrivenVarp)
    // AstClockingItem::user3p()         // AstClocking*. Clocking block of the item, captured
    //                                   //               by AssertPreClockingVisitor
    // AstPExpr::user1()                 // bool.         Created from AstUntil
    // AstPExprClause::user1()           // bool.         Gated by the disable iff of its PExpr
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;
    // STATE
    // Current context:
    AstNetlist* const m_netlistp = nullptr;  // Current netlist
    AstNodeModule* m_modp = nullptr;  // Current module
    AstClocking* m_clockingp = nullptr;  // Current clocking block
    // Reset each module:
    AstClocking* m_defaultClockingp = nullptr;  // Default clocking for current module
    AstVar* m_defaultClkEvtVarp = nullptr;  // Event var for default clocking (for ##0)
    AstDefaultDisable* m_defaultDisablep = nullptr;  // Default disable for current module
    // Reset each assertion:
    AstSenItem* m_senip = nullptr;  // Last sensitivity
    // Reset each always:
    AstSenItem* m_seniAlwaysp = nullptr;  // Clock taken from the always
    AstSenItem* m_seniInferredp = nullptr;  // Clock inferred from that always
    const AstNode* m_alwaysBlockerp = nullptr;  // Statement that prevents inferring it
    bool m_alwaysWarned = false;  // Reported taking the clock as non-standard
    // Reset each assertion:
    AstNodeExpr* m_disablep = nullptr;  // Last disable
    AstIf* m_disableSeqIfp = nullptr;  // Used for handling disable iff in sequences
    AstPExpr* m_pexprp = nullptr;  // Last AstPExpr
    bool m_underCover = false;  // True if the enclosing assertion is a cover
    // The s_eventually whose process can report the property's outcome, see visit(AstPropSpec).
    std::unordered_set<const AstEventually*> m_rootEventuallyps;
    // Of the others, those an expression's outcome depends on, and those of the expressions
    // looked at, see findLiveEventuallys
    std::unordered_set<const AstEventually*> m_liveEventuallyps;
    std::unordered_set<const AstEventually*> m_seenEventuallyps;
    bool m_droppedCover = false;  // True if the enclosing assertion is a cover V3Assert removes
    bool m_coverPasses = false;  // True if the enclosing cover has a pass statement
    bool m_negated = false;  // Under an odd number of property 'not's
    bool m_hasNonConsRep = false;  // True if the enclosing property has a nonconsecutive rep
    // Other:
    V3UniqueNames m_cycleDlyNames{"__VcycleDly"};  // Cycle delay counter name generator
    V3UniqueNames m_consRepNames{"__VconsRep"};  // Consecutive repetition counter name generator
    V3UniqueNames m_gotoRepNames{"__VgotoRep"};  // Goto repetition counter name generator
    V3UniqueNames m_nonConsRepNames{"__VnonConsRep"};  // Nonconsecutive rep name generator
    V3UniqueNames m_disableCntNames{"__VdisableCnt"};  // Disable condition counter name generator
    V3UniqueNames m_blockNames{"__VassertBlock"};  // Names of blocks with temporaries
    V3UniqueNames m_activeNames{"__VassertsActive"};  // Active asserts map name generator
    V3UniqueNames m_drivenNames{"__VclockingDriven"};  // Clockvar drive flag name generator
    V3UniqueNames m_indexNames{"__VclockingIndex"};  // Drive selection index name generator
    bool m_inAssign = false;  // True if in an AssignNode
    bool m_inAssignDlyLhs = false;  // True if in AssignDly's LHS
    AstNodeExpr* m_lhsSelp = nullptr;  // Outermost selection above this node in AssignDly's LHS
    bool m_inSynchDrive = false;  // True if in synchronous drive
    bool m_inConcatAssign = false;  // True if in assignment to a concatenation
    bool m_inSampled = false;  // True if under a sampled value (IEEE 1800-2023 16.5.1)
    std::vector<SynchDrive> m_drives;  // Clockvars written by the synchronous drive
    std::unordered_set<const AstVar*> m_topInoutps;  // Ports for isTopInoutRef
    bool m_hasCycleDelay = false;  // True if node has cycle delay beneath
    // Whether calling a task blocks; this pass deletes no task
    std::unordered_map<const AstNodeFTask*, bool> m_taskBlocks;
    std::vector<AstSequence*> m_seqsToCleanup;  // Sequences to clean up after traversal

    // METHODS

    // Clockvar of a clocking item, also after it is unlinked
    static AstVar* clockvarp(AstClockingItem* itemp) {
        return itemp->varp() ? itemp->varp() : VN_AS(itemp->user1p(), Var);
    }
    // Whether drives of an output clockvar are recorded per bit: of a packed clockvar, or of
    // each element of an unpacked array of packed elements
    static bool drivesBits(AstClockingItem* itemp) {
        const AstNodeDType* dtypep = clockvarp(itemp)->dtypep()->skipRefp();
        while (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = adtypep->subDTypep()->skipRefp();
        }
        return dtypep->isIntegralOrPacked();
    }
    // Calls fn for each packed part of a value of dtypep, with a function selecting the part
    // from an expression of that type: the value itself, or each element of an unpacked array
    using SelectFunc = std::function<AstNodeExpr*(AstNodeExpr*)>;
    static void forEachPacked(const AstNodeDType* dtypep, const SelectFunc& selectp,
                              const std::function<void(const SelectFunc&)>& fn) {
        const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep->skipRefp(), UnpackArrayDType);
        if (!adtypep) {
            fn(selectp);
            return;
        }
        for (int i = 0; i < adtypep->elementsConst(); ++i) {
            forEachPacked(
                adtypep->subDTypep(),
                [&selectp, i](AstNodeExpr* exprp) {
                    AstNodeExpr* const fromp = selectp(exprp);
                    return new AstArraySel{fromp->fileline(), fromp, i};
                },
                fn);
        }
    }
    static void forEachPacked(const AstNodeDType* dtypep,
                              const std::function<void(const SelectFunc&)>& fn) {
        forEachPacked(dtypep, [](AstNodeExpr* exprp) { return exprp; }, fn);
    }
    // Assignments clearing the drives recorded in varp
    static AstNodeStmt* newDrivenClearp(FileLine* flp, AstVar* varp) {
        AstNodeStmt* stmtsp = nullptr;
        forEachPacked(varp->dtypep(), [&](const SelectFunc& selectp) {
            AstNodeExpr* const lhsp = selectp(new AstVarRef{flp, varp, VAccess::WRITE});
            stmtsp = AstNode::addNext(
                stmtsp,
                new AstAssign{flp, lhsp, new AstConst{flp, AstConst::DTyped{}, lhsp->dtypep()}});
        });
        return stmtsp;
    }
    // Whether varp records a drive
    static AstNodeExpr* newDrivenAnyp(FileLine* flp, AstVar* varp) {
        AstNodeExpr* condp = nullptr;
        forEachPacked(varp->dtypep(), [&](const SelectFunc& selectp) {
            AstNodeExpr* const anyp
                = new AstRedOr{flp, selectp(new AstVarRef{flp, varp, VAccess::READ})};
            condp = condp ? new AstLogOr{flp, condp, anyp} : anyp;
        });
        return condp;
    }
    // Drives of an output clockvar, added to the module with its clocking item: the driven bits
    // if recorded per bit (drivesBits), of the clockvar's type, else a flag set by each drive
    AstVar* getCreateDrivenVarp(AstClockingItem* itemp) {
        if (!itemp->user2p()) {
            // Drives with a cycle delay set the bits in an NBA, they are cleared when applied
            FileLine* const flp = new FileLine{itemp->fileline()};
            flp->warnOff(V3ErrorCode::BLKANDNBLK, true);
            AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, m_drivenNames.get(itemp),
                                            drivesBits(itemp) ? clockvarp(itemp)->dtypep()
                                                              : itemp->findBitDType()};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            itemp->user2p(varp);
        }
        return VN_AS(itemp->user2p(), Var);
    }
    // Assignment of a drive's value to the signal, only of the bits set in bitsVarp if any,
    // for each packed part: signal = (signal & ~bits) | (value & bits)
    static AstNodeStmt* newDrivenAssignp(FileLine* flp, AstNodeExpr* sigp, AstNodeExpr* valuep,
                                         AstVar* bitsVarp) {
        if (!bitsVarp) return new AstAssign{flp, sigp->cloneTreePure(false), valuep};
        AstNodeStmt* stmtsp = nullptr;
        forEachPacked(sigp->dtypep(), [&](const SelectFunc& selectp) {
            AstNodeExpr* const oldp = sigp->cloneTreePure(false);
            V3LinkLValue::linkLValueSet(oldp, VAccess::READ);
            AstNodeExpr* const bitsp = selectp(new AstVarRef{flp, bitsVarp, VAccess::READ});
            AstNodeExpr* const newp
                = new AstOr{flp, new AstAnd{flp, selectp(oldp), new AstNot{flp, bitsp}},
                            new AstAnd{flp, selectp(valuep->cloneTreePure(false)),
                                       bitsp->cloneTreePure(false)}};
            stmtsp = AstNode::addNext(
                stmtsp, new AstAssign{flp, selectp(sigp->cloneTreePure(false)), newp});
        });
        VL_DO_DANGLING(valuep->deleteTree(), valuep);
        return stmtsp;
    }
    // Whether an expression a clockvar drives is of a net, or a port that is or may be one
    static bool isNetRef(const AstNodeExpr* exprp) {
        return exprp->exists([](const AstNodeVarRef* refp) {
            return refp->access().isWriteOrRW()
                   && (refp->varp()->isNet() || refp->varp()->isInout());
        });
    }
    // Whether an expression is of an inout of the top that C++ writes without an enable, or of a
    // port connected to one
    bool isTopInoutRef(const AstNode* exprp) const {
        return exprp->exists([&](const AstNodeVarRef* refp) {
            const AstVar* const varp = refp->varp();
            return (varp->isPrimaryIO() && varp->isInout()) || m_topInoutps.count(varp);
        });
    }
    void findTopInouts(const AstNetlist* netlistp) {
        if (v3Global.opt.pinsInoutEnables() || !v3Global.opt.libCreate().empty()) return;
        // Modules are sorted by level, so those with the instances of a module come before it
        for (const AstNode* modp = netlistp->modulesp(); modp; modp = modp->nextp()) {
            modp->foreach([&](const AstPin* pinp) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !portp->isInout() || !pinp->exprp()) return;
                if (isTopInoutRef(pinp->exprp())) m_topInoutps.emplace(portp);
            });
        }
    }
    // Variable of a forked process, set to valuep when the process starts
    static AstVar* makeForkLocalp(AstForkItem* itemp, const std::string& name,
                                  AstNodeExpr* valuep) {
        FileLine* const flp = itemp->fileline();
        AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP, name, valuep->dtypep()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        itemp->addDeclsp(varp);
        itemp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, valuep});
        return varp;
    }
    // Reference to a variable in the scope of a driven clockvar, made like the clockvar's
    static AstNodeExpr* newDriveRefp(FileLine* flp, const SynchDrive& drive, AstVar* varp,
                                     const VAccess& access) {
        if (const AstVarXRef* const xrefp = VN_CAST(drive.refp, VarXRef)) {
            AstVarXRef* const newp = new AstVarXRef{flp, varp, xrefp->dotted(), access};
            newp->inlinedDots(xrefp->inlinedDots());
            return newp;
        } else if (const AstMemberRef* const memberRefp = VN_CAST(drive.refp, MemberRef)) {
            // The interface expression is evaluated again, so it must not have side effects;
            // cloneTreePure warns if it has any
            AstMemberRef* const newRefp
                = new AstMemberRef{flp, memberRefp->fromp()->cloneTreePure(false), varp};
            newRefp->access(access);
            return newRefp;
        }
        return new AstVarRef{flp, varp, access};
    }
    // Assignment setting the drive flag of a driven clockvar
    AstAssign* newDrivenSetp(FileLine* flp, const SynchDrive& drive) {
        AstVar* const varp = getCreateDrivenVarp(drive.itemp);
        AstAssign* const setp = new AstAssign{flp, newDriveRefp(flp, drive, varp, VAccess::WRITE),
                                              new AstConst{flp, AstConst::BitTrue{}}};
        setp->user1(true);
        return setp;
    }
    // Final name of a clockvar, given to its declaration at the lift.
    static string clockvarName(const AstClocking* const clockingp, const string& name) {
        return clockingp->name() + "__DOT__" + name;
    }
    // Clocking item before its variable is lifted, or retained on the variable after lifting.
    static AstClockingItem* clockingItemOf(const AstVar* const varp) {
        return VN_CAST(varp->user1p() ? varp->user1p() : varp->firstAbovep(), ClockingItem);
    }
    // Clocking block of a clocking item
    static AstClocking* clockingOf(const AstClockingItem* const itemp) {
        UASSERT_OBJ(itemp->user3p(), itemp, "Clocking item not captured in a clocking block");
        return VN_AS(itemp->user3p(), Clocking);
    }
    // Clocking event of a driven clockvar, referenced from the drive like the clockvar, or
    // nullptr if unsupported, which is reported on the drive's cycle delay
    AstSenTree* newDriveSentreep(AstDelay* delayp, const SynchDrive& drive) {
        AstSenTree* const origp = clockingOf(drive.itemp)->sentreep();
        if (VN_IS(drive.refp, VarRef)) return origp->cloneTree(false);
        if (origp->exists([](const AstVarXRef*) { return true; })) {
            // The reference is relative to the clocking block
            delayp->v3warn(E_UNSUPPORTED, "Unsupported: cycle delay in synchronous drive to"
                                          " clockvar in another scope, whose clocking event"
                                          " has a hierarchical reference");
            return nullptr;
        }
        const AstMemberRef* const memberRefp = VN_CAST(drive.refp, MemberRef);
        // Processes outside classes evaluate their events also when not waiting on them,
        // possibly before the interface reference is set, so the event is guarded against a
        // null reference, which needs an integral value; scheduling does not guard it
        const bool guardNull = memberRefp && !VN_IS(m_modp, Class);
        if (guardNull) {
            for (AstSenItem* const itemp : origp->sensespList()) {
                if (!itemp->sensp()->dtypep()->skipRefp()->isIntegralOrPacked()) {
                    delayp->v3warn(E_UNSUPPORTED,
                                   "Unsupported: cycle delay in synchronous drive through"
                                   " an interface reference outside a class, to clocking"
                                   " block with non-integral clocking event");
                    return nullptr;
                }
            }
        }
        // Interface declaring the clocking block, if driven through an interface reference
        AstIface* const ifacep
            = memberRefp ? VN_AS(memberRefp->fromp()->dtypep()->skipRefp(), IfaceRefDType)
                               ->ifaceViaCellp()
                         : nullptr;
        AstSenTree* const sentreep = origp->cloneTree(false);
        std::vector<AstVarRef*> refps;
        sentreep->foreach([&](AstVarRef* refp) {
            if (!refp->classOrPackagep()) refps.push_back(refp);
        });
        for (AstVarRef* const refp : refps) {
            AstVar* const varp = refp->varp();
            if (ifacep) {
                // Mark the variable as read through an interface reference, as V3Width does for
                // a member select. The mark is the interface declaring the variable, whose
                // instances all share it, so drives through references to any instances agree.
                UASSERT_OBJ(!varp->sensIfacep() || varp->sensIfacep() == ifacep, refp,
                            "Variable read through references to different interfaces");
                varp->sensIfacep(ifacep);
            }
            refp->replaceWith(newDriveRefp(refp->fileline(), drive, varp, refp->access()));
            VL_DO_DANGLING(pushDeletep(refp), refp);
        }
        if (guardNull) {
            for (AstSenItem* const itemp : sentreep->sensespList()) {
                guardNullIface(itemp, memberRefp->fromp());
            }
        }
        return sentreep;
    }
    // Make an integral clocking event through an interface reference false while the reference
    // is null
    static void guardNullIface(AstSenItem* sensesp, AstNodeExpr* fromp) {
        FileLine* const flp = sensesp->fileline();
        AstNodeExpr* const sensp = sensesp->sensp()->unlinkFrBack();
        sensesp->sensp(new AstCond{flp, newNotNullp(flp, fromp), sensp,
                                   new AstConst{flp, AstConst::DTyped{}, sensp->dtypep()}});
        if (AstNodeExpr* const condp = sensesp->condp()) {
            condp->unlinkFrBack();
            sensesp->condp(new AstLogAnd{flp, newNotNullp(flp, fromp), condp});
        }
    }
    static AstNodeExpr* newNotNullp(FileLine* flp, AstNodeExpr* fromp) {
        return new AstNeq{flp, fromp->cloneTreePure(false), new AstConst{flp, AstConst::Null{}}};
    }
    // Procedural '##0': if the default clocking event has not yet occurred in this time step,
    // wait for it; otherwise continue without suspension (IEEE 1800-2023 14.11)
    AstIf* newCycleDelayZerop(FileLine* flp) const {
        AstVar* const evtVarp = m_defaultClkEvtVarp;
        UASSERT_OBJ(evtVarp, flp, "Default clocking event var not pre-created");
        AstCMethodHard* const isTriggeredp = new AstCMethodHard{
            flp, new AstVarRef{flp, evtVarp, VAccess::READ}, VCMethod::EVENT_IS_TRIGGERED};
        isTriggeredp->dtypeSetBit();
        AstEventControl* const waitp = new AstEventControl{
            flp,
            new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_EVENT,
                                               new AstVarRef{flp, evtVarp, VAccess::READ}}},
            nullptr};
        return new AstIf{flp, new AstNot{flp, isTriggeredp}, waitp};
    }

    // Iterate the operands of a sampled value function or a sampled expression
    void iterateSampled(AstNodeExpr* nodep) {
        VL_RESTORER(m_inSampled);
        m_inSampled = true;
        iterateChildren(nodep);
    }

    static void checkSamplingFuncDType(AstNodeExpr* nodep, const AstNode* exprp,
                                       bool allowUnpacked = false) {
        const AstNodeDType* const dtypep = exprp->dtypep()->skipRefp();
        if (!dtypep->isDouble()
            && !(allowUnpacked ? V3AssertCommon::isSampledType(dtypep)
                               : dtypep->isIntegralOrPacked())) {
            nodep->v3error("Expected numeric type, but got a " << dtypep->prettyDTypeNameQ()
                                                               << " data type");
        }
    }

    // True if default clocking has exactly the event expression
    bool isDefaultClock(const AstSenItem* senip) const {
        if (!m_defaultClockingp) return false;
        const AstSenItem* const defaultp = m_defaultClockingp->sentreep()->sensesp();
        return !defaultp->nextp() && defaultp->sameEvent(senip);
    }
    AstSenTree* newSenTree(AstNode* nodep, AstSenTree* useTreep = nullptr,
                           AstNodeCoverOrAssert* cassertp = nullptr) {
        // Create sentree based on clocked or default clock
        // Return nullptr for always
        if (useTreep) return useTreep;
        AstSenTree* newp = nullptr;
        AstSenItem* senip = m_senip;
        bool fromAlways = false;
        // A clock inferred from the always procedure takes precedence over default clocking
        // (IEEE 1800-2023 16.9.3, 16.16)
        if (!senip && m_defaultClockingp && !m_seniInferredp) {
            senip = m_defaultClockingp->sentreep()->sensesp();
        }
        if (!senip) {
            senip = m_seniAlwaysp;
            fromAlways = true;
        }
        if (!senip) {
            nodep->v3error("Concurrent assertion has no clock (IEEE 1800-2023 16.16)\n"
                           << nodep->warnMore()
                           << "... Suggest provide a clocking event, a default"
                              " clocking, or a clocked procedural context");
            newp = new AstSenTree{nodep->fileline(), nullptr};
        } else {
            if (cassertp && fromAlways) cassertp->senFromAlways(true);
            if (fromAlways && m_alwaysBlockerp && !m_alwaysWarned && !isDefaultClock(senip)) {
                m_alwaysWarned = true;
                nodep->v3warn(NONSTD, "Non-standard clock inferred from a procedure with a"
                                      " blocking timing control or another event control"
                                      " (IEEE 1800-2023 16.14.6).\n"
                                          << nodep->warnContextPrimary() << '\n'
                                          << m_alwaysBlockerp->warnOther()
                                          << "... Location of the timing control\n"
                                          << m_alwaysBlockerp->warnContextSecondary()
                                          << nodep->warnMore()
                                          << "... Suggest declare default clocking with the"
                                             " same event");
            }
            // The procedure's clock is one event expression of its event control
            newp = new AstSenTree{nodep->fileline(), senip->cloneTree(!fromAlways)};
        }
        return newp;
    }
    // Run the subroutine call match items of a sequence only when it matches
    static void guardMatchItemCalls(AstExprStmt* nodep) {
        // The calls run at each match of the sequence (IEEE 1800-2023 16.11). A sequence lowered
        // here is a single-cycle expression, evaluated once per attempt, so it matches when the
        // result is true. Any other match item is an assignment, as V3LinkInc lowers increments.
        for (AstNodeStmt* const stmtp : nodep->stmtspList()) {
            if (VN_IS(stmtp, Assign)) continue;
            VNRelinker relinker;
            stmtp->unlinkFrBack(&relinker);
            relinker.relink(
                new AstIf{stmtp->fileline(), nodep->resultp()->cloneTreePure(false), stmtp});
        }
    }
    // The current operand of a value change function is sampled, also in a procedure
    // (IEEE 1800-2023 16.9.3). An event expression reads it when its event occurs.
    static AstNodeExpr* newCurrentClone(AstNodeExpr* exprp, bool sampled) {
        AstNodeExpr* const clonep = exprp->cloneTreePure(false);
        if (!sampled) return clonep;
        return new AstSampled{exprp->fileline(), clonep, exprp->dtypep(), true};
    }
    void lowerFell(AstFell* nodep, bool sampled) {
        checkSamplingFuncDType(nodep, nodep->exprp());
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        if (exprp->width() > 1) exprp = new AstSel{fl, exprp, 0, 1};
        AstSenTree* sentreep = nodep->sentreep();
        if (sentreep) sentreep->unlinkFrBack();
        AstPast* const pastp = new AstPast{fl, exprp};
        pastp->dtypeFrom(exprp);
        pastp->sentreep(newSenTree(nodep, sentreep));
        exprp = new AstAnd{fl, pastp, new AstNot{fl, newCurrentClone(exprp, sampled)}};
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void lowerRose(AstRose* nodep, bool sampled) {
        checkSamplingFuncDType(nodep, nodep->exprp());
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        if (exprp->width() > 1) exprp = new AstSel{fl, exprp, 0, 1};
        AstSenTree* sentreep = nodep->sentreep();
        if (sentreep) sentreep->unlinkFrBack();
        AstPast* const pastp = new AstPast{fl, exprp};
        pastp->dtypeFrom(exprp);
        pastp->sentreep(newSenTree(nodep, sentreep));
        exprp = new AstAnd{fl, new AstNot{fl, pastp}, newCurrentClone(exprp, sampled)};
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void lowerStable(AstStable* nodep, bool sampled) {
        checkSamplingFuncDType(nodep, nodep->exprp(), /* allowUnpacked */ true);
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        AstSenTree* sentreep = nodep->sentreep();
        if (sentreep) sentreep->unlinkFrBack();
        AstPast* const pastp = new AstPast{fl, exprp};
        pastp->dtypeFrom(exprp);
        pastp->sentreep(newSenTree(nodep, sentreep));
        exprp = AstEq::newTyped(fl, pastp, newCurrentClone(exprp, sampled));
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // Collect disjoint outermost clocked functions, then lower outside the read-only walk.
    void lowerClockedSenFunctions(AstNode* const nodep) {
        std::vector<AstNodeExpr*> nodes;
        AssertPreClockedSamplesVisitor::apply(nodep, nodes);
        for (AstNodeExpr* const samplep : nodes) {
            // Recurse selectively: unclocked functions and other handlers are not dispatched.
            lowerClockedSenFunctions(samplep);
            if (AstFell* const fellp = VN_CAST(samplep, Fell)) {
                lowerFell(fellp, false);
            } else if (AstRose* const rosep = VN_CAST(samplep, Rose)) {
                lowerRose(rosep, false);
            } else {
                lowerStable(VN_AS(samplep, Stable), false);
            }
        }
    }

    // VISITORS
    //========== Statements
    void visit(AstClocking* const nodep) override {
        VL_RESTORER(m_clockingp);
        m_clockingp = nodep;
        UINFO(8, "   CLOCKING" << nodep);
        if (nodep->isDefault()) {
            if (m_defaultClockingp && m_defaultClockingp != nodep) {
                nodep->v3error("Only one default clocking block allowed per module"
                               " (IEEE 1800-2023 14.12)");
            } else {
                m_defaultClockingp = nodep;
                m_defaultClkEvtVarp = nodep->ensureEventp();
            }
        }
        iterateChildren(nodep);
        if (nodep->eventp()) nodep->addNextHere(nodep->eventp()->unlinkFrBack());
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstModportClockingRef* const nodep) override {
        // It has to be converted to a list of ModportClockingVarRefs,
        // because clocking blocks are removed in this pass
        for (AstNode* const itemp : nodep->clockingp()->itemspList()) {
            if (AstClockingItem* const citemp = VN_CAST(itemp, ClockingItem)) {
                if (AstVar* const varp
                    = citemp->varp() ? citemp->varp() : VN_AS(citemp->user1p(), Var)) {
                    AstModportVarRef* const modVarp = new AstModportVarRef{
                        nodep->fileline(), varp->name(), citemp->direction()};
                    modVarp->varp(varp);
                    nodep->addNextHere(modVarp);
                    if (citemp->direction().isOutput()) {
                        // Drives through the modport set the drive flag
                        AstVar* const drivenVarp = getCreateDrivenVarp(citemp);
                        AstModportVarRef* const drivenRefp = new AstModportVarRef{
                            nodep->fileline(), drivenVarp->name(), VDirection::OUTPUT};
                        drivenRefp->varp(drivenVarp);
                        nodep->addNextHere(drivenRefp);
                    }
                }
            }
        }
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstClockingItem* const nodep) override {
        // Get a ref to the sampled/driven variable
        AstVar* const varp = nodep->varp();
        if (!varp) {
            // Unused item
            return;
        }
        // Flag set by drives of an output clockvar, possibly visited before this item
        if (nodep->direction().isOutput()) m_modp->addStmtsp(getCreateDrivenVarp(nodep));
        FileLine* const flp = nodep->fileline();
        V3Const::constifyEdit(nodep->skewp());
        if (!VN_IS(nodep->skewp(), Const)) {
            nodep->skewp()->v3error("Skew must be constant (IEEE 1800-2023 14.4)");
            // Continue with the default skew (IEEE 1800-2023 14.3), so the clockvar is made
            AstNode* const badp = nodep->skewp()->unlinkFrBack();
            nodep->skewp(nodep->direction().isOutput() ? new AstConst{flp, 0}
                                                       : new AstConst{flp, AstConst::OneStep{}});
            VL_DO_DANGLING(pushDeletep(badp), badp);
        }
        AstConst* const skewp = VN_AS(nodep->skewp(), Const);
        if (skewp->num().isNegative()) skewp->v3error("Skew cannot be negative");
        AstNodeExpr* const exprp = nodep->exprp();
        varp->name(clockvarName(m_clockingp, varp->name()));
        m_clockingp->addNextHere(varp->unlinkFrBack());
        nodep->user1p(varp);
        varp->user1p(nodep);
        if (nodep->direction() == VDirection::OUTPUT) {
            varp->clockvarOutput(true);
            exprp->foreach([](const AstNodeVarRef* varrefp) {
                // Prevent confusing BLKANDNBLK warnings on clockvars due to generated assignments
                varrefp->fileline()->warnOff(V3ErrorCode::BLKANDNBLK, true);
            });
            AstVarRef* const skewedReadRefp = new AstVarRef{flp, varp, VAccess::READ};
            skewedReadRefp->user1(true);
            // Initialize the clockvar. Not from an inout of the top, as its first value from C++
            // would stay driven on the bits that no drive selects
            if (!isTopInoutRef(exprp)) {
                AstVarRef* const skewedWriteRefp = new AstVarRef{flp, varp, VAccess::WRITE};
                skewedWriteRefp->user1(true);
                // The output expression is a destination, but its initializer only reads it.
                AstNodeExpr* const initExprp = exprp->cloneTreePure(false);
                V3LinkLValue::linkLValueSet(initExprp, VAccess::READ);
                AstInitialStatic* const initClockvarp
                    = new AstInitialStatic{flp, new AstAssign{flp, skewedWriteRefp, initExprp}};
                m_modp->addStmtsp(initClockvarp);
            }
            // Each drive is recorded, so the signal is also assigned when driven with the same
            // value again, e.g. after another assignment to the signal (IEEE 1800-2023 14.16.2)
            AstVar* const drivenVarp = getCreateDrivenVarp(nodep);
            m_modp->addStmtsp(new AstInitialStatic{flp, newDrivenClearp(flp, drivenVarp)});
            // Assign the clockvar to the actual var if it was driven, only its driven bits if
            // recorded per bit. A net resolves its drivers, and masking the bits would change a
            // driven 'z, so its driver takes the whole clockvar.
            const bool drivesNet = isNetRef(exprp);
            AstVar* const bitsVarp = drivesBits(nodep) && !drivesNet ? drivenVarp : nullptr;
            AstIf* const ifp = new AstIf{flp, newDrivenAnyp(flp, drivenVarp)};
            // Only in the time step of the clocking event
            AstCMethodHard* const trigp = new AstCMethodHard{
                nodep->fileline(), new AstVarRef{flp, m_clockingp->ensureEventp(), VAccess::READ},
                VCMethod::EVENT_IS_TRIGGERED};
            trigp->dtypeSetBit();
            ifp->condp(new AstLogAnd{flp, ifp->condp()->unlinkFrBack(), trigp});
            // A skew rounding to no time precision ticks is a zero skew
            AstNodeExpr* const ticksp
                = V3Timing::delayToTicks(skewp->cloneTree(false), m_modp->timeunit());
            const bool zeroSkew = ticksp->isZero();
            VL_DO_DANGLING(ticksp->deleteTree(), ticksp);
            if (zeroSkew || !skewp->fileline()->timingOn()) {
                // Drive the var in Re-NBA (IEEE 1800-2023 14.16), ignoring skews where timing is
                // turned off
                ifp->addThensp(newDrivenAssignp(flp, exprp, skewedReadRefp, bitsVarp));
                AstSenTree* senTreep = m_clockingp->sentreep()->cloneTree(false);
                forEachPacked(drivenVarp->dtypep(), [&](const SelectFunc& selectp) {
                    senTreep->addSensesp(
                        new AstSenItem{flp, VEdgeType::ET_CHANGED,
                                       selectp(new AstVarRef{flp, drivenVarp, VAccess::READ})});
                });
                m_clockingp->addNextHere(new AstAlwaysReactive{flp, senTreep, ifp});
            } else {
                // Fork only the assignment, so this AlwaysPostponed can be retriggered
                // before the assignment happens. The process takes the clockvar and the driven
                // bits now, the other bits of the var when it applies the drive after the skew
                AstFork* const forkp = new AstFork{flp, VJoinType::JOIN_NONE};
                forkp->immediateStart(true);
                AstForkItem* itemp = nullptr;
                AstNodeStmt* applyp;
                if (drivesNet) {
                    // Without variables of the process: V3Fork makes a task of a process with
                    // some, but V3Tristate needs the driver of a net in this module. The
                    // assignment takes its value before its delay, so now
                    applyp = newDrivenAssignp(flp, exprp, skewedReadRefp, bitsVarp);
                } else {
                    itemp = new AstForkItem{flp, nullptr};
                    forkp->addForksp(itemp);
                    AstVar* const valueVarp
                        = makeForkLocalp(itemp, "__VclockingValue", skewedReadRefp);
                    AstVar* const takenBitsVarp
                        = bitsVarp ? makeForkLocalp(itemp, "__VclockingBits",
                                                    new AstVarRef{flp, bitsVarp, VAccess::READ})
                                   : nullptr;
                    applyp = newDrivenAssignp(
                        flp, exprp, new AstVarRef{flp, valueVarp, VAccess::READ}, takenBitsVarp);
                }
                ifp->addThensp(forkp);
                // Read the clockvar in Postponed, so a drive late in the time step is applied
                // at this event plus the skew (IEEE 1800-2023 14.16)
                m_clockingp->addNextHere(new AstAlwaysPostponed{flp, ifp});
                if (v3Global.opt.timing().isSetTrue()) {
                    AstDelay* const delayp = new AstDelay{flp, skewp->unlinkFrBack(), false};
                    delayp->timeunit(m_modp->timeunit());
                    if (drivesNet) {
                        VN_AS(applyp, Assign)->timingControlp(delayp);
                    } else {
                        delayp->addStmtsp(applyp);
                        applyp = delayp;
                    }
                } else if (v3Global.opt.timing().isSetFalse()) {
                    nodep->v3warn(E_NOTIMING,
                                  "Clocking output skew greater than #0 requires --timing");
                } else {
                    nodep->v3warn(E_NEEDTIMINGOPT,
                                  "Use --timing or --no-timing to specify how "
                                  "clocking output skew greater than #0 should be handled");
                }
                if (itemp) {
                    itemp->addStmtsp(applyp);
                } else {
                    forkp->addForksp(new AstForkItem{flp, applyp});
                }
            }
            ifp->addThensp(newDrivenClearp(flp, drivenVarp));
        } else if (nodep->direction() == VDirection::INPUT) {
            // Ref to the clockvar
            AstVarRef* const refp = new AstVarRef{flp, varp, VAccess::WRITE};
            refp->user1(true);
            if (skewp->num().is1Step()) {
                // #1step means the value that is sampled is always the signal's last value
                // before the clock edge (IEEE 1800-2023 14.4)
                AstSampled* const sampledp
                    = new AstSampled{flp, exprp->cloneTreePure(false), exprp->dtypep(), true};
                AstAssign* const assignp = new AstAssign{flp, refp, sampledp};
                m_clockingp->addNextHere(new AstAlways{
                    flp, VAlwaysKwd::ALWAYS, m_clockingp->sentreep()->cloneTree(false), assignp});
            } else if (skewp->isZero()) {
                // #0 means the var has to be sampled in Observed (IEEE 1800-2023 14.13)
                AstAssign* const assignp = new AstAssign{flp, refp, exprp->cloneTreePure(false)};
                m_clockingp->addNextHere(new AstAlwaysObserved{
                    flp, m_clockingp->sentreep()->cloneTree(false), assignp});
            } else {
                // Create a queue where we'll store sampled values with timestamps
                AstSampleQueueDType* const queueDtp
                    = new AstSampleQueueDType{flp, exprp->dtypep()};
                m_netlistp->typeTablep()->addTypesp(queueDtp);
                AstVar* const queueVarp
                    = new AstVar{flp, VVarType::MODULETEMP, "__Vqueue__" + varp->name(), queueDtp};
                queueVarp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_clockingp->addNextHere(queueVarp);
                // Create a process like this:
                //     always_comb queue.push(<sampled var>);
                AstCMethodHard* const pushp = new AstCMethodHard{
                    flp, new AstVarRef{flp, queueVarp, VAccess::WRITE}, VCMethod::DYN_PUSH,
                    new AstTime{nodep->fileline(), m_modp->timeunit()}};
                pushp->addPinsp(exprp->cloneTreePure(false));
                pushp->dtypeSetVoid();
                m_clockingp->addNextHere(
                    new AstAlways{flp, VAlwaysKwd::ALWAYS_COMB, nullptr, pushp->makeStmt()});
                // Create a process like this:
                //     always @<clocking event> queue.pop(<skew>, /*out*/<skewed var>);
                AstCMethodHard* const popp = new AstCMethodHard{
                    flp, new AstVarRef{flp, queueVarp, VAccess::READWRITE}, VCMethod::DYN_POP,
                    new AstTime{nodep->fileline(), m_modp->timeunit()}};
                popp->addPinsp(skewp->cloneTree(false));
                refp->access(VAccess::READWRITE);  // Only conditionally assigned
                popp->addPinsp(refp);
                popp->dtypeSetVoid();
                m_clockingp->addNextHere(new AstAlways{flp, VAlwaysKwd::ALWAYS,
                                                       m_clockingp->sentreep()->cloneTree(false),
                                                       popp->makeStmt()});
            }
        } else {
            nodep->v3fatalSrc("Invalid direction");
        }
    }
    void visit(AstDelay* nodep) override {
        m_hasCycleDelay |= nodep->isCycleDelay();
        // Only cycle delays are relevant in this stage; also only process once
        if (!nodep->isCycleDelay()) {
            if (m_inSynchDrive) {
                nodep->v3error("Only cycle delays can be used in synchronous drives"
                               " (IEEE 1800-2023 14.16)");
            }
            iterateChildren(nodep);
            return;
        }
        if (m_inAssign && !m_inSynchDrive) {
            nodep->v3error("Cycle delays not allowed as intra-assignment delays"
                           " (IEEE 1800-2023 14.11)");
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }
        if (nodep->stmtsp()) nodep->addNextHere(nodep->stmtsp()->unlinkFrBackWithNext());
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* valuep = V3Const::constifyEdit(nodep->lhsp()->unlinkFrBack());
        const AstConst* const constp = VN_CAST(valuep, Const);
        if (!constp && m_pexprp) {
            // V3AssertNfa handles non-const delays in sequences before this pass and
            // replaces the property; this branch should never be reached.
            nodep->v3fatalSrc("Non-constant cycle delay in assertion: "
                              "should have been caught by V3AssertNfa");
        } else if (constp && constp->isZero()) {
            VL_DO_DANGLING(pushDeletep(valuep), valuep);
            if (m_inSynchDrive) {
                // ##0 has no effect in synchronous drives (IEEE 1800-2023 14.11)
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            if (m_pexprp) {
                // ##0 in sequence context = zero delay = same clock tick
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            // Procedural ##0: synchronize with default clocking event (IEEE 1800-2023 14.11)
            if (!m_defaultClockingp) {
                nodep->v3error("Usage of cycle delays requires default clocking"
                               " (IEEE 1800-2023 14.11)");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            nodep->replaceWith(newCycleDelayZerop(flp));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        AstSenTree* sentreep = nullptr;
        if (!m_drives.empty()) {
            if (m_inConcatAssign) {
                // Also the clockvars may be of different clocking blocks
                nodep->v3error("Cycle delays cannot be used in synchronous drives to a"
                               " concatenation (IEEE 1800-2023 14.16)");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                VL_DO_DANGLING(pushDeletep(valuep), valuep);
                return;
            }
            // Count the cycles of the driven clockvar's clocking block (IEEE 1800-2023 14.16)
            sentreep = newDriveSentreep(nodep, m_drives.front());
            if (!sentreep) {
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                VL_DO_DANGLING(pushDeletep(valuep), valuep);
                return;
            }
        } else if (!m_defaultClockingp) {
            if (!m_pexprp) {
                nodep->v3error("Usage of cycle delays requires default clocking"
                               " (IEEE 1800-2023 14.11)");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                VL_DO_DANGLING(pushDeletep(valuep), valuep);
                return;
            }
            sentreep = new AstSenTree{flp, m_senip->cloneTree(true)};
        } else {
            sentreep = m_defaultClockingp->sentreep()->cloneTree(false);
        }
        AstEventControl* const controlp
            = new AstEventControl{nodep->fileline(), sentreep, nullptr};
        // A non-constant delay is counted at runtime. The count is integral of 64 bits, as
        // V3Width makes delays, or real, which is rounded (IEEE 1800-2023 6.12.1)
        AstNodeDType* const cntDTypep = nodep->findBasicDType(VBasicDTypeKwd::UINT32);
        if (valuep->isDouble()) {
            valuep = new AstRToIRoundS{flp, valuep};
            valuep->dtypep(cntDTypep);
        } else {
            valuep = new AstSel{flp, valuep, 0, cntDTypep->width()};
        }
        if (m_inSynchDrive) {
            // The intra-assignment timing control waits for the cycles, which V3Timing counts.
            // If the count is zero, it waits for none, like with a constant '##0'
            // (IEEE 1800-2023 14.11)
            controlp->countp(valuep);
            nodep->replaceWith(controlp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        const std::string delayName = m_cycleDlyNames.get(nodep);
        AstNodeExpr* throughoutp
            = nodep->throughoutp() ? nodep->throughoutp()->unlinkFrBack() : nullptr;

        AstVar* const cntVarp
            = new AstVar{flp, VVarType::BLOCKTEMP, delayName + "__counter", cntDTypep};
        cntVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        AstBegin* const beginp = new AstBegin{flp, delayName + "__block", nullptr, true};
        beginp->addDeclsp(cntVarp);
        beginp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, cntVarp, VAccess::WRITE}, valuep});
        // If the count is zero, a procedural delay waits like a procedural '##0'
        // (IEEE 1800-2023 14.11)
        if (!constp) {
            beginp->addStmtsp(new AstIf{
                flp,
                new AstEq{flp, new AstVarRef{flp, cntVarp, VAccess::READ}, new AstConst{flp, 0}},
                newCycleDelayZerop(flp)});
        }

        // Throughout: create flag tracking whether condition held every tick
        AstVar* throughoutOkp = nullptr;
        if (throughoutp) {
            throughoutOkp = new AstVar{flp, VVarType::BLOCKTEMP, delayName + "__throughoutOk",
                                       nodep->findBasicDType(VBasicDTypeKwd::LOGIC_IMPLICIT)};
            throughoutOkp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            beginp->addDeclsp(throughoutOkp);
            beginp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, throughoutOkp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitTrue{}}});
            // Check condition at tick 0 (sequence start, before entering loop)
            beginp->addStmtsp(
                new AstIf{flp, new AstLogNot{flp, throughoutp->cloneTreePure(false)},
                          new AstAssign{flp, new AstVarRef{flp, throughoutOkp, VAccess::WRITE},
                                        new AstConst{flp, AstConst::BitFalse{}}}});
        }

        {
            AstLoop* const loopp = new AstLoop{flp};
            // When throughout is present, exit loop early if condition fails
            AstNodeExpr* loopCondp
                = new AstGt{flp, new AstVarRef{flp, cntVarp, VAccess::READ}, new AstConst{flp, 0}};
            if (throughoutOkp) {
                loopCondp = new AstLogAnd{flp, loopCondp,
                                          new AstVarRef{flp, throughoutOkp, VAccess::READ}};
            }
            loopp->addStmtsp(new AstLoopTest{flp, loopp, loopCondp});
            loopp->addStmtsp(controlp);
            loopp->addStmtsp(
                new AstAssign{flp, new AstVarRef{flp, cntVarp, VAccess::WRITE},
                              new AstSub{flp, new AstVarRef{flp, cntVarp, VAccess::READ},
                                         new AstConst{flp, 1}}});
            // Check throughout condition at each tick during delay (IEEE 1800-2023 16.9.9)
            if (throughoutp) {
                loopp->addStmtsp(
                    new AstIf{flp, new AstLogNot{flp, throughoutp},
                              new AstAssign{flp, new AstVarRef{flp, throughoutOkp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitFalse{}}}});
            }
            beginp->addStmtsp(loopp);
        }
        // Compose wrappers on remaining sequence: throughout gate (inner), disable iff (outer)
        AstNodeStmt* remainp
            = nodep->nextp() ? VN_AS(nodep->nextp(), NodeStmt)->unlinkFrBackWithNext() : nullptr;
        if (throughoutOkp) {
            // If condition failed during delay, fail assertion
            remainp = new AstIf{flp, new AstVarRef{flp, throughoutOkp, VAccess::READ}, remainp,
                                new AstPExprClause{flp, /*pass=*/false}};
        }
        if (m_disableSeqIfp && remainp) remainp = newDisableGatep(remainp);
        if (remainp) {
            if (throughoutOkp) {
                // throughoutOkp is declared in beginp scope -- check must be inside it
                beginp->addStmtsp(remainp);
            } else {
                nodep->addNextHere(remainp);
            }
        }
        nodep->replaceWith(beginp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    // The statements, run only if the disable condition has not held since the procedural
    // expression started
    AstNodeStmt* newDisableGatep(AstNodeStmt* stmtsp) {
        UASSERT_OBJ(m_disableSeqIfp, stmtsp, "No disable condition to gate by");
        AstIf* const ifp = m_disableSeqIfp->cloneTree(false);
        ifp->addThensp(stmtsp);
        return ifp;
    }
    void visit(AstPExprClause* nodep) override {
        if (!nodep->user1() || !m_disableSeqIfp) return;
        nodep->user1(false);
        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        relinker.relink(newDisableGatep(nodep));
    }
    void visit(AstSenTree* nodep) override {
        const AstSampled* sampledp;
        if (nodep->exists([&sampledp](const AstSampled* const sp) {
                sampledp = sp;
                return true;
            })) {
            sampledp->v3warn(E_UNSUPPORTED, "Unsupported: $sampled inside sensitivity list");
        }
        // Clockvar references in event expressions need resolving without lowering sampled values.
        nodep->foreach([this](AstNode* const np) {
            if (AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                visit(refp);
            } else if (AstMemberRef* const refp = VN_CAST(np, MemberRef)) {
                visit(refp);
            }
        });
        lowerClockedSenFunctions(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        UINFO(8, " -varref:  " << nodep);
        UINFO(8, " -varref-var-back:  " << nodep->varp()->backp());
        UINFO(8, " -varref-var-user1:  " << nodep->varp()->user1p());
        if (AstClockingItem* const itemp = clockingItemOf(nodep->varp())) {
            if (nodep->user1()) return;

            // ensure linking still works, this has to be done only once
            if (AstVarXRef* xrefp = VN_CAST(nodep, VarXRef)) {
                UINFO(8, " -clockvarxref-in:  " << xrefp);
                string dotted = xrefp->dotted();
                const size_t dotPos = dotted.rfind('.');
                dotted.erase(dotPos, string::npos);
                xrefp->dotted(dotted);
                // Finalize before any clone: the declaration is renamed only after its lift.
                const AstVar* const varp = nodep->varp();
                xrefp->name(itemp->user1p() ? varp->name()
                                            : clockvarName(clockingOf(itemp), varp->name()));
                UINFO(8, " -clockvarxref-out: " << xrefp);
            }

            if (nodep->access().isReadOrRW() && itemp->direction() == VDirection::OUTPUT) {
                nodep->v3error("Cannot read from output clockvar (IEEE 1800-2023 14.3)");
            }
            if (m_inSampled && itemp->direction() == VDirection::INPUT) {
                // A non-constant skew is reported with the clocking item
                const AstConst* const skewp
                    = VN_CAST(V3Const::constifyEdit(itemp->skewp()), Const);
                if (skewp && !skewp->num().is1Step()) {
                    nodep->v3error("Cannot sample input clockvar with a skew other than #1step"
                                   " (IEEE 1800-2023 16.5.1).");
                }
            }
            if (nodep->access().isWriteOrRW()) {
                if (itemp->direction() == VDirection::OUTPUT) {
                    if (!m_inAssignDlyLhs) {
                        nodep->v3error("Only non-blocking assignments can write "
                                       "to clockvars (IEEE 1800-2023 14.16)");
                    }
                    if (m_inAssign) {
                        m_inSynchDrive = true;
                        m_drives.push_back({itemp, nodep, m_lhsSelp ? m_lhsSelp : nodep});
                    }
                } else if (itemp->direction() == VDirection::INPUT) {
                    nodep->v3error("Cannot write to input clockvar (IEEE 1800-2023 14.3)");
                }
            }
            nodep->user1(true);
        }
    }
    void visit(AstMemberRef* nodep) override {
        if (AstClockingItem* const itemp = clockingItemOf(nodep->varp())) {
            if (nodep->access().isReadOrRW() && itemp->direction() == VDirection::OUTPUT) {
                nodep->v3error("Cannot read from output clockvar (IEEE 1800-2023 14.3)");
            }
            if (nodep->access().isWriteOrRW()) {
                if (itemp->direction() == VDirection::OUTPUT) {
                    if (!m_inAssignDlyLhs) {
                        nodep->v3error("Only non-blocking assignments can write "
                                       "to clockvars (IEEE 1800-2023 14.16)");
                    }
                    if (m_inAssign) {
                        m_inSynchDrive = true;
                        m_drives.push_back({itemp, nodep, m_lhsSelp ? m_lhsSelp : nodep});
                    }
                } else if (itemp->direction() == VDirection::INPUT) {
                    nodep->v3error("Cannot write to input clockvar (IEEE 1800-2023 14.3)");
                }
            }
        }
    }
    // Selection of a part of an AssignDly's LHS: note the outermost one for the clockvar below
    void visitLhsSel(AstNodeExpr* nodep, AstNodeExpr* fromp, AstNodeExpr* indexp) {
        if (!m_inAssignDlyLhs) {
            iterateChildren(nodep);
            return;
        }
        {
            VL_RESTORER(m_lhsSelp);
            if (!m_lhsSelp) m_lhsSelp = nodep;
            iterateAndNextNull(fromp);
        }
        VL_RESTORER(m_lhsSelp);
        m_lhsSelp = nullptr;
        iterateAndNextNull(indexp);
    }
    void visit(AstSel* nodep) override { visitLhsSel(nodep, nodep->fromp(), nodep->lsbp()); }
    void visit(AstArraySel* nodep) override { visitLhsSel(nodep, nodep->fromp(), nodep->bitp()); }
    void visit(AstNodeAssign* nodep) override {
        if (nodep->user1()) return;
        VL_RESTORER(m_inAssign);
        VL_RESTORER(m_inSynchDrive);
        VL_RESTORER(m_inConcatAssign);
        VL_RESTORER_CLEAR(m_drives);
        m_inAssign = true;
        m_inSynchDrive = false;
        {
            // The braces of a concatenation are a replication, by one
            const AstNodeExpr* lhsp = nodep->lhsp();
            if (const AstReplicate* const repp = VN_CAST(lhsp, Replicate)) lhsp = repp->srcp();
            m_inConcatAssign = VN_IS(lhsp, Concat);
        }
        {
            VL_RESTORER(m_inAssignDlyLhs);
            VL_RESTORER(m_lhsSelp);
            m_inAssignDlyLhs = VN_IS(nodep, AssignDly);
            m_lhsSelp = nullptr;
            iterate(nodep->lhsp());
        }
        iterate(nodep->rhsp());
        if (AstNode* const controlp = nodep->timingControlp()) {
            // Only an intra-assignment event control, not e.g. the clock of a sampled value
            // function in the RHS
            if (m_inSynchDrive && VN_IS(controlp, SenTree)) {
                controlp->v3error("Event controls cannot be used in "
                                  "synchronous drives (IEEE 1800-2023 14.16)");
            }
            iterate(controlp);
        }
        // A drive without a cycle delay, also after removing '##0', updates the clockvar now
        if (m_inSynchDrive && !nodep->timingControlp()) {
            AstAssign* const assignp = new AstAssign{
                nodep->fileline(), nodep->lhsp()->unlinkFrBack(), nodep->rhsp()->unlinkFrBack()};
            assignp->user1(true);
            nodep->replaceWith(assignp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            nodep = assignp;
        }
        // Record each clockvar of the LHS as driven, e.g. in a concatenation which other
        // simulators accept, although IEEE 1800-2023 14.16 does not allow it. A packed clockvar,
        // or a packed element of an unpacked one, sets its driven bits in the same assignment,
        // so after a cycle delay they are the bits selected when the drive was issued:
        // {clockvar[sel], driven[sel]} = {v, '1}. An unpacked array, and other clockvars, cannot
        // be concatenated, and set their driven bits or flag when the drive takes effect.
        AstNodeStmt* setsp = nullptr;
        AstBegin* indexBlockp = nullptr;  // Evaluates impure selection indices before the drive
        for (const SynchDrive& drive : m_drives) {
            FileLine* const flp = nodep->fileline();
            if (!drivesBits(drive.itemp)) {
                setsp = AstNode::addNext(setsp, newDrivenSetp(flp, drive));
                continue;
            }
            AstNodeExpr* const newRefp
                = newDriveRefp(flp, drive, getCreateDrivenVarp(drive.itemp), VAccess::WRITE);
            AstNodeExpr* bitsp = newRefp;
            if (drive.targetp != drive.refp) {
                // The selection is evaluated again for the driven bits, so an impure index is
                // evaluated once into a temporary
                for (AstNodeExpr* selp = drive.targetp; selp != drive.refp;) {
                    AstSel* const bitSelp = VN_CAST(selp, Sel);
                    AstArraySel* const arraySelp = VN_CAST(selp, ArraySel);
                    if (!bitSelp && !arraySelp) break;
                    AstNodeExpr* const indexp = bitSelp ? bitSelp->lsbp() : arraySelp->bitp();
                    selp = bitSelp ? bitSelp->fromp() : arraySelp->fromp();
                    if (indexp->isPure()) continue;
                    if (!indexBlockp) {
                        indexBlockp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
                    }
                    AstVar* const indexVarp = new AstVar{flp, VVarType::BLOCKTEMP,
                                                         m_indexNames.get(""), indexp->dtypep()};
                    indexVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                    indexBlockp->addDeclsp(indexVarp);
                    AstVarRef* const readp = new AstVarRef{flp, indexVarp, VAccess::READ};
                    if (bitSelp) {
                        bitSelp->lsbp()->replaceWith(readp);
                    } else {
                        arraySelp->bitp()->replaceWith(readp);
                    }
                    indexBlockp->addStmtsp(
                        new AstAssign{flp, new AstVarRef{flp, indexVarp, VAccess::WRITE}, indexp});
                }
                bitsp = drive.targetp->cloneTreePure(false);
                AstNode* const clonedRefp = drive.refp->clonep();
                clonedRefp->replaceWith(newRefp);
                VL_DO_DANGLING(pushDeletep(clonedRefp), clonedRefp);
            }
            if (!bitsp->dtypep()->skipRefp()->isIntegralOrPacked()) {
                // An unpacked array, whole or a part of it, cannot be concatenated: all its bits
                // are set when the drive takes effect
                forEachPacked(bitsp->dtypep(), [&](const SelectFunc& selectp) {
                    AstNodeExpr* const lhsp = selectp(bitsp->cloneTreePure(false));
                    AstConst* const onesp = new AstConst{flp, AstConst::DTyped{}, lhsp->dtypep()};
                    onesp->num().setAllBits1();
                    AstAssign* const setp = new AstAssign{flp, lhsp, onesp};
                    setp->user1(true);
                    setsp = AstNode::addNext(setsp, setp);
                });
                VL_DO_DANGLING(pushDeletep(bitsp), bitsp);
                continue;
            }
            AstConst* const onesp = new AstConst{flp, AstConst::DTyped{}, bitsp->dtypep()};
            onesp->num().setAllBits1();
            nodep->lhsp(new AstConcat{flp, nodep->lhsp()->unlinkFrBack(), bitsp});
            nodep->rhsp(new AstConcat{flp, nodep->rhsp()->unlinkFrBack(), onesp});
        }
        if (indexBlockp) {
            // Not processed again when visiting the block
            nodep->user1(true);
            nodep->replaceWith(indexBlockp);
            indexBlockp->addStmtsp(nodep);
        }
        if (!setsp) return;
        if (AstEventControl* const controlp = VN_CAST(nodep->timingControlp(), EventControl)) {
            controlp->addStmtsp(setsp);
        } else {
            nodep->addNextHere(setsp);
        }
    }
    void visit(AstAlways* nodep) override {
        VL_RESTORER(m_seniInferredp);
        VL_RESTORER(m_alwaysBlockerp);
        VL_RESTORER(m_alwaysWarned);
        iterateAndNextNull(nodep->sentreep());
        m_seniInferredp = V3AssertCommon::inferredClock(nodep);
        m_seniAlwaysp = m_seniInferredp;
        // Without an inferred clock, an only event expression is still the clock
        AstSenItem* const sensesp = nodep->sentreep() ? nodep->sentreep()->sensesp() : nullptr;
        if (!m_seniAlwaysp && sensesp && !sensesp->nextp()) m_seniAlwaysp = sensesp;
        m_alwaysBlockerp
            = m_seniAlwaysp ? V3AssertCommon::inferenceBlockerp(nodep, m_taskBlocks) : nullptr;
        m_alwaysWarned = false;
        iterateAndNextNull(nodep->stmtsp());
        m_seniAlwaysp = nullptr;
        // Except for its event control, the expressions of an always_ff in a checker are
        // sampled, also in its immediate and deferred assertions (IEEE 1800-2023 17.5)
        const AstModule* const modp = VN_CAST(m_modp, Module);
        if (modp && modp->isChecker() && nodep->keyword() == VAlwaysKwd::ALWAYS_FF) {
            for (AstNodeVarRef* const refp : AssertPreCheckerReadsVisitor::reads(nodep)) {
                VNRelinker relinker;
                refp->unlinkFrBack(&relinker);
                relinker.relink(new AstSampled{refp->fileline(), refp, refp->dtypep(), true});
            }
        }
    }

    void visit(AstNodeCoverOrAssert* nodep) override {
        if (nodep->sentreep()) return;  // Already processed

        VL_RESTORER(m_senip);
        VL_RESTORER(m_disablep);
        m_senip = nullptr;
        m_disablep = nullptr;

        // Find Clocking's buried under nodep->exprsp
        iterateChildren(nodep);
        if (!nodep->immediate()) {
            nodep->sentreep(newSenTree(nodep, nullptr, nodep));
            // An empty SenTree only follows the no-clock error.
            if (!nodep->sentreep()->sensesp()) {
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            }
        }
    }
    void visit(AstFalling* nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        checkSamplingFuncDType(nodep, nodep->exprp());
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        if (exprp->width() > 1) exprp = new AstSel{fl, exprp, 0, 1};
        AstNodeExpr* const futurep = new AstFuture{fl, exprp, newSenTree(nodep)};
        futurep->dtypeFrom(exprp);
        exprp = new AstAnd{fl, exprp->cloneTreePure(false), new AstNot{fl, futurep}};
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstFell* const nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        lowerFell(nodep, true);
    }
    void visit(AstFuture* nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        checkSamplingFuncDType(nodep, nodep->exprp(), /* allowUnpacked */ true);
        AstSenTree* const sentreep = nodep->sentreep();
        if (sentreep) VL_DO_DANGLING(pushDeletep(sentreep->unlinkFrBack()), sentreep);
        nodep->sentreep(newSenTree(nodep));
    }
    void visit(AstPast* nodep) override {
        checkSamplingFuncDType(nodep, nodep->exprp(), /* allowUnpacked */ true);
        {
            VL_RESTORER(m_inSampled);
            m_inSampled = true;
            iterateAndNextNull(nodep->exprp());
        }
        if (!nodep->sentreep()) nodep->sentreep(newSenTree(nodep));
    }
    // V3AssertNfa lowers the forms below, but leaves a property with a nonconsecutive
    // repetition to this pass, which has no lowering for them. Report them there, and leave
    // other properties V3AssertNfa did not lower to the errors that made it decline them.
    bool replaceUnsupportedSeq(AstNode* nodep, const string& what) {
        if (!m_hasNonConsRep) return false;
        nodep->v3warn(E_UNSUPPORTED,
                      "Unsupported: " << what << " in a property with nonconsecutive repetition");
        nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // Whether an expression takes more than one cycle, including a repetition lowered into a
    // procedural expression
    static bool isMultiCycle(const AstNode* const nodep) {
        return nodep->exists(
            [](const AstNodeExpr* const np) { return VN_IS(np, PExpr) || np->isMultiCycleSva(); });
    }
    // Whether an operand of 'and' or 'or' is a property rather than a sequence (IEEE 1800-2023
    // 16.12)
    static bool isProperty(const AstNode* const nodep) {
        return nodep->exists([](const AstNodeExpr* const np) {
            return VN_IS(np, Implication) || VN_IS(np, Until) || VN_IS(np, PropAlways)
                   || VN_IS(np, Eventually) || VN_IS(np, AbortOn);
        });
    }
    void visit(AstSAnd* nodep) override {
        const char* const whatp = nodep->propertyControl() ? "property 'if' or 'case'"
                                  : isProperty(nodep->lhsp()) || isProperty(nodep->rhsp())
                                      ? "property 'and'"
                                      : "sequence 'and'";
        if (!replaceUnsupportedSeq(nodep, whatp)) iterateChildren(nodep);
    }
    void visit(AstSIntersect* nodep) override {
        if (!replaceUnsupportedSeq(nodep, "'intersect'")) iterateChildren(nodep);
    }
    void visit(AstSOr* nodep) override {
        const char* const whatp = isProperty(nodep->lhsp()) || isProperty(nodep->rhsp())
                                      ? "property 'or'"
                                      : "sequence 'or'";
        if (!replaceUnsupportedSeq(nodep, whatp)) iterateChildren(nodep);
    }
    void visit(AstSThroughout* nodep) override {
        if (!replaceUnsupportedSeq(nodep, "'throughout'")) iterateChildren(nodep);
    }
    void visit(AstSWithin* nodep) override {
        if (!replaceUnsupportedSeq(nodep, "'within'")) iterateChildren(nodep);
    }
    void visit(AstSExpr* nodep) override {
        if (!replaceUnsupportedSeq(nodep, "cycle delay")) iterateChildren(nodep);
    }
    void visit(AstSConsRep* nodep) override {
        // IEEE 1800-2023 16.9.2 -- Lower standalone exact [*N] (N >= 2) via saturating counter.
        // Range/unbounded forms and SExpr-contained forms are lowered by V3AssertNfa.
        iterateChildren(nodep);
        if (nodep->unbounded() || nodep->maxCountp()) {
            replaceUnsupportedSeq(nodep, "ranged consecutive repetition");
            return;
        }
        const AstConst* const constp = VN_CAST(nodep->countp(), Const);
        if (VL_UNLIKELY(!constp || constp->toSInt() < 1)) {
            nodep->v3fatalSrc("Consecutive repetition count must be a positive constant"
                              " (should have been caught by V3Width)");
            return;
        }
        const int n = constp->toSInt();
        // The counter below clones the operand, and checks it in a single cycle
        if (n > 1 && isMultiCycle(nodep->exprp())
            && replaceUnsupportedSeq(nodep, "consecutive repetition of a multi-cycle sequence")) {
            return;
        }
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const exprp = nodep->exprp()->unlinkFrBack();
        if (n == 1) {
            nodep->replaceWith(exprp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        // Saturating counter: if (expr) cnt <= min(cnt+1, N); else cnt <= 0;
        AstVar* const cntVarp = new AstVar{flp, VVarType::MODULETEMP, m_consRepNames.get(""),
                                           nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
        cntVarp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(cntVarp);
        AstNodeExpr* const exprClonep = exprp->cloneTreePure(false);
        AstNodeExpr* const saturatingIncrp = new AstCond{
            flp,
            new AstLt{flp, new AstVarRef{flp, cntVarp, VAccess::READ},
                      new AstConst{flp, static_cast<uint32_t>(n)}},
            new AstAdd{flp, new AstVarRef{flp, cntVarp, VAccess::READ}, new AstConst{flp, 1u}},
            new AstConst{flp, static_cast<uint32_t>(n)}};
        AstAssignDly* const incrAssignp
            = new AstAssignDly{flp, new AstVarRef{flp, cntVarp, VAccess::WRITE}, saturatingIncrp};
        AstAssignDly* const resetAssignp = new AstAssignDly{
            flp, new AstVarRef{flp, cntVarp, VAccess::WRITE}, new AstConst{flp, 0u}};
        AstIf* const ifp = new AstIf{flp, exprClonep, incrAssignp, resetAssignp};
        AstSenTree* const senTreep = newSenTree(nodep);
        AstAlways* const alwaysp = new AstAlways{flp, VAlwaysKwd::ALWAYS, senTreep, ifp};
        cntVarp->addNextHere(alwaysp);
        // Match: cnt >= N-1 (previous cycles via NBA) && expr (current cycle)
        AstNodeExpr* const cntCheckp = new AstGte{flp, new AstVarRef{flp, cntVarp, VAccess::READ},
                                                  new AstConst{flp, static_cast<uint32_t>(n - 1)}};
        cntCheckp->dtypeSetBit();
        AstNodeExpr* const matchp = new AstAnd{flp, cntCheckp, exprp};
        matchp->dtypeSetBit();
        nodep->replaceWith(matchp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstRising* nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        checkSamplingFuncDType(nodep, nodep->exprp());
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        if (exprp->width() > 1) exprp = new AstSel{fl, exprp, 0, 1};
        AstNodeExpr* const futurep = new AstFuture{fl, exprp, newSenTree(nodep)};
        futurep->dtypeFrom(exprp);
        exprp = new AstAnd{fl, new AstNot{fl, exprp->cloneTreePure(false)}, futurep};
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstRose* const nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        lowerRose(nodep, true);
    }
    static AstAssocArrayDType* getProcessAssocArrayType(FileLine* const flp) {
        // Type of __VassertsActive___x[std::process]
        AstNodeDType* valp
            = v3Global.rootp()->typeTablep()->findBasicDType(flp, VBasicDTypeKwd::BIT);
        AstClassRefDType* keyp
            = new AstClassRefDType{flp, v3Global.rootp()->stdPackageProcessp(), nullptr};
        keyp->classOrPackagep(v3Global.rootp()->stdPackageProcessp());
        v3Global.rootp()->typeTablep()->addTypesp(keyp);
        AstAssocArrayDType* const typep = new AstAssocArrayDType{flp, valp, keyp};
        typep->dtypep(typep);
        v3Global.rootp()->typeTablep()->addTypesp(typep);
        return typep;
    }
    static AstStmtExpr* getProcessAssocArrayDelete(AstVarRef* const refp) {
        // Constructs refp.delete(std::process::self()) statement
        FileLine* const flp = refp->fileline();
        AstCMethodHard* const deletep = new AstCMethodHard{
            flp, refp, VCMethod::ASSOC_ERASE, v3Global.rootp()->stdPackageProcessSelfp(flp)};
        deletep->dtypep(refp->findVoidDType());
        return new AstStmtExpr{flp, deletep};
    }
    static AstStmtExpr* getProcessAssocArrayClear(AstVarRef* const refp) {
        // Constructs refp.delete() statement
        FileLine* const flp = refp->fileline();
        AstCMethodHard* const clearp = new AstCMethodHard{flp, refp, VCMethod::ASSOC_CLEAR};
        clearp->dtypep(refp->findVoidDType());
        return new AstStmtExpr{flp, clearp};
    }
    static AstNodeExpr* getProcessAssocArraySize(AstVarRef* const refp) {
        // Constructs refp.size() statement
        AstCMethodHard* const sizep
            = new AstCMethodHard{refp->fileline(), refp, VCMethod::ASSOC_SIZE};
        sizep->dtypep(refp->findBasicDType(VBasicDTypeKwd::UINT32));
        return sizep;
    }
    // Whether the statements stmtsp run anything, as more than empty blocks
    static bool runsStatements(const AstNode* stmtsp) {
        for (const AstNode* np = stmtsp; np; np = np->nextp()) {
            if (np->exists([](const AstNode* subp) { return !VN_IS(subp, Begin); })) return true;
        }
        return false;
    }
    // Whether nodep folds to constant true
    static bool foldsTrue(AstNodeExpr* nodep) {
        AstNodeExpr* const foldedp = V3Const::constifyEdit(nodep->cloneTreePure(false));
        const AstConst* const constp = VN_CAST(foldedp, Const);
        const bool isTrue = constp && constp->num().isNeqZero();
        VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
        return isTrue;
    }
    // Find, of the outermost expression around nodep, the s_eventually not as the property whose
    // outcome it depends on: those whose opaque variable is left once it is constant folded with
    // one for each of them, as V3Const folds the processes lowered from them, once for each
    // expression.
    void findLiveEventuallys(AstEventually* const nodep) {
        AstNodeExpr* topp = nodep;
        while (AstNodeExpr* const abovep = VN_CAST(topp->abovep(), NodeExpr)) topp = abovep;
        // Those in the expression, other than inside another, and those inside one, by it
        std::vector<AstEventually*> leafps;
        std::unordered_map<const AstEventually*, const AstEventually*> outerOf;
        topp->foreach([&](AstEventually* eventuallyp) {
            if (m_rootEventuallyps.count(eventuallyp) || outerOf.count(eventuallyp)) return;
            leafps.push_back(eventuallyp);
            // Of nodep, its operand is in the process lowered from it
            if (AstNodeExpr* const exprp = eventuallyp->exprp()) {
                exprp->foreach(
                    [&](const AstEventually* innerp) { outerOf.emplace(innerp, eventuallyp); });
            }
        });
        for (AstEventually* const leafp : leafps) m_seenEventuallyps.insert(leafp);
        for (const auto& pair : outerOf) m_seenEventuallyps.insert(pair.first);
        // A concurrent property is under the $sampled visit(AstPropSpec) put above it
        UASSERT_OBJ(topp != nodep, nodep, "s_eventually not as the property outside one");
        AstNodeExpr* const clonep = topp->cloneTreePure(false);
        std::unordered_map<const AstVar*, const AstEventually*> leafOf;
        std::vector<AstVar*> varps;
        for (AstEventually* const leafp : leafps) {
            FileLine* const flp = leafp->fileline();
            // Each of its own name, as V3Const takes references to variables of one name as the
            // same, so would fold two of them, as in an 'iff', as if of one s_eventually.
            AstVar* const varp
                = new AstVar{flp, VVarType::MODULETEMP,
                             "__VeventuallyLeaf" + cvtToStr(varps.size()), leafp->dtypep()};
            varps.push_back(varp);
            leafOf.emplace(varp, leafp);
            AstNode* const copyp = leafp->clonep();
            copyp->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
            VL_DO_DANGLING(copyp->deleteTree(), copyp);
        }
        AstNodeExpr* const foldedp = V3Const::constifyEdit(clonep);
        foldedp->foreach([&](const AstVarRef* refp) {
            const auto it = leafOf.find(refp->varp());
            if (it != leafOf.end()) m_liveEventuallyps.insert(it->second);
        });
        VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
        for (AstVar* const varp : varps) VL_DO_DANGLING(varp->deleteTree(), varp);
    }
    // With a disable iff, a count of the times its condition turned true, which cancels the
    // attempts started before (IEEE 1800-2023 16.12.1): cancelp, if any, then runs, and an
    // attempt stops once the count differs from the one it started with. A $sampled in the
    // condition is reported as unsupported.
    AstVar* newDisableCountp(FileLine* flp, AstNodeStmt* cancelp) {
        if (!m_disablep || m_disablep->exists([](const AstSampled*) { return true; })) {
            if (cancelp) VL_DO_DANGLING(cancelp->deleteTree(), cancelp);
            return nullptr;
        }
        AstVar* const countp = new AstVar{flp, VVarType::MODULETEMP, m_disableCntNames.get(""),
                                          m_modp->findBasicDType(VBasicDTypeKwd::UINT32)};
        countp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(countp);
        AstNodeStmt* const stmtsp = new AstAssign{
            flp, new AstVarRef{flp, countp, VAccess::WRITE},
            new AstAdd{flp, new AstVarRef{flp, countp, VAccess::READ}, new AstConst{flp, 1}}};
        if (cancelp) stmtsp->addNext(cancelp);
        countp->addNextHere(
            new AstAlways{flp, VAlwaysKwd::ALWAYS,
                          new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_POSEDGE,
                                                             m_disablep->cloneTreePure(false)}},
                          stmtsp});
        return countp;
    }
    // The count an attempt starts with, and whether it is still the count
    static AstVar* newStartCountp(FileLine* flp, AstBegin* bodyp, AstVar* countp) {
        AstVar* const startp
            = new AstVar{flp, VVarType::BLOCKTEMP, "__VstartCnt", countp->dtypep()};
        startp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        bodyp->addDeclsp(startp);
        bodyp->prependStmtsp(new AstAssign{flp, new AstVarRef{flp, startp, VAccess::WRITE},
                                           new AstVarRef{flp, countp, VAccess::READ}});
        return startp;
    }
    static AstNodeExpr* newNotCancelledp(FileLine* flp, AstVar* startp, AstVar* countp) {
        return new AstEq{flp, new AstVarRef{flp, startp, VAccess::READ},
                         new AstVarRef{flp, countp, VAccess::READ}};
    }

    void visit(AstEventually* nodep) override {
        if (v3Global.opt.timing().isSetFalse() || !v3Global.opt.timing().isSetTrue()) {
            nodep->v3warn(E_NOTIMING, nodep->verilogKwd() << " requires --timing");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        const bool root = m_rootEventuallyps.count(nodep);
        if (nodep->exprp()->isMultiCycleSva()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: property/sequence operator inside "
                                             << nodep->verilogKwd());
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitTrue{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        UASSERT_OBJ(!nodep->loBoundp(), nodep,
                    "Ranged eventually should be removed by V3AssertNfa");
        // Tracking of active attempts uses std::process
        if (!v3Global.rootp()->stdPackageProcessp()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: " << nodep->verilogKwd()
                                                         << " without the std package (--no-std)");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }

        AstSenTree* const sentreep = newSenTree(nodep);
        if (!sentreep->sensesp()) {
            VL_DO_DANGLING(pushDeletep(sentreep), sentreep);
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        // Its process reports the outcome of the property, so elsewhere its outcome would be an
        // operand of an expression: unless the expression does not depend on it, or the cover
        // holding it is removed, see V3Assert, where it is removed as the expression folded
        // would remove its process, before its operand is lowered
        if (!root) {
            if (!m_seenEventuallyps.count(nodep)) findLiveEventuallys(nodep);
            // Or as V3AssertNfa found, or as each attempt is disabled (IEEE 1800-2023 16.12.1)
            if (m_droppedCover || nodep->unused() || !m_liveEventuallyps.count(nodep)
                || (m_disablep && m_disablep->isPure() && foldsTrue(m_disablep))) {
                VL_DO_DANGLING(pushDeletep(sentreep), sentreep);
                nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                return;
            }
        }

        FileLine* const flp = nodep->fileline();

        // Track active assertions
        AstVar* const activep = new AstVar{flp, VVarType::MODULETEMP, m_activeNames.get(""),
                                           getProcessAssocArrayType(flp)};
        activep->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(activep);

        // Assertion condition check
        AstLoop* const loopp = new AstLoop{flp};
        AstSampled* const condp
            = new AstSampled{flp, nodep->exprp()->unlinkFrBack(), nullptr, true};
        loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLogNot{flp, condp}});
        loopp->addStmtsp(new AstEventControl{flp, sentreep, nullptr});

        // Add assertion to the active set
        AstAssocSel* const selp = new AstAssocSel{flp, new AstVarRef{flp, activep, VAccess::WRITE},
                                                  v3Global.rootp()->stdPackageProcessSelfp(flp)};
        AstAssign* const incrementp = new AstAssign{flp, selp, new AstConst{flp, 1}};
        AstPExprClause* const clausep = new AstPExprClause{flp};
        AstStmtExpr* const deletep
            = getProcessAssocArrayDelete(new AstVarRef{flp, activep, VAccess::WRITE});

        // Main assertion block
        AstBegin* const bodyp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
        bodyp->addStmtsp(incrementp);
        bodyp->addStmtsp(loopp);
        // A disable iff cancels the attempts started before it, also at end of simulation
        if (AstVar* const countp = newDisableCountp(
                flp, getProcessAssocArrayClear(new AstVarRef{flp, activep, VAccess::WRITE}))) {
            AstVar* const startp = newStartCountp(flp, bodyp, countp);
            AstLoopTest* const testp = VN_AS(loopp->stmtsp(), LoopTest);
            testp->condp(new AstLogAnd{flp, testp->condp()->unlinkFrBack(),
                                       newNotCancelledp(flp, startp, countp)});
            AstIf* const ifp = new AstIf{flp, newNotCancelledp(flp, startp, countp), clausep};
            ifp->addThensp(deletep);
            bodyp->addStmtsp(ifp);
        } else {
            bodyp->addStmtsp(clausep);
            bodyp->addStmtsp(deletep);
        }

        // Validate assertion condition for each active assert
        AstVar* const activeCountp = new AstVar{flp, VVarType::BLOCKTEMP, "__VassertCount",
                                                nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
        activeCountp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);

        AstAssign* const initActiveCountp
            = new AstAssign{flp, new AstVarRef{flp, activeCountp, VAccess::WRITE},
                            getProcessAssocArraySize(new AstVarRef{flp, activep, VAccess::READ})};
        AstLoop* const finalLoopp = new AstLoop{flp};
        AstIf* const finalBodypCondp
            = new AstIf{flp, condp->cloneTreePure(false), new AstPExprClause{flp},
                        new AstPExprClause{flp, false}};
        finalLoopp->addStmtsp(
            new AstLoopTest{flp, finalLoopp,
                            new AstNeq{flp, new AstVarRef{flp, activeCountp, VAccess::READ},
                                       new AstConst{flp, 0}}});
        finalLoopp->addStmtsp(finalBodypCondp);
        finalLoopp->addStmtsp(
            new AstAssign{flp, new AstVarRef{flp, activeCountp, VAccess::WRITE},
                          new AstSub{flp, new AstVarRef{flp, activeCountp, VAccess::READ},
                                     new AstConst{flp, 1}}});

        // Final assertion block
        AstBegin* const finalp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
        finalp->addDeclsp(activeCountp);
        finalp->addStmtsp(initActiveCountp);
        finalp->addStmtsp(finalLoopp);

        VL_RESTORER(m_pexprp);
        m_pexprp = new AstPExpr{flp, bodyp, finalp, nodep->dtypep()};
        VL_RESTORER(m_hasCycleDelay);
        m_hasCycleDelay = false;
        iterate(bodyp);
        iterate(finalp);

        if (m_hasCycleDelay) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: cycle delay in s_eventually");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            VL_DO_DANGLING(m_pexprp->deleteTree(), m_pexprp);
            return;
        }
        // Not as the property, and the outcome depends on it, see above
        if (!root) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: '" << nodep->verilogKwd()
                                                          << "' as an operand of this property"
                                                             " expression.");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitTrue{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            VL_DO_DANGLING(m_pexprp->deleteTree(), m_pexprp);
            return;
        }

        nodep->replaceWith(m_pexprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstStable* const nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        lowerStable(nodep, true);
    }
    void visit(AstSteady* nodep) override {
        if (nodep->user1SetOnce()) return;
        iterateSampled(nodep);
        checkSamplingFuncDType(nodep, nodep->exprp(), /* allowUnpacked */ true);
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* exprp = nodep->exprp()->unlinkFrBack();
        AstNodeExpr* const futurep = new AstFuture{fl, exprp, newSenTree(nodep)};
        futurep->dtypeFrom(exprp);
        exprp = AstEq::newTyped(fl, exprp->cloneTreePure(false), futurep);
        exprp->dtypeSetBit();
        nodep->replaceWith(exprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstSampled* nodep) override {
        iterateSampled(nodep);
        if (!nodep->internal()) {
            checkSamplingFuncDType(nodep, nodep->exprp(), /* allowUnpacked */ true);
        }
    }

    // Validate repetition count: must be a non-negative elaboration-time constant.
    // Shared by goto [->N] and nonconsecutive [=N] repetition.
    // On error, replaces nodep with BitFalse placeholder and returns nullptr.
    const AstConst* validateRepCount(AstNode* nodep, AstNodeExpr*& countp) {
        countp = V3Const::constifyEdit(countp);
        const AstConst* const constp = VN_CAST(countp, Const);
        if (!constp) {
            nodep->v3error("Repetition count is not an elaboration-time constant"
                           " (IEEE 1800-2023 16.9.2)");
            VL_DO_DANGLING(pushDeletep(countp), countp);
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalseErroring{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return nullptr;
        }
        if (constp->toSInt() < 0) {
            nodep->v3error("Repetition count must be non-negative"
                           " (IEEE 1800-2023 16.9.2)");
            VL_DO_DANGLING(pushDeletep(countp), countp);
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalseErroring{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return nullptr;
        }
        if (constp->isZero()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: zero repetition count"
                                         " (IEEE 1800-2023 16.9.2)");
            VL_DO_DANGLING(pushDeletep(countp), countp);
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return nullptr;
        }
        return constp;
    }

    // Lower goto/nonconsecutive repetition to a counter-based PExpr loop.
    // IEEE 1800-2023 16.9.2:
    //   Goto [->N]: count N occurrences, then check consequent
    //   Nonconsec [=N] = [->N] ##1 !b[*0:$]: count N, then scan trailing !b window
    // Generated structure for goto [->N]:
    //   begin
    //     automatic uint32 cnt = 0;
    //     loop { test(cnt < N); if (sampled(expr)) cnt++; if (cnt < N) @(clk); }
    //     // consequent check or pass clause
    //   end
    // Generated structure for nonconsec [=N] with implication:
    //   begin
    //     automatic uint32 cnt = 0;
    //     loop { test(cnt < N); if (sampled(expr)) cnt++; if (cnt < N) @(clk); }
    //     if (!isOverlapped) @(clk);  // |=>
    //     loop { if (!sampled(rhs)) fail; else if overlapped { @(clk); if (sampled(expr)) pass; }
    //            else if (sampled(expr)) pass; else @(clk); }
    //   end
    AstPExpr* createRepPExpr(FileLine* flp, AstNodeExpr* exprp, AstNodeExpr* countp,
                             AstNodeExpr* rhsp, bool isOverlapped, bool isNonConsec) {
        AstSenTree* const sentreep = newSenTree(exprp);

        const std::string name
            = isNonConsec ? m_nonConsRepNames.get(exprp) : m_gotoRepNames.get(exprp);
        AstVar* const cntVarp = new AstVar{flp, VVarType::BLOCKTEMP, name + "__counter",
                                           exprp->findBasicDType(VBasicDTypeKwd::UINT32)};
        cntVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);

        AstBegin* const beginp = new AstBegin{flp, name + "__block", nullptr, true};
        beginp->addDeclsp(cntVarp);
        beginp->addStmtsp(
            new AstAssign{flp, new AstVarRef{flp, cntVarp, VAccess::WRITE}, new AstConst{flp, 0}});

        // Counting loop: find N occurrences of expr (shared by goto and nonconsec)
        AstLoop* const loopp = new AstLoop{flp};
        loopp->addStmtsp(new AstLoopTest{flp, loopp,
                                         new AstLt{flp, new AstVarRef{flp, cntVarp, VAccess::READ},
                                                   countp->cloneTreePure(false)}});
        // if (expr) cnt++ -- sampled is applied to whole property expr by V3Assert
        loopp->addStmtsp(
            new AstIf{flp, exprp,
                      new AstAssign{flp, new AstVarRef{flp, cntVarp, VAccess::WRITE},
                                    new AstAdd{flp, new AstVarRef{flp, cntVarp, VAccess::READ},
                                               new AstConst{flp, 1}}}});
        loopp->addStmtsp(
            new AstIf{flp, new AstLt{flp, new AstVarRef{flp, cntVarp, VAccess::READ}, countp},
                      new AstEventControl{flp, sentreep->cloneTree(false), nullptr}});

        beginp->addStmtsp(loopp);

        if (isNonConsec && rhsp) {
            // IEEE 1800-2023 16.9.2: b[=N] matches at the N-th b and at every later tick before
            // the next b. The implication holds only if the consequent holds for each of these
            // matches (16.12.7), so fail at the first failing consequent, and pass once the next
            // b ends the matches.
            AstVar* const doneVarp
                = new AstVar{flp, VVarType::BLOCKTEMP, name + "__done", exprp->findBitDType()};
            doneVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            beginp->addDeclsp(doneVarp);
            beginp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, doneVarp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitFalse{}}});
            auto setDone = [&]() {
                return new AstAssign{flp, new AstVarRef{flp, doneVarp, VAccess::WRITE},
                                     new AstConst{flp, AstConst::BitTrue{}}};
            };
            const auto newClockWait
                = [&]() { return new AstEventControl{flp, sentreep->cloneTree(false), nullptr}; };
            // The window waits on its own, so its outcomes are gated by the disable iff when
            // the procedural expression is visited (IEEE 1800-2023 16.12)
            AstNodeStmt* const failsp = new AstPExprClause{flp, false};
            failsp->user1(true);
            failsp->addNext(setDone());
            AstNodeStmt* const passsp = new AstPExprClause{flp, true};
            passsp->user1(true);
            passsp->addNext(setDone());
            AstLoop* const windowp = new AstLoop{flp};
            windowp->addStmtsp(new AstLoopTest{
                flp, windowp, new AstNot{flp, new AstVarRef{flp, doneVarp, VAccess::READ}}});
            if (isOverlapped) {
                // The consequent of a match starts at its end point: check it at this tick,
                // then the next b closes the matches
                AstNodeStmt* const holdsp = newClockWait();
                holdsp->addNext(new AstIf{flp, exprp->cloneTreePure(false), passsp});
                windowp->addStmtsp(new AstIf{flp, rhsp, holdsp, failsp});
            } else {
                // The consequent of a match starts one tick after its end point, including the
                // consequent of the last match at the tick of the next b
                beginp->addStmtsp(newClockWait());
                AstIf* const closep
                    = new AstIf{flp, exprp->cloneTreePure(false), passsp, newClockWait()};
                windowp->addStmtsp(new AstIf{flp, rhsp, closep, failsp});
            }
            beginp->addStmtsp(windowp);
        } else if (rhsp) {
            // Goto rep: check consequent once at match endpoint
            if (!isOverlapped) {
                beginp->addStmtsp(new AstEventControl{flp, sentreep->cloneTree(false), nullptr});
            }
            beginp->addStmtsp(new AstIf{flp, rhsp, new AstPExprClause{flp, true},
                                        new AstPExprClause{flp, false}});
        } else {
            // Standalone: pass at the first match, the N-th b. For b[=N], it ends the first
            // match of b[->N] ##1 !b[*0:$], as !b[*0] is empty (IEEE 1800-2023 16.9.2).
            beginp->addStmtsp(new AstPExprClause{flp, true});
        }
        VL_DO_DANGLING(pushDeletep(sentreep), sentreep);

        return new AstPExpr{flp, beginp, exprp->findBitDType()};
    }

    // Reject ranged goto/nonconsecutive repetition V3AssertNfa did not lower; createRepPExpr
    // counts only the minimum. Replaces the node with BitFalse so lowering continues.
    bool rejectRepRange(AstNode* nodep, AstNodeExpr* maxCountp, bool isNonConsec) {
        if (!maxCountp) return false;
        if (isNonConsec) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: [=M:N] nonconsecutive range repetition"
                                         " (IEEE 1800-2023 16.9.2)");
        } else {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: [->M:N] goto range repetition in this"
                                         " context (IEEE 1800-2023 16.9.2)");
        }
        nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }

    void visit(AstSGotoRep* nodep) override {
        // Standalone goto rep (not inside implication antecedent)
        iterateChildren(nodep);
        if (rejectRepRange(nodep, nodep->maxCountp(), false)) return;
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* countp = nodep->countp()->unlinkFrBack();
        if (!validateRepCount(nodep, countp)) return;
        AstNodeExpr* const exprp = nodep->exprp()->unlinkFrBack();
        AstPExpr* const pexprp = createRepPExpr(flp, exprp, countp, nullptr, true, false);
        nodep->replaceWith(pexprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstSNonConsRep* nodep) override {
        // Standalone nonconsecutive rep (not inside implication antecedent)
        iterateChildren(nodep);
        if (rejectRepRange(nodep, nodep->maxCountp(), true)) return;
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* countp = nodep->countp()->unlinkFrBack();
        if (!validateRepCount(nodep, countp)) return;
        AstNodeExpr* const exprp = nodep->exprp()->unlinkFrBack();
        AstPExpr* const pexprp = createRepPExpr(flp, exprp, countp, nullptr, true, true);
        nodep->replaceWith(pexprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstExprStmt* nodep) override {
        iterateChildren(nodep);
        if (nodep->matchItems()) guardMatchItemCalls(nodep);
    }
    // A cover counts the matches of an implication, its antecedent holding, unless the
    // implication is negated: 'not p' succeeds where p fails, also where p would succeed
    // vacuously (IEEE 1800-2023 16.12.3), so there p keeps its vacuous successes
    bool coverMatch() const { return m_underCover && !m_negated; }
    void visit(AstLogNot* nodep) override {
        VL_RESTORER(m_negated);
        m_negated = !m_negated;
        iterateChildren(nodep);
    }
    // An abort property operator V3AssertNfa left, as of a property of several ticks through a
    // named property or the clock of its procedure; V3AssertNfa lowers one of one tick
    void visit(AstAbortOn* nodep) override {
        UASSERT_OBJ(nodep->propp()->isMultiCycleSva() || nodep->condp()->isMultiCycleSva(), nodep,
                    "Abort property operator of one tick should be lowered by V3AssertNfa");
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: abort property operator over a property"
                                     " of several ticks through a named property or the"
                                     " clock of its procedure.");
        nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitTrue{}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstImplication* nodep) override {
        if (nodep->sentreep()) return;  // Already processed

        // Top-level followed-by is claimed by V3AssertNfa; anything reaching here
        // is nested inside iff/implies/or. IEEE 1800-2023 16.12.9 permits the
        // composition, but silent lowering would drop non-vacuous-fail semantics.
        if (nodep->isFollowedBy()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: followed-by (#-# / #=#) nested inside property operator"
                          " (iff/implies/or) (IEEE 1800-2023 16.12.9)");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }

        // Handle goto repetition as antecedent before iterateChildren,
        // so the standalone AstSGotoRep visitor doesn't process it
        if (AstSGotoRep* const gotop = VN_CAST(nodep->lhsp(), SGotoRep)) {
            iterateChildren(gotop);
            iterateAndNextNull(nodep->rhsp());
            if (isMultiCycle(nodep->rhsp())
                && replaceUnsupportedSeq(nodep, "multi-cycle consequent of a repetition")) {
                return;
            }
            if (rejectRepRange(nodep, gotop->maxCountp(), false)) return;
            FileLine* const flp = nodep->fileline();
            AstNodeExpr* countp = gotop->countp()->unlinkFrBack();
            if (!validateRepCount(nodep, countp)) return;
            AstNodeExpr* const exprp = gotop->exprp()->unlinkFrBack();
            AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
            AstPExpr* const pexprp
                = createRepPExpr(flp, exprp, countp, rhsp, nodep->isOverlapped(), false);
            nodep->replaceWith(pexprp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }

        // Handle nonconsecutive repetition as antecedent before iterateChildren,
        // so the standalone AstSNonConsRep visitor doesn't process it
        if (AstSNonConsRep* const ncrp = VN_CAST(nodep->lhsp(), SNonConsRep)) {
            iterateChildren(ncrp);
            iterateAndNextNull(nodep->rhsp());
            if (isMultiCycle(nodep->rhsp())
                && replaceUnsupportedSeq(nodep, "multi-cycle consequent of a repetition")) {
                return;
            }
            if (rejectRepRange(nodep, ncrp->maxCountp(), true)) return;
            FileLine* const flp = nodep->fileline();
            AstNodeExpr* countp = ncrp->countp()->unlinkFrBack();
            if (!validateRepCount(nodep, countp)) return;
            AstNodeExpr* const exprp = ncrp->exprp()->unlinkFrBack();
            AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
            AstPExpr* const pexprp
                = createRepPExpr(flp, exprp, countp, rhsp, nodep->isOverlapped(), true);
            nodep->replaceWith(pexprp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }

        iterateChildren(nodep);

        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
        AstNodeExpr* lhsp = nodep->lhsp()->unlinkFrBack();

        // Lower sequence match items (IEEE 16.11): (expr, var = val, ...) |-> / |=>
        if (AstExprStmt* const exprStmtp = VN_CAST(lhsp, ExprStmt)) {
            AstNodeExpr* const antExprp = exprStmtp->resultp()->unlinkFrBack();

            if (nodep->isOverlapped()) {
                // |-> : assign to __Vpropvar via always_comb (continuous).
                // The assign evaluates RHS once; V3Sampled snapshots the
                // result so all consequent refs read the same value.
                AstNodeStmt* matchAssignsp = nullptr;
                for (AstNode* const stmtp : exprStmtp->stmtspList()) {
                    if (AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
                        assignp->unlinkFrBack();
                        matchAssignsp = AstNode::addNextNull(matchAssignsp, assignp);
                    }
                }
                if (exprStmtp->stmtsp()) {
                    // Keep the guarded subroutine calls, evaluated with the antecedent
                    exprStmtp->resultp(antExprp);
                } else {
                    VL_DO_DANGLING(pushDeletep(lhsp), lhsp);
                    lhsp = antExprp;
                }

                if (matchAssignsp) {
                    AstAlways* const alwaysp
                        = new AstAlways{flp, VAlwaysKwd::ALWAYS_COMB, nullptr, matchAssignsp};
                    m_modp->addStmtsp(alwaysp);
                }
            } else {
                // |=> : assign to __Vpropvar via NBA in a clocked always block.
                // The NBA commits before the next cycle's sampled snapshot,
                // so the consequent (which already references __Vpropvar)
                // sees the captured value.
                AstNodeStmt* matchAssignsp = nullptr;
                for (AstNode* const stmtp : exprStmtp->stmtspList()) {
                    if (AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
                        assignp->unlinkFrBack();
                        AstNodeExpr* const assignLhsp = assignp->lhsp()->unlinkFrBack();
                        AstNodeExpr* const assignRhsp = assignp->rhsp()->unlinkFrBack();
                        AstAssignDly* const dlyp = new AstAssignDly{flp, assignLhsp, assignRhsp};
                        VL_DO_DANGLING(pushDeletep(assignp), assignp);
                        matchAssignsp = AstNode::addNextNull(matchAssignsp, dlyp);
                    }
                }
                VL_DO_DANGLING(pushDeletep(lhsp), lhsp);
                lhsp = antExprp;

                if (matchAssignsp) {
                    AstIf* const condp
                        = new AstIf{flp, antExprp->cloneTreePure(false), matchAssignsp};
                    AstAlways* const alwaysp
                        = new AstAlways{flp, VAlwaysKwd::ALWAYS, newSenTree(nodep), condp};
                    m_modp->addStmtsp(alwaysp);
                }
            }
        }

        if (AstPExpr* const pexprp = VN_CAST(rhsp, PExpr)) {
            // Implication with sequence expression on RHS (IEEE 1800-2023 16.11, 16.12.7).
            // The PExpr was lowered from the property expression earlier in this pass.
            // Wrap the PExpr body with the antecedent check so the sequence only
            // starts when the antecedent holds.
            AstNodeExpr* condp;
            if (nodep->isOverlapped()) {
                // Overlapped implication (|->): check antecedent on same cycle.
                // disable iff is applied at the assertion level, not at the
                // antecedent gate, matching the existing non-PExpr overlapped path.
                condp = lhsp;
            } else {
                // Non-overlapped implication (|=>): check antecedent from previous cycle
                if (m_disablep) {
                    lhsp
                        = new AstAnd{flp, new AstNot{flp, m_disablep->cloneTreePure(false)}, lhsp};
                }
                AstPast* const pastp
                    = new AstPast{flp, lhsp, nullptr, nullptr, /* propertyTiming */ true};
                pastp->dtypeFrom(lhsp);
                pastp->sentreep(newSenTree(nodep));
                condp = pastp;
            }
            // Wrap existing PExpr body: if (antecedent) { <original body> } else { vacuous pass },
            // which a cover with no pass statement has no use for
            AstBegin* const bodyp = pexprp->bodyp();
            AstIf* const guardp = new AstIf{flp, condp};
            if (AstNodeStmt* const stmtsp = bodyp->stmtsp()) {
                guardp->addThensp(stmtsp->unlinkFrBackWithNext());
            }
            if (!coverMatch() || m_coverPasses) {
                AstNodeStmt* vacuousp = new AstPExprClause{flp, true, true};
                if (!nodep->isOverlapped()) {
                    // The antecedent of the attempt of the tick before is false; there is none
                    // before the first tick
                    AstPast* const startedp
                        = new AstPast{flp, new AstConst{flp, AstConst::BitTrue{}}, nullptr,
                                      nullptr, /* propertyTiming */ true};
                    startedp->dtypeSetBit();
                    startedp->sentreep(newSenTree(nodep));
                    vacuousp = new AstIf{flp, startedp, vacuousp};
                }
                guardp->addElsesp(vacuousp);
            }
            bodyp->addStmtsp(guardp);
            nodep->replaceWith(pexprp);
            // Don't iterate pexprp here -- it was already iterated when created
            // (in visit(AstSExpr*)), so delays and disable iff are already processed.
        } else if (nodep->isOverlapped()) {
            AstNodeExpr* const exprp
                = coverMatch() ? static_cast<AstNodeExpr*>(new AstLogAnd{flp, lhsp, rhsp})
                               : new AstLogOr{flp, new AstLogNot{flp, lhsp}, rhsp};
            nodep->replaceWith(exprp);
        } else {
            if (m_disablep) {
                lhsp = new AstAnd{flp, new AstNot{flp, m_disablep->cloneTreePure(false)}, lhsp};
            }

            AstPast* const pastp
                = new AstPast{flp, lhsp, nullptr, nullptr, /* propertyTiming */ true};
            pastp->dtypeFrom(lhsp);
            pastp->sentreep(newSenTree(nodep));
            AstNodeExpr* const exprp
                = m_underCover ? static_cast<AstNodeExpr*>(new AstAnd{flp, pastp, rhsp})
                               : new AstOr{flp, new AstNot{flp, pastp}, rhsp};
            exprp->dtypeSetBit();
            nodep->replaceWith(exprp);
        }
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstUntil* nodep) override {
        FileLine* const flp = nodep->fileline();
        UASSERT_OBJ(
            !m_pexprp, nodep,
            "'" << nodep->verilogKwd()
                << "' in complex property expression should have been rejected by V3AssertNfa");
        if (nodep->isStrong()
            && (v3Global.opt.timing().isSetFalse() || !v3Global.opt.timing().isSetTrue())) {
            nodep->v3warn(E_NOTIMING, nodep->verilogKwd() << " requires --timing");
            nodep->replaceWith(new AstConst{flp, AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        if (nodep->isStrong()) {
            // p s_until q / p s_until_with q: q must eventually be true. Until then, p must
            // be true on every sampled tick. For s_until, check q first: when q is true on
            // this tick, p is not required. For s_until_with, p must be true on the q tick too.
            AstNodeExpr* const rawLhsp = nodep->lhsp()->unlinkFrBack();
            AstNodeExpr* const rawRhsp = nodep->rhsp()->unlinkFrBack();
            AstSampled* const lhsp = new AstSampled{flp, rawLhsp, rawLhsp->dtypep(), true};
            AstSampled* const rhsp = new AstSampled{flp, rawRhsp, rawRhsp->dtypep(), true};
            AstNodeExpr* finalCondp = rhsp->cloneTreePure(false);
            if (nodep->isOverlapping()) {
                finalCondp = new AstLogAnd{flp, lhsp->cloneTreePure(false), finalCondp};
            }

            // Track active assertion attempts. Only the count is needed to emit final failures.
            AstVar* const activep = new AstVar{flp, VVarType::MODULETEMP, m_activeNames.get(""),
                                               nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            activep->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(activep);

            AstVar* const donep
                = new AstVar{flp, VVarType::BLOCKTEMP, "__VassertDone", nodep->findBitDType()};
            donep->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            auto setDone = [&]() {
                return new AstAssign{flp, new AstVarRef{flp, donep, VAccess::WRITE},
                                     new AstConst{flp, AstConst::BitTrue{}}};
            };

            AstLoop* const loopp = new AstLoop{flp};
            AstAssign* const decrementVarp = new AstAssign{
                flp, new AstVarRef{flp, activep, VAccess::WRITE},
                new AstSub{flp, new AstVarRef{flp, activep, VAccess::READ}, new AstConst{flp, 1}}};
            loopp->addStmtsp(new AstLoopTest{
                flp, loopp, new AstLogNot{flp, new AstVarRef{flp, donep, VAccess::READ}}});
            {
                AstNodeStmt* const passp = new AstPExprClause{flp};
                passp->addNext(decrementVarp);
                passp->addNext(setDone());
                AstNodeExpr* passCondp = rhsp;
                if (nodep->isOverlapping()) {
                    passCondp = new AstLogAnd{flp, lhsp->cloneTreePure(false), passCondp};
                }
                loopp->addStmtsp(new AstIf{flp, passCondp, passp});
            }
            {
                AstNodeStmt* const failp = new AstPExprClause{flp, false};
                failp->addNext(decrementVarp->cloneTree(false));
                failp->addNext(setDone());
                loopp->addStmtsp(new AstIf{
                    flp,
                    new AstLogAnd{flp,
                                  new AstLogNot{flp, new AstVarRef{flp, donep, VAccess::READ}},
                                  new AstLogNot{flp, lhsp}},
                    failp});
            }
            AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, 1}, false};
            delayp->timeunit(m_modp->timeunit());
            loopp->addStmtsp(new AstIf{
                flp, new AstLogNot{flp, new AstVarRef{flp, donep, VAccess::READ}}, delayp});

            // Main assertion block
            AstBegin* const bodyp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
            bodyp->addDeclsp(donep);
            bodyp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, donep, VAccess::WRITE},
                                           new AstConst{flp, AstConst::BitFalse{}}});
            FileLine* const flp = activep->fileline();
            bodyp->addStmtsp(
                new AstAssign{flp, new AstVarRef{flp, activep, VAccess::WRITE},
                              new AstAdd{flp, new AstVarRef{flp, activep, VAccess::READ},
                                         new AstConst{flp, 1}}});
            bodyp->addStmtsp(loopp);
            // A disable iff cancels the attempts started before it, also at end of simulation
            if (AstVar* const countp = newDisableCountp(
                    flp, new AstAssign{flp, new AstVarRef{flp, activep, VAccess::WRITE},
                                       new AstConst{flp, 0}})) {
                AstVar* const startp = newStartCountp(flp, bodyp, countp);
                AstLoopTest* const testp = VN_AS(loopp->stmtsp(), LoopTest);
                testp->condp(new AstLogAnd{flp, testp->condp()->unlinkFrBack(),
                                           newNotCancelledp(flp, startp, countp)});
            }

            // Validate assertion condition for each active assert
            AstVar* const activeCountp = new AstVar{flp, VVarType::BLOCKTEMP, "__VassertCount",
                                                    nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            activeCountp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);

            AstAssign* const initActiveCountp
                = new AstAssign{flp, new AstVarRef{flp, activeCountp, VAccess::WRITE},
                                new AstVarRef{flp, activep, VAccess::READ}};
            AstLoop* const finalLoopp = new AstLoop{flp};
            finalLoopp->addStmtsp(
                new AstLoopTest{flp, finalLoopp,
                                new AstNeq{flp, new AstVarRef{flp, activeCountp, VAccess::READ},
                                           new AstConst{flp, 0}}});
            finalLoopp->addStmtsp(new AstIf{flp, finalCondp, new AstPExprClause{flp},
                                            new AstPExprClause{flp, false}});
            finalLoopp->addStmtsp(
                new AstAssign{flp, new AstVarRef{flp, activeCountp, VAccess::WRITE},
                              new AstSub{flp, new AstVarRef{flp, activeCountp, VAccess::READ},
                                         new AstConst{flp, 1}}});

            // Final assertion block
            AstBegin* const finalp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
            finalp->addDeclsp(activeCountp);
            finalp->addStmtsp(initActiveCountp);
            finalp->addStmtsp(finalLoopp);

            AstPExpr* const pexprp = new AstPExpr{flp, bodyp, finalp, nodep->dtypep()};
            VL_RESTORER(m_pexprp);
            VL_RESTORER(m_hasCycleDelay);
            m_pexprp = pexprp;
            m_hasCycleDelay = false;
            iterate(bodyp);
            iterate(finalp);

            UASSERT_OBJ(!m_hasCycleDelay, nodep,
                        "s_until cycle delay should have been handled by V3AssertNfa");

            nodep->replaceWith(pexprp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        AstLoop* const loopp = new AstLoop{flp};
        AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
        AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
        AstLogAnd* const loopCondp = new AstLogAnd{flp, lhsp, new AstLogNot{flp, rhsp}};
        loopp->addStmtsp(new AstLoopTest{flp, loopp, loopCondp});
        loopp->addStmtsp(new AstEventControl{flp, newSenTree(nodep), nullptr});

        AstNodeExpr* const rhsCopyp = rhsp->cloneTreePure(false);
        AstNodeExpr* const passCondp
            = nodep->isOverlapping() ? new AstLogAnd{flp, lhsp->cloneTreePure(false), rhsCopyp}
                                     : rhsCopyp;
        AstBegin* const beginp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
        // An attempt of a negated weak until still pending at the end of simulation fails, as
        // the until holds there (IEEE 1800-2023 F.5.3): the attempts pending are counted, and
        // the final block reports the until holding for each, which the negation swaps
        AstVar* activep = nullptr;
        if (m_negated) {
            activep = new AstVar{flp, VVarType::MODULETEMP, m_activeNames.get(""),
                                 nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            activep->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(activep);
        }
        // A disable iff cancels the attempts started before it, which then neither wait nor
        // report, also at end of simulation
        AstVar* const disableCountp = newDisableCountp(
            flp, activep ? new AstAssign{flp, new AstVarRef{flp, activep, VAccess::WRITE},
                                         new AstConst{flp, 0}}
                         : nullptr);
        AstVar* const startp
            = disableCountp ? newStartCountp(flp, beginp, disableCountp) : nullptr;
        if (startp) {
            loopCondp->unlinkFrBack();
            VN_AS(loopp->stmtsp(), LoopTest)
                ->condp(
                    new AstLogAnd{flp, loopCondp, newNotCancelledp(flp, startp, disableCountp)});
        }
        AstBegin* finalp = nullptr;
        if (activep) {
            const auto newAddp = [&](AstVar* varp, bool increment) -> AstNodeStmt* {
                AstNodeExpr* const readp = new AstVarRef{flp, varp, VAccess::READ};
                AstConst* const onep = new AstConst{flp, 1};
                AstNodeExpr* const valuep
                    = increment ? static_cast<AstNodeExpr*>(new AstAdd{flp, readp, onep})
                                : new AstSub{flp, readp, onep};
                return new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, valuep};
            };
            beginp->addStmtsp(newAddp(activep, true));
            beginp->addStmtsp(loopp);
            AstNodeStmt* const decrementp = newAddp(activep, false);
            if (startp) {
                beginp->addStmtsp(
                    new AstIf{flp, newNotCancelledp(flp, startp, disableCountp), decrementp});
            } else {
                beginp->addStmtsp(decrementp);
            }
            AstVar* const countp = new AstVar{flp, VVarType::BLOCKTEMP, "__VassertCount",
                                              nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            countp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            AstLoop* const finalLoopp = new AstLoop{flp};
            finalLoopp->addStmtsp(new AstLoopTest{
                flp, finalLoopp,
                new AstNeq{flp, new AstVarRef{flp, countp, VAccess::READ}, new AstConst{flp, 0}}});
            finalLoopp->addStmtsp(new AstPExprClause{flp});
            finalLoopp->addStmtsp(newAddp(countp, false));
            finalp = new AstBegin{flp, m_blockNames.get(""), nullptr, true};
            finalp->addDeclsp(countp);
            finalp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, countp, VAccess::WRITE},
                                            new AstVarRef{flp, activep, VAccess::READ}});
            finalp->addStmtsp(finalLoopp);
        } else {
            beginp->addStmtsp(loopp);
        }
        AstNodeStmt* const reportp
            = new AstIf{flp, passCondp, new AstPExprClause{flp}, new AstPExprClause{flp, false}};
        beginp->addStmtsp(
            startp ? new AstIf{flp, newNotCancelledp(flp, startp, disableCountp), reportp}
                   : reportp);

        AstPExpr* const pexprp = new AstPExpr{flp, beginp, finalp, nodep->dtypep()};
        pexprp->user1(1);
        nodep->replaceWith(pexprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstDefaultDisable* nodep) override {
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstInferredDisable* nodep) override {
        AstNode* newp;
        if (m_defaultDisablep) {
            newp = m_defaultDisablep->condp()->cloneTreePure(true);
        } else {
            newp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstPropSpec* nodep) override {
        iterateAndNextNull(nodep->sensesp());
        if (m_senip && m_senip != nodep->sensesp())
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: Only one PSL clock allowed per assertion");
        const AstCover* const coverp = VN_CAST(nodep->backp(), Cover);
        const bool seqEvent = coverp && coverp->isSeqEvent();
        if (!nodep->disablep() && m_defaultDisablep && !seqEvent) {
            nodep->disablep(m_defaultDisablep->condp()->cloneTreePure(true));
        }
        m_disablep = nodep->disablep();
        // Unlink and just keep a pointer to it, convert to sentree as needed
        m_senip = nodep->sensesp();
        iterateNull(nodep->disablep());
        if (!VN_AS(nodep->backp(), NodeCoverOrAssert)->immediate()) {
            const AstNodeDType* const propDtp = nodep->propp()->dtypep();
            nodep->propp(new AstSampled{nodep->fileline(), nodep->propp()->unlinkFrBack(),
                                        propDtp->dtypep(), true});
        }
        // The s_eventually as the property, also through implications and a not, which this pass
        // lowers.
        VL_RESTORER_CLEAR(m_rootEventuallyps);
        VL_RESTORER(m_droppedCover);
        // Without coverage, V3Assert keeps only a cover with a pass statement, which it runs, so
        // one that runs anything
        m_droppedCover = coverp && !seqEvent && !v3Global.opt.coverageUser()
                         && !runsStatements(coverp->passsp());
        const AstNode* rootp = nodep->propp();
        if (const AstSampled* const sampledp = VN_CAST(rootp, Sampled)) rootp = sampledp->exprp();
        while (rootp) {
            if (const AstImplication* const implp = VN_CAST(rootp, Implication)) {
                rootp = implp->rhsp();
            } else if (const AstLogNot* const notp = VN_CAST(rootp, LogNot)) {
                rootp = notp->lhsp();
            } else {
                if (const AstEventually* const eventuallyp = VN_CAST(rootp, Eventually)) {
                    m_rootEventuallyps.insert(eventuallyp);
                }
                rootp = nullptr;
            }
        }
        // A cover counts the nonvacuous successes only, so an implication antecedent must
        // hold, but runs its pass statement on a vacuous success too (IEEE 1800-2023 16.14.3)
        VL_RESTORER(m_underCover);
        VL_RESTORER(m_coverPasses);
        VL_RESTORER(m_negated);
        m_underCover = VN_IS(nodep->backp(), Cover);
        m_coverPasses = m_underCover && VN_AS(nodep->backp(), Cover)->passsp();
        m_negated = false;
        VL_RESTORER(m_hasNonConsRep);
        m_hasNonConsRep = nodep->propp()->exists([](const AstSNonConsRep*) { return true; });
        iterate(nodep->propp());
        iterateNull(nodep->matchCountp());
    }
    void visit(AstSClocked* nodep) override {
        // V3AssertNfa hoists or reports the clocking events in the assertions it lowers; the
        // ones left here came from the body of an instance chain left to this pass
        nodep->v3warn(E_UNSUPPORTED,
                      "Unsupported: clocking event inside nested property instance");
        nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstPExpr* nodep) override {
        // V3AssertNfa handles multi-cycle property expressions before this pass,
        // so the following unsupported paths are defensive and typically unreached.
        if (m_pexprp && m_pexprp->user1()) {  // LCOV_EXCL_START
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Complex property expression inside 'until''");
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }  // LCOV_EXCL_STOP
        // 'not p' passes where p fails, and fails where p passes, also vacuously (IEEE 1800-2023
        // 16.12.3): the 'not's are dropped, an odd number of them swapping the clauses of p. At
        // the end of simulation only failures are reported, so there p failing is dropped.
        if (VN_IS(nodep->backp(), LogNot)) {
            bool negated = false;
            while (AstLogNot* const notp = VN_CAST(nodep->backp(), LogNot)) {
                notp->replaceWith(nodep->unlinkFrBack());
                VL_DO_DANGLING(pushDeletep(notp), notp);
                negated = !negated;
            }
            if (negated) {
                std::vector<AstPExprClause*> clauseps;
                nodep->bodyp()->foreach(
                    [&](AstPExprClause* clausep) { clauseps.push_back(clausep); });
                for (AstPExprClause* const clausep : clauseps) {
                    clausep->replaceWith(
                        new AstPExprClause{clausep->fileline(), !clausep->pass()});
                    VL_DO_DANGLING(pushDeletep(clausep), clausep);
                }
                clauseps.clear();
                if (nodep->finalp()) {
                    nodep->finalp()->foreach(
                        [&](AstPExprClause* clausep) { clauseps.push_back(clausep); });
                }
                for (AstPExprClause* const clausep : clauseps) {
                    if (clausep->pass()) {
                        clausep->replaceWith(new AstPExprClause{clausep->fileline(), false});
                    } else {
                        clausep->unlinkFrBack();
                    }
                    VL_DO_DANGLING(pushDeletep(clausep), clausep);
                }
            }
            iterate(nodep);
            return;
        }
        // Sequence expression as antecedent of implication is not yet supported
        if (AstImplication* const implp = VN_CAST(nodep->backp(), Implication)) {
            if (implp->lhsp() == nodep) {  // LCOV_EXCL_START
                implp->v3warn(E_UNSUPPORTED,
                              "Unsupported: Implication with sequence expression as antecedent");
                nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                return;
            }  // LCOV_EXCL_STOP
        }
        VL_RESTORER(m_pexprp);
        VL_RESTORER(m_disableSeqIfp);
        m_pexprp = nodep;

        if (m_disablep) {
            const AstSampled* sampledp = nullptr;
            if (m_disablep->exists([&sampledp](const AstSampled* const sp) {
                    sampledp = sp;
                    return true;
                })) {
                sampledp->v3warn(E_UNSUPPORTED,
                                 "Unsupported: $sampled inside disabled condition of a sequence");
                m_disablep = new AstConst{m_disablep->fileline(), AstConst::BitFalse{}};
                // always a copy is used, so remove it now
                pushDeletep(m_disablep);  // m_disablep used later
            }
            FileLine* const flp = nodep->fileline();
            // Add counter which counts times the condition turned true
            AstVar* const disableCntp
                = new AstVar{flp, VVarType::MODULETEMP, m_disableCntNames.get(""),
                             nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            disableCntp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(disableCntp);
            AstVarRef* const readCntRefp = new AstVarRef{flp, disableCntp, VAccess::READ};
            AstVarRef* const writeCntRefp = new AstVarRef{flp, disableCntp, VAccess::WRITE};
            AstAssign* const incrStmtp = new AstAssign{
                flp, writeCntRefp, new AstAdd{flp, readCntRefp, new AstConst{flp, 1}}};
            AstAlways* const alwaysp
                = new AstAlways{flp, VAlwaysKwd::ALWAYS,
                                new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_POSEDGE,
                                                                   m_disablep->cloneTree(false)}},
                                incrStmtp};
            disableCntp->addNextHere(alwaysp);

            // Store value of that counter at the beginning of sequence evaluation
            AstBegin* const bodyp = nodep->bodyp();
            AstVar* const initialCntp = new AstVar{flp, VVarType::BLOCKTEMP, "__VinitialCnt",
                                                   nodep->findBasicDType(VBasicDTypeKwd::UINT32)};
            initialCntp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            AstAssign* const assignp
                = new AstAssign{flp, new AstVarRef{flp, initialCntp, VAccess::WRITE},
                                readCntRefp->cloneTree(false)};
            UASSERT_OBJ(!bodyp->name().empty(), bodyp, "Sequence body should be named");
            bodyp->addDeclsp(initialCntp);
            bodyp->prependStmtsp(assignp);

            m_disableSeqIfp
                = new AstIf{flp, new AstEq{flp, new AstVarRef{flp, initialCntp, VAccess::READ},
                                           readCntRefp->cloneTree(false)}};
            // Delete it, because it is always copied before insetion to the AST
            pushDeletep(m_disableSeqIfp);  // m_disableSeqIfp used later
        }
        iterateChildren(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_defaultClockingp);
        VL_RESTORER(m_defaultClkEvtVarp);
        VL_RESTORER(m_defaultDisablep);
        VL_RESTORER(m_modp);
        if (!VN_IS(nodep, Class)) {
            // A class nested in a module is in the scope of the module's default clocking
            m_defaultClockingp = V3AssertCommon::moduleDefaultClockingp(nodep);
            m_defaultClkEvtVarp
                = m_defaultClockingp ? m_defaultClockingp->ensureEventp() : nullptr;
        }
        m_defaultDisablep = nodep->defaultDisablep();
        m_modp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {
        VL_RESTORER(m_defaultDisablep);
        m_defaultDisablep = nodep->defaultDisablep();
        iterateChildren(nodep);
    }
    // Property and sequence declarations are removed here, after V3Undriven, which lints the
    // variables they declare and read
    void visit(AstProperty* nodep) override {
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstSequence* nodep) override {
        // Collect for post-traversal cleanup
        m_seqsToCleanup.push_back(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // Delete sequence declarations after inlining
    void cleanupSequences() {
        // All instances outside sequence declarations were inlined. Instances inside
        // them are not uses: they were inlined with the body that contains them, or are
        // unused like that body (IEEE 1800-2023 16.8 does not require a declaration to
        // be used). Property declarations are gone.
        for (AstSequence* const seqp : m_seqsToCleanup) seqp->unlinkFrBack();
        m_netlistp->foreach([](const AstSchemaRef* refp) {
            UASSERT_OBJ(!VN_IS(refp->schemap(), Sequence), refp, "Sequence instance not inlined");
        });
        for (AstSequence* const seqp : m_seqsToCleanup) VL_DO_DANGLING(seqp->deleteTree(), seqp);
    }

public:
    // CONSTRUCTORS
    explicit AssertPreVisitor(AstNetlist* nodep)
        : m_netlistp{nodep} {
        { AssertPreClockingVisitor{nodep}; }
        findTopInouts(nodep);
        // Process
        iterate(nodep);
        if (!m_seqsToCleanup.empty()) cleanupSequences();
    }
    ~AssertPreVisitor() override = default;
};

//######################################################################
// Top Assert class

void V3AssertPre::assertPreAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { AssertPreVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("assertpre", 0, dumpTreeEitherLevel() >= 3);
}
