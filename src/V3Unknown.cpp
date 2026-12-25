// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Add Unknown assigns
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
// V3Unknown's Transformations:
//
// Each module:
//   UnknownInoutVisitor:
//      Copy each part-select actual of an inout argument not known within its vector in and
//      out through a temporary around the call's statement, so the read and write below
//      handle its bits out of range.
//   UnknownVisitor:
//      TBD: Eliminate tristates by adding __in, __inen, __en wires in parallel
//          Need __en in changed list if a signal is on the LHS of a assign
//      Constants:
//          RHS, Replace 5'bx_1_x with a module global we init to a random value
//              CONST(5'bx_1_x) -> VARREF(_{numberedtemp})
//                              -> VAR(_{numberedtemp})
//                              -> INITIAL(VARREF(_{numberedtemp}),
//                                         OR(5'bx_1_x,AND(random,5'b0_1_x))
//              OPTIMIZE: Must not collapse this initial back into the equation.
//      Dynamic array and queue element indices:
//          Convert to the runtime's 32-bit signed index, keeping an index whose value does
//          not fit, or with X or Z bits, invalid
//      Part-select writes that may be partly out of range:
//          A constant position narrows the select to its bits in range. A variable one marks
//          the select a partial write (AstSel::partialWrite), at a signed 64-bit position.
//
// Once scheduled (partialWritesAll):
//   UnknownPartialWriteVisitor:
//      Split each partial write into a plain write when its position puts it within the
//      select or variable below it, and else the partial write, emitted as a runtime
//      VL_ASSIGNSEL_PARTIAL_* call writing only the bits within.
//
//   KnownVisitor:
//      Variables and expressions:
//          If is of a four-state dtype replace it with a two-state counterpart
//      Complex dtypes:
//          Substitute four-state subDTypes with their two-state counterpart
//
// Post V3Unknown phase there should be no four-state constructs in an AST
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Unknown.h"

#include "V3Const.h"
#include "V3MemberMap.h"
#include "V3SharedTmps.h"
#include "V3Stats.h"
#include "V3Task.h"
#include "V3Timing.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

uint64_t V3Unknown::staticMax(const AstNodeExpr* exprp) {
    const uint64_t widthMax = exprp->width() < VL_QUADSIZE ? (1ULL << exprp->width()) - 1
                                                           : std::numeric_limits<uint64_t>::max();
    // Arithmetic that may exceed the width wraps, so only the width bounds it
    const auto bounded = [widthMax](uint64_t value, bool overflow) {
        return overflow ? widthMax : std::min(value, widthMax);
    };
    if (const AstConst* const constp = VN_CAST(exprp, Const)) {
        const V3Number& num = constp->num();
        if (!num.isFourState() && num.width() <= VL_QUADSIZE) return num.toUQuad();
    } else if (const AstAnd* const andp = VN_CAST(exprp, And)) {
        return std::min(V3Unknown::staticMax(andp->lhsp()), V3Unknown::staticMax(andp->rhsp()));
    } else if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
        return std::max(V3Unknown::staticMax(condp->thenp()),
                        V3Unknown::staticMax(condp->elsep()));
    } else if (const AstExtend* const extendp = VN_CAST(exprp, Extend)) {
        return V3Unknown::staticMax(extendp->lhsp());
    } else if (const AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
        // Unchanged unless its sign bit may be set
        const uint64_t lhs = V3Unknown::staticMax(extendp->lhsp());
        const int lhsWidth = extendp->lhsp()->width();
        if (lhsWidth <= VL_QUADSIZE && lhs < (1ULL << (lhsWidth - 1))) return lhs;
    } else if (const AstAdd* const addp = VN_CAST(exprp, Add)) {
        const uint64_t lhs = V3Unknown::staticMax(addp->lhsp());
        const uint64_t rhs = V3Unknown::staticMax(addp->rhsp());
        return bounded(lhs + rhs, lhs + rhs < lhs);
    } else if (const AstMul* const mulp = VN_CAST(exprp, Mul)) {
        const uint64_t lhs = V3Unknown::staticMax(mulp->lhsp());
        const uint64_t rhs = V3Unknown::staticMax(mulp->rhsp());
        return bounded(lhs * rhs, lhs != 0 && rhs > widthMax / lhs);
    } else if (const AstShiftL* const shiftp = VN_CAST(exprp, ShiftL)) {
        const uint64_t lhs = V3Unknown::staticMax(shiftp->lhsp());
        const uint64_t shift = V3Unknown::staticMax(shiftp->rhsp());
        if (shift >= VL_QUADSIZE) return bounded(0, true);
        return bounded(lhs << shift, lhs > (widthMax >> shift));
    }
    return widthMax;
}

//######################################################################

class UnknownVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on Netlist
    //  AstSel::user()          -> bool.  Set true if already processed
    //  AstArraySel::user()     -> bool.  Set true if already processed
    //  AstSliceSel::user()     -> bool.  Set true if already processed
    //  AstNodeDType::user()    -> bool.  Set true if member initializers converted
    //  AstCond::user()         -> bool.  Set true if guarding a select
    //  AstNode::user2p()       -> AstIf* Inserted if assignment for conditional
    //  AstArraySel::user3()    -> bool.  Set true if passed by reference, or selected from
    //                                    for an element passed by reference
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;
    static const std::string s_xrandPrefix;
    // Most nodes of a position containing a guarded select that is copied, not evaluated once.
    // A guarded bit or element select of a variable index is about 10 to 20 nodes, so one level
    // of nesting is copied and stays visible to Gate and Dfg, while deeper nesting, whose copies
    // would multiply at each level, is evaluated once.
    static constexpr int MAX_COPIED_NODES = 32;

    // STATE - across all visitors
    VDouble0 m_statUnkVars;  // Statistic of xrand variable created
    VDouble0 m_statElses;  // Statistic of else branches created for array selects
    VDouble0 m_statPartReads;  // Statistic of part-select reads checked bit by bit
    VDouble0 m_statPartWrites;  // Statistic of part-select writes of their bits in range
    V3UniqueNames m_lvboundNames;  // For generating unique temporary variable names
    std::unique_ptr<V3UniqueNames> m_xrandNames;  // For generating unique temporary variable names
    VMemberMap m_memberMap;  // Member lookup; dtype declarations stay intact during this pass
    // Never-written variable of each queue or dynamic, associative or wildcard array type, of the
    // current module or task
    std::unordered_map<const AstNodeDType*, AstVar*> m_emptyVarps;

    // STATE - for current visit position (use VL_RESTORER)
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    bool m_constXCvt = false;  // Convert X's
    bool m_allowXUnique = true;  // Allow unique assignments
    bool m_caseValue = false;  // In the value of a case item, see visit(AstNodeExpr*)
    // The event of each type never fired, read by an event read out of range only waited on or
    // tested, in the current module
    std::unordered_map<const AstNodeDType*, AstVar*> m_neverFiredVarps;
    // Actuals of the output arguments of the current call, written by V3Task's copy-out
    std::unordered_set<const AstNode*> m_outArgps;

    // METHODS

    // Convert the X bits of the member initializers within a data type, as visit(AstMemberDType)
    // does, before V3Const::newSelectedDefaultp may clone them into a default value, as the type
    // table is visited after the modules. Follows every element and member data type, as
    // the default may be of a member selected through any of them.
    void convertMemberInitializers(AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (dtypep->user1SetOnce()) return;
        if (AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
            if (sdtypep->packed()) return;  // No member initializers (IEEE 1800-2023 7.2.2)
            for (AstMemberDType* const memberp : sdtypep->memberspList()) {
                iterate(memberp);
                convertMemberInitializers(memberp->subDTypep());
            }
        } else if (AstNodeDType* const subDTypep = dtypep->subDTypep()) {
            convertMemberInitializers(subDTypep);
        }
    }

    void addVar(AstVar* varp) {
        if (m_ftaskp) {
            varp->funcLocal(true);
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            m_ftaskp->prependDeclsp(varp);
        } else {
            m_modp->prependStmtsp(varp);
        }
    }

    // Evaluate the value of blocking 'assignp' into a temporary before its intra-assignment
    // timing control, which then holds the assignment, as V3Timing does. The target is selected
    // when the wait ends (IEEE 1800-2023 9.4.5).
    void factorOutTimingControl(AstAssign* assignp) {
        FileLine* const fl = assignp->fileline();
        AstNodeExpr* const rhsp = assignp->rhsp();
        AstVar* const varp
            = new AstVar{fl, VVarType::MODULETEMP, m_lvboundNames.get(rhsp), rhsp->dtypep()};
        addVar(varp);
        rhsp->replaceWith(new AstVarRef{fl, varp, VAccess::READ});
        assignp->addHereThisAsNext(
            new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, rhsp});
        V3Timing::factorOutTimingControl(assignp, assignp->timingControlp());
    }
    // Whether 'nodep' is in the target of 'assignp'
    static bool inTarget(const AstNode* nodep, const AstNodeAssign* assignp) {
        for (; nodep != assignp; nodep = nodep->backp()) {
            if (nodep == assignp->lhsp()) return true;
        }
        return false;
    }

    // Evaluate each position of the selects of target 'prep' that is not repeatable into a
    // temporary before statement 'stmtp', as a check skipping the assignment would skip it. If
    // 'dropped', as the check always skips it, evaluate it as a statement of its own instead, as
    // a temporary not read would be removed with any random value it draws. They are evaluated in
    // the order the selects nest. The one of select 'checkedp', if any, is evaluated by its check
    // 'condpp', so evaluate that before any later one.
    void hoistNonRepeatablePositions(AstNodeExpr* prep, AstNodeStmt* stmtp, bool dropped,
                                     const AstNodeExpr* checkedp = nullptr,
                                     AstNodeExpr** condpp = nullptr) {
        std::vector<std::pair<const AstNodeExpr*, AstNodeExpr*>> selects;  // Last one first
        AstNodeExpr* exprp = prep;
        while (exprp) {
            if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                selects.emplace_back(selp, selp->lsbp());
                exprp = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                selects.emplace_back(selp, selp->bitp());
                exprp = selp->fromp();
            } else if (AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
                exprp = selp->fromp();
            } else if (AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                exprp = selp->fromp();
            } else {
                exprp = nullptr;
            }
        }
        bool checked = false;
        for (const auto& select : vlstd::reverse_view(selects)) {
            if (select.first == checkedp) checked = true;
            AstNodeExpr* const posp = select.second;
            if (posp->isRepeatable()) continue;
            FileLine* const fl = posp->fileline();
            if (checked && !(*condpp)->isRepeatable()) {
                AstVar* const inRangep = createAddTemp(*condpp);
                stmtp->addHereThisAsNext(
                    new AstAssign{fl, new AstVarRef{fl, inRangep, VAccess::WRITE}, *condpp});
                *condpp = new AstVarRef{fl, inRangep, VAccess::READ};
            }
            if (dropped) {
                AstConst* const zerop
                    = new AstConst{fl, AstConst::WidthedValue{}, posp->width(), 0};
                zerop->dtypeFrom(posp);
                VNRelinker relinker;
                posp->unlinkFrBack(&relinker);
                relinker.relink(zerop);
                // The value of the position is intentionally discarded
                FileLine* const stmtFlp = new FileLine{fl};
                stmtFlp->warnOff(V3ErrorCode::IGNOREDRETURN, true);
                stmtp->addHereThisAsNext(new AstStmtExpr{stmtFlp, posp});
                continue;
            }
            AstVar* const varp = createAddTemp(posp);
            VNRelinker relinker;
            posp->unlinkFrBack(&relinker);
            relinker.relink(new AstVarRef{fl, varp, VAccess::READ});
            stmtp->addHereThisAsNext(
                new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, posp});
        }
    }

    // Delete the statements in list 'stmtsp' that have no effect, given that the variables in
    // 'readps' are read after them: assignments of pure values to internal temporaries not read
    // later, and conditions left with no statements. Walking back from the statements with
    // effects keeps only the lifted temporaries (V3LiftExpr) these read. Updates 'readps'.
    void deleteNoEffect(AstNode* stmtsp, std::unordered_set<const AstVar*>& readps) {
        std::vector<AstNode*> stmtps;
        for (AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) stmtps.push_back(stmtp);
        const auto addReads = [&](AstNode* nodep) {
            nodep->foreach([&](const AstNodeVarRef* refp) {
                if (refp->access().isReadOrRW()) readps.emplace(refp->varp());
            });
        };
        for (auto it = stmtps.rbegin(); it != stmtps.rend(); ++it) {
            AstNode* const stmtp = *it;
            if (AstIf* const ifp = VN_CAST(stmtp, If)) {
                std::unordered_set<const AstVar*> elseReadps{readps};
                if (ifp->thensp()) deleteNoEffect(ifp->thensp(), readps);
                if (ifp->elsesp()) deleteNoEffect(ifp->elsesp(), elseReadps);
                readps.insert(elseReadps.begin(), elseReadps.end());
                if (!ifp->thensp() && !ifp->elsesp() && ifp->condp()->isPure()) {
                    VL_DO_DANGLING(pushDeletep(ifp->unlinkFrBack()), ifp);
                } else {
                    addReads(ifp->condp());
                }
                continue;
            }
            const AstAssign* const assignp = VN_CAST(stmtp, Assign);
            const AstVarRef* const refp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
            if (refp && refp->varp()->isInternal() && !readps.count(refp->varp())
                && assignp->rhsp()->isPure()) {
                VL_DO_DANGLING(pushDeletep(stmtp->unlinkFrBack()), stmtp);
                continue;
            }
            addReads(stmtp);
        }
    }
    void replaceBoundLvalue(AstNodeExpr* nodep, AstNodeExpr* condp) {
        // Spec says a out-of-range LHS SEL results in a NOP.
        // We wrap the expression into IF
        const AstNodeExpr* const checkedp = nodep;
        AstNodeExpr* prep = nodep;

        // Scan back to put the condlvalue above all selects (IE top of the lvalue)
        while (VN_IS(prep->backp(), NodeSel) || VN_IS(prep->backp(), Sel)
               || VN_IS(prep->backp(), MemberRef) || VN_IS(prep->backp(), StructSel)) {
            // V3Task needs the select that narrows an actual to its formal, to invert it
            if (VN_IS(prep->backp()->backp(), ResizeLValue)) break;
            prep = VN_AS(prep->backp(), NodeExpr);
        }
        if (VN_IS(prep->backp(), AssignForce) || VN_IS(prep->backp(), Release)) {
            AstNode* const stmtp = prep->backp();
            if (!stmtp->backp()) {
                // Already removed for another select of the target wholly out of range
                VL_DO_DANGLING(condp->deleteTree(), condp);
                return;
            }
            if (condp->isZero()) {
                // Only bits out of range are forced or released, so nothing is written
                // (IEEE 1800-2023 11.5.1). A force still evaluates its value when executed
                // (IEEE 1800-2023 10.6): the statements lifted from it (V3LiftExpr) that have an
                // effect run in its place, and its result is dropped.
                const AstAssignForce* const forcep = VN_CAST(stmtp, AssignForce);
                if (AstExprStmt* const exprStmtp
                    = forcep ? VN_CAST(forcep->rhsp(), ExprStmt) : nullptr) {
                    std::unordered_set<const AstVar*> readps;
                    deleteNoEffect(exprStmtp->stmtsp(), readps);
                    if (AstNode* const stmtsp = exprStmtp->stmtsp()) {
                        stmtp->addHereThisAsNext(stmtsp->unlinkFrBackWithNext());
                    }
                }
                stmtp->unlinkFrBack();
                VL_DO_DANGLING(pushDeletep(stmtp), stmtp);
                VL_DO_DANGLING(condp->deleteTree(), condp);
                return;
            }
            // The conversion done in this function breaks force and release statements
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Force / release statement with complex select expression");
            VL_DO_DANGLING(condp->deleteTree(), condp);
            return;
        }
        FileLine* const fl = nodep->fileline();
        // A select at a constant position wholly out of range is never reached, but may stay
        // in a statement kept to evaluate an earlier position, so it is given one in range
        if (AstSel* const selp = VN_CAST(nodep, Sel)) {
            if (condp->isZero() && VN_IS(selp->lsbp(), Const)) {
                AstNodeExpr* const lsbp = selp->lsbp();
                lsbp->replaceWith(
                    new AstConst{lsbp->fileline(), AstConst::WidthedValue{}, lsbp->width(), 0});
                VL_DO_DANGLING(pushDeletep(lsbp), lsbp);
            }
        }
        VL_DANGLING(nodep);  // Zap it so we don't use it by mistake - use prep

        // Already exists; rather than IF(a,... IF(b... optimize to IF(a&b,
        // Saves us teaching V3Const how to optimize, and it won't be needed again.
        // Both are evaluated, the earlier first, as either may evaluate a position once
        if (AstIf* const ifp = VN_AS(prep->user2p(), If)) {
            VNRelinker replaceHandle;
            AstNodeExpr* const earliercondp = ifp->condp()->unlinkFrBack(&replaceHandle);
            if (condp->isZero()) {
                // Always skipped, but the earlier check is evaluated for the positions it reads
                ifp->addHereThisAsNext(new AstStmtExpr{fl, earliercondp});
                replaceHandle.relink(condp);
            } else {
                AstNodeExpr* const newp = new AstAnd{condp->fileline(), earliercondp, condp};
                UINFO(4, "Edit BOUNDLVALUE " << newp);
                replaceHandle.relink(newp);
            }
        } else {
            AstNodeStmt* stmtp = nullptr;  // Grab above point before we replace 'prep'
            for (AstNode* abovep = prep->backp(); !stmtp; abovep = abovep->backp()) {
                stmtp = VN_CAST(abovep, NodeStmt);
            }
            // A blocking assignment checks its target when its timing control ends; a select in
            // its value guards the whole statement, as the value is evaluated before
            if (AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
                if (assignp->timingControlp() && inTarget(prep, assignp)) {
                    factorOutTimingControl(assignp);
                }
            }
            hoistNonRepeatablePositions(prep, stmtp, condp->isZero(), checkedp, &condp);
            VNRelinker replaceHandle;
            AstNodeStmt* const origStmtp = stmtp->unlinkFrBack(&replaceHandle);
            AstNodeStmt* elseStmtp = nullptr;
            const bool hasSideEffects = origStmtp->exists(
                [](AstNode* const np) { return !np->isPure() || np->isTimingControl(); });
            // The other parts of a concatenation target are written (IEEE 1800-2023 11.5.1)
            if (hasSideEffects || VN_IS(prep->backp(), Concat)) {
                // Copy original statement and replace `prep` with reference to tmp var to make
                // sure that side effect will take place
                ++m_statElses;
                elseStmtp = origStmtp->cloneTree(false);
                AstVar* const varp = new AstVar{fl, VVarType::MODULETEMP, m_lvboundNames.get(prep),
                                                prep->dtypep()};
                // A nonblocking assignment cannot write an automatic variable
                // (IEEE 1800-2023 10.4.2), nor a nonblocking trigger fire one (15.5.1), as they
                // do so later. Static, so also a static method can use it.
                const AstFireEvent* const firep = VN_CAST(origStmtp, FireEvent);
                if (VN_IS(origStmtp, AssignDly) || (firep && firep->isDelayed())) {
                    varp->lifetime(VLifetime::STATIC_EXPLICIT);
                    m_modp->prependStmtsp(varp);
                } else {
                    addVar(varp);
                }
                AstNode* const prepCopyp = prep->clonep();
                // As written by the original, e.g. read-write as a library call's inout argument
                prepCopyp->replaceWith(new AstVarRef{fl, varp, prep->getVAccessRecurse()});
                VL_DO_DANGLING(pushDeletep(prepCopyp), prepCopyp);
                // Start from the default value (IEEE 1800-2023 7.4.6), not what an earlier
                // execution left, as an inout argument reads it, and push_back() extends it
                // An event has no value to reset
                if (!varp->isEvent()) {
                    elseStmtp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                        new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                      new AstCReset{fl, varp, false}},
                        elseStmtp);
                }
            }
            AstIf* const newp = new AstIf{fl, condp, origStmtp, elseStmtp};
            replaceHandle.relink(newp);
            newp->branchPred(VBranchPred::BP_LIKELY);
            newp->isBoundsCheck(true);
            prep->user2p(newp);  // Save so we may And it next time
        }
    }

    // Return the select of a part of 'nodep', or nullptr
    static AstNodeExpr* selectOfp(AstNodeExpr* nodep) {
        AstNode* const backp = nodep->backp();
        const AstNode* fromp = nullptr;
        if (const AstNodeSel* const selp = VN_CAST(backp, NodeSel)) {
            fromp = selp->fromp();
        } else if (const AstSel* const selp = VN_CAST(backp, Sel)) {
            fromp = selp->fromp();
        } else if (const AstStructSel* const selp = VN_CAST(backp, StructSel)) {
            fromp = selp->fromp();
        }
        return fromp == nodep ? VN_AS(backp, NodeExpr) : nullptr;
    }

    // Whether the event 'readp' reads is only waited on or tested for being triggered: it is the
    // event of a sense item or of 'triggered', or one that a conditional chooses or a select
    // selects from, not an operand of another expression, as an event in an index or a condition
    static bool isTestedEvent(const AstNode* readp) {
        for (const AstNode* nodep = readp;; nodep = nodep->backp()) {
            const AstNode* const abovep = nodep->backp();
            if (VN_IS(abovep, SenItem)) return VN_AS(abovep, SenItem)->sensp() == nodep;
            if (const AstCMethodHard* const callp = VN_CAST(abovep, CMethodHard)) {
                return callp->method() == VCMethod::EVENT_IS_TRIGGERED;
            }
            if (!VN_IS(abovep, Cond) && !VN_IS(abovep, NodeSel) && !VN_IS(abovep, StructSel)) {
                return false;
            }
        }
    }

    // Default of a type V3Const::newDTypeDefaultp does not build, or nullptr: null for a class
    // handle or a virtual interface, and for a queue or a dynamic, associative or wildcard array
    // a read of a variable of its type never written, so empty, whose nonexistent elements read
    // the default the variable's type gives them, as of member initializers. So too for an
    // unpacked union, which has no value built.
    AstNodeExpr* newOtherDefaultp(FileLine* flp, AstNodeDType* dtypep, bool tested) {
        // An event read at an invalid index is null (IEEE 1800-2023 7.4.5). One only waited on
        // or tested for being triggered, in place (see SenExprBuilder::getEvent), reads an
        // event never fired instead, which nothing else reads, so waiting on it blocks, as on
        // null (IEEE 1800-2023 15.5.5.2 leaves that undefined).
        if (dtypep->isEvent() && tested) {
            AstVar*& varpr = m_neverFiredVarps[dtypep];
            if (!varpr) {
                // Static, so also a static method can read it
                varpr = new AstVar{flp, VVarType::MODULETEMP,
                                   "__VneverFired" + std::to_string(m_neverFiredVarps.size()),
                                   dtypep};
                varpr->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->prependStmtsp(varpr);
            }
            return new AstVarRef{flp, varpr, VAccess::READ};
        }
        // Only an assignable event can be null
        if (dtypep->isEvent()) v3Global.setAssignsEvents();
        if (VN_IS(dtypep, ClassRefDType) || VN_IS(dtypep, IfaceRefDType) || dtypep->isEvent()) {
            AstConst* const nullp = new AstConst{flp, AstConst::Null{}};
            nullp->dtypep(dtypep);
            return nullp;
        }
        if (!VN_IS(dtypep, QueueDType) && !VN_IS(dtypep, DynArrayDType)
            && !VN_IS(dtypep, AssocArrayDType) && !VN_IS(dtypep, WildcardArrayDType)
            && !VN_IS(dtypep, UnionDType)) {
            return nullptr;
        }
        AstVar*& varpr = m_emptyVarps[dtypep];
        if (!varpr) {
            varpr = new AstVar{flp, VVarType::XTEMP, m_xrandNames->get("empty"), dtypep};
            addVar(varpr);
        }
        return new AstVarRef{flp, varpr, VAccess::READ};
    }

    // If 'dtypep' is 'innerp', or holds it as a member or element of an unpacked struct, union or
    // array
    static bool containsDType(const AstNodeDType* dtypep, const AstNodeDType* innerp) {
        dtypep = dtypep->skipRefp();
        if (dtypep == innerp) return true;
        if (const AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
            if (sdtypep->packed()) return false;
            for (const AstMemberDType* const memberp : sdtypep->memberspList()) {
                if (containsDType(memberp->subDTypep(), innerp)) return true;
            }
            return false;
        }
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            return containsDType(adtypep->subDTypep(), innerp);
        }
        return false;
    }

    AstVar* createAddTemp(const AstNodeExpr* const nodep) {
        AstVar* const varp = new AstVar{nodep->fileline(), VVarType::XTEMP,
                                        m_xrandNames->get(nodep), nodep->dtypep()};
        addVar(varp);
        return varp;
    }

    // Return whether the value of 'exprp', signed or unsigned as its type, is known to be from
    // 'lo' to 'hi', setting those
    static bool staticRange(const AstNodeExpr* exprp, int64_t& lo, int64_t& hi) {
        const int width = exprp->width();
        if (width > VL_QUADSIZE) return false;
        // Values within 32 bits, whose sums and products by small constants fit 64 bits
        static constexpr int64_t LIMIT = int64_t{1} << VL_IDATASIZE;
        // The range is one the expression's type represents, so arithmetic did not wrap
        const auto represented = [&]() {
            if (lo <= -LIMIT || hi >= LIMIT) return false;
            if (width >= VL_QUADSIZE) return true;
            const int64_t limit = int64_t{1} << (exprp->isSigned() ? width - 1 : width);
            return exprp->isSigned() ? lo >= -limit && hi < limit : lo >= 0 && hi < limit;
        };
        int64_t llo = 0;
        int64_t lhi = 0;
        int64_t rlo = 0;
        int64_t rhi = 0;
        const auto operands = [&](const AstNodeBiop* biopp) {
            return staticRange(biopp->lhsp(), llo, lhi) && staticRange(biopp->rhsp(), rlo, rhi);
        };
        const auto multiply = [&](const AstNodeBiop* biopp) {
            if (!operands(biopp) || llo < 0 || rlo < 0) return false;
            if (lhi > 0 && rhi > LIMIT / lhi) return false;
            lo = llo * rlo;
            hi = lhi * rhi;
            return true;
        };
        if (const AstConst* const constp = VN_CAST(exprp, Const)) {
            const V3Number& num = constp->num();
            if (num.isFourState()) return false;
            lo = hi = exprp->isSigned() ? num.toSQuad() : static_cast<int64_t>(num.toUQuad());
        } else if (const AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            // Zero-extended: the value of its operand, read as unsigned
            if (!staticRange(extendp->lhsp(), lo, hi)) return false;
            if (lo < 0) return false;
        } else if (const AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            // Sign-extended: the value of its operand, unchanged while its sign bit is clear
            const AstNodeExpr* const lhsp = extendp->lhsp();
            if (!staticRange(lhsp, lo, hi)) return false;
            if (!lhsp->isSigned()
                && (lhsp->width() >= VL_QUADSIZE || hi >= (int64_t{1} << (lhsp->width() - 1)))) {
                return false;
            }
        } else if (const AstAdd* const addp = VN_CAST(exprp, Add)) {
            if (!operands(addp)) return false;
            lo = llo + rlo;
            hi = lhi + rhi;
        } else if (const AstSub* const subp = VN_CAST(exprp, Sub)) {
            if (!operands(subp)) return false;
            lo = llo - rhi;
            hi = lhi - rlo;
        } else if (const AstMul* const mulp = VN_CAST(exprp, Mul)) {
            if (!multiply(mulp)) return false;
        } else if (const AstMulS* const mulp = VN_CAST(exprp, MulS)) {
            if (!multiply(mulp)) return false;
        } else if (const AstShiftL* const shiftp = VN_CAST(exprp, ShiftL)) {
            if (!operands(shiftp) || llo < 0 || rlo < 0 || rhi >= VL_IDATASIZE) return false;
            lo = llo << rlo;
            hi = lhi << rhi;
        } else if (!exprp->isSigned()) {
            lo = 0;
            hi = static_cast<int64_t>(std::min<uint64_t>(V3Unknown::staticMax(exprp), LIMIT));
        } else {
            return false;
        }
        return represented();
    }

    // Return array index 'bitp' truncated to the bits that address 'elements' elements
    static AstNodeExpr* newIndexTrunc(AstNodeExpr* bitp, int elements) {
        // V3Width keeps all bits of the index for the bounds check
        const int width = V3Number::log2b(elements - 1) + 1;
        if (bitp->width() <= width) return bitp;
        return V3Const::constifyEdit(new AstSel{bitp->fileline(), bitp, 0, width});
    }

    // GCC does not fold a check taking wide arithmetic, so in the guarded write of a select of
    // a wide vector it may see a constant position that the check excludes, addressing a word
    // past the vector's, and warn (-Warray-bounds). Keep such a position within the vector,
    // where the check holds it anyway.
    static void keepGuardedPositionInWords(AstSel* nodep, const AstNodeExpr* condp,
                                           uint32_t maxmsb) {
        AstNodeExpr* const bitp = nodep->lsbp();
        if (!nodep->fromp()->isWide() || bitp->width() >= VL_IDATASIZE) return;
        if ((uint64_t{1} << bitp->width())
            <= uint64_t{VL_EDATASIZE} * nodep->fromp()->widthWords()) {
            return;  // The position cannot address past the words
        }
        if (!condp->exists([](const AstNodeExpr* exprp) { return exprp->isWide(); })) return;
        FileLine* const flp = nodep->fileline();
        bitp->unlinkFrBack();
        AstNodeExpr* const maxp
            = new AstConst{flp, AstConst::WidthedValue{}, bitp->width(), maxmsb};
        AstNodeExpr* const zerop = new AstConst{flp, AstConst::WidthedValue{}, bitp->width(), 0};
        nodep->lsbp(
            new AstCond{flp, new AstGte{flp, maxp, bitp->cloneTreePure(false)}, bitp, zerop});
    }

    // Return a reference to a new temporary, replacing 'exprp' with an assignment to it
    AstVarRef* newExprStmtTemp(AstNodeExpr*& exprp) {
        AstVar* const varp = createAddTemp(exprp);
        FileLine* const flp = exprp->fileline();
        exprp = new AstExprStmt{
            flp, new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, exprp},
            new AstVarRef{flp, varp, VAccess::READ}};
        return new AstVarRef{flp, varp, VAccess::READ};
    }

    // Whether 'exprp' is always a multiple of 'factor'
    static bool isMultipleOf(const AstNodeExpr* exprp, uint32_t factor) {
        if (const AstConst* const constp = VN_CAST(exprp, Const)) {
            return !constp->num().isFourState() && constp->num().fitsInUInt()
                   && constp->toUInt() % factor == 0;
        } else if (const AstMul* const mulp = VN_CAST(exprp, Mul)) {
            return isMultipleOf(mulp->lhsp(), factor) || isMultipleOf(mulp->rhsp(), factor);
        } else if (const AstShiftL* const shiftp = VN_CAST(exprp, ShiftL)) {
            const AstConst* const amountp = VN_CAST(shiftp->rhsp(), Const);
            return isMultipleOf(shiftp->lhsp(), factor)
                   || (amountp && !amountp->num().isFourState() && amountp->num().fitsInUInt()
                       && amountp->toUInt() < VL_IDATASIZE
                       && (1ULL << amountp->toUInt()) % factor == 0);
        } else if (const AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop)) {
            if (VN_IS(exprp, Add) || VN_IS(exprp, Sub)) {
                return isMultipleOf(biopp->lhsp(), factor) && isMultipleOf(biopp->rhsp(), factor);
            }
        } else if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
            return isMultipleOf(condp->thenp(), factor) && isMultipleOf(condp->elsep(), factor);
        } else if (VN_IS(exprp, Extend) || VN_IS(exprp, ExtendS)) {
            return isMultipleOf(VN_AS(exprp, NodeUniop)->lhsp(), factor);
        }
        return false;
    }
    // Whether 'exprp' is costly to copy: large, and containing a select guarded by this pass, as
    // in nested selects, whose copies would multiply. A temporary for a cheaper one would hide
    // it from later optimizations.
    static bool costlyToCopy(const AstNodeExpr* exprp) {
        return exprp->isLargerThan(MAX_COPIED_NODES)
               && exprp->exists([](const AstCond* condp) { return condp->user1(); });
    }
    // Return a copy of 'exprp' to use after it, or if it is not repeatable or 'once', a
    // temporary that 'exprp' becomes an assignment to
    AstNodeExpr* newExprStmtOrClone(AstNodeExpr*& exprp, bool once = false) {
        // A clone evaluates the expression again
        if (once || !exprp->isRepeatable()) return newExprStmtTemp(exprp);
        return exprp->cloneTreePure(false);
    }
    // If the value 'fromp' a select reads is impure, such as a method's result, make it a
    // temporary, so it is evaluated once whatever the position; return the assignment to it
    AstNodeStmt* newImpureValueAssign(AstNodeExpr* fromp) {
        if (fromp->isRepeatable()) return nullptr;
        FileLine* const fl = fromp->fileline();
        VNRelinker relinker;
        fromp->unlinkFrBack(&relinker);
        AstVar* const varp = createAddTemp(fromp);
        relinker.relink(new AstVarRef{fl, varp, VAccess::READ});
        return new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, fromp};
    }
    // Return 'exprp' evaluated after statements 'stmtsp', if any, through a temporary, as a
    // wide value could otherwise be computed before them
    AstNodeExpr* newAfterStmts(AstNodeStmt* stmtsp, AstNodeExpr* exprp) {
        if (!stmtsp) return exprp;
        FileLine* const fl = exprp->fileline();
        AstVar* const varp = createAddTemp(exprp);
        stmtsp->addNext(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, exprp});
        return new AstExprStmt{fl, stmtsp, new AstVarRef{fl, varp, VAccess::READ}};
    }

    // Return dynamic array or queue element index 'indexp', which is signed and narrower, or
    // wider, than 32 bits, converted to the runtime's 32-bit signed index, which selects no
    // element when negative or past the end. With 'saturate', for a slice position, also an
    // unsigned 32-bit one, one that does not fit becomes the most negative or most positive index
    // instead, so a queue slice bound past either end is limited to the queue (IEEE 1800-2023
    // 7.10.1), and every position of a padded slice stays outside the array.
    AstNodeExpr* newDynIndexp(AstNodeExpr* indexp, bool saturate = false) {
        FileLine* const flp = indexp->fileline();
        const int width = indexp->width();
        if (width < VL_IDATASIZE) return new AstExtendS{flp, indexp, VL_IDATASIZE};
        // A wider index selects an element only if it fits in 32 signed bits, that is, bits 31
        // and above are all equal; otherwise use the most negative index, which also selects no
        // element as an offset from the back, unlike -1 (IEEE 1800-2023 7.4.5, 7.10.1). An
        // offset from the back counts modulo 2**width, so an unsigned one with all those bits
        // set is negative as well.
        // The index is used twice, so use a nontrivial one through a temporary, as a clone
        // would be evaluated again, doubling nested selects at each level.
        AstNodeExpr* const valuep = VN_IS(indexp, VarRef) || VN_IS(indexp, Const)
                                        ? indexp->cloneTreePure(false)
                                        : newExprStmtTemp(indexp);
        const int highWidth = width - (VL_IDATASIZE - 1);
        AstNodeExpr* const highp = new AstSel{flp, indexp, VL_IDATASIZE - 1, highWidth};
        AstNodeExpr* const lowp = new AstSel{flp, valuep, 0, VL_IDATASIZE};
        if (saturate && !indexp->isSigned()) {
            // An unsigned position fits only if bits 31 and above are all clear
            AstNodeExpr* const fitsp
                = new AstEq{flp, highp, new AstConst{flp, AstConst::WidthedValue{}, highWidth, 0}};
            return new AstCond{flp, fitsp, lowp, newMaxDynIndexp(flp)};
        }
        // All equal, i.e. all clear or all set, if adding one leaves at most one
        AstNodeExpr* const fitsp = new AstLt{
            flp, new AstAdd{flp, highp, new AstConst{flp, AstConst::WidthedValue{}, highWidth, 1}},
            new AstConst{flp, AstConst::WidthedValue{}, highWidth, 2}};
        AstNodeExpr* elsep = newInvalidDynIndexp(flp);
        if (saturate) {
            AstNodeExpr* const signp = new AstSel{flp, valuep->cloneTreePure(false), width - 1, 1};
            elsep = new AstCond{flp, signp, elsep, newMaxDynIndexp(flp)};
        }
        return new AstCond{flp, fitsp, lowp, elsep};
    }
    // The most positive index, past the end, also as a first position of a slice
    static AstConst* newMaxDynIndexp(FileLine* flp) {
        return new AstConst{flp, AstConst::WidthedValue{}, VL_IDATASIZE,
                            (1U << (VL_IDATASIZE - 1)) - 1};
    }
    // The most negative index, which selects no element, also as an offset from the back
    static AstConst* newInvalidDynIndexp(FileLine* flp) {
        return new AstConst{flp, AstConst::WidthedValue{}, VL_IDATASIZE, 1U << (VL_IDATASIZE - 1)};
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        UINFO(4, " MOD   " << nodep);
        VL_RESTORER(m_modp);
        VL_RESTORER_CLEAR(m_emptyVarps);
        VL_RESTORER_CLEAR(m_neverFiredVarps);
        VL_RESTORER(m_constXCvt);
        VL_RESTORER(m_allowXUnique);
        auto xrandNames = std::make_unique<V3UniqueNames>(s_xrandPrefix);
        {
            m_modp = nodep;
            m_constXCvt = true;
            // Class X randomization causes Vxrand in strange places, so disable.
            // Constant pool tables (e.g. enum values) must stay constants.
            if (VN_IS(nodep, Class) || nodep->isConstPool()) m_allowXUnique = false;
            m_lvboundNames.reset();
            xrandNames.swap(m_xrandNames);
            iterateChildren(nodep);
            xrandNames.swap(m_xrandNames);
        }
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        VL_RESTORER_CLEAR(m_emptyVarps);
        m_ftaskp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstCase* nodep) override {
        iterateChildren(nodep);
        // A guard of a select in the expression may assign a temporary, as for a position
        // costly to copy; V3Case needs the expression pure (V3LiftExpr), so it is assigned to a
        // temporary before the statement
        if (nodep->exprp()->isPure()) return;
        FileLine* const fl = nodep->exprp()->fileline();
        AstNodeExpr* const exprp = nodep->exprp()->unlinkFrBack();
        AstVar* const varp = createAddTemp(exprp);
        nodep->addHereThisAsNext(
            new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, exprp});
        nodep->exprp(new AstVarRef{fl, varp, VAccess::READ});
    }
    void visit(AstCaseItem* nodep) override {
        VL_RESTORER(m_constXCvt);
        VL_RESTORER(m_caseValue);
        m_constXCvt = false;  // Avoid losing the X's in casex
        m_caseValue = true;
        iterateAndNextNull(nodep->condsp());
        m_constXCvt = true;
        m_caseValue = false;
        iterateAndNextNull(nodep->stmtsp());
    }
    void visit(AstNodeExpr* nodep) override {
        // Only a case item's value, also as a value of a condition giving it, keeps its X's,
        // which V3Case matches; an operand of anything else is converted, as it is computed
        if (!m_caseValue) {
            iterateChildren(nodep);
            return;
        }
        VL_RESTORER(m_constXCvt);
        VL_RESTORER(m_caseValue);
        m_constXCvt = true;
        m_caseValue = false;
        if (AstCond* const condp = VN_CAST(nodep, Cond)) {
            iterateAndNextNull(condp->condp());
            m_constXCvt = false;
            m_caseValue = true;
            iterateAndNextNull(condp->thenp());
            iterateAndNextNull(condp->elsep());
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstNodeDType* nodep) override {
        VL_RESTORER(m_constXCvt);
        m_constXCvt = false;  // Avoid losing the X's in casex
        iterateChildren(nodep);
    }
    void visit(AstMemberDType* nodep) override {
        VL_RESTORER(m_constXCvt);
        VL_RESTORER(m_allowXUnique);
        m_constXCvt = false;
        iterateAndNextNull(nodep->childDTypep());
        // A member's declaration initializer is an explicit value that stays a constant, as it
        // initializes each variable of the struct type, so its X bits take a constant
        // --x-assign value.
        m_constXCvt = true;
        m_allowXUnique = false;
        iterateAndNextNull(nodep->valuep());
    }
    // A nonexistent element of an associative array reads the default of its type, X for a
    // 4-state one, also for each 4-state member of an unpacked struct or element of a fixed
    // array (IEEE 1800-2023 7.8.6, Table 7-1), which V3EmitC gives as --x-assign gives X.
    // Marked before KnownVisitor makes element types 2-state.
    static bool isXDefault(const AstNodeDType* subDTypep) {
        const AstNodeDType* const dtypep = subDTypep->skipRefp();
        if (dtypep->isIntegralOrPacked()) return dtypep->isFourstate();
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType)) {
            return isXDefault(adtypep->subDTypep());
        }
        if (const AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
            for (const AstMemberDType* const itemp : sdtypep->memberspList()) {
                if (isXDefault(itemp->subDTypep())) return true;
            }
        }
        return false;
    }
    void visit(AstAssocArrayDType* nodep) override {
        if (isXDefault(nodep->subDTypep())) nodep->xDefault(true);
        visit(static_cast<AstNodeDType*>(nodep));
    }
    void visit(AstWildcardArrayDType* nodep) override {
        if (isXDefault(nodep->subDTypep())) nodep->xDefault(true);
        visit(static_cast<AstNodeDType*>(nodep));
    }
    void visit(AstVar* nodep) override {
        VL_RESTORER(m_allowXUnique);
        if (nodep->isParam() || nodep->constPoolEntry()) m_allowXUnique = false;
        iterateChildren(nodep);
    }
    void visit(AstInitialStatic* nodep) override {
        VL_RESTORER(m_allowXUnique);
        // The default value of an input port is a constant expression, as for a parameter, and
        // V3Inst applies it to the model's primary inputs when the model is constructed
        const AstAssign* const assignp = VN_CAST(nodep->stmtsp(), Assign);
        const AstVarRef* const refp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
        if (refp && refp->varp()->isInput() && refp->varp()->hasUserInit()) {
            m_allowXUnique = false;
        }
        iterateChildren(nodep);
    }
    void visitEqNeqCase(AstNodeBiop* nodep) {
        UINFO(4, " N/EQCASE->EQ " << nodep);
        V3Const::constifyEdit(nodep->lhsp());  // lhsp may change
        V3Const::constifyEdit(nodep->rhsp());  // rhsp may change
        if (VN_IS(nodep->lhsp(), Const) && VN_IS(nodep->rhsp(), Const)) {
            // Both sides are constant, node can be constant
            VL_DO_DANGLING(V3Const::constifyEdit(nodep), nodep);
            return;
        } else {
            AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
            AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
            AstNodeExpr* newp;
            // If we got ==1'bx it can never be true (but 1'bx==1'bx can be!)
            if (((VN_IS(lhsp, Const) && VN_AS(lhsp, Const)->num().isFourState())
                 || (VN_IS(rhsp, Const) && VN_AS(rhsp, Const)->num().isFourState()))) {
                newp = new AstConst(nodep->fileline(), AstConst::WidthedValue{}, 1,
                                    (VN_IS(nodep, EqCase) ? 0 : 1));
                VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
                VL_DO_DANGLING(rhsp->deleteTree(), rhsp);
            } else {
                if (VN_IS(nodep, EqCase)) {
                    newp = new AstEq{nodep->fileline(), lhsp, rhsp};
                } else {
                    newp = new AstNeq{nodep->fileline(), lhsp, rhsp};
                }
            }
            nodep->replaceWith(newp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            // Iterate tree now that we may have gotten rid of Xs
            iterateChildren(newp);
        }
    }
    void visitEqNeqWild(AstNodeBiop* nodep) {
        UINFO(4, " N/EQWILD->EQ " << nodep);
        V3Const::constifyEdit(nodep->lhsp());  // lhsp may change
        V3Const::constifyEdit(nodep->rhsp());  // rhsp may change
        if (VN_IS(nodep->lhsp(), Const) && VN_IS(nodep->rhsp(), Const)) {
            // Both sides are constant, node can be constant
            VL_DO_DANGLING(V3Const::constifyEdit(nodep), nodep);
            return;
        } else {
            AstNodeExpr* lhsp = nodep->lhsp()->unlinkFrBack();
            AstNodeExpr* rhsp = nodep->rhsp()->unlinkFrBack();
            if (const AstConst* const constp = VN_CAST(rhsp, Const)) {
                // X or Z's become mask, ala case statements.
                V3Number nummask{rhsp, rhsp->width()};
                nummask.opBitsNonXZ(constp->num());
                V3Number numval{rhsp, rhsp->width()};
                numval.opBitsOne(constp->num());
                lhsp = new AstAnd{nodep->fileline(), lhsp,
                                  new AstConst{nodep->fileline(), nummask}};
                AstNodeExpr* const valp = new AstConst{nodep->fileline(), numval};
                VL_DO_DANGLING(rhsp->deleteTree(), rhsp);
                rhsp = valp;
            } else if (rhsp->dtypep()->isFourstate()) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: RHS of ==? or !=? is fourstate but not a constant");
            }
            AstNodeExpr* newp;
            if (VN_IS(nodep, EqWild)) {
                newp = new AstEq{nodep->fileline(), lhsp, rhsp};
            } else {
                newp = new AstNeq{nodep->fileline(), lhsp, rhsp};
            }
            nodep->replaceWith(newp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            // Iterate tree now that we may have gotten rid of the compare
            iterateChildren(newp);
        }
    }

    void visit(AstEqCase* nodep) override { visitEqNeqCase(nodep); }
    void visit(AstNeqCase* nodep) override { visitEqNeqCase(nodep); }
    void visit(AstEqWild* nodep) override { visitEqNeqWild(nodep); }
    void visit(AstNeqWild* nodep) override { visitEqNeqWild(nodep); }
    void visit(AstIsUnknown* nodep) override {
        iterateChildren(nodep);
        // Ahh, we're two state, so this is easy
        UINFO(4, " ISUNKNOWN->0 " << nodep);
        AstConst* const newp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        nodep->replaceWith(newp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstCountBits* nodep) override {
        // Ahh, we're two state, so this is easy
        std::array<bool, 3> dropop;
        dropop[0] = VN_IS(nodep->rhsp(), Const) && VN_AS(nodep->rhsp(), Const)->num().isAnyX();
        dropop[1] = VN_IS(nodep->thsp(), Const) && VN_AS(nodep->thsp(), Const)->num().isAnyX();
        dropop[2] = VN_IS(nodep->fhsp(), Const) && VN_AS(nodep->fhsp(), Const)->num().isAnyX();
        UINFO(4, " COUNTBITS(" << dropop[0] << dropop[1] << dropop[2] << " " << nodep);

        AstNodeExpr* nonXp = nullptr;
        if (!dropop[0]) {
            nonXp = nodep->rhsp();
        } else if (!dropop[1]) {
            nonXp = nodep->thsp();
        } else if (!dropop[2]) {
            nonXp = nodep->fhsp();
        } else {  // Was all X-s
            UINFO(4, " COUNTBITS('x)->0 " << nodep);
            AstConst* const newp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        if (dropop[0]) {
            nodep->rhsp()->unlinkFrBack()->deleteTree();
            nodep->rhsp(nonXp->cloneTreePure(true));
        }
        if (dropop[1]) {
            nodep->thsp()->unlinkFrBack()->deleteTree();
            nodep->thsp(nonXp->cloneTreePure(true));
        }
        if (dropop[2]) {
            nodep->fhsp()->unlinkFrBack()->deleteTree();
            nodep->fhsp(nonXp->cloneTreePure(true));
        }
        iterateChildren(nodep);
    }
    void visit(AstConst* nodep) override {
        if (m_constXCvt && nodep->num().isFourState()) {
            UINFO(4, " CONST4 " << nodep);
            UINFOTREE(9, nodep, "", "Const_old");
            // CONST(num) -> VARREF(newvarp)
            //          -> VAR(newvarp)
            //          -> INITIAL(VARREF(newvarp, OR(num_No_Xs,AND(random,num_1s_Where_X))
            V3Number numb1{nodep, nodep->width()};
            numb1.opBitsOne(nodep->num());
            V3Number numbx{nodep, nodep->width()};
            numbx.opBitsXZ(nodep->num());
            if (!m_allowXUnique || v3Global.opt.xAssign() != "unique") {
                // All X bits just become 0; fastest simulation, but not nice
                V3Number numnew{nodep, numb1.width()};
                if (v3Global.opt.xAssign() == "1") {
                    numnew.opOr(numb1, numbx);
                } else {
                    numnew.opAssign(numb1);
                }
                AstConst* const newp = new AstConst{nodep->fileline(), numnew};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                UINFO(4, "   -> " << newp);
            } else {
                // Make a Vxrand variable
                // We use the special XTEMP type so it doesn't break pure functions
                UASSERT_OBJ(m_modp, nodep, "X number not under module");
                AstVar* const newvarp
                    = new AstVar{nodep->fileline(), VVarType::XTEMP, m_xrandNames->get(nullptr),
                                 VFlagLogicPacked{}, nodep->width()};
                newvarp->lifetime(VLifetime::STATIC_EXPLICIT);
                ++m_statUnkVars;
                VNRelinker replaceHandle;
                nodep->unlinkFrBack(&replaceHandle);
                AstNodeVarRef* const newref1p
                    = new AstVarRef{nodep->fileline(), newvarp, VAccess::READ};
                replaceHandle.relink(newref1p);  // Replace const with varref
                AstInitial* const newinitp = new AstInitial{
                    nodep->fileline(),
                    new AstAssign{
                        nodep->fileline(),
                        new AstVarRef{nodep->fileline(), newvarp, VAccess::WRITE},
                        new AstOr{nodep->fileline(), new AstConst{nodep->fileline(), numb1},
                                  new AstAnd{
                                      nodep->fileline(), new AstConst{nodep->fileline(), numbx},
                                      new AstVarRef{nodep->fileline(), newvarp, VAccess::READ}}}}};
                // Add inits in front of other statement.
                // In the future, we should stuff the initp into the module's constructor.
                // Must not unlink the statements, as one of them is being iterated
                AstNode* const newStmtsp = AstNode::addNext<AstNode, AstNode>(newvarp, newinitp);
                m_modp->prependStmtsp(newStmtsp);
                UINFOTREE(9, newref1p, "", "_newref");
                UINFOTREE(9, newvarp, "", "_newvar");
                UINFOTREE(9, newinitp, "", "_newini");
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
            }
        }
    }

    // Replace part-select read 'nodep' of 'maxmsb' + 1 bits, at position 'lsbp' not known to
    // keep it in range. A selection partly out of range reads its bits in range, and the others
    // as out-of-range bits (IEEE 1800-2023 11.5.1): the end of the value it overlaps, shifted
    // into place.
    void replacePartRead(AstSel* nodep, AstNodeExpr* lsbp, uint32_t maxmsb) {
        FileLine* const fl = nodep->fileline();
        const int width = nodep->widthConst();
        const int lsbWidth = lsbp->width();
        const uint32_t topLsb = maxmsb + 1 - width;  // Position of the topmost whole selection
        const auto newConst = [fl](int constWidth, uint32_t value) {
            return new AstConst{fl, AstConst::WidthedValue{}, constWidth, value};
        };
        VNRelinker replaceHandle;
        nodep->unlinkFrBack(&replaceHandle);
        // Read several times, so an impure value is read once into a temporary
        AstNodeStmt* const fromAssignp = newImpureValueAssign(nodep->fromp());
        // A position costly to copy is evaluated once, as it is used several times
        AstNodeExpr* const refp = newExprStmtOrClone(lsbp, costlyToCopy(lsbp));
        // As the select's own type: the value may be an X, of a lower select out of range,
        // already replaced by a 2-state constant
        const bool fourState = nodep->dtypep()->isFourstate();
        // A 2-state value of up to 64 bits already reads as zero above its top bit
        const bool clipsAbove = !fourState && nodep->fromp()->width() <= VL_QUADSIZE;
        AstNodeExpr* const wholep = V3Const::constifyEdit(
            new AstGte{fl, newConst(lsbWidth, clipsAbove ? maxmsb : topLsb), lsbp});
        nodep->lsbp(newIndexTrunc(refp->cloneTreePure(false), maxmsb + 1));
        // Partly below, only for a signed position, as an unsigned one is never negative: the
        // position of its top bit is less than its width less one. It cannot wrap into that.
        AstNodeExpr* belowp = nullptr;
        AstNodeExpr* lowp = nullptr;
        AstNodeExpr* upp = nullptr;
        if (refp->isSigned()) {
            AstNodeExpr* const topp
                = new AstAdd{fl, refp->cloneTreePure(false),
                             newConst(lsbWidth, static_cast<uint32_t>(width - 1))};
            topp->dtypeFrom(refp);
            AstSel* const lowSelp = new AstSel{fl, nodep->fromp()->cloneTreePure(false), 0, width};
            lowSelp->user1(true);
            upp = new AstSub{fl, newConst(lsbWidth, static_cast<uint32_t>(width - 1)),
                             topp->cloneTreePure(false)};
            upp->dtypeFrom(refp);
            lowp = new AstShiftL{fl, lowSelp, upp, width};
            // Folding the condition may delete its operands, so they are not used after
            belowp = V3Const::constifyEdit(
                new AstGte{fl, newConst(lsbWidth, static_cast<uint32_t>(width - 2)), topp});
        }
        V3Number xnum{nodep, width};
        // Bits of a 2-state vector read as zero, of a 4-state one as X
        if (fourState) xnum.setAllBitsX();
        const auto newShiftedX = [&](AstNodeExpr* shiftp, bool left) -> AstNodeExpr* {
            AstNodeExpr* const amountp
                = new AstSub{fl, newConst(shiftp->width(), static_cast<uint32_t>(width)),
                             shiftp->cloneTreePure(false)};
            amountp->dtypeFrom(shiftp);
            AstNodeExpr* const xp = new AstConst{fl, xnum};
            if (left) return new AstShiftL{fl, xp, amountp, width};
            return new AstShiftR{fl, xp, amountp, width};
        };
        AstNodeExpr* partp = new AstConst{fl, xnum};
        if (!clipsAbove) {
            // Partly above: its position is within the value
            AstSel* const highSelp = new AstSel{fl, nodep->fromp()->cloneTreePure(false),
                                                static_cast<int>(topLsb), width};
            highSelp->user1(true);
            AstNodeExpr* const downp
                = new AstSub{fl, refp->cloneTreePure(false), newConst(lsbWidth, topLsb)};
            downp->dtypeFrom(refp);
            AstNodeExpr* highp = new AstShiftR{fl, highSelp, downp, width};
            if (fourState) highp = new AstOr{fl, highp, newShiftedX(downp, true)};
            AstNodeExpr* const abovep = V3Const::constifyEdit(
                new AstGte{fl, newConst(lsbWidth, maxmsb), refp->cloneTreePure(false)});
            partp = new AstCond{fl, abovep, highp, partp};
        }
        if (belowp) {
            if (fourState) lowp = new AstOr{fl, lowp, newShiftedX(upp, false)};
            partp = new AstCond{fl, belowp, lowp, partp};
        }
        VL_DO_DANGLING(refp->deleteTree(), refp);
        AstNodeExpr* const newp = new AstCond{fl, wholep, nodep, partp};
        newp->user1(true);
        replaceHandle.relink(newAfterStmts(fromAssignp, newp));
        // Added X's, tristate them too
        iterate(newp);
    }

    // Replace read 'nodep' at position 'lsbp', wider than its value of 'valueWidth' bits, which
    // V3Width may have padded. Its bits in range are the value's, with bits out of range on
    // either side (IEEE 1800-2023 11.5.1), so it selects from the value padded by its width on
    // both sides, if it overlaps the value.
    void replaceWidePartRead(AstSel* nodep, AstNodeExpr* lsbp, int valueWidth) {
        FileLine* const fl = nodep->fileline();
        const int width = nodep->widthConst();
        const bool fourState = nodep->dtypep()->isFourstate();
        VNRelinker replaceHandle;
        nodep->unlinkFrBack(&replaceHandle);
        AstNodeStmt* stmtsp = newImpureValueAssign(nodep->fromp());
        AstNodeExpr* valuep = nodep->fromp()->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        // The position is used several times, so one not repeatable or costly to copy is
        // assigned once to a temporary, after the value
        AstNodeExpr* refp = lsbp;
        if (!lsbp->isRepeatable() || costlyToCopy(lsbp)) {
            AstVar* const varp = createAddTemp(lsbp);
            AstNodeStmt* const assignp
                = new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, lsbp};
            stmtsp = stmtsp ? AstNode::addNext(stmtsp, assignp) : assignp;
            refp = new AstVarRef{fl, varp, VAccess::READ};
        }
        if (valuep->width() > valueWidth) {
            valuep = new AstSel{fl, valuep, 0, valueWidth};
            valuep->user1(true);  // In range
        }
        V3Number xnum{fl, width, 0};
        // Bits of a 2-state vector read as zero, of a 4-state one as X
        if (fourState) xnum.setAllBitsX();
        const int paddedWidth = valueWidth + 2 * width;
        AstNodeExpr* const lowp = new AstConcat{fl, valuep, new AstConst{fl, xnum}};
        lowp->dtypeSetBitOrLogicSized(valueWidth + width, VSigning::UNSIGNED, fourState);
        AstNodeExpr* const paddedp = new AstConcat{fl, new AstConst{fl, xnum}, lowp};
        paddedp->dtypeSetBitOrLogicSized(paddedWidth, VSigning::UNSIGNED, fourState);
        // The position in the padded value, signed, wide enough not to wrap
        const int posWidth = std::max(lsbp->width(), V3Number::log2b(paddedWidth) + 1) + 2;
        const auto newConst = [fl, posWidth](uint32_t value) {
            AstConst* const constp = new AstConst{fl, AstConst::WidthedValue{}, posWidth, value};
            constp->dtypeSetLogicSized(posWidth, VSigning::SIGNED);
            return constp;
        };
        // A constant is signed as its number, as V3Width may give a positive one a signed type
        const AstConst* const constp = VN_CAST(refp, Const);
        const bool isSigned = constp ? constp->num().isSigned() : refp->isSigned();
        const auto newPadPosition = [&](AstNodeExpr* posp) -> AstNodeExpr* {
            AstNodeExpr* extendp;
            if (isSigned) {
                extendp = new AstExtendS{fl, posp, posWidth};
            } else {
                extendp = new AstExtend{fl, posp, posWidth};
            }
            extendp->dtypeSetLogicSized(posWidth, VSigning::SIGNED);
            AstNodeExpr* const addp = new AstAdd{fl, extendp, newConst(width)};
            addp->dtypeSetLogicSized(posWidth, VSigning::SIGNED);
            return addp;
        };
        AstNodeExpr* const abovep
            = new AstGtS{fl, newPadPosition(refp->cloneTreePure(false)), newConst(0)};
        abovep->dtypeSetBit();
        AstNodeExpr* const belowp
            = new AstLtS{fl, newPadPosition(refp->cloneTreePure(false)),
                         newConst(static_cast<uint32_t>(valueWidth + width))};
        belowp->dtypeSetBit();
        AstNodeExpr* const overlapp = new AstAnd{fl, abovep, belowp};
        overlapp->dtypeSetBit();
        AstSel* const selp
            = new AstSel{fl, paddedp, newIndexTrunc(newPadPosition(refp), paddedWidth), width};
        // In range when it overlaps, the only case the condition reads it
        selp->user1(true);
        AstNodeExpr* const newp = new AstCond{fl, overlapp, selp, new AstConst{fl, xnum}};
        newp->user1(true);
        replaceHandle.relink(newAfterStmts(stmtsp, newp));
        // Added X's, tristate them too
        iterate(newp);
    }

    // A write of 'width' bits of 'selp' outside its storage, to a new temporary variable
    AstVarRef* newOutsideBitsp(AstSel* selp, int64_t width) {
        FileLine* const fl = selp->fileline();
        AstNodeDType* const dtypep
            = selp->findBitOrLogicDType(static_cast<int>(width), static_cast<int>(width),
                                        VSigning::UNSIGNED, selp->dtypep()->isFourstate());
        AstVar* const varp
            = new AstVar{fl, VVarType::MODULETEMP, m_lvboundNames.get(selp), dtypep};
        addVar(varp);
        return new AstVarRef{fl, varp, VAccess::WRITE};
    }
    // Replace part-select write 'nodep' of 'maxmsb' + 1 bits, at position 'lsbp' not known to
    // keep it in range, so it writes only its bits in range (IEEE 1800-2023 11.5.1), of the
    // matching bits of the value assigned. Return whether replaced, taking 'lsbp'; else the
    // write is only guarded by its position.
    bool replacePartWrite(AstSel* nodep, AstNodeExpr* lsbp, uint32_t maxmsb) {
        // A release of a constant part-select is narrowed as its force is
        AstRelease* const releasep = VN_CAST(nodep->backp(), Release);
        AstNodeAssign* const assignp = VN_CAST(nodep->backp(), NodeAssign);
        // An output or inout argument of a call
        AstArg* const argp = VN_CAST(nodep->backp(), Arg);
        // An output argument, which V3Task's copy-out assignment writes
        const bool outArg = m_outArgps.count(nodep);
        if (!argp
            && (releasep ? releasep->lhsp() != nodep : !assignp || assignp->lhsp() != nodep)) {
            return false;
        }
        FileLine* const fl = nodep->fileline();
        const int width = nodep->widthConst();
        const int64_t valueWidth = int64_t{maxmsb} + 1;
        if (const AstConst* const constp = VN_CAST(lsbp, Const)) {
            const V3Number& num = constp->num();
            if (num.isFourState()) return false;
            int64_t lsb;
            if (num.isSigned() && num.isNegative()) {
                V3Number magnitude{nodep, num.width()};
                magnitude.opNegate(num);
                if (!magnitude.fitsInUInt()) return false;
                lsb = -int64_t{magnitude.toUInt()};
            } else if (num.fitsInUInt()) {
                lsb = num.toUInt();
            } else {
                return false;
            }
            const int64_t low = std::max<int64_t>(lsb, 0);
            const int64_t high = std::min<int64_t>(lsb + width, valueWidth);
            if (high <= low) return false;  // Wholly out of range
            const int count = static_cast<int>(high - low);
            AstSel* const newp
                = new AstSel{fl, nodep->fromp()->unlinkFrBack(), static_cast<int>(low), count};
            newp->user1(true);
            if (argp) {
                // The call writes the bits outside the storage to temporaries, discarded
                AstNodeExpr* targetp = newp;
                if (low > lsb) {
                    targetp = new AstConcat{fl, targetp, newOutsideBitsp(nodep, low - lsb)};
                }
                if (lsb + width > high) {
                    targetp
                        = new AstConcat{fl, newOutsideBitsp(nodep, lsb + width - high), targetp};
                }
                nodep->replaceWith(targetp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                VL_DO_DANGLING(lsbp->deleteTree(), lsbp);
                return true;
            }
            nodep->replaceWith(newp);
            if (assignp) {
                // Of a value with statements lifted from it (V3LiftExpr), the result is selected
                AstExprStmt* const exprStmtp = VN_CAST(assignp->rhsp(), ExprStmt);
                AstNodeExpr* const valuep = exprStmtp ? exprStmtp->resultp() : assignp->rhsp();
                VNRelinker relinker;
                valuep->unlinkFrBack(&relinker);
                AstSel* const valueSelp
                    = new AstSel{fl, valuep, static_cast<int>(low - lsb), count};
                relinker.relink(valueSelp);
                if (exprStmtp) exprStmtp->dtypeFrom(valueSelp);
            }
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            VL_DO_DANGLING(lsbp->deleteTree(), lsbp);
            return true;
        }
        // A variable position, of a blocking, nonblocking or continuous assignment or of an
        // output argument: marked, to write only the bits in range at runtime
        // (VL_ASSIGNSEL_PARTIAL_*). An intra-assignment delay keeps the marked write, as
        // V3Timing captures its position then.
        if (!outArg
            && (argp
                || (!VN_IS(assignp, Assign) && !VN_IS(assignp, AssignDly)
                    && !VN_IS(assignp, AssignW)))) {
            return false;
        }
        if (valueWidth + width >= AstSel::FAR_POSITION) return false;
        // The position as a 64-bit signed integer, as the write takes it at runtime
        // (VL_ASSIGNSEL_PARTIAL_*). An unsigned one is extended so it does not wrap; a wider one
        // not fitting becomes the most negative, out of range like it.
        const bool fourstate = lsbp->isFourstateOrNoDtype();
        AstNodeExpr* posp = lsbp;
        if (!posp->isSigned() && posp->width() < VL_QUADSIZE) {
            // Zero-extended straight to 64 bits, as it fits
            posp = new AstExtend{fl, posp, VL_QUADSIZE};
            posp->dtypeSetBitOrLogicSized(VL_QUADSIZE, VSigning::SIGNED, fourstate);
        } else if (!posp->isSigned()) {
            posp = new AstExtend{fl, posp, posp->width() + 1};
            posp->dtypeSetBitOrLogicSized(posp->width(), VSigning::SIGNED, fourstate);
        }
        if (posp->width() > VL_QUADSIZE) {
            // An output argument's copy-out assignment is not made yet to hold the read before
            // it, so its position, repeatable after V3LiftExpr, is copied
            if (!posp->isRepeatable() || (!outArg && costlyToCopy(posp))) {
                AstVar* const varp = createAddTemp(posp);
                assignp->addHereThisAsNext(
                    new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, posp});
                posp = new AstVarRef{fl, varp, VAccess::READ};
            }
            const auto newLow = [&]() {
                AstNodeExpr* const lowp
                    = new AstSel{fl, posp->cloneTreePure(false), 0, VL_QUADSIZE};
                lowp->dtypeSetBitOrLogicSized(VL_QUADSIZE, VSigning::SIGNED, fourstate);
                return lowp;
            };
            AstNodeExpr* const extendedp = new AstExtendS{fl, newLow(), posp->width()};
            extendedp->dtypeFrom(posp);
            V3Number mostNegative{nodep, VL_QUADSIZE};
            mostNegative.setBit(VL_QUADSIZE - 1, 1);
            mostNegative.isSigned(true);
            AstNodeExpr* const fitp
                = new AstCond{fl, new AstEq{fl, extendedp, posp->cloneTreePure(false)}, newLow(),
                              new AstConst{fl, mostNegative}};
            fitp->dtypeSetBitOrLogicSized(VL_QUADSIZE, VSigning::SIGNED, fourstate);
            VL_DO_DANGLING(pushDeletep(posp), posp);
            posp = fitp;
        } else if (posp->width() < VL_QUADSIZE) {
            posp = new AstExtendS{fl, posp, VL_QUADSIZE};
            posp->dtypeSetBitOrLogicSized(VL_QUADSIZE, VSigning::SIGNED, fourstate);
        }
        nodep->lsbp(posp);
        nodep->partialWrite(true);
        ++m_statPartWrites;
        return true;
    }

    void visit(AstSel* nodep) override {
        iterateChildren(nodep);
        if (!nodep->user1SetOnce()) {
            // Guard against reading/writing past end of bit vector array
            // Not a select of a method's result, such as a queue's popped element, though the
            // method writes its object
            const bool lvalue = nodep->isLValue();
            // Find range of dtype we are selecting from
            // Similar code in V3Const::warnSelect
            // Reading the padding of a value narrower than the selection is as reading out of
            // range
            const int valueWidth = nodep->valueWidth() && !lvalue
                                       ? nodep->valueWidth()
                                       : nodep->fromp()->dtypep()->width();
            const uint32_t maxmsb = valueWidth - 1;
            UINFOTREE(9, nodep, "", "sel_old");

            // If (maxmsb >= selected), we're in bound
            // See if the condition is constant true (e.g. always in bound due to constant select)
            // Note below has null backp(); the Edit function knows how to deal with that.
            AstConst* const maxmsbConstp = new AstConst{
                nodep->fileline(), AstConst::WidthedValue{}, nodep->lsbp()->width(), maxmsb};
            AstNodeExpr* lsbp = V3Const::constifyEdit(nodep->lsbp()->unlinkFrBack());
            int64_t lo = 0;
            int64_t hi = 0;
            if (maxmsb + 1 >= static_cast<uint32_t>(nodep->widthConst())
                && (V3Unknown::staticMax(lsbp) <= maxmsb + 1 - nodep->widthConst()
                    || (lsbp->isSigned() && staticRange(lsbp, lo, hi) && lo >= 0
                        && hi <= static_cast<int64_t>(maxmsb) + 1 - nodep->widthConst()))) {
                // We don't need to add a conditional; the whole selection is in range
                VL_DO_DANGLING(maxmsbConstp->deleteTree(), maxmsbConstp);
                nodep->lsbp(newIndexTrunc(lsbp, maxmsb + 1));
                return;
            }
            if (!lvalue && static_cast<uint32_t>(nodep->widthConst()) > maxmsb + 1) {
                VL_DO_DANGLING(maxmsbConstp->deleteTree(), maxmsbConstp);
                ++m_statPartReads;
                replaceWidePartRead(nodep, lsbp, static_cast<int>(maxmsb + 1));
                return;
            }
            // A selection aligned to its width keeps the check of its position only, as it is
            // never partly in range: an element of a packed array, the only select whose width
            // is its declared element width, whose position V3WidthSel computes as a multiple
            // of that width without wrapping, or as a constant out of range; or one at a
            // multiple of its power-of-two width, which survives wrapping arithmetic
            const uint32_t selWidth = nodep->widthConst();
            if (const AstConst* const constp = VN_CAST(lsbp, Const)) {
                UASSERT_OBJ(static_cast<uint32_t>(nodep->declElWidth()) != selWidth
                                || selWidth == 1 || !constp->num().fitsInUInt()
                                || constp->toUInt() > maxmsb || constp->toUInt() % selWidth == 0,
                            nodep, "Packed array element at a position within it");
            }
            const bool part = selWidth > 1;
            const bool aligned
                = part && maxmsb + 1 >= selWidth && (maxmsb + 1) % selWidth == 0
                  && (static_cast<uint32_t>(nodep->declElWidth()) == selWidth
                      || ((selWidth & (selWidth - 1)) == 0 && isMultipleOf(lsbp, selWidth)));
            // A write that may be partly in range
            if (lvalue && part && !aligned && replacePartWrite(nodep, lsbp, maxmsb)) {
                VL_DO_DANGLING(maxmsbConstp->deleteTree(), maxmsbConstp);
                return;
            }
            const bool partRead = !lvalue && part && maxmsb + 1 >= selWidth;
            if (partRead && !aligned) {
                VL_DO_DANGLING(maxmsbConstp->deleteTree(), maxmsbConstp);
                ++m_statPartReads;
                replacePartRead(nodep, lsbp, maxmsb);
                return;
            }
            // A position costly to copy is evaluated once, as it is used twice
            nodep->lsbp(newIndexTrunc(newExprStmtOrClone(lsbp, costlyToCopy(lsbp)), maxmsb + 1));
            AstNodeExpr* condp
                = V3Const::constifyEdit(new AstGte{nodep->fileline(), maxmsbConstp, lsbp});
            if (condp->isNeqZero()) {
                // The position is in range, which is all this checks
                VL_DO_DANGLING(condp->deleteTree(), condp);
                return;
            }
            if (!lvalue) {
                // SEL(...) -> COND(LTE(bit<=maxmsb), SEL(...), {width{1'bx}}), or zeros if 2-state
                VNRelinker replaceHandle;
                nodep->unlinkFrBack(&replaceHandle);
                AstNodeStmt* const fromAssignp = newImpureValueAssign(nodep->fromp());
                // Out-of-range read is x for a 4-state value, else 0 (IEEE 1800-2023 11.5.1)
                V3Number xnum{nodep, nodep->width()};  // Zero
                if (nodep->dtypep()->isFourstate()) xnum.setAllBitsX();
                AstNodeExpr* const xexprp = new AstConst{nodep->fileline(), xnum};
                AstNodeExpr* const newp = [&]() -> AstNodeExpr* {
                    if (condp->isZero()) {
                        VL_DO_DANGLING(condp->deleteTree(), condp);
                        VL_DO_DANGLING(nodep->deleteTree(), nodep);
                        return xexprp;
                    }
                    AstCond* const guardp = new AstCond{nodep->fileline(), condp, nodep, xexprp};
                    guardp->user1(true);
                    return guardp;
                }();
                UINFOTREE(9, newp, "", "_new");
                // Link in conditional
                replaceHandle.relink(newAfterStmts(fromAssignp, newp));
                // Added X's, tristate them too
                iterate(newp);
            } else {  // lvalue
                keepGuardedPositionInWords(nodep, condp, maxmsb);
                replaceBoundLvalue(nodep, condp);
            }
        }
    }

    void visit(AstSliceSel* nodep) override {
        iterateChildren(nodep);
        if (nodep->user1SetOnce()) return;
        // A slice not entirely within the array is treated as an invalid index
        // (IEEE 1800-2023 7.4.5), for both reads and writes
        FileLine* const fl = nodep->fileline();
        const AstUnpackArrayDType* const adtypep
            = VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
        AstConst* const maxLsbp = new AstConst{
            fl, AstConst::WidthedValue{}, nodep->lsbp()->width(),
            static_cast<uint32_t>(adtypep->elementsConst() - nodep->declRange().elements())};
        AstNodeExpr* lsbp = V3Const::constifyEdit(nodep->lsbp()->unlinkFrBack());
        AstNodeExpr* condp = nullptr;
        if (V3Unknown::staticMax(lsbp) <= maxLsbp->num().toUQuad()) {
            VL_DO_DANGLING(maxLsbp->deleteTree(), maxLsbp);
        } else {
            AstNodeExpr* const indexp = newExprStmtOrClone(lsbp);
            condp = new AstGte{fl, maxLsbp, lsbp};
            lsbp = indexp;
        }
        // The position is within the array when used, so it fits in 32 bits
        if (lsbp->width() > 32) lsbp = new AstSel{fl, lsbp, 0, 32};
        nodep->lsbp(lsbp);
        if (!condp) return;
        const AstNodeVarRef* const varrefp = VN_CAST(nodep->fromp()->baseFromp(true), NodeVarRef);
        if (varrefp && varrefp->access().isWriteOrRW()) {
            replaceBoundLvalue(nodep, condp);
        } else {
            // Reading an invalid slice gives the initial value of a variable of its type
            VNRelinker replaceHandle;
            nodep->unlinkFrBack(&replaceHandle);
            AstVarRef* const defaultp = new AstVarRef{fl, createAddTemp(nodep), VAccess::READ};
            replaceHandle.relink(new AstCond{fl, condp, nodep, defaultp});
        }
    }

    void visit(AstNodeFTaskRef* nodep) override {
        VL_RESTORER_CLEAR(m_outArgps);
        // An element passed by reference is an lvalue, even to a 'const ref' argument, which
        // only reads it (IEEE 1800-2023 13.5.2), and so is each element of an outer dimension,
        // of any array kind, or struct it is selected from, e.g. 'a[i][j]', 'q[i][k][j]' of
        // 'q[3][$][2]', or 'a[i].m'. Index expressions keep their form as reads.
        for (const auto& tconnect :
             V3Task::taskConnects(nodep, nodep->taskp()->declsp(), nullptr, false)) {
            if (tconnect.first->isWritable() && !tconnect.first->isNonOutput()) {
                m_outArgps.emplace(tconnect.second->exprp());
            }
            if (!tconnect.first->isRef() && !tconnect.first->isConstRef()) continue;
            for (AstNodeExpr* exprp = tconnect.second->exprp(); exprp;) {
                if (AstArraySel* const selp = VN_CAST(exprp, ArraySel)) selp->user3(true);
                if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                    exprp = selp->fromp();
                } else if (AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                    exprp = selp->fromp();
                } else {
                    break;
                }
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstArraySel* nodep) override {
        // A constant index with X or Z selects no element (IEEE 1800-2023 7.4.5); its X or Z
        // bits are replaced when iterating
        const AstConst* const constIndexp = VN_CAST(nodep->bitp(), Const);
        const bool xIndex = constIndexp && constIndexp->num().isFourState();
        iterateChildren(nodep);
        if (!nodep->user1SetOnce()) {
            UINFOTREE(9, nodep, "", "in");
            // Guard against reading/writing past end of arrays
            // Not a select of a method's result, such as a queue's popped element, though the
            // method writes its object
            const bool lvalue = nodep->user3() || nodep->isLValue();
            // Find range of dtype we are selecting from
            int declElements = -1;
            AstNodeDType* const dtypep = nodep->fromp()->dtypep()->skipRefp();
            UASSERT_OBJ(dtypep, nodep, "Select of non-selectable type");
            const AstNodeArrayDType* const adtypep = VN_CAST(dtypep, NodeArrayDType);
            UASSERT_OBJ(adtypep, nodep, "Select from non-array " << dtypep->prettyTypeNameQ());
            declElements = adtypep->elementsConst();
            UINFOTREE(9, nodep, "", "arraysel_old");

            // If value MODDIV constant, where constant <= declElements, known ok
            // V3Random makes these to intentionally prevent exceeding enum array bounds.
            if (const AstModDiv* const moddivp = VN_CAST(nodep->bitp(), ModDiv)) {
                if (const AstConst* const modconstp = VN_CAST(moddivp->rhsp(), Const)) {
                    if (modconstp->width() <= 32
                        && modconstp->toUInt() <= static_cast<uint32_t>(declElements)) {
                        UINFO(9, "arraysel mod const " << declElements
                                                       << " >= " << modconstp->toUInt());
                        return;
                    }
                }
            }

            // See if the condition is constant true
            AstConst* const declElementsp
                = new AstConst{nodep->fileline(), AstConst::WidthedValue{}, nodep->bitp()->width(),
                               static_cast<uint32_t>(declElements - 1)};
            AstNodeExpr* bitp = V3Const::constifyEdit(nodep->bitp()->unlinkFrBack());
            if (!xIndex && V3Unknown::staticMax(bitp) <= static_cast<uint64_t>(declElements - 1)) {
                // We don't need to add a conditional; we know the existing expression is ok
                VL_DO_DANGLING(declElementsp->deleteTree(), declElementsp);
                nodep->bitp(newIndexTrunc(bitp, declElements));
                return;
            }
            nodep->bitp(newIndexTrunc(newExprStmtOrClone(bitp), declElements));
            AstNodeExpr* condp = new AstGte{nodep->fileline(), declElementsp, bitp};
            if (xIndex) {
                VL_DO_DANGLING(condp->deleteTree(), condp);
                condp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
            }
            // The value read: this element, or for an element of an outer dimension, the
            // element, or struct member or bits of it, selected. Not a class member, which is
            // not part of the array's value.
            AstNodeExpr* readp = nodep;
            if (!lvalue) {
                while (AstNodeExpr* const abovep = selectOfp(readp)) {
                    // The condition below would skip an impure index; V3LiftExpr lifts them
                    // out of statements
                    if (!abovep->isPure()) break;
                    readp = abovep;
                }
            }
            // Preserve declaration initializers and their containing-member overrides on the
            // pure selected path without broadening whole-aggregate default eligibility.
            if (!lvalue) convertMemberInitializers(nodep->dtypep());
            // An unpacked union read whole, also within a struct read whole, reads as a variable
            // of its type never written, not the element at index 0. A member read through it
            // keeps the default of the member's own type.
            const auto otherDefaultp = [&](AstNodeDType* dtypep) -> AstNodeExpr* {
                if (VN_IS(dtypep, UnionDType) && !containsDType(readp->dtypep(), dtypep)) {
                    return nullptr;
                }
                return newOtherDefaultp(nodep->fileline(), dtypep, isTestedEvent(readp));
            };
            AstNodeExpr* const defaultp
                = lvalue ? nullptr
                         : V3Const::newSelectedDefaultp(readp, nodep, m_memberMap, otherDefaultp);
            if (defaultp) {
                // ARRAYSEL(...) -> COND(LT(bit<maxbit), ARRAYSEL(...), {width{1'bx}})
                VNRelinker replaceHandle;
                readp->unlinkFrBack(&replaceHandle);
                FileLine* const fl = readp->fileline();
                AstNodeExpr* valuep = readp;
                AstNodeStmt* stmtsp = nullptr;
                if (!nodep->fromp()->isRepeatable()) {
                    // An impure array, such as a method's result, is selected from at an index
                    // kept in range, so is evaluated whatever the index, as copying it whole
                    // could evaluate it per element
                    AstVar* const inRangep = createAddTemp(condp);
                    stmtsp = new AstAssign{fl, new AstVarRef{fl, inRangep, VAccess::WRITE}, condp};
                    AstNodeExpr* const indexp = nodep->bitp()->unlinkFrBack();
                    nodep->bitp(new AstCond{
                        fl, new AstVarRef{fl, inRangep, VAccess::READ}, indexp,
                        new AstConst{fl, AstConst::WidthedValue{}, indexp->width(), 0}});
                    AstVar* const elementp = createAddTemp(readp);
                    stmtsp->addNext(
                        new AstAssign{fl, new AstVarRef{fl, elementp, VAccess::WRITE}, readp});
                    condp = new AstVarRef{fl, inRangep, VAccess::READ};
                    valuep = new AstVarRef{fl, elementp, VAccess::READ};
                }
                AstCond* const newp = new AstCond{fl, condp, valuep, defaultp};
                newp->user1(true);
                UINFOTREE(9, newp, "", "_new");
                // Link in conditional, can blow away temp xor
                replaceHandle.relink(newAfterStmts(stmtsp, newp));
                // Added X's, tristate them too. An ancestor's Cond is visited when iteration
                // continues with it, after the ancestor's own visit, which has not finished.
                if (readp == nodep) iterate(newp);
            } else if (!lvalue) {  // No default value, just use zero
                // ARRAYSEL(...) -> ARRAYSEL(COND(LT(bit<maxbit), bit, 0))
                VNRelinker replaceHandle;
                AstNodeExpr* const asBitp = nodep->bitp()->unlinkFrBack(&replaceHandle);
                AstNodeExpr* const newp
                    = new AstCond{asBitp->fileline(), condp, asBitp,
                                  new AstConst{asBitp->fileline(), AstConst::WidthedValue{},
                                               asBitp->width(), 0}};
                newp->user1(true);
                // Added X's, tristate them too
                UINFOTREE(9, newp, "", "_new");
                replaceHandle.relink(newp);
                iterate(newp);
            } else {  // lvalue
                replaceBoundLvalue(nodep, condp);
            }
        }
    }
    void visit(AstDynArraySel* nodep) override { visitDynSel(nodep); }
    void visit(AstQueueSel* nodep) override { visitDynSel(nodep); }
    // Element of a dynamic array or queue: convert the index to the runtime's 32-bit index. A
    // 32-bit unsigned index past the int range wraps to negative, which as an element index or
    // offset from the back selects no element, as it should.
    void visitDynSel(AstNodeSel* nodep) {
        // An index with X or Z bits selects no element: a read gives the default value and a
        // write is ignored (IEEE 1800-2023 7.4.5)
        if (AstConst* const constp = VN_CAST(nodep->bitp(), Const)) {
            if (constp->num().isFourState()) {
                constp->replaceWith(newInvalidDynIndexp(constp->fileline()));
                VL_DO_DANGLING(pushDeletep(constp), constp);
                iterateChildren(nodep);
                return;
            }
        }
        iterateChildren(nodep);
        AstNodeExpr* const indexp = nodep->bitp();
        // A narrower unsigned index is zero extended by the C++ conversion
        if (indexp->width() < VL_IDATASIZE ? !indexp->isSigned()
                                           : indexp->width() == VL_IDATASIZE) {
            return;
        }
        VNRelinker relinkHandle;
        indexp->unlinkFrBack(&relinkHandle);
        relinkHandle.relink(newDynIndexp(indexp));
    }
    // Number of leading arguments of slice 'nodep' that index a dynamic array or queue: its
    // positions
    static int dynIndexArgs(const AstCMethodHard* nodep) {
        const AstNodeDType* const fromDtypep = nodep->fromp()->dtypep()->skipRefp();
        if (!VN_IS(fromDtypep, DynArrayDType) && !VN_IS(fromDtypep, QueueDType)) return 0;
        switch (nodep->method()) {
        case VCMethod::DYN_SLICE:
        case VCMethod::DYN_SLICE_BACK_BACK:
        case VCMethod::DYN_SLICE_FRONT_BACK:
        case VCMethod::DYN_SLICE_PAD:
        case VCMethod::DYN_SLICE_PAD_BACK_BACK:
        case VCMethod::DYN_SLICE_PAD_FRONT_BACK:
        case VCMethod::DYN_SLICE_ASSIGN:
        case VCMethod::DYN_SLICE_ASSIGN_BACK_BACK:
        case VCMethod::DYN_SLICE_ASSIGN_FRONT_BACK: return 2;
        case VCMethod::DYN_SLICE_PLUS:
        case VCMethod::DYN_SLICE_PLUS_BACK:
        case VCMethod::DYN_SLICE_PLUS_PAD:
        case VCMethod::DYN_SLICE_ASSIGN_PLUS:
        case VCMethod::DYN_SLICE_ASSIGN_PLUS_BACK:
        case VCMethod::DYN_SLICE_ASSIGN_PLUS_PAD: return 1;  // Then the constant width
        default: return 0;
        }
    }
    // Whether X or Z in argument 'n' of slice method 'method' becomes the most positive index,
    // rather than the most negative one, so the slice selects no element (IEEE 1800-2023
    // 7.10.1): a first position, or a last position counted from the back
    static bool sliceArgHigh(VCMethod method, int n) {
        switch (method) {
        case VCMethod::DYN_SLICE:
        case VCMethod::DYN_SLICE_ASSIGN:
        case VCMethod::DYN_SLICE_PAD: return n == 0;
        case VCMethod::DYN_SLICE_FRONT_BACK:
        case VCMethod::DYN_SLICE_ASSIGN_FRONT_BACK:
        case VCMethod::DYN_SLICE_PAD_FRONT_BACK: return true;
        case VCMethod::DYN_SLICE_BACK_BACK:
        case VCMethod::DYN_SLICE_ASSIGN_BACK_BACK:
        case VCMethod::DYN_SLICE_PAD_BACK_BACK: return n == 1;
        default: return false;
        }
    }
    static AstNodeExpr* indexArgp(AstCMethodHard* nodep, int n) {
        AstNodeExpr* pinp = nodep->pinsp();
        for (; n > 0; --n) pinp = VN_AS(pinp->nextp(), NodeExpr);
        return pinp;
    }
    void visit(AstCMethodHard* nodep) override {
        // No element exists at an associative array index with X or Z bits, so exists() returns
        // 0 and delete() does nothing (IEEE 1800-2023 7.8.6, 7.9.2, 7.9.3)
        const bool exists = nodep->method() == VCMethod::ASSOC_EXISTS;
        if ((exists || nodep->method() == VCMethod::ASSOC_ERASE)
            && isFourStateAssocIndex(nodep->pinsp())) {
            replaceAssocMethod(nodep, exists);
            return;
        }
        const int indexes = dynIndexArgs(nodep);
        // A slice with a position with X or Z bits selects no element (IEEE 1800-2023 7.10.1)
        // Indexes replaced as unknown, which need no conversion
        std::array<bool, 2> unknown{};
        for (int n = 0; n < indexes; ++n) {
            if (AstConst* const constp = VN_CAST(indexArgp(nodep, n), Const)) {
                if (constp->num().isFourState()) {
                    unknown[n] = true;
                    FileLine* const flp = constp->fileline();
                    constp->replaceWith(sliceArgHigh(nodep->method(), n)
                                            ? newMaxDynIndexp(flp)
                                            : newInvalidDynIndexp(flp));
                    VL_DO_DANGLING(pushDeletep(constp), constp);
                }
            }
        }
        iterateChildren(nodep);
        for (int n = 0; n < indexes; ++n) {
            if (unknown[n]) continue;
            AstNodeExpr* const indexp = indexArgp(nodep, n);
            // A narrower unsigned position is zero extended by the C++ conversion. A 32-bit
            // unsigned one past the int range would wrap to negative, so saturates.
            if (indexp->width() < VL_IDATASIZE
                    ? !indexp->isSigned()
                    : indexp->width() == VL_IDATASIZE && indexp->isSigned()) {
                continue;
            }
            VNRelinker relinkHandle;
            indexp->unlinkFrBack(&relinkHandle);
            relinkHandle.relink(newDynIndexp(indexp, true));
        }
    }
    // Whether associative array index 'indexp' is a constant with X or Z bits, also under its
    // cast to the key type or its conversion to a wildcard key
    static bool isFourStateAssocIndex(const AstNodeExpr* indexp) {
        while (const AstNodeUniop* const castp = VN_CAST(indexp, NodeUniop)) {
            if (!VN_IS(castp, Extend) && !VN_IS(castp, ExtendS) && !VN_IS(castp, CCast)
                && !VN_IS(castp, CvtWildcardKey))
                break;
            indexp = castp->lhsp();
        }
        const AstConst* const constp = VN_CAST(indexp, Const);
        return constp && constp->num().isFourState();
    }
    // Replace associative array method 'nodep', exists() if 'exists' else delete(), given such an
    // index
    void replaceAssocMethod(AstCMethodHard* nodep, bool exists) {
        if (exists) {
            nodep->v3warn(SELRANGE, "Associative array index has X or Z bits, so exists() returns"
                                    " 0 (IEEE 1800-2023 7.8.6).");
            AstConst* const newp
                = new AstConst{nodep->fileline(), AstConst::WidthedValue{}, nodep->width(), 0};
            newp->dtypeFrom(nodep);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        nodep->v3warn(SELRANGE, "Associative array index has X or Z bits, so delete() does"
                                " nothing (IEEE 1800-2023 7.8.6).");
        AstStmtExpr* const stmtp = VN_AS(nodep->backp(), StmtExpr);
        VL_DO_DANGLING(pushDeletep(stmtp->unlinkFrBack()), stmtp);
    }
    // An associative array element whose index has X or Z bits, which is invalid: a read gives
    // the default value, and a write is ignored, through a temporary (IEEE 1800-2023 7.8.6)
    void visitAssocElement(AstNodeSel* nodep) {
        if (!isFourStateAssocIndex(nodep->bitp())) {
            iterateChildren(nodep);
            return;
        }
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* newp;
        if (nodep->isLValue()) {
            nodep->v3warn(SELRANGE, "Associative array index has X or Z bits, so the write is"
                                    " ignored (IEEE 1800-2023 7.8.6).");
            newp = new AstVarRef{flp, createAddTemp(nodep), nodep->getVAccessRecurse()};
        } else {
            nodep->v3warn(SELRANGE, "Associative array index has X or Z bits, so the read returns"
                                    " the default value (IEEE 1800-2023 7.8.6).");
            AstCMethodHard* const callp = new AstCMethodHard{flp, nodep->fromp()->unlinkFrBack(),
                                                             VCMethod::ARRAY_AT_DEFAULT};
            callp->dtypeFrom(nodep);
            newp = callp;
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstAssocSel* nodep) override { visitAssocElement(nodep); }
    void visit(AstWildcardSel* nodep) override { visitAssocElement(nodep); }
    //--------------------
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit UnknownVisitor(AstNetlist* nodep)
        : m_lvboundNames{"__Vlvbound"}
        , m_xrandNames{std::make_unique<V3UniqueNames>(s_xrandPrefix)} {
        iterate(nodep);
    }
    ~UnknownVisitor() override {  //
        V3Stats::addStat("Unknowns, variables created", m_statUnkVars);
        V3Stats::addStat("Unknowns, else branches created", m_statElses);
        V3Stats::addStat("Unknowns, partial range reads", m_statPartReads);
        V3Stats::addStat("Unknowns, partial range writes", m_statPartWrites);
    }
};

const std::string UnknownVisitor::s_xrandPrefix = "__Vxrand";

//######################################################################
// Known visitor

class KnownVisitor final : public VNVisitor {
    static AstNodeDType* dtypepToTwostate(AstNodeDType* const dtypep) {
        if (AstEnumDType* const edtypep = VN_CAST(dtypep, EnumDType)) {
            if (AstEnumDType* const resultp = edtypep->originalDTypep()) return resultp;
        } else if (AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
            if (AstNodeUOrStructDType* const resultp = sdtypep->originalDTypep()) return resultp;
        } else if (AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType)) {
            if (basicp->isIntegralOrPacked()) return basicp->findStatesCounterpart(false);
        }
        return nullptr;
    }
    static void setTwostateIfAble(AstNode* const nodep) {
        if (AstNodeDType* const dtypep = dtypepToTwostate(nodep->dtypep())) {
            nodep->dtypep(dtypep);
        }
    }
    template <typename T>
    static void subDTypeUpdate(T* const nodep) {
        if (AstNodeDType* const dtypep = dtypepToTwostate(nodep->subDTypep())) {
            nodep->refDTypep(dtypep);
        }
    }

    // VISITORS
    // DTypes visitors
    void visit(AstNodeArrayDType* const nodep) override {
        subDTypeUpdate(nodep);
        iterateChildren(nodep);
    }
    void visit(AstAssocArrayDType* const nodep) override {
        subDTypeUpdate(nodep);
        if (AstNodeDType* const dtypep = dtypepToTwostate(nodep->keyDTypep())) {
            nodep->keyDTypep(dtypep);
        }
    }
    void visit(AstWildcardArrayDType* const nodep) override { subDTypeUpdate(nodep); }
    void visit(AstConstDType* const nodep) override { subDTypeUpdate(nodep); }
    void visit(AstQueueDType* const nodep) override {
        subDTypeUpdate(nodep);
        iterateChildren(nodep);
    }
    void visit(AstDynArrayDType* const nodep) override { subDTypeUpdate(nodep); }
    void visit(AstUnsizedArrayDType* const nodep) override { subDTypeUpdate(nodep); }
    void visit(AstSampleQueueDType* const nodep) override {
        if (AstNodeDType* const dtypep = dtypepToTwostate(nodep->subDTypep())) {
            nodep->refDTypep(dtypep);
            nodep->dtypep(dtypep);
        }
    }
    void visit(AstEnumDType* const nodep) override {
        subDTypeUpdate(nodep);
        iterateChildren(nodep);
    }
    void visit(AstNodeUOrStructDType* const nodep) override {
        if (nodep->isFourstate()) {
            nodep->mimicsFourstate(true);
            nodep->isFourstate(false);
            subDTypeUpdate(nodep);
        }
        iterateChildren(nodep);
    }
    void visit(AstMemberDType* const nodep) override {
        iterateChildren(nodep);
        if (AstNodeDType* const dtypep = dtypepToTwostate(nodep->subDTypep())) {
            nodep->refDTypep(dtypep);
            nodep->dtypep(dtypep);
        } else {
            setTwostateIfAble(nodep);
        }
    }
    void visit(AstRefDType* const nodep) override {
        if (AstNodeDType* const dtypep = nodep->refDTypep()) {
            if (AstNodeDType* const newp = dtypepToTwostate(dtypep)) nodep->refDTypep(newp);
        }
        nodep->dtypep(nodep->subDTypep());
    }
    void visit(AstParamTypeDType* const nodep) override { setTwostateIfAble(nodep); }
    void visit(AstTypedef* const nodep) override { setTwostateIfAble(nodep); }

    // Other visitors
    void visit(AstVar* const nodep) override {
        iterateChildren(nodep);
        setTwostateIfAble(nodep);
    }
    void visit(AstNodeExpr* const nodep) override {
        iterateChildren(nodep);
        setTwostateIfAble(nodep);
    }
    void visit(AstNodeAssign* const nodep) override {
        iterateChildren(nodep);
        nodep->dtypeFrom(nodep->lhsp());
    }
    void visit(AstWith* const nodep) override {
        iterateChildren(nodep);
        nodep->dtypeFrom(nodep->exprp());
    }
    void visit(AstFunc* const nodep) override {
        iterateChildren(nodep);
        if (const AstVar* const varp = nodep->fvarp()) nodep->dtypeFrom(varp);
    }
    void visit(AstNode* const nodep) override { iterateChildren(nodep); }

public:
    explicit KnownVisitor(AstNetlist* const netlistp) { iterate(netlistp); }
    ~KnownVisitor() override = default;
};

//######################################################################
// Partial write splitting

class UnknownPartialWriteVisitor final : public VNVisitor {
    // Splits each assignment to a part-select marked partialWrite into a plain write when its
    // position puts it within the select or variable below it, and else the marked write,
    // writing only its bits within at runtime (VL_ASSIGNSEL_PARTIAL_*). As a plain write, its
    // check of the position can be merged with others' (V3MergeCond). Done once scheduled, so a
    // nonblocking write is split where V3Delayed commits it.

    // NODE STATE
    // AstNodeAssign::user1()  -> bool: Already split
    const VNUser1InUse m_user1InUse;

    // STATE
    V3SharedTmps m_tmps{"__VpartialWrite", VVarType::BLOCKTEMP};  // Temporary variables
    AstScope* m_scopep = nullptr;  // Scope of the current function
    VDouble0 m_statSplit;  // Statistic of writes split

    // METHODS
    // Return 'exprp', or a variable assigned it before statement 'stmtp', to read it again
    AstNodeExpr* makeRepeatable(AstNodeExpr* exprp, AstNodeStmt* stmtp, const std::string& name) {
        if (VN_IS(exprp, VarRef) || VN_IS(exprp, Const)) return exprp;
        FileLine* const fl = exprp->fileline();
        AstVarScope* const vscp = m_tmps.make(fl, m_scopep, exprp->dtypep(), name);
        stmtp->addHereThisAsNext(
            new AstAssign{fl, new AstVarRef{fl, vscp, VAccess::WRITE}, exprp});
        return new AstVarRef{fl, vscp, VAccess::READ};
    }
    void split(AstNodeAssign* assignp) {
        AstSel* const selp = VN_AS(assignp->lhsp(), Sel);
        FileLine* const fl = selp->fileline();
        const int width = selp->widthConst();
        const int windowWidth = selp->fromp()->width();
        if (width > windowWidth) return;  // Never within
        const uint32_t lastPos = static_cast<uint32_t>(windowWidth - width);
        if (VN_IS(selp->lsbp(), Const)) {
            const int64_t pos = selp->partialWritePos();
            if (pos < 0 || pos > static_cast<int64_t>(lastPos)) return;
            AstNodeExpr* const oldLsbp = selp->lsbp()->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(oldLsbp), oldLsbp);
            selp->lsbp(new AstConst{fl, static_cast<uint32_t>(pos)});
            selp->partialWrite(false);
            ++m_statSplit;
            return;
        }
        if (!assignp->rhsp()->isPure()) {
            assignp->rhsp(makeRepeatable(assignp->rhsp()->unlinkFrBack(), assignp, "Value"));
        }
        // A repeatable position is read again as it is, so equal checks of positions can be
        // merged
        if (!selp->lsbp()->isRepeatable()) {
            selp->lsbp(makeRepeatable(selp->lsbp()->unlinkFrBack(), assignp, "Pos"));
        }
        // Within when not above the last position, as an unsigned 64-bit number
        AstNodeExpr* const posp = selp->lsbp();
        AstNodeExpr* const condp
            = new AstLte{fl, posp->cloneTreePure(false),
                         new AstConst{fl, AstConst::WidthedValue{}, posp->width(), lastPos}};
        // The position within a narrow variable needs only the bits of the last one, so its
        // shifts are not seen as too far even where the check skips them
        const AstNodeExpr* basep = selp->fromp();
        if (const AstSel* const lowerp = VN_CAST(basep, Sel)) basep = lowerp->fromp();
        int posBits = VL_IDATASIZE;
        if (!basep->isWide()) {
            posBits = 1;
            while ((uint64_t{1} << posBits) <= lastPos) ++posBits;
        }
        AstNodeExpr* const narrowPosp = new AstSel{fl, posp->cloneTreePure(false), 0, posBits};
        AstSel* const withinp
            = new AstSel{fl, selp->fromp()->cloneTreePure(false), narrowPosp, width};
        AstNodeAssign* const plainp
            = assignp->cloneType(withinp, assignp->rhsp()->cloneTreePure(false));
        VNRelinker relinker;
        assignp->unlinkFrBack(&relinker);
        AstIf* const ifp = new AstIf{fl, condp, plainp, assignp};
        ifp->branchPred(VBranchPred::BP_LIKELY);
        relinker.relink(ifp);
        ++m_statSplit;
    }

    // VISITORS
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep->scopep();
        iterateChildren(nodep);
    }
    void visit(AstNodeAssign* nodep) override {
        const AstSel* const selp = VN_CAST(nodep->lhsp(), Sel);
        if (selp && selp->partialWrite() && !nodep->user1SetOnce()) split(nodep);
    }
    void visit(AstNodeExpr*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit UnknownPartialWriteVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~UnknownPartialWriteVisitor() override {
        V3Stats::addStat("Unknowns, partial range writes split", m_statSplit);
    }
};

void V3Unknown::partialWritesAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { UnknownPartialWriteVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("partialwrites", 0, dumpTreeEitherLevel() >= 3);
}

//######################################################################
// Inout argument copies

class UnknownInoutVisitor final : public VNVisitor {
    // Copies each part-select actual of an inout argument, not known within its vector, in and
    // out through a temporary around the call's statement, so the reads and writes below write
    // and read only its bits in range (IEEE 1800-2023 11.5.1)

    // STATE - for current visit position (use VL_RESTORER)
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    V3UniqueNames m_names{"__Vinout"};  // Temporary variable names

    // METHODS
    AstVar* newTemp(FileLine* flp, AstNodeDType* dtypep) {
        AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP, m_names.get(""), dtypep};
        if (m_ftaskp) {
            varp->funcLocal(true);
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            m_ftaskp->prependDeclsp(varp);
        } else {
            m_modp->prependStmtsp(varp);
        }
        return varp;
    }
    // Return whether part-select 'selp' is at a constant position within its vector
    static bool constWithin(const AstSel* selp) {
        const AstConst* const constp = VN_CAST(selp->lsbp(), Const);
        if (!constp) return false;
        // V3WidthSel makes a constant position 32 bits
        const V3Number& num = constp->num();
        const int64_t lsb = num.isSigned() ? int64_t{num.toSInt()} : int64_t{num.toUInt()};
        return lsb >= 0 && lsb + selp->widthConst() <= selp->fromp()->width();
    }
    // Set the access of the variables 'exprp' reads and writes as an argument
    static void setAccess(AstNodeExpr* exprp, VAccess access) {
        exprp->foreach([access](AstVarRef* refp) {
            if (refp->access().isRW()) refp->access(access);
        });
    }
    // Return a read of part-select 'selp', its value padded as V3Width pads a read's, so it
    // reads its bits above the value as out of range
    static AstSel* newSelRead(AstSel* selp) {
        AstSel* const readp = selp->cloneTreePure(false);
        setAccess(readp, VAccess::READ);
        AstNodeExpr* const fromp = readp->fromp();
        const int valueWidth = fromp->width();
        const int width = valueWidth + readp->widthConst() - 1;
        if (width <= valueWidth) return readp;
        FileLine* const flp = fromp->fileline();
        const bool fourstate = fromp->dtypep()->isFourstate();
        AstNodeDType* const dtypep
            = readp->findBitOrLogicDType(width, width, VSigning::UNSIGNED, fourstate);
        readp->valueWidth(valueWidth);
        fromp->unlinkFrBack();
        AstNodeExpr* paddedp;
        if (fourstate) {
            V3Number xnum{readp, width - valueWidth};
            xnum.setAllBitsX();
            paddedp = new AstConcat{flp, new AstConst{flp, xnum}, fromp};
        } else {
            paddedp = new AstExtend{flp, fromp, width};
        }
        paddedp->dtypep(dtypep);
        readp->fromp(paddedp);
        return readp;
    }
    // Return whether 'exprp', an actual or a part of a concatenation actual, holds a
    // part-select not at a constant position within its vector
    static bool hasPartialSel(const AstNodeExpr* exprp) {
        if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            return hasPartialSel(concatp->lhsp()) || hasPartialSel(concatp->rhsp());
        }
        const AstSel* const selp = VN_CAST(exprp, Sel);
        return selp && !constWithin(selp);
    }
    // Return a read of actual 'exprp', its part-selects read as newSelRead does
    static AstNodeExpr* newActualRead(AstNodeExpr* exprp) {
        if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            AstNodeExpr* const newp
                = new AstConcat{concatp->fileline(), newActualRead(concatp->lhsp()),
                                newActualRead(concatp->rhsp())};
            newp->dtypeFrom(concatp);
            return newp;
        }
        if (AstSel* const selp = VN_CAST(exprp, Sel)) return newSelRead(selp);
        AstNodeExpr* const readp = exprp->cloneTreePure(false);
        setAccess(readp, VAccess::READ);
        return readp;
    }
    // Add after 'afterp' the copy-out of temporary 'varp' to actual 'exprp' at bit 'lsb' of
    // it, one assignment per part of a concatenation, as V3Const splits assignments to one
    void addCopyOut(AstNode*& lastp, AstNodeExpr* exprp, AstVar* varp, int lsb) {
        if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            const int rhsWidth = concatp->rhsp()->width();
            addCopyOut(lastp, concatp->lhsp()->unlinkFrBack(), varp, lsb + rhsWidth);
            addCopyOut(lastp, concatp->rhsp()->unlinkFrBack(), varp, lsb);
            VL_DO_DANGLING(pushDeletep(concatp), concatp);
            return;
        }
        FileLine* const flp = exprp->fileline();
        setAccess(exprp, VAccess::WRITE);
        AstNodeExpr* const valuep = new AstVarRef{flp, varp, VAccess::READ};
        AstNodeExpr* const partp = exprp->width() == varp->width()
                                       ? valuep
                                       : new AstSel{flp, valuep, lsb, exprp->width()};
        AstAssign* const assignp = new AstAssign{flp, exprp, partp};
        lastp->addNextHere(assignp);
        lastp = assignp;
    }
    // Evaluate each position of the selects in actual 'exprp' that is not repeatable, as a
    // method call, into a temporary before statement 'stmtp', in the order the selects nest, so
    // that the copy-in and copy-out read it once (IEEE 1800-2023 13.5)
    void hoistNonRepeatablePositions(AstNodeExpr* exprp, AstNode* stmtp) {
        if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            hoistNonRepeatablePositions(concatp->lhsp(), stmtp);
            hoistNonRepeatablePositions(concatp->rhsp(), stmtp);
            return;
        }
        std::vector<AstNodeExpr*> posps;  // Outermost first
        while (exprp) {
            if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                posps.push_back(selp->lsbp());
                exprp = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                posps.push_back(selp->bitp());
                exprp = selp->fromp();
            } else if (AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
                exprp = selp->fromp();
            } else if (AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                exprp = selp->fromp();
            } else {
                exprp = nullptr;
            }
        }
        for (auto it = posps.rbegin(); it != posps.rend(); ++it) {
            AstNodeExpr* const posp = *it;
            if (posp->isRepeatable()) continue;
            FileLine* const fl = posp->fileline();
            AstVar* const varp = newTemp(fl, posp->dtypep());
            VNRelinker relinker;
            posp->unlinkFrBack(&relinker);
            relinker.relink(new AstVarRef{fl, varp, VAccess::READ});
            stmtp->addHereThisAsNext(
                new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, posp});
        }
    }
    // Copy the inout arguments of call 'refp' of statement 'stmtp' whose actual is or
    // concatenates such a part-select, and the output arguments whose actual concatenates
    // one, which V3Task's copy-out would assign whole. An assignment 'assignp' of the call's
    // result takes it after the copy-out, made when the call returns (IEEE 1800-2023 13.5).
    // Both copies read the position, evaluated once before.
    void copyInoutSels(AstNodeFTaskRef* refp, AstNode* stmtp, AstAssign* assignp) {
        struct Copy final {
            AstNodeExpr* pinp;  // Argument expression
            AstNodeExpr* actualp;  // Actual, under the conversion to the formal if any
            AstNodeExpr* convp;  // Conversion of a read of the actual to the formal, or null
            bool inout;  // Copied in too
        };
        // Every written argument is copied, so the copy-outs stay in argument order
        std::vector<Copy> copies;
        bool partial = false;  // Whether an argument needs the copy
        for (const auto& itr :
             V3Task::taskConnects(refp, refp->taskp()->declsp(), nullptr, false)) {
            // An argument not given takes its default
            if (!itr.second || !itr.first->isWritable() || itr.first->isRef()) continue;
            AstNodeExpr* const pinp = itr.second->exprp();
            // V3Task converts real, string and unpacked arguments
            if (!itr.first->dtypep()->skipRefp()->isIntegralOrPacked()
                || !pinp->dtypep()->skipRefp()->isIntegralOrPacked()) {
                continue;
            }
            // V3Width converts an actual of another width than its formal by an extension or a
            // select, under a ResizeLValue
            AstNodeExpr* actualp = pinp;
            AstNodeExpr* convp = nullptr;
            if (AstResizeLValue* const resizep = VN_CAST(pinp, ResizeLValue)) {
                convp = resizep->lhsp();
                if (AstSel* const selp = VN_CAST(convp, Sel)) {
                    actualp = selp->fromp();
                } else {
                    actualp = VN_AS(convp, NodeUniop)->lhsp();
                }
                // A concatenation converted is under a replication of one
                if (AstReplicate* const replicatep = VN_CAST(actualp, Replicate)) {
                    actualp = replicatep->srcp();
                }
            }
            if (hasPartialSel(actualp)
                && (itr.first->isInout() || convp || VN_IS(actualp, Concat))) {
                partial = true;
            }
            copies.push_back({pinp, actualp, convp, itr.first->isInout()});
        }
        if (!partial) return;
        for (const Copy& copy : copies) hoistNonRepeatablePositions(copy.actualp, stmtp);
        FileLine* const fl = refp->fileline();
        AstNode* callStmtp = stmtp;  // Statement making the call
        if (assignp) {
            // The result, assigned after the copy-out
            AstVar* const resultVarp = newTemp(fl, refp->dtypep());
            AstNodeExpr* const callp = refp->unlinkFrBack();
            assignp->rhsp(new AstVarRef{fl, resultVarp, VAccess::READ});
            callStmtp = new AstAssign{fl, new AstVarRef{fl, resultVarp, VAccess::WRITE}, callp};
            stmtp->addHereThisAsNext(callStmtp);
        }
        AstNode* lastp = callStmtp;  // Last copy-out
        for (const Copy& copy : copies) {
            // The formal's value, and the actual's of another width
            AstVar* const varp = newTemp(fl, (copy.convp ? copy.convp : copy.pinp)->dtypep());
            AstVar* const actualVarp = copy.convp ? newTemp(fl, copy.actualp->dtypep()) : varp;
            if (copy.inout) {
                callStmtp->addHereThisAsNext(
                    new AstAssign{fl, new AstVarRef{fl, actualVarp, VAccess::WRITE},
                                  newActualRead(copy.actualp)});
                if (copy.convp) {
                    // Converted as V3Width converts the actual
                    AstNodeExpr* const readp = new AstVarRef{fl, actualVarp, VAccess::READ};
                    AstNodeExpr* convertedp;
                    if (VN_IS(copy.convp, Sel)) {
                        convertedp = new AstSel{fl, readp, 0, varp->width()};
                    } else if (VN_IS(copy.convp, ExtendS)) {
                        convertedp = new AstExtendS{fl, readp, varp->width()};
                    } else {
                        UASSERT_OBJ(VN_IS(copy.convp, Extend), copy.convp, "Unexpected resize");
                        convertedp = new AstExtend{fl, readp, varp->width()};
                    }
                    convertedp->dtypeFrom(varp);
                    callStmtp->addHereThisAsNext(
                        new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, convertedp});
                }
            }
            copy.pinp->replaceWith(
                new AstVarRef{fl, varp, copy.inout ? VAccess::READWRITE : VAccess::WRITE});
            if (copy.convp) {
                // Assigned to the actual as an assignment of the formal converts it
                AstNodeExpr* const valuep = new AstVarRef{fl, varp, VAccess::READ};
                AstNodeExpr* convertedp;
                if (actualVarp->width() < varp->width()) {
                    convertedp = new AstSel{fl, valuep, 0, actualVarp->width()};
                } else if (varp->isSigned()) {
                    // Extended as its value, the formal, is signed (IEEE 1800-2023 11.8.3)
                    convertedp = new AstExtendS{fl, valuep, actualVarp->width()};
                } else {
                    convertedp = new AstExtend{fl, valuep, actualVarp->width()};
                }
                convertedp->dtypeFrom(actualVarp);
                AstAssign* const convAssignp
                    = new AstAssign{fl, new AstVarRef{fl, actualVarp, VAccess::WRITE}, convertedp};
                lastp->addNextHere(convAssignp);
                lastp = convAssignp;
                addCopyOut(lastp, copy.actualp->unlinkFrBack(), actualVarp, 0);
                VL_DO_DANGLING(pushDeletep(copy.pinp), copy.pinp);
            } else {
                addCopyOut(lastp, copy.actualp, varp, 0);
            }
        }
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstStmtExpr* nodep) override {
        if (AstNodeFTaskRef* const refp = VN_CAST(nodep->exprp(), NodeFTaskRef)) {
            copyInoutSels(refp, nodep, nullptr);
        }
    }
    void visit(AstAssign* nodep) override {
        if (AstNodeFTaskRef* const refp = VN_CAST(nodep->rhsp(), NodeFTaskRef)) {
            copyInoutSels(refp, nodep, nodep);
        }
    }
    void visit(AstAssignDly* nodep) override {
        if (AstNodeFTaskRef* const refp = VN_CAST(nodep->rhsp(), NodeFTaskRef)) {
            copyInoutSels(refp, nodep, nullptr);
        }
    }
    // A call V3LiftExpr lifted from a condition evaluated more than once, e.g. of a 'wait'
    void visit(AstExprStmt* nodep) override { iterateAndNextNull(nodep->stmtsp()); }
    void visit(AstNodeExpr*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit UnknownInoutVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~UnknownInoutVisitor() override = default;
};

//######################################################################
// Unknown class functions

void V3Unknown::unknownAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { UnknownInoutVisitor{nodep}; }
    { UnknownVisitor{nodep}; }  // Destruct before checking
    { KnownVisitor{nodep}; }
    v3Global.fourstateResolved(true);  // set fourstateResolved before checking
    V3Global::dumpCheckGlobalTree("unknown", 0, dumpTreeEitherLevel() >= 3);
}
