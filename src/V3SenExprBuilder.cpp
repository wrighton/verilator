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

//######################################################################
// Variables a statement within an expression writes. Writing a member through a handle
// variable writes the variable.

class SenStmtWritesVisitor final : public VNVisitorConst {
    // STATE
    std::unordered_set<const AstVar*> m_writtenps;  // Written
    // A statement writes through a reference or calls a function, so it may change what any
    // read through a reference, also one aliasing another, gives
    bool m_opaque = false;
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
    void visit(AstNodeAssign* nodep) override {
        if (m_inStmt && !VN_IS(nodep->lhsp(), NodeVarRef)) m_opaque = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        if (m_inStmt) m_opaque = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodCall* nodep) override {
        if (m_inStmt) m_opaque = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        // E.g. a queue's delete() through a reference
        if (m_inStmt) m_opaque = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (m_inStmt) m_opaque = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    explicit SenStmtWritesVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    // Returns the variables the statements of 'nodep' write, and whether they may write more
    static std::pair<std::unordered_set<const AstVar*>, bool> apply(const AstNode* nodep) {
        SenStmtWritesVisitor visitor{const_cast<AstNode*>(nodep)};
        return {std::move(visitor.m_writtenps), visitor.m_opaque};
    }
};

// Builds the condition under which evaluating an expression reads through no null class or
// virtual interface reference. Checks come innermost first, so that the short-circuit
// evaluation of their conjunction also guards the outer references themselves.
class SenExprBuilder::NullGuardVisitor final : public VNVisitor {
    AstNodeExpr* m_guardp = nullptr;  // Conjunction of the checks so far, nullptr if none
    // For temporaries, if the expression has effects and is evaluated after the checks, see
    // newCopyp
    SenExprBuilder* m_builderp = nullptr;
    // Variables a statement within the expression writes, e.g. the result of a lowered call.
    // A guard is evaluated before the expression, so it cannot read them.
    std::unordered_set<const AstVar*> m_stmtWrittenps;
    // A statement may write more than m_stmtWrittenps (see SenStmtWritesVisitor::m_opaque), and
    // every read through a reference is checked where it executes
    bool m_stmtsOpaque = false;
    bool readsStmtWritten(const AstNodeExpr* nodep) const {
        if (m_stmtsOpaque) return true;
        return !m_stmtWrittenps.empty() && nodep->exists([&](const AstVarRef* refp) {
            return m_stmtWrittenps.count(refp->varp()) != 0;
        });
    }
    // A copy of the operand 'nodep' for a check. With 'm_builderp', the operand is instead
    // evaluated by the check into a temporary, which the expression then reads in its place, so
    // it is evaluated once (IEEE 1800-2023 9.4.2.3), and reads the same value as the check even
    // where effects of the expression change what it reads
    AstNodeExpr* newCopyp(AstNodeExpr* const nodep) {
        if (!m_builderp) return nodep->cloneTree(false);
        FileLine* const flp = nodep->fileline();
        AstVarScope* const tempp = m_builderp->createTemp(nodep);
        nodep->replaceWith(new AstVarRef{flp, tempp, VAccess::READ});
        return new AstExprStmt{
            flp, new AstAssign{flp, new AstVarRef{flp, tempp, VAccess::WRITE}, nodep},
            new AstVarRef{flp, tempp, VAccess::READ}};
    }
    // Add a check to the conjunction
    void addCheck(AstNodeExpr* const condp) {
        if (!condp) return;
        m_guardp = m_guardp ? new AstLogAnd{condp->fileline(), m_guardp, condp} : condp;
    }
    // Returns the checks of a subexpression or statement list, or nullptr if there are none
    AstNodeExpr* newSubGuard(AstNode* const nodep) {
        AstNodeExpr* const outerp = m_guardp;
        m_guardp = nullptr;
        iterateAndNextNull(nodep);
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
        iterateAndNextNull(operandps[0]);
        AstNodeExpr* const outerp = m_guardp;
        // The checks of each later operand
        std::vector<AstNodeExpr*> guardps(operandps.size(), nullptr);
        for (size_t i = 1; i < operandps.size(); ++i) {
            m_guardp = nullptr;
            iterateAndNextNull(operandps[i]);
            guardps[i] = m_guardp;
        }
        m_guardp = outerp;
        FileLine* const flp = nodep->fileline();
        // Whether the operand ends the evaluation of the chain
        const auto newEndsp = [&](AstNodeExpr* const operandp) -> AstNodeExpr* {
            AstNodeExpr* const copyp = newCopyp(operandp);
            return isAnd ? static_cast<AstNodeExpr*>(new AstLogNot{flp, copyp}) : copyp;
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
    // The checks of a branch apply only if it is selected. A condition a statement sets cannot
    // be read before the expression, so then the branches are checked only where they execute.
    void visitBranches(AstNodeExpr* const condp, AstNode* const thensp, AstNode* const elsesp) {
        addCheck(newSubGuard(condp));
        if (readsStmtWritten(condp)) return;
        AstNodeExpr* const thenGuardp = newSubGuard(thensp);
        AstNodeExpr* const elseGuardp = newSubGuard(elsesp);
        if (!thenGuardp && !elseGuardp) return;
        FileLine* const flp = condp->fileline();
        AstNodeExpr* const selectorp = newCopyp(condp);
        AstNodeExpr* const selectp = new AstCond{
            flp, selectorp, thenGuardp ? thenGuardp : new AstConst{flp, AstConst::BitTrue{}},
            elseGuardp ? elseGuardp : new AstConst{flp, AstConst::BitTrue{}}};
        selectp->dtypeSetBit();
        addCheck(selectp);
    }
    void visit(AstCond* nodep) override {
        visitBranches(nodep->condp(), nodep->thenp(), nodep->elsep());
    }
    // A temporary the checks set could not follow the statements, as in a loop, so what an
    // expression with statements reads is copied
    void visit(AstExprStmt* nodep) override {
        VL_RESTORER(m_builderp);
        m_builderp = nullptr;
        iterateChildren(nodep);
    }
    // An 'if' is a statement of an expression, as a lowered call or conditional
    void visit(AstIf* nodep) override {
        visitBranches(nodep->condp(), nodep->thensp(), nodep->elsesp());
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildren(nodep);
        AstNodeExpr* const fromp = nodep->fromp();
        if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
        FileLine* const flp = fromp->fileline();
        addCheck(new AstNeq{flp, newCopyp(fromp), new AstConst{flp, AstConst::Null{}}});
    }
    void visit(AstCMethodCall* nodep) override {
        // A method call also reads through its receiver (as upstream #9318)
        iterateChildren(nodep);
        AstNodeExpr* const fromp = nodep->fromp();
        if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
        FileLine* const flp = fromp->fileline();
        addCheck(new AstNeq{flp, newCopyp(fromp), new AstConst{flp, AstConst::Null{}}});
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // Returns the checks of 'exprp', or nullptr if there are none. If 'inPlaceChecked', the
    // expression is evaluated with a check at each read through a reference
    // (NullSafeVisitor), so no check is needed where its statements may change the reference.
    // With 'builderp', 'exprp' has effects and is evaluated after the checks, see newCopyp.
    static AstNodeExpr* newGuard(AstNodeExpr* const exprp, bool inPlaceChecked = false,
                                 SenExprBuilder* builderp = nullptr) {
        NullGuardVisitor visitor;
        visitor.m_builderp = builderp;
        bool stmtsOpaque;
        std::tie(visitor.m_stmtWrittenps, stmtsOpaque) = SenStmtWritesVisitor::apply(exprp);
        visitor.m_stmtsOpaque = inPlaceChecked && stmtsOpaque;
        visitor.iterate(exprp);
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
    AstNodeExpr* const guardp = NullGuardVisitor::newGuard(exprp, true);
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

AstNodeStmt* SenExprBuilder::wrapStmtWithNullCheck(FileLine* flp, AstNodeStmt* stmtp,
                                                   AstNodeExpr* exprp) {
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp);
    if (!checkp) return stmtp;
    return new AstIf{flp, checkp, stmtp};
}

AstNodeExpr* SenExprBuilder::newGuardedp(FileLine* flp, AstNodeExpr* checkp,
                                         AstNodeExpr* triggerp) {
    if (!checkp) return triggerp;
    AstNodeExpr* const falsep = new AstConst{flp, AstConst::BitFalse{}};
    AstNodeExpr* const condp = new AstCond{flp, checkp, triggerp, falsep};
    condp->dtypeSetBit();
    return condp;
}

AstNodeExpr* SenExprBuilder::wrapExprWithNullCheck(FileLine* flp, AstNodeExpr* triggerp,
                                                   AstNodeExpr* exprp) {
    return newGuardedp(flp, NullGuardVisitor::newGuard(exprp), triggerp);
}

AstNodeExpr* SenExprBuilder::newNullCheckedp(FileLine* flp, AstNodeExpr* exprp) {
    if (isRepeatableCond(exprp)) return wrapExprWithNullCheck(flp, exprp, exprp);
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp, false, this);
    if (!checkp) return exprp;
    // The guard sets temporaries the expression reads, so the expression is evaluated by a
    // statement the guard selects, before which V3Premit computes any wide part of it
    AstVarScope* const resultp = createTemp(m_prevNames.get("__VnullChecked"), exprp->dtypep());
    AstNodeStmt* const stmtsp = new AstAssign{flp, new AstVarRef{flp, resultp, VAccess::WRITE},
                                              new AstConst{flp, AstConst::BitFalse{}}};
    stmtsp->addNext(new AstIf{
        flp, checkp, new AstAssign{flp, new AstVarRef{flp, resultp, VAccess::WRITE}, exprp}});
    return new AstExprStmt{flp, stmtsp, new AstVarRef{flp, resultp, VAccess::READ}};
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
            m_results.m_preUpdates.push_back(
                wrapStmtWithNullCheck(flp,
                                      new AstAssign{flp, new AstVarRef{flp, currp, VAccess::WRITE},
                                                    exprp->cloneTree(false)},
                                      exprp));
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
            m_results.m_inits.push_back(wrapStmtWithNullCheck(flp, initp, exprp));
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
            m_results.m_postUpdates.push_back(wrapStmtWithNullCheck(flp, cmhp->makeStmt(), exprp));
        } else {
            m_results.m_postUpdates.push_back(
                wrapStmtWithNullCheck(flp, new AstAssign{flp, wrPrev(), rdCurr()}, exprp));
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
    AstNodeExpr* const senp = senItemp->sensp();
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
    return wrapStmtWithNullCheck(flp, clearp->makeStmt(), senp);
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
            return {wrapExprWithNullCheck(flp, firedp, senp), false};
        }
        firedp = wrapExprWithNullCheck(flp, firedp, senp);
        return {new AstLogAnd{flp, newNotFinishp(flp), firedp}, false};
    }
    case VEdgeType::ET_TRUE: {
        // A level read through a null reference is false, not the value of an earlier capture
        AstNodeExpr* const levelp = currp();
        if (!hasStmts(senp)) return {wrapExprWithNullCheck(flp, levelp, senp), false};
        AstVarRef* const nullHitp = new AstVarRef{flp, getCreateNullHit(senp), VAccess::READ};
        return {new AstLogAnd{flp, new AstLogNot{flp, nullHitp}, levelp}, false};
    }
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
    if (!senItemp->condp()) return createTerm(senItemp);
    FileLine* const flp = senItemp->fileline();
    if (m_captureEvents || senItemp->edgeType() != VEdgeType::ET_EVENT) {
        auto term = createTerm(senItemp);
        term.first = newIffAndp(senItemp, term.first, newIffCondp(senItemp));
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

AstNodeExpr* SenExprBuilder::newIffAndp(const AstSenItem* senItemp, AstNodeExpr* termp,
                                        AstNodeExpr* condp) {
    FileLine* const flp = senItemp->fileline();
    // The condition is evaluated only when the event occurs (IEEE 1800-2023 9.4.2.3), which only a
    // condition with effects or random draws can show; another is evaluated with the event, which
    // is cheaper
    if (isRepeatableCond(senItemp->condp())) return new AstAnd{flp, condp, termp};
    return new AstLogAnd{flp, termp, condp};
}

bool SenExprBuilder::isRepeatableCond(AstNodeExpr* condp) {
    // Each node is checked, as the purity of some does not include that of their operands
    return !condp->exists([](AstNode* nodep) { return !nodep->isPure() || VN_IS(nodep, Rand); });
}

AstNodeExpr* SenExprBuilder::newIffCondp(const AstSenItem* senItemp) {
    // Evaluated instead of the condition, so its random draws are not drawn twice
    return newNullCheckedp(senItemp->fileline(),
                           V3Const::cloneTreePureButDraws(senItemp->condp()));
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
        termp = newIffAndp(senItemp, termp, newNullCheckedp(flp, condp->cloneTreePure(false)));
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
    FileLine* const flp = exprp->fileline();
    if (!hasStmts(exprp)) return wrapExprWithNullCheck(flp, exprp, exprp);
    AstVarScope* const nullHitp = createTemp(m_prevNames.get("__VnullHit"), exprp->findBitDType());
    AstVarScope* const valuep = createTemp(exprp);
    AstNodeStmt* const stmtsp = newNullSafeCapturep(exprp, nullHitp, valuep);
    AstNodeExpr* const resultp
        = new AstLogAnd{flp, new AstLogNot{flp, new AstVarRef{flp, nullHitp, VAccess::READ}},
                        new AstVarRef{flp, valuep, VAccess::READ}};
    return new AstExprStmt{flp, stmtsp, resultp};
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
