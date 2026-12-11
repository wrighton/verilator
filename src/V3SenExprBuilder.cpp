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

//######################################################################
// Lift nullable receiver checks along the statement's actual control flow, so a null
// receiver is only checked where it is dereferenced. A null receiver exits the block.
// Visit only original nodes: inserted checks have already been processed.

class SenExprBuilder::GuardVisitor final : public VNVisitor {
    SenExprBuilder& m_builder;  // Allocates temporaries in the enclosing scope
    AstJumpBlock* const m_blockp;  // Exit for an unevaluable statement
    AstNodeStmt* m_stmtsp = nullptr;  // Checks lifted before the current statement

    void addStmtsp(AstNodeStmt* stmtp) { m_stmtsp = AstNode::addNextNull(m_stmtsp, stmtp); }

    AstNodeStmt* lift(AstNodeExpr* exprp) {
        VL_RESTORER(m_stmtsp);
        m_stmtsp = nullptr;
        iterate(exprp);
        return m_stmtsp;
    }

    template <typename T>
    void guardReceiver(T* nodep) {
        iterateChildrenConst(nodep);
        AstNodeExpr* const fromp = nodep->fromp();
        if (!isNullableRef(fromp)) return;
        FileLine* const flp = fromp->fileline();
        AstVarScope* const receiverp = m_builder.createTemp(fromp);
        fromp->replaceWith(new AstVarRef{flp, receiverp, VAccess::READ});
        addStmtsp(new AstAssign{flp, new AstVarRef{flp, receiverp, VAccess::WRITE}, fromp});
        addStmtsp(new AstIf{flp,
                            new AstEq{flp, new AstVarRef{flp, receiverp, VAccess::READ},
                                      new AstConst{flp, AstConst::Null{}}},
                            new AstJumpGo{flp, m_blockp}});
    }

    void visit(AstMemberRef* nodep) override { guardReceiver(nodep); }
    void visit(AstCMethodCall* nodep) override { guardReceiver(nodep); }

    void visit(AstExprStmt* nodep) override {
        iterateAndNextConstNull(nodep->stmtsp());
        if (nodep->stmtsp()) addStmtsp(nodep->stmtsp()->unlinkFrBackWithNext());
        iterate(nodep->resultp());
        nodep->replaceWith(nodep->resultp()->unlinkFrBack());
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstCond* nodep) override {
        iterate(nodep->condp());
        AstNodeStmt* const thenp = lift(nodep->thenp());
        AstNodeStmt* const elsep = lift(nodep->elsep());
        if (!thenp && !elsep) return;
        FileLine* const flp = nodep->fileline();
        AstVarScope* const valuep = m_builder.createTemp(nodep);
        AstIf* const ifp = new AstIf{flp, nodep->condp()->unlinkFrBack(), thenp, elsep};
        ifp->addThensp(new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE},
                                     nodep->thenp()->unlinkFrBack()});
        ifp->addElsesp(new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE},
                                     nodep->elsep()->unlinkFrBack()});
        addStmtsp(ifp);
        nodep->replaceWith(new AstVarRef{flp, valuep, VAccess::READ});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // The right operand is evaluated only if the left one is true for '&&', false for '||'
    void visitLogical(AstNodeBiop* nodep, bool isOr) {
        iterate(nodep->lhsp());
        AstNodeStmt* const rhsStmtsp = lift(nodep->rhsp());
        if (!rhsStmtsp) return;
        FileLine* const flp = nodep->fileline();
        AstVarScope* const valuep = m_builder.createTemp(nodep);
        addStmtsp(new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE},
                                nodep->lhsp()->unlinkFrBack()});
        rhsStmtsp->addNext(new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE},
                                         nodep->rhsp()->unlinkFrBack()});
        AstNodeExpr* const condp = new AstVarRef{flp, valuep, VAccess::READ};
        addStmtsp(isOr ? new AstIf{flp, condp, nullptr, rhsStmtsp}
                       : new AstIf{flp, condp, rhsStmtsp});
        nodep->replaceWith(new AstVarRef{flp, valuep, VAccess::READ});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstLogAnd* nodep) override { visitLogical(nodep, false); }
    void visit(AstLogOr* nodep) override { visitLogical(nodep, true); }
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_stmtsp);
        m_stmtsp = nullptr;
        iterateChildrenConst(nodep);
        if (m_stmtsp) nodep->addHereThisAsNext(m_stmtsp);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    GuardVisitor(SenExprBuilder& builder, AstJumpBlock* blockp)
        : m_builder{builder}
        , m_blockp{blockp} {
        iterateAndNextConstNull(blockp->stmtsp());
    }
};

//######################################################################
// Variables a statement within an expression writes. Writing a member through a handle
// variable writes the variable.

class SenStmtWritesVisitor final : public VNVisitorConst {
    // STATE
    std::unordered_set<const AstVar*> m_writtenps;  // Written
    bool m_inStmt = false;  // Under a statement of an AstExprStmt

    // VISITORS
    void visit(AstExprStmt* nodep) override {
        {
            VL_RESTORER(m_inStmt);
            m_inStmt = true;
            iterateAndNextConstNull(nodep->stmtsp());
        }
        iterateAndNextConstNull(nodep->resultp());
    }
    void visit(AstNodeVarRef* nodep) override {
        if (m_inStmt && nodep->access().isWriteOrRW()) m_writtenps.emplace(nodep->varp());
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    explicit SenStmtWritesVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    static std::unordered_set<const AstVar*> apply(const AstNode* nodep) {
        return SenStmtWritesVisitor{const_cast<AstNode*>(nodep)}.m_writtenps;
    }
};

//######################################################################
// Build the condition under which evaluating an expression reads through no null class or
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
    // The right operand of '&&' and '||' and the branches of '?:' are evaluated only when
    // the expression selects them (IEEE 1800-2023 11.4.7, 11.4.11), so their checks apply
    // only then. A check on an unselected operand would suppress the events of the others.
    void visit(AstLogAnd* nodep) override {
        addCheck(newSubGuard(nodep->lhsp()));
        if (AstNodeExpr* const rhsGuardp = newSubGuard(nodep->rhsp())) {
            FileLine* const flp = nodep->fileline();
            addCheck(new AstLogOr{flp, new AstLogNot{flp, nodep->lhsp()->cloneTree(false)},
                                  rhsGuardp});
        }
    }
    void visit(AstLogOr* nodep) override {
        addCheck(newSubGuard(nodep->lhsp()));
        if (AstNodeExpr* const rhsGuardp = newSubGuard(nodep->rhsp())) {
            addCheck(new AstLogOr{nodep->fileline(), nodep->lhsp()->cloneTree(false), rhsGuardp});
        }
    }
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
        visitor.m_stmtWrittenps = SenStmtWritesVisitor::apply(exprp);
        visitor.iterateConst(exprp);
        return visitor.m_guardp;
    }
};

//######################################################################
// SenExprBuilder implementation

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

bool SenExprBuilder::hasNullableBase(const AstNode* nodep) {
    return nodep->exists([](const AstNode* nodep) {
        const AstNodeExpr* fromp = nullptr;
        if (const AstMemberRef* const memberRefp = VN_CAST(nodep, MemberRef)) {
            fromp = memberRefp->fromp();
        } else if (const AstCMethodCall* const cMethodCallp = VN_CAST(nodep, CMethodCall)) {
            fromp = cMethodCallp->fromp();
        }
        return fromp && isNullableRef(fromp);
    });
}

//######################################################################
// Whether an expression contains statements, as an inlined call

class SenHasStmtsVisitor final : public VNVisitorConst {
    // STATE
    bool m_found = false;  // Found an AstExprStmt

    // VISITORS
    void visit(AstExprStmt*) override { m_found = true; }
    void visit(AstNode* nodep) override {
        if (!m_found) iterateChildrenConst(nodep);
    }

    explicit SenHasStmtsVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    static bool apply(const AstNode* nodep) {
        return SenHasStmtsVisitor{const_cast<AstNode*>(nodep)}.m_found;
    }
};

bool SenExprBuilder::hasStmts(const AstNode* exprp) { return SenHasStmtsVisitor::apply(exprp); }

//######################################################################
// Rewrites a capture of a sen expression with statements so each access through a nullable
// reference checks it where the access executes, honouring what the statements set before. An
// access through null sets a flag instead, a read giving an arbitrary value and a statement
// being skipped, and so are the later statements of the expression, so the flagged capture, then
// discarded, has no more side effects than it must. The references no statement changes are also
// checked before the expression, see newNullSafeCapturep.

class SenExprBuilder::NullSafeVisitor final : public VNVisitor {
    // STATE
    SenExprBuilder& m_builder;  // For temporaries
    AstVarScope* const m_nullHitp;  // Set when an access finds its reference null
    std::vector<AstNodeExpr*> m_writeBaseps;  // Nullable bases of members an lvalue writes
    // Accesses already checked, and the expressions made, which iteration revisits
    std::unordered_set<const AstNode*> m_doneps;
    std::vector<AstExprStmt*> m_exprStmtps;  // The expressions with statements rewritten
    bool m_checked = false;  // Checked an access
    // Stand-ins for reads through null, by type, see guardRead
    std::unordered_map<const AstNodeDType*, AstVarScope*> m_anyps;

    // METHODS
    AstNodeStmt* newSetNullHit(FileLine* flp) const {
        return new AstAssign{flp, new AstVarRef{flp, m_nullHitp, VAccess::WRITE},
                             new AstConst{flp, AstConst::BitTrue{}}};
    }
    // Check that the reference 'basep' is not null. A base other than a variable reference, as
    // a checked member read, is first moved into a temporary, assigned by a statement appended
    // to 'stmtsp', so it is evaluated once.
    AstNodeExpr* newNotNull(AstNodeExpr* basep, AstNodeStmt*& stmtsp) {
        FileLine* const flp = basep->fileline();
        if (!VN_IS(basep, VarRef)) {
            AstVarScope* const tempp = m_builder.createTemp(basep);
            AstVarRef* const refp = new AstVarRef{flp, tempp, VAccess::READ};
            basep->replaceWith(refp);
            AstNodeStmt* const assignp
                = new AstAssign{flp, new AstVarRef{flp, tempp, VAccess::WRITE}, basep};
            stmtsp = stmtsp ? AstNode::addNext(stmtsp, assignp) : assignp;
            basep = refp;
        }
        return new AstNeq{flp, basep->cloneTree(false), new AstConst{flp, AstConst::Null{}}};
    }
    // Check the member read 'nodep' through a nullable reference
    void guardRead(AstMemberRef* nodep) {
        FileLine* const flp = nodep->fileline();
        AstNodeStmt* stmtsp = nullptr;
        AstNodeExpr* const checkp = newNotNull(nodep->fromp(), stmtsp);
        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        // The capture is discarded, so any value of the type stands in for the read
        AstVarScope*& anypr = m_anyps[nodep->dtypep()];
        if (!anypr) anypr = m_builder.createTemp(nodep);
        AstExprStmt* const elsep
            = new AstExprStmt{flp, newSetNullHit(flp), new AstVarRef{flp, anypr, VAccess::READ}};
        m_doneps.emplace(elsep);
        AstNodeExpr* newp = new AstCond{flp, checkp, nodep, elsep};
        if (stmtsp) {
            newp = new AstExprStmt{flp, stmtsp, newp};
            m_doneps.emplace(newp);
        }
        relinker.relink(newp);
        m_checked = true;
    }
    // Check the statement 'stmtp' accessing through the nullable references 'bases'
    void guardStmt(AstNodeStmt* stmtp, const std::vector<AstNodeExpr*>& bases) {
        FileLine* const flp = stmtp->fileline();
        AstNodeStmt* stmtsp = nullptr;
        AstNodeExpr* condp = nullptr;
        for (AstNodeExpr* const basep : bases) {
            AstNodeExpr* const checkp = newNotNull(basep, stmtsp);
            condp = condp ? new AstLogAnd{flp, condp, checkp} : checkp;
        }
        VNRelinker relinker;
        stmtp->unlinkFrBack(&relinker);
        AstNodeStmt* const ifp = new AstIf{flp, condp, stmtp, newSetNullHit(flp)};
        relinker.relink(stmtsp ? AstNode::addNext(stmtsp, ifp) : ifp);
        m_checked = true;
    }
    // Skip the statements of 'nodep' once an access found its reference null
    void skipAfterHit(AstExprStmt* nodep) {
        for (AstNode *stmtp = nodep->stmtsp(), *nextp; stmtp; stmtp = nextp) {
            nextp = stmtp->nextp();
            if (VN_IS(stmtp, Comment)) continue;
            FileLine* const flp = stmtp->fileline();
            VNRelinker relinker;
            stmtp->unlinkFrBack(&relinker);
            relinker.relink(
                new AstIf{flp, new AstLogNot{flp, new AstVarRef{flp, m_nullHitp, VAccess::READ}},
                          VN_AS(stmtp, NodeStmt)});
        }
    }

    // VISITORS
    void visit(AstExprStmt* nodep) override {
        if (!m_doneps.emplace(nodep).second) return;
        m_exprStmtps.push_back(nodep);
        iterateChildren(nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (!m_doneps.emplace(nodep).second) return;
        iterateChildren(nodep);
        if (!isNullableRef(nodep->fromp())) return;
        if (nodep->access().isWriteOrRW()) {
            m_writeBaseps.push_back(nodep->fromp());
        } else {
            guardRead(nodep);
        }
    }
    // A method call is a statement after V3Task, its result returned through an argument
    void visit(AstStmtExpr* nodep) override {
        AstCMethodCall* const callp = VN_CAST(nodep->exprp(), CMethodCall);
        if (!callp || !isNullableRef(callp->fromp())) {
            iterateChildren(nodep);
            return;
        }
        if (!m_doneps.emplace(callp).second) return;
        iterateChildren(callp);
        guardStmt(nodep, {callp->fromp()});
    }
    void visit(AstNodeAssign* nodep) override {
        iterateAndNextNull(nodep->rhsp());
        VL_RESTORER_CLEAR(m_writeBaseps);
        iterateAndNextNull(nodep->lhsp());
        if (!m_writeBaseps.empty()) guardStmt(nodep, m_writeBaseps);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // CONSTRUCTORS
    NullSafeVisitor(SenExprBuilder& builder, AstNodeAssign* capturep, AstVarScope* nullHitp)
        : m_builder{builder}
        , m_nullHitp{nullHitp} {
        iterate(capturep);
        if (m_checked) {
            for (AstExprStmt* const exprStmtp : m_exprStmtps) skipAfterHit(exprStmtp);
        }
    }

public:
    // Rewrite the capture 'capturep' of a sen expression
    static void apply(SenExprBuilder& builder, AstNodeAssign* capturep, AstVarScope* nullHitp) {
        NullSafeVisitor{builder, capturep, nullHitp};
    }
};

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
    return createTemp(name, exprp->dtypep());
}

AstVarScope* SenExprBuilder::createTemp(const string& name, AstNodeDType* dtypep) {
    // Not shared between instances, as the users might move the variables into processes
    FileLine* const flp = m_scopep->fileline();
    AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, name, dtypep};
    varp->isInternal(true);
    m_scopep->modp()->addStmtsp(varp);
    AstVarScope* const vscp = new AstVarScope{flp, m_scopep, varp};
    m_scopep->addVarsp(vscp);
    m_results.m_vars.push_back(varp);
    return vscp;
}

AstVarScope* SenExprBuilder::getCreateNullHit(AstNodeExpr* exprp) {
    const auto result = m_nullHit.emplace(*exprp, nullptr);
    if (result.second)
        result.first->second = createTemp(m_prevNames.get("__VnullHit"), exprp->findBitDType());
    return result.first->second;
}

AstNodeStmt* SenExprBuilder::newNullSafeCapturep(AstNodeExpr* exprp, AstVarScope* nullHitp,
                                                 AstVarScope* valuep) {
    FileLine* const flp = exprp->fileline();
    // The references no statement changes are checked before the expression, so a capture
    // reading through them while null runs no statement, as the flag skips them
    AstNodeExpr* const guardp = NullGuardVisitor::newGuard(exprp);
    AstNodeStmt* const stmtsp
        = new AstAssign{flp, new AstVarRef{flp, nullHitp, VAccess::WRITE},
                        guardp ? static_cast<AstNodeExpr*>(new AstLogNot{flp, guardp})
                               : new AstConst{flp, AstConst::BitFalse{}}};
    AstAssign* const capturep
        = new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE}, exprp};
    NullSafeVisitor::apply(*this, capturep, nullHitp);
    return AstNode::addNext<AstNodeStmt, AstNodeStmt>(stmtsp, capturep);
}

void SenExprBuilder::addNullSafeCapture(std::vector<AstNodeStmt*>& stmtps, AstNodeExpr* exprp,
                                        AstVarScope* nullHitp, AstVarScope* dstp) {
    FileLine* const flp = exprp->fileline();
    AstVarScope* const valuep = createTemp(exprp);
    stmtps.push_back(newNullSafeCapturep(exprp->cloneTree(false), nullHitp, valuep));
    stmtps.push_back(new AstIf{flp,
                               new AstLogNot{flp, new AstVarRef{flp, nullHitp, VAccess::READ}},
                               new AstAssign{flp, new AstVarRef{flp, dstp, VAccess::WRITE},
                                             new AstVarRef{flp, valuep, VAccess::READ}}});
}

AstNodeStmt* SenExprBuilder::guardStmt(AstNodeStmt* stmtp) {
    if (!hasNullableBase(stmtp)) return stmtp;
    AstJumpBlock* const blockp = new AstJumpBlock{stmtp->fileline(), stmtp};
    GuardVisitor{*this, blockp};
    return blockp;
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
        if (hasStmts(exprp)) {
            addNullSafeCapture(m_results.m_preUpdates, exprp, getCreateNullHit(exprp), currp);
        } else {
            m_results.m_preUpdates.push_back(guardStmt(new AstAssign{
                flp, new AstVarRef{flp, currp, VAccess::WRITE}, exprp->cloneTree(false)}));
        }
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

AstNodeExpr* SenExprBuilder::getEvent(AstNodeExpr* senp) {
    if (isSimpleExpr(senp) || v3Global.assignsEvents() || !senp->isPure()) return getCurr(senp);
    ++m_inPlaceEvents;
    return senp->cloneTree(false);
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
        if (hasStmts(exprp)) {
            addNullSafeCapture(m_results.m_inits, exprp, getCreateNullHit(exprp), prevp);
        } else {
            AstAssign* const initp = new AstAssign{flp, new AstVarRef{flp, prevp, VAccess::WRITE},
                                                   keptPortConnection(exprp->cloneTree(false))};
            m_results.m_inits.push_back(guardStmt(initp));
        }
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
            m_results.m_postUpdates.push_back(guardStmt(cmhp->makeStmt()));
        } else {
            m_results.m_postUpdates.push_back(guardStmt(new AstAssign{flp, wrPrev(), rdCurr()}));
        }
    }

    return prevp;
}

AstNodeExpr* SenExprBuilder::stateAccessp(AstNodeExpr* exprp) {
    AstNodeSel* const selp = VN_CAST(exprp, NodeSel);
    // An element of a queue or dynamic array, and what it is selected from, is accessed as it
    // was. So is a member of a struct, or any other select than of an array.
    if (!selp || VN_IS(selp, QueueSel) || VN_IS(selp, DynArraySel)) return exprp;
    if (!VN_IS(selp, AssocSel) && !VN_IS(selp, WildcardSel)) {
        VNRelinker relinker;
        AstNodeExpr* const fromp = selp->fromp()->unlinkFrBack(&relinker);
        relinker.relink(stateAccessp(fromp));
        return exprp;
    }
    AstNodeExpr* const fromp = stateAccessp(selp->fromp()->unlinkFrBack());
    AstCMethodHard* const newp = new AstCMethodHard{
        selp->fileline(), fromp, VCMethod::ASSOC_AT_STATE, selp->bitp()->unlinkFrBack()};
    newp->dtypeFrom(selp);
    VL_DO_DANGLING(selp->deleteTree(), selp);
    return newp;
}

bool SenExprBuilder::isFixedEvent(const AstNodeExpr* exprp) {
    if (VN_IS(exprp, NodeVarRef)) return true;
    if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
        // A class handle may be reassigned or null, but not one to a fork's dynamic scope,
        // holding the automatic variables of the forking process
        const AstClassRefDType* const dtypep
            = VN_CAST(refp->fromp()->dtypep()->skipRefp(), ClassRefDType);
        return VN_IS(refp->fromp(), VarRef) && dtypep && dtypep->classp()->isDynScope();
    }
    return false;
}

bool SenExprBuilder::isComputedFromVars(AstNodeExpr* exprp) {
    // Some operators have effects, as $urandom_range
    return exprp->isPure() && exprp->forall([](const AstNode* nodep) {
        return VN_IS(nodep, VarRef) || VN_IS(nodep, Const) || VN_IS(nodep, NodeUniop)
               || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop);
    });
}

bool SenExprBuilder::isNeverFiredEvent(const AstNodeExpr* exprp) {
    // A module temporary, which a user cannot declare, or an element of an array of it
    if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
        return refp->varp()->varType() == VVarType::MODULETEMP;
    }
    const AstCond* const condp = VN_CAST(exprp, Cond);
    if (!condp) return false;
    const AstArraySel* const selp = VN_CAST(condp->thenp(), ArraySel);
    return selp && VN_IS(selp->fromp(), ConsArray) && isNeverFiredEvent(condp->elsep());
}

bool SenExprBuilder::isFixedElement(const AstNodeExpr* exprp) {
    // An index out of range selects the event V3Unknown reads instead
    if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
        return isComputedFromVars(condp->condp()) && isFixedElement(condp->thenp())
               && isNeverFiredEvent(condp->elsep());
    }
    const AstArraySel* const selp = VN_CAST(exprp, ArraySel);
    return selp && isComputedFromVars(selp->bitp())
           && (isFixedEvent(selp->fromp()) || isFixedElement(selp->fromp()));
}

void SenExprBuilder::collectSelectors(AstNodeExpr* exprp, std::vector<AstNodeExpr*>& selectorps) {
    // Not the indices of the event read at an index out of range
    if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
        selectorps.push_back(condp->condp());
        collectSelectors(condp->thenp(), selectorps);
    } else if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
        selectorps.push_back(selp->bitp());
        collectSelectors(selp->fromp(), selectorps);
    }
}

AstVarScope* SenExprBuilder::getCapturedElement(AstNodeExpr* exprp) {
    const auto pair = m_captured.emplace(*exprp, nullptr);
    if (!pair.second) return pair.first->second;
    FileLine* const flp = exprp->fileline();
    AstVarScope* const vscp = createTemp(exprp);
    pair.first->second = vscp;
    // The element is selected by copies of its indices, and of the conditions guarding them,
    // taken again when one of them changes value
    AstNodeExpr* const elemp = exprp->cloneTree(false);
    std::vector<AstNodeExpr*> selectorps;
    collectSelectors(elemp, selectorps);
    AstNodeStmt* capturesp = nullptr;
    AstNodeExpr* changedp = nullptr;
    for (AstNodeExpr* const selectorp : selectorps) {
        if (VN_IS(selectorp, Const)) continue;
        AstVarScope* const copyp = createTemp(selectorp);
        AstNodeExpr* const neqp = AstNeq::newTyped(flp, selectorp->cloneTree(false),
                                                   new AstVarRef{flp, copyp, VAccess::READ});
        changedp = changedp ? new AstLogOr{flp, changedp, neqp} : neqp;
        changedp->dtypeSetBit();
        capturesp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
            capturesp, new AstAssign{flp, new AstVarRef{flp, copyp, VAccess::WRITE},
                                     selectorp->cloneTree(false)});
        selectorp->replaceWith(new AstVarRef{flp, copyp, VAccess::READ});
        VL_DO_DANGLING(selectorp->deleteTree(), selectorp);
    }
    capturesp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
        capturesp, new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, elemp});
    if (changedp) {
        m_results.m_preUpdates.push_back(new AstIf{flp, changedp, capturesp->cloneTree(true)});
    }
    m_results.m_inits.push_back(capturesp);
    return vscp;
}

AstVarScope* SenExprBuilder::getCaptured(AstNodeExpr* exprp) {
    const auto pair = m_captured.emplace(*exprp, nullptr);
    if (pair.second) {
        AstVarScope* const vscp = createTemp(exprp);
        pair.first->second = vscp;
        FileLine* const flp = exprp->fileline();
        m_results.m_inits.push_back(
            new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, exprp->cloneTree(false)});
    }
    return pair.first->second;
}

AstVarScope* SenExprBuilder::getConsumedSeq(const AstSenItem* senItemp) {
    const auto pair = m_consumedSeqs.emplace(*senItemp, nullptr);
    if (pair.second) {
        pair.first->second
            = createTemp(m_prevNames.get("consumedSeq"), senItemp->findUInt64DType());
    }
    return pair.first->second;
}

AstVarScope* SenExprBuilder::getIffLatchedSeq(const AstSenItem* senItemp) {
    AstVarScope*& vscpr = m_iffLatchedSeqs.at(*senItemp);
    if (!vscpr) vscpr = createTemp(m_prevNames.get("iffLatchedSeq"), senItemp->findUInt64DType());
    return vscpr;
}

bool SenExprBuilder::isIffLatched(const AstSenItem* senItemp) const {
    return m_iffLatchedSeqs.count(*senItemp);
}

bool SenExprBuilder::isPlainEventTrigger(const AstSenItem* senItemp) const {
    const AstVarRef* const refp = VN_CAST(senItemp->sensp(), VarRef);
    return refp && !senItemp->condp() && m_plainEvents.count(refp->varScopep());
}

AstNodeStmt* SenExprBuilder::newClearStmtp(const AstSenItem* senItemp) {
    if (!m_samplesIff) return nullptr;
    return newClearFiredStmtp(senItemp, getEvent(senItemp->sensp()));
}

AstNodeStmt* SenExprBuilder::newClearFiredStmtp(const AstSenItem* senItemp,
                                                AstNodeExpr* clearFromp) {
    FileLine* const flp = senItemp->fileline();
    // The event is modified, so the select (e.g. assoc array) must be an lvalue
    AstNodeExpr* const targetp = clearFromp->getVAccessTargetRecurse();
    if (AstNodeVarRef* const refp = VN_CAST(targetp, NodeVarRef)) {
        refp->access(VAccess::WRITE);
    } else if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef)) {
        // An event member itself is not written, only the container selected from
        if (refp != clearFromp) refp->access(VAccess::WRITE);
    }
    // Waiting on an event does not create the element of an associative array holding it: the
    // element whose fired state was read, or the default value read for it, is cleared
    AstCMethodHard* const clearp
        = new AstCMethodHard{flp, stateAccessp(clearFromp), VCMethod::EVENT_CLEAR_FIRED};
    clearp->dtypeSetVoid();
    return guardStmt(clearp->makeStmt());
}

void SenExprBuilder::setIffLatched(const AstSenItem* senItemp) {
    m_iffLatchedSeqs.emplace(*senItemp, nullptr);
}

AstNodeStmt* SenExprBuilder::newConsumeStmtp(const AstSenItem* senItemp) {
    FileLine* const flp = senItemp->fileline();
    // A trigger reading only the latched occurrences forgets them
    if (isIffLatched(senItemp)) {
        return new AstAssign{flp, new AstVarRef{flp, getIffLatchedSeq(senItemp), VAccess::WRITE},
                             new AstConst{flp, AstConst::Unsized64{}, 0}};
    }
    return new AstAssign{flp, new AstVarRef{flp, getConsumedSeq(senItemp), VAccess::WRITE},
                         new AstCExpr{flp, "vlSymsp->__Vm_waitSeq++", 64}};
}

// Do not trigger user named-event processes after $finish.
AstNodeExpr* SenExprBuilder::newNotFinishp(FileLine* flp) {
    return new AstCExpr{flp,
                        "VL_LIKELY(!vlSymsp->_vm_contextp__->gotFinish() && "
                        "!vlSymsp->_vm_contextp__->finishPending())",
                        1};
}

AstNodeStmt* SenExprBuilder::newIffLatchStmtsp(const AstSenItem* senItemp) {
    FileLine* const flp = senItemp->fileline();
    // The fire stamped the event with the model's wait sequence. Reading it there keeps the
    // event, which no trigger reads otherwise, a member, rather than a local made on every call.
    AstCMethodHard* const seqp
        = new AstCMethodHard{flp, senItemp->sensp()->cloneTree(false), VCMethod::EVENT_WAIT_SEQ};
    seqp->dtypeSetUInt64();
    return new AstIf{
        flp, newIffCondp(senItemp),
        new AstAssign{flp, new AstVarRef{flp, getIffLatchedSeq(senItemp), VAccess::WRITE}, seqp}};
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
            return {guardExpr(resultp), fireAtInit};
        }
        return {guardExpr(newChangedp(flp, currp(), prevp())), fireAtInit};
    }
    case VEdgeType::ET_BOTHEDGE:  //
        return {guardExpr(lsb(new AstXor{flp, currp(), prevp()})), false};
    case VEdgeType::ET_POSEDGE:  //
        return {guardExpr(lsb(new AstAnd{flp, currp(), new AstNot{flp, prevp()}})), false};
    case VEdgeType::ET_NEGEDGE:  //
        return {guardExpr(lsb(new AstAnd{flp, new AstNot{flp, currp()}, prevp()})), false};
    case VEdgeType::ET_EVENT: {
        UASSERT_OBJ(v3Global.hasEvents(), senItemp, "Inconsistent");
        // A conditional of events with a condition with X or Z bits folds to no event
        if (VN_IS(senp, Const)) {
            senp->v3warn(E_UNSUPPORTED, "Unsupported: event control on a conditional of events "
                                        "with a condition with X or Z bits");
            return {new AstConst{flp, AstConst::BitFalse{}}, false};
        }

        // Assigning an event variable affects only waits started after the assignment (IEEE
        // 1800-2023 15.5.5.1), so a dynamic wait reads a copy of the event taken when it starts,
        // or, for an element of a fixed array at indices computed from variables by operators,
        // taken again when an index changes value, as the wait follows the indices. Events are
        // only assigned if assignable. One reached through a class handle, selected otherwise, as
        // by a conditional operator, or an element of a queue, dynamic or associative array, is
        // read through it.
        AstVarScope* capturedp = nullptr;
        if (m_captureEvents && v3Global.assignsEvents()) {
            if (isFixedEvent(senp)) {
                capturedp = getCaptured(senp);
            } else if (isFixedElement(senp)) {
                capturedp = getCapturedElement(senp);
            }
        }

        AstNodeExpr* const eventp
            = capturedp ? new AstVarRef{flp, capturedp, VAccess::READ} : getEvent(senp);
        AstCMethodHard* callp;
        if (m_captureEvents) {
            // A wait that starts wakes on the fires after it started or last evaluated its
            // trigger, without changing the event, which other waits also see (see
            // VlEvent::firedSince)
            if (!m_results.m_consumedSeqp) {
                m_results.m_consumedSeqp
                    = createTemp(m_prevNames.get("consumedSeq"), senp->findUInt64DType());
                v3Global.setWaitsDynamicEvents();
            }
            callp
                = new AstCMethodHard{flp, eventp, VCMethod::EVENT_FIRED_SINCE,
                                     new AstVarRef{flp, m_results.m_consumedSeqp, VAccess::READ}};
            callp->addPinsp(new AstCExpr{flp, "vlSymsp->__Vm_waitSeqEvaluated", 64});
        } else if (isPlainEventTrigger(senItemp)) {
            // Clear 'fired' state when done (guarded if through a nullable reference)
            m_results.m_postUpdates.push_back(
                newClearFiredStmtp(senItemp, eventp->cloneTree(false)));
            // Get 'fired' state
            callp = new AstCMethodHard{flp, eventp, VCMethod::EVENT_IS_FIRED};
        } else {
            // A static trigger is set by the fires the triggers were not computed with yet, and
            // since a wait starting on it consumed the fires so far (see newConsumeStmtp),
            // without changing the event, which other triggers also see
            UASSERT_OBJ(m_eventSeqAfterp, senItemp,
                        "Static event trigger without a wait sequence");
            callp
                = new AstCMethodHard{flp, eventp, VCMethod::EVENT_FIRED_SINCE,
                                     new AstVarRef{flp, getConsumedSeq(senItemp), VAccess::READ}};
            callp->addPinsp(new AstVarRef{flp, m_eventSeqAfterp, VAccess::READ});
        }
        callp->dtypeSetBit();
        AstNodeExpr* firedp = callp;
        if (!m_captureEvents && senItemp->condp()) {
            // The condition is sampled with the trigger, on the 'fired' state a wait starting on
            // the event clears (see newClearStmtp)
            AstCMethodHard* const isFiredp
                = new AstCMethodHard{flp, eventp->cloneTree(false), VCMethod::EVENT_IS_FIRED};
            isFiredp->dtypeSetBit();
            firedp = new AstLogAnd{flp, isFiredp, firedp};
            // Qualified by build()
            return {guardExpr(firedp), false};
        }
        firedp = guardExpr(firedp);
        return {new AstLogAnd{flp, newNotFinishp(flp), firedp}, false};
    }
    case VEdgeType::ET_TRUE:
        // An unevaluable level is false, not the value from a previous evaluation
        return {hasNullableBase(senp) ? guardExpr(senp->cloneTree(false)) : currp(), false};
    default:  // LCOV_EXCL_START
        senItemp->v3fatalSrc("Unknown edge type");
        return {nullptr, false};
    }  // LCOV_EXCL_STOP
}

std::pair<AstNodeExpr*, bool> SenExprBuilder::build(const AstSenItem* senItemp) {
    if (!senItemp->condp()) return createTerm(senItemp);
    FileLine* const flp = senItemp->fileline();
    if (m_captureEvents || senItemp->edgeType() != VEdgeType::ET_EVENT) {
        auto term = createTerm(senItemp);
        term.first = new AstAnd{flp, newIffCondp(senItemp), term.first};
        return term;
    }
    AstNodeExpr* termp;
    if (isIffLatched(senItemp)) {
        // The occurrences a fire latched the condition true of (see newIffLatchStmtsp)
        termp = new AstGt{flp, new AstVarRef{flp, getIffLatchedSeq(senItemp), VAccess::READ},
                          new AstVarRef{flp, m_eventSeqAfterp, VAccess::READ}};
    } else {
        termp = new AstLogAnd{flp, createTerm(senItemp).first, newIffCondp(senItemp)};
    }
    return {new AstLogAnd{flp, newNotFinishp(flp), termp}, false};
}

AstNodeExpr* SenExprBuilder::newIffCondp(const AstSenItem* senItemp) {
    // Evaluated instead of the condition, so its random draws are not drawn twice
    return guardExpr(V3Const::cloneTreePureButDraws(senItemp->condp()));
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
    if (!hasNullableBase(exprp)) return exprp;
    FileLine* const flp = exprp->fileline();
    if (hasStmts(exprp)) {
        AstVarScope* const nullHitp = createTemp(m_prevNames.get("__VnullHit"), exprp->findBitDType());
        AstVarScope* const valuep = createTemp(exprp);
        AstNodeStmt* const stmtsp = newNullSafeCapturep(exprp, nullHitp, valuep);
        AstNodeExpr* const resultp
            = new AstLogAnd{flp, new AstLogNot{flp, new AstVarRef{flp, nullHitp, VAccess::READ}},
                            new AstVarRef{flp, valuep, VAccess::READ}};
        return new AstExprStmt{flp, stmtsp, resultp};
    }
    AstVarScope* const valuep = createTemp(exprp);
    AstNodeStmt* const stmtsp = new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE},
                                              new AstConst{flp, AstConst::BitFalse{}}};
    AstNode::addNext<AstNodeStmt, AstNodeStmt>(
        stmtsp, guardStmt(new AstAssign{flp, new AstVarRef{flp, valuep, VAccess::WRITE}, exprp}));
    return new AstExprStmt{flp, stmtsp, new AstVarRef{flp, valuep, VAccess::READ}};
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
    m_captured.clear();
    m_nullHit.clear();
    m_hasPreUpdate.clear();
    m_hasPostUpdate.clear();
    Results ans = std::move(m_results);
    m_results = {};
    return ans;
}

AstNodeExpr* SenExprBuilder::newNullGuard(AstNodeExpr* exprp) {
    return NullGuardVisitor::newGuard(exprp);
}
