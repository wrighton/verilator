// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Builder for sensitivity checking expressions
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
// SenExprBuilder constructs the initialization, pre-update, trigger, and
// post-update AST for AstSenTree and AstSenItem nodes.
//
// For each sensitivity expression, it allocates previous-value (and, for
// non-simple expressions, current-value) temporaries, guards member accesses
// and method calls through nullable references (class handles and virtual
// interfaces), and produces the trigger predicate along with the statements
// that maintain state across evaluation rounds.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3SenExprBuilder.h"

#include "V3Const.h"

//######################################################################
// SenExprBuilder implementation

// Builds the condition under which evaluating an expression reads through no null class or
// virtual interface reference. Checks come innermost first, so that the short-circuit
// evaluation of their conjunction also guards the outer references themselves.
class SenExprBuilder::NullGuardVisitor final : public VNVisitorConst {
    AstNodeExpr* m_guardp = nullptr;  // Conjunction of the checks so far, nullptr if none
    // Variables a statement within the expression writes, e.g. the result of a lowered call.
    // A guard is evaluated before the expression, so it cannot read them.
    std::unordered_set<const AstVar*> m_stmtWrittenps;
    bool readsStmtWritten(const AstNodeExpr* nodep) const {
        return !m_stmtWrittenps.empty() && nodep->exists([&](const AstVarRef* refp) {
            return m_stmtWrittenps.count(refp->varp()) != 0;
        });
    }
    // Add a check to the conjunction
    void addCheck(AstNodeExpr* const condp) {
        if (!condp) return;
        m_guardp = m_guardp ? new AstLogAnd{condp->fileline(), m_guardp, condp} : condp;
    }
    // Returns the checks of a subexpression, or nullptr if there are none
    AstNodeExpr* newSubGuard(AstNode* const nodep) {
        AstNodeExpr* const outerp = m_guardp;
        m_guardp = nullptr;
        iterateConst(nodep);
        AstNodeExpr* const guardp = m_guardp;
        m_guardp = outerp;
        return guardp;
    }
    // The operands of a chain of the operator of 'rootp', as 'a && b && c', left to right
    static std::vector<AstNodeExpr*> chainOperands(AstNodeBiop* const rootp) {
        std::vector<AstNodeExpr*> operandps;
        std::vector<AstNodeExpr*> pendingps{rootp};
        while (!pendingps.empty()) {
            AstNodeExpr* const nodep = pendingps.back();
            pendingps.pop_back();
            if (nodep->type() == rootp->type()) {
                AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
                pendingps.push_back(biopp->rhsp());
                pendingps.push_back(biopp->lhsp());
            } else {
                operandps.push_back(nodep);
            }
        }
        return operandps;
    }
    // An operand of a chain of '&&' is evaluated only if those before it are true, and of
    // '||' only if they are false, and the branches of '?:' only if selected
    // (IEEE 1800-2023 11.4.7, 11.4.11), so their checks apply only then. A check on an
    // operand not evaluated would suppress the events of the others. The checks of the chain
    // 'a1 && ... && an' are 'G(a1) && (!a1 || G(a2) && (!a2 || ... G(an)))', cloning each
    // operand at most once. A chain of alternating '&&' and '||' still clones the operands
    // before each, as each is the first operand of the next.
    void visitChain(AstNodeBiop* const nodep) {
        const bool isAnd = VN_IS(nodep, LogAnd);
        const std::vector<AstNodeExpr*> operandps = chainOperands(nodep);
        // The first operand is evaluated wherever the chain is
        iterateConst(operandps[0]);
        AstNodeExpr* const outerp = m_guardp;
        // The checks of each later operand
        std::vector<AstNodeExpr*> guardps(operandps.size(), nullptr);
        for (size_t i = 1; i < operandps.size(); ++i) {
            m_guardp = nullptr;
            iterateConst(operandps[i]);
            guardps[i] = m_guardp;
        }
        m_guardp = outerp;
        FileLine* const flp = nodep->fileline();
        // Whether the operand ends the evaluation of the chain
        const auto newEndsp = [&](AstNodeExpr* const operandp) -> AstNodeExpr* {
            AstNodeExpr* const clonep = operandp->cloneTree(false);
            return isAnd ? static_cast<AstNodeExpr*>(new AstLogNot{flp, clonep}) : clonep;
        };
        // From the last operand back, the checks of the operands after one, if they are
        // evaluated
        AstNodeExpr* restp = nullptr;
        for (size_t i = operandps.size() - 1; i > 0; --i) {
            AstNodeExpr* guardp = guardps[i];
            if (restp) {
                AstNodeExpr* const laterp = new AstLogOr{flp, newEndsp(operandps[i]), restp};
                guardp = guardp ? new AstLogAnd{flp, guardp, laterp} : laterp;
            }
            restp = guardp;
        }
        if (restp) addCheck(new AstLogOr{flp, newEndsp(operandps[0]), restp});
    }
    void visit(AstLogAnd* nodep) override { visitChain(nodep); }
    void visit(AstLogOr* nodep) override { visitChain(nodep); }
    void visit(AstCond* nodep) override {
        addCheck(newSubGuard(nodep->condp()));
        AstNodeExpr* const thenGuardp = newSubGuard(nodep->thenp());
        AstNodeExpr* const elseGuardp = newSubGuard(nodep->elsep());
        if (!thenGuardp && !elseGuardp) return;
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const condp
            = new AstCond{flp, nodep->condp()->cloneTree(false),
                          thenGuardp ? thenGuardp : new AstConst{flp, AstConst::BitTrue{}},
                          elseGuardp ? elseGuardp : new AstConst{flp, AstConst::BitTrue{}}};
        condp->dtypeSetBit();
        addCheck(condp);
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        AstNodeExpr* const fromp = nodep->fromp();
        if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
        FileLine* const flp = fromp->fileline();
        addCheck(new AstNeq{flp, fromp->cloneTree(false), new AstConst{flp, AstConst::Null{}}});
    }
    void visit(AstCMethodCall* nodep) override {
        // A method call also reads through its receiver (as upstream #9318)
        iterateChildrenConst(nodep);
        AstNodeExpr* const fromp = nodep->fromp();
        if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
        FileLine* const flp = fromp->fileline();
        addCheck(new AstNeq{flp, fromp->cloneTree(false), new AstConst{flp, AstConst::Null{}}});
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // Returns the checks of 'exprp', or nullptr if there are none
    static AstNodeExpr* newGuard(AstNodeExpr* const exprp) {
        NullGuardVisitor visitor;
        exprp->foreach([&](const AstExprStmt* stmtp) {
            stmtp->stmtsp()->foreachAndNext([&](const AstVarRef* refp) {
                if (refp->access().isWriteOrRW()) visitor.m_stmtWrittenps.insert(refp->varp());
            });
        });
        visitor.iterateConst(exprp);
        return visitor.m_guardp;
    }
};

bool SenExprBuilder::isSupportedDType(AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefp();
    if (VN_IS(dtypep, BasicDType)) return true;
    if (VN_IS(dtypep, PackArrayDType)) return true;
    if (VN_IS(dtypep, UnpackArrayDType)) return isSupportedDType(dtypep->subDTypep());
    if (VN_IS(dtypep, NodeUOrStructDType)) return true;  // All are packed at the moment
    // Reference changes compare handle identity, not the referred-to contents.
    if (VN_IS(dtypep, ClassRefDType)) return true;
    const AstIfaceRefDType* const ifacep = VN_CAST(dtypep, IfaceRefDType);
    return ifacep && ifacep->isVirtual();
}

bool SenExprBuilder::isSimpleExpr(const AstNode* const exprp) {
    return exprp->forall([](const AstNode* const nodep) {
        return VN_IS(nodep, Const) || VN_IS(nodep, NodeVarRef) || VN_IS(nodep, Sel)
               || VN_IS(nodep, NodeSel) || VN_IS(nodep, MemberRef) || VN_IS(nodep, CMethodHard);
    });
}

bool SenExprBuilder::isNullableRef(const AstNodeExpr* const refp) {
    if (!refp->dtypep()) return false;
    const AstNodeDType* const dtypep = refp->dtypep()->skipRefp();
    const AstIfaceRefDType* const ifaceDtypep = VN_CAST(dtypep, IfaceRefDType);
    return VN_IS(dtypep, ClassRefDType) || (ifaceDtypep && ifaceDtypep->isVirtual());
}

AstVarScope* SenExprBuilder::createTemp(AstNodeExpr* exprp) {
    // For readability, use the scoped signal name if the trigger is a simple AstVarRef
    string name;
    if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
        const AstVarScope* const vscp = refp->varScopep();
        name = "__" + vscp->scopep()->nameDotless() + "__" + vscp->varp()->name();
        name = m_prevNames.get(name);
    } else {
        name = m_prevNames.get(exprp);
    }
    // Not shared between instances, as the users might move the variables into processes
    FileLine* const flp = m_scopep->fileline();
    AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, name, exprp->dtypep()};
    varp->isInternal(true);
    m_scopep->modp()->addStmtsp(varp);
    AstVarScope* const vscp = new AstVarScope{flp, m_scopep, varp};
    m_scopep->addVarsp(vscp);
    m_results.m_vars.push_back(varp);
    return vscp;
}

AstNodeStmt* SenExprBuilder::wrapStmtWithNullCheck(FileLine* flp, AstNodeStmt* stmtp,
                                                   AstNodeExpr* exprp) {
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp);
    if (!checkp) return stmtp;
    return new AstIf{flp, checkp, stmtp};
}

AstNodeExpr* SenExprBuilder::wrapExprWithNullCheck(FileLine* flp, AstNodeExpr* triggerp,
                                                   AstNodeExpr* exprp) {
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp);
    if (!checkp) return triggerp;
    AstNodeExpr* const falsep = new AstConst{flp, AstConst::BitFalse{}};
    AstNodeExpr* const condp = new AstCond{flp, checkp, triggerp, falsep};
    condp->dtypeSetBit();
    return condp;
}

AstNodeExpr* SenExprBuilder::getCurr(AstNodeExpr* exprp) {
    // For simple expressions like varrefs or selects, just use them directly
    if (isSimpleExpr(exprp)) return exprp->cloneTree(false);

    // Create the 'current value' variable
    FileLine* const flp = exprp->fileline();
    const auto result = m_curr.emplace(*exprp, nullptr);
    if (result.second) result.first->second = createTemp(exprp);
    AstVarScope* const currp = result.first->second;

    // Add pre update if it does not exist yet in this round
    if (m_hasPreUpdate.emplace(*currp).second) {
        m_results.m_preUpdates.push_back(wrapStmtWithNullCheck(
            flp,
            new AstAssign{flp, new AstVarRef{flp, currp, VAccess::WRITE}, exprp->cloneTree(false)},
            exprp));
    }
    return new AstVarRef{flp, currp, VAccess::READ};
}

AstNodeExpr* SenExprBuilder::keptPortConnection(AstNodeExpr* exprp) {
    if (!m_keptPortDriversp) return exprp;
    const auto isDriven
        = [this](AstVarRef* refp) { return m_keptPortDriversp->count(refp->varScopep()) != 0; };
    if (!exprp->exists(isDriven)) return exprp;
    AstNodeExpr* connp = exprp->cloneTree(false);
    // Each round reads through one variable or port of the paths to the connections
    for (size_t round = 0; round <= m_keptPortDriversp->size(); ++round) {
        std::vector<AstVarRef*> refps;
        connp->foreach([&](AstVarRef* refp) {
            if (isDriven(refp)) refps.push_back(refp);
        });
        if (refps.empty()) {
            // A constant is an edge from the initial value, as for an unconnected
            // variable that would be set to it
            const auto anyVarRef = [](const AstNodeVarRef*) { return true; };
            if (!connp->exists(anyVarRef)) break;
            ++m_keptPortInits;
            VL_DO_DANGLING(exprp->deleteTree(), exprp);
            return connp;
        }
        for (AstVarRef* const refp : refps) {
            AstNodeExpr* const driverp
                = m_keptPortDriversp->at(refp->varScopep())->cloneTree(false);
            if (refp == connp) {
                connp = driverp;
            } else {
                refp->replaceWith(driverp);
            }
            VL_DO_DANGLING(refp->deleteTree(), refp);
        }
        if (connp->nodeCount() > MAX_CONNECTION_NODES) break;
    }
    VL_DO_DANGLING(connp->deleteTree(), connp);
    return exprp;
}

bool SenExprBuilder::isSimpleCompare(const AstNodeExpr* const exprp) {
    const AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop);
    return biopp
           && (VN_IS(exprp, Gte) || VN_IS(exprp, GteS) || VN_IS(exprp, Lte) || VN_IS(exprp, LteS)
               || VN_IS(exprp, Gt) || VN_IS(exprp, GtS) || VN_IS(exprp, Lt) || VN_IS(exprp, LtS))
           && isSimpleExpr(biopp->lhsp()) && isSimpleExpr(biopp->rhsp());
}

const SenExprBuilder::FuncVars& SenExprBuilder::funcVars(const AstCFunc* const funcp) {
    const auto pair = m_funcVars.emplace(funcp, FuncVars{});
    FuncVars& vars = pair.first->second;
    if (pair.second) {
        ++m_funcScans;
        for (const AstNode* argp = funcp->argsp(); argp; argp = argp->nextp()) {
            if (const AstVar* const varp = VN_CAST(argp, Var)) vars.m_args.emplace(varp);
        }
        funcp->foreach([&vars](const AstNodeVarRef* const refp) {
            if (refp->access().isWriteOrRW()) vars.m_written.emplace(refp->varp());
        });
    }
    return vars;
}

bool SenExprBuilder::isUnchanging(const AstNodeExpr* const exprp, const FuncVars& vars) {
    return !exprp->exists([](const AstMemberRef*) { return true; })
           && exprp->forall([&vars](const AstNodeVarRef* const refp) {
                  const AstVar* const varp = refp->varp();
                  return varp->isInput() && vars.m_args.count(varp) && !vars.m_written.count(varp);
              });
}

bool SenExprBuilder::isInRangeMember(const AstNodeExpr* const senp) {
    if (!m_waitFuncp) return false;
    const AstMemberRef* const memberp = VN_CAST(senp, MemberRef);
    const AstCond* const condp = memberp ? VN_CAST(memberp->fromp(), Cond) : nullptr;
    if (!condp || !isSimpleCompare(condp->condp()) || !VN_IS(condp->elsep(), Const)
        || !VN_AS(condp->elsep(), Const)->num().isNull()) {
        return false;
    }
    const AstArraySel* const selp = VN_CAST(condp->thenp(), ArraySel);
    if (!selp || !isSimpleExpr(selp)) return false;
    const AstNodeVarRef* const arrayRefp = VN_CAST(selp->fromp(), NodeVarRef);
    if (!arrayRefp) return false;
    const FuncVars& vars = funcVars(m_waitFuncp);
    return !vars.m_written.count(arrayRefp->varp()) && isUnchanging(condp->condp(), vars)
           && isUnchanging(selp->bitp(), vars);
}

AstNodeExpr* SenExprBuilder::getEvent(AstNodeExpr* senp) {
    if (!isSimpleExpr(senp) && !v3Global.assignsEvents() && isInRangeMember(senp)) {
        ++m_inPlaceEvents;
        return senp->cloneTree(false);
    }
    return getCurr(senp);
}

void SenExprBuilder::markEventWritten(AstNodeExpr* const exprp, const AstNodeExpr* const eventp) {
    if (AstCond* const condp = VN_CAST(exprp, Cond)) {
        markEventWritten(condp->thenp(), eventp);
        markEventWritten(condp->elsep(), eventp);
        return;
    }
    AstNodeExpr* const targetp = exprp->getVAccessTargetRecurse();
    if (AstNodeVarRef* const refp = VN_CAST(targetp, NodeVarRef)) {
        refp->access(VAccess::WRITE);
    } else if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef)) {
        // An event member itself is not written, only the container selected from
        if (refp != eventp) refp->access(VAccess::WRITE);
    }
}

AstVarScope* SenExprBuilder::getPrev(AstNodeExpr* exprp) {
    FileLine* const flp = exprp->fileline();
    const auto rdCurr = [this, exprp]() { return getCurr(exprp); };

    AstNode* scopeExprp = exprp;
    if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) scopeExprp = refp->varScopep();
    // Create the 'previous value' variable
    const auto pair = m_prev.emplace(*scopeExprp, nullptr);
    if (pair.second) {
        AstVarScope* const prevp = createTemp(exprp);
        pair.first->second = prevp;
        // Add the initializer init (guarded if through a nullable reference)
        AstAssign* const initp = new AstAssign{flp, new AstVarRef{flp, prevp, VAccess::WRITE},
                                               keptPortConnection(exprp->cloneTree(false))};
        m_results.m_inits.push_back(wrapStmtWithNullCheck(flp, initp, exprp));
    }

    AstVarScope* const prevp = pair.first->second;

    const auto wrPrev = [flp, prevp]() { return new AstVarRef{flp, prevp, VAccess::WRITE}; };

    // Add post update if it does not exist yet
    if (m_hasPostUpdate.emplace(*exprp).second) {
        AstNodeDType* const exprDtp = exprp->dtypep()->skipRefp();
        if (!isSupportedDType(exprDtp)) {
            exprp->v3warn(
                E_UNSUPPORTED,
                "Unsupported: Cannot detect changes on expression of complex type "
                    << exprDtp->prettyDTypeNameQ() << "\n"
                    << exprp->warnMore()
                    << "... May be caused by combinational cycles reported with UNOPTFLAT");
            return prevp;
        }
        if (VN_IS(exprDtp, UnpackArrayDType)) {
            AstCMethodHard* const cmhp
                = new AstCMethodHard{flp, wrPrev(), VCMethod::UNPACKED_ASSIGN, rdCurr()};
            cmhp->dtypeSetVoid();
            m_results.m_postUpdates.push_back(wrapStmtWithNullCheck(flp, cmhp->makeStmt(), exprp));
        } else {
            m_results.m_postUpdates.push_back(
                wrapStmtWithNullCheck(flp, new AstAssign{flp, wrPrev(), rdCurr()}, exprp));
        }
    }

    return prevp;
}

std::pair<AstNodeExpr*, bool> SenExprBuilder::createTerm(const AstSenItem* senItemp) {
    FileLine* const flp = senItemp->fileline();
    AstNodeExpr* const senp = senItemp->sensp();

    const auto currp = [this, senp]() { return getCurr(senp); };
    const auto prevp
        = [this, flp, senp]() { return new AstVarRef{flp, getPrev(senp), VAccess::READ}; };
    const auto lsb = [flp](AstNodeExpr* opp) { return new AstSel{flp, opp, 0, 1}; };

    // All event signals should be 1-bit at this point
    switch (senItemp->edgeType()) {
    case VEdgeType::ET_CHANGED:
    case VEdgeType::ET_HYBRID: {
        // If a change sense folded to a constant, run it once at time 0 only
        if (VN_IS(senp, Const)) return {new AstConst{flp, AstConst::BitFalse{}}, true};
        // Hybrid needs to run on startup
        const bool fireAtInit = senItemp->edgeType() == VEdgeType::ET_HYBRID;
        if (VN_IS(senp->dtypep()->skipRefp(), UnpackArrayDType)) {
            // operand order reversed to avoid calling neq() method on non-VlUnpacked type, see
            // issue #5125
            AstCMethodHard* const resultp
                = new AstCMethodHard{flp, prevp(), VCMethod::UNPACKED_NEQ, currp()};
            resultp->dtypeSetBit();
            return {wrapExprWithNullCheck(flp, resultp, senp), fireAtInit};
        }
        return {wrapExprWithNullCheck(flp, newChangedp(flp, currp(), prevp()), senp), fireAtInit};
    }
    case VEdgeType::ET_BOTHEDGE:  //
        return {wrapExprWithNullCheck(flp, lsb(new AstXor{flp, currp(), prevp()}), senp), false};
    case VEdgeType::ET_POSEDGE:  //
        return {wrapExprWithNullCheck(flp, lsb(new AstAnd{flp, currp(), new AstNot{flp, prevp()}}),
                                      senp),
                false};
    case VEdgeType::ET_NEGEDGE:  //
        return {wrapExprWithNullCheck(flp, lsb(new AstAnd{flp, new AstNot{flp, currp()}, prevp()}),
                                      senp),
                false};
    case VEdgeType::ET_EVENT: {
        UASSERT_OBJ(v3Global.hasEvents(), senItemp, "Inconsistent");
        // A conditional of events with a condition with X or Z bits folds to no event
        if (VN_IS(senp, Const)) {
            senp->v3warn(E_UNSUPPORTED, "Unsupported: event control on a conditional of events "
                                        "with a condition with X or Z bits");
            return {new AstConst{flp, AstConst::BitFalse{}}, false};
        }

        // Clear 'fired' state when done (guarded if through a nullable reference)
        // The event is modified, so the select (e.g. assoc array) must be an lvalue
        AstNodeExpr* const clearFromp = getEvent(senp);
        AstNodeExpr* const firedFromp = clearFromp->cloneTree(false);
        markEventWritten(clearFromp, clearFromp);
        AstCMethodHard* const clearp
            = new AstCMethodHard{flp, clearFromp, VCMethod::EVENT_CLEAR_FIRED};
        clearp->dtypeSetVoid();
        AstNodeStmt* const clearStmtp = wrapStmtWithNullCheck(flp, clearp->makeStmt(), senp);
        m_results.m_postUpdates.push_back(clearStmtp);
        m_results.m_destructivePostUpdates.push_back(clearStmtp);

        // Get 'fired' state
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, firedFromp, VCMethod::EVENT_IS_FIRED};
        callp->dtypeSetBit();
        AstNodeExpr* const firedp = wrapExprWithNullCheck(flp, callp, senp);
        // Do not trigger user named-event processes after $finish.
        AstNodeExpr* const notFinishp
            = new AstCExpr{flp,
                           "VL_LIKELY(!vlSymsp->_vm_contextp__->gotFinish() && "
                           "!vlSymsp->_vm_contextp__->finishPending())",
                           1};
        return {new AstLogAnd{flp, notFinishp, firedp}, false};
    }
    case VEdgeType::ET_TRUE:  //
        return {currp(), false};
    default:  // LCOV_EXCL_START
        senItemp->v3fatalSrc("Unknown edge type");
        return {nullptr, false};
    }  // LCOV_EXCL_STOP
}

AstNodeExpr* SenExprBuilder::newChangedp(FileLine* flp, AstNodeExpr* currp, AstNodeExpr* prevp) {
    if (!currp->dtypep()->skipRefp()->isDouble()) return AstNeq::newTyped(flp, currp, prevp);
    return new AstNeq{flp, new AstRealToBits{flp, currp}, new AstRealToBits{flp, prevp}};
}

AstNodeExpr* SenExprBuilder::newNullGuard(AstNodeExpr* const exprp) {
    return NullGuardVisitor::newGuard(exprp);
}

std::pair<AstNodeExpr*, bool> SenExprBuilder::build(const AstSenItem* senItemp) {
    auto term = createTerm(senItemp);
    if (senItemp->condp()) {
        term.first = new AstAnd{senItemp->fileline(), newIffCondp(senItemp), term.first};
    }
    return term;
}

AstNodeExpr* SenExprBuilder::newIffCondp(const AstSenItem* senItemp) {
    AstNodeExpr* const condp = senItemp->condp();
    // Evaluated instead of the condition, so its random draws are not drawn twice
    return wrapExprWithNullCheck(senItemp->fileline(), V3Const::cloneTreePureButDraws(condp),
                                 condp);
}

AstNodeExpr* SenExprBuilder::buildXInitialEdge(const AstSenItem* senItemp) {
    // Emulate a transition from X to the value the expression has at the first trigger
    // evaluation: a posedge if it is 1, a negedge if it is 0 (IEEE 1800-2023 9.4.2),
    // qualified by 'iff' (9.4.2.3). Named events and level triggers have no X state.
    FileLine* const flp = senItemp->fileline();
    AstNodeExpr* const senp = senItemp->sensp();
    AstNodeExpr* termp = nullptr;
    switch (senItemp->edgeType()) {
    case VEdgeType::ET_CHANGED:
    case VEdgeType::ET_BOTHEDGE: termp = new AstConst{flp, AstConst::BitTrue{}}; break;
    case VEdgeType::ET_POSEDGE: termp = new AstSel{flp, getCurr(senp), 0, 1}; break;
    case VEdgeType::ET_NEGEDGE:
        termp = new AstNot{flp, new AstSel{flp, getCurr(senp), 0, 1}};
        break;
    default: return nullptr;
    }
    termp = wrapExprWithNullCheck(flp, termp, senp);
    if (AstNodeExpr* const condp = senItemp->condp()) {
        termp = new AstAnd{flp, wrapExprWithNullCheck(flp, condp->cloneTreePure(false), condp),
                           termp};
    }
    return termp;
}

std::pair<AstNodeExpr*, bool> SenExprBuilder::build(const AstSenTree* senTreep) {
    FileLine* const flp = senTreep->fileline();
    AstNodeExpr* resultp = nullptr;
    bool firedAtInitialization = false;
    for (const AstSenItem* const senItemp : senTreep->sensespList()) {
        const auto& pair = build(senItemp);
        if (AstNodeExpr* const termp = pair.first) {
            resultp = resultp ? new AstOr{flp, resultp, termp} : termp;
            firedAtInitialization |= pair.second;
        }
    }
    return {resultp, firedAtInitialization};
}

AstNodeExpr* SenExprBuilder::guardExpr(AstNodeExpr* exprp) {
    return wrapExprWithNullCheck(exprp->fileline(), exprp, exprp);
}

SenExprBuilder::Results SenExprBuilder::getResultsAndClearUpdates() {
    m_hasPreUpdate.clear();
    m_hasPostUpdate.clear();
    Results ans = std::move(m_results);
    m_results = {};
    return ans;
}

SenExprBuilder::Results SenExprBuilder::getAndClearResults() {
    m_curr.clear();
    m_prev.clear();
    m_hasPreUpdate.clear();
    m_hasPostUpdate.clear();
    return std::move(m_results);
}
