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

#include "V3Stats.h"

//######################################################################
// SenExprBuilder implementation

bool SenExprBuilder::isSupportedDType(AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefp();
    if (VN_IS(dtypep, BasicDType)) return true;
    if (VN_IS(dtypep, PackArrayDType)) return true;
    if (VN_IS(dtypep, UnpackArrayDType)) return isSupportedDType(dtypep->subDTypep());
    if (VN_IS(dtypep, NodeUOrStructDType)) return true;  // All are packed at the moment
    // Per IEEE, detects reference object pointer changes, not contents of the class changes
    if (VN_IS(dtypep, ClassRefDType)) return true;
    return false;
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
// Whether an expression reads any of a set of variables

class SenReadsAnyVisitor final : public VNVisitorConst {
    // STATE
    const std::unordered_set<const AstVar*>& m_varps;  // The variables
    bool m_found = false;  // Reads one

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        if (m_varps.count(nodep->varp())) m_found = true;
    }
    void visit(AstNode* nodep) override {
        if (!m_found) iterateChildrenConst(nodep);
    }

    SenReadsAnyVisitor(AstNode* nodep, const std::unordered_set<const AstVar*>& varps)
        : m_varps{varps} {
        iterateConst(nodep);
    }

public:
    static bool apply(const AstNode* nodep, const std::unordered_set<const AstVar*>& varps) {
        return !varps.empty() && SenReadsAnyVisitor{const_cast<AstNode*>(nodep), varps}.m_found;
    }
};

//######################################################################
// Whether evaluating an expression again, before the expression itself, would not be a plain
// rereading of it: it evaluates an operand conditionally ('&&', '||' or '?:'), or has a side
// effect, as a queue's 'pop_front()', or a value that may differ between evaluations, as
// '$urandom'

class SenNotClonableVisitor final : public VNVisitorConst {
    // STATE
    bool m_found = false;  // Found such a node

    // VISITORS
    void visit(AstLogAnd*) override { m_found = true; }
    void visit(AstLogOr*) override { m_found = true; }
    void visit(AstCond*) override { m_found = true; }
    void visit(AstNode* nodep) override {
        if (!nodep->isPure() || !nodep->isPredictOptimizable()) m_found = true;
        if (!m_found) iterateChildrenConst(nodep);
    }

    explicit SenNotClonableVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    static bool apply(const AstNode* nodep) {
        return SenNotClonableVisitor{const_cast<AstNode*>(nodep)}.m_found;
    }
};

//######################################################################
// The depth of an expression

class SenExprDepthVisitor final : public VNVisitorConst {
    // STATE
    int m_depth = 0;  // Depth of the current node
    int m_maxDepth = 0;  // Maximum depth found

    // VISITORS
    void visit(AstNode* nodep) override {
        VL_RESTORER(m_depth);
        ++m_depth;
        m_maxDepth = std::max(m_maxDepth, m_depth);
        iterateChildrenConst(nodep);
    }

    explicit SenExprDepthVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    static int apply(const AstNode* nodep) {
        return SenExprDepthVisitor{const_cast<AstNode*>(nodep)}.m_maxDepth;
    }
};

//######################################################################
// Builds the condition under which evaluating an expression reads through no null class or
// virtual interface reference. Checks come innermost first, so that the short-circuit
// evaluation of their conjunction also guards the outer references themselves.

class SenExprBuilder::NullGuardVisitor final : public VNVisitorConst {
    // STATE
    AstNodeExpr* m_guardp = nullptr;  // Conjunction of the checks so far, nullptr if none
    // Variables a statement within the expression writes, e.g. the result of a lowered call.
    // A guard is evaluated before the expression, so it cannot read them.
    std::unordered_set<const AstVar*> m_stmtWrittenps;
    // Check every reference wherever it is read, as if every operand were evaluated
    const bool m_unconditional;
    size_t m_copies = 0;  // Operands copied into the checks

    // METHODS
    AstNodeExpr* checksp() const { return m_guardp; }
    // Whether the checks may evaluate 'nodep' again, before the expression: rereading it gives
    // its value, as it reads nothing a statement of the expression writes, and evaluates no
    // operand conditionally, whose own checks would clone it once more at each level of nesting
    bool isClonable(const AstNodeExpr* const nodep) const {
        return !SenNotClonableVisitor::apply(nodep)
               && !SenReadsAnyVisitor::apply(nodep, m_stmtWrittenps);
    }
    // Add a check to the conjunction
    void addCheck(AstNodeExpr* const condp) {
        if (!condp) return;
        m_guardp = m_guardp ? new AstLogAnd{condp->fileline(), m_guardp, condp} : condp;
    }
    // Returns the checks of a subexpression, or nullptr if there are none
    AstNodeExpr* newSubGuard(AstNode* const nodep) {
        VL_RESTORER(m_guardp);
        m_guardp = nullptr;
        iterateConst(nodep);
        return checksp();
    }
    // Check the reference read through, unless a statement of the expression writes it
    void addRefCheck(AstNodeExpr* const fromp) {
        if (!isNullableRef(fromp) || SenReadsAnyVisitor::apply(fromp, m_stmtWrittenps)) return;
        FileLine* const flp = fromp->fileline();
        addCheck(new AstNeq{flp, fromp->cloneTree(false), new AstConst{flp, AstConst::Null{}}});
    }
    // The operands of a chain of the operator of 'rootp', as 'a && b && c', left to right
    static std::vector<AstNodeExpr*> chainOperands(AstNodeBiop* const rootp) {
        std::vector<AstNodeExpr*> operandps;
        std::vector<AstNodeExpr*> pendingps{rootp};
        while (!pendingps.empty()) {
            AstNodeExpr* const nodep = pendingps.back();
            pendingps.pop_back();
            if (nodep->type() == rootp->type()) {
                const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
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
    // operand at most once.
    void visitChain(AstNodeBiop* const nodep) {
        const bool isAnd = VN_IS(nodep, LogAnd);
        const std::vector<AstNodeExpr*> operandps = chainOperands(nodep);
        // The checks evaluate the operands deciding whether a later one is evaluated again
        if (m_unconditional
            || !std::all_of(
                operandps.begin(), operandps.end() - 1,
                [this](const AstNodeExpr* const operandp) { return isClonable(operandp); })) {
            iterateChildrenConst(nodep);
            return;
        }
        // The first operand is evaluated wherever the chain is
        iterateConst(operandps[0]);
        // The checks of each later operand
        std::vector<AstNodeExpr*> guardps(operandps.size(), nullptr);
        for (size_t i = 1; i < operandps.size(); ++i) guardps[i] = newSubGuard(operandps[i]);
        FileLine* const flp = nodep->fileline();
        // Whether the operand ends the evaluation of the chain
        const auto newEndsp = [&](AstNodeExpr* const operandp) -> AstNodeExpr* {
            ++m_copies;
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

    // VISITORS
    void visit(AstLogAnd* nodep) override { visitChain(nodep); }
    void visit(AstLogOr* nodep) override { visitChain(nodep); }
    void visit(AstCond* nodep) override {
        // As for a chain, the checks of the branches evaluate the condition again
        if (m_unconditional || !isClonable(nodep->condp())) {
            iterateChildrenConst(nodep);
            return;
        }
        addCheck(newSubGuard(nodep->condp()));
        AstNodeExpr* const thenGuardp = newSubGuard(nodep->thenp());
        AstNodeExpr* const elseGuardp = newSubGuard(nodep->elsep());
        if (!thenGuardp && !elseGuardp) return;
        FileLine* const flp = nodep->fileline();
        ++m_copies;
        AstNodeExpr* const condp
            = new AstCond{flp, nodep->condp()->cloneTree(false),
                          thenGuardp ? thenGuardp : new AstConst{flp, AstConst::BitTrue{}},
                          elseGuardp ? elseGuardp : new AstConst{flp, AstConst::BitTrue{}}};
        condp->dtypeSetBit();
        addCheck(condp);
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        addRefCheck(nodep->fromp());
    }
    void visit(AstCMethodCall* nodep) override {
        iterateChildrenConst(nodep);
        addRefCheck(nodep->fromp());
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    NullGuardVisitor(AstNodeExpr* exprp, bool unconditional)
        : m_stmtWrittenps{SenStmtWritesVisitor::apply(exprp)}
        , m_unconditional{unconditional} {
        iterateConst(exprp);
    }

public:
    // Returns the checks of 'exprp', or nullptr if there are none
    static AstNodeExpr* newGuard(AstNodeExpr* exprp, bool unconditional) {
        const NullGuardVisitor visitor{exprp, unconditional};
        AstNodeExpr* guardp = visitor.m_guardp;
        // A check of an operand depending on the earlier operands nests in theirs. Past V3Depth's
        // limit (compLimitParens() parentheses, two levels each), V3Depth would move part of it
        // into a temporary computed whether or not those hold, so then check every reference
        // unconditionally.
        if (!unconditional && guardp
            && SenExprDepthVisitor::apply(guardp) > v3Global.opt.compLimitParens() / 2) {
            VL_DO_DANGLING(guardp->deleteTree(), guardp);
            return NullGuardVisitor{exprp, true}.m_guardp;
        }
        V3Stats::addStatSum("Scheduling, null check operand copies", visitor.m_copies);
        return guardp;
    }
};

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
    AstNodeExpr* const guardp = NullGuardVisitor::newGuard(exprp, false);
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
                                                   AstNodeExpr* exprp, bool unconditional) {
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp, unconditional);
    return checkp ? new AstIf{flp, checkp, stmtp} : stmtp;
}

AstNodeExpr* SenExprBuilder::wrapExprWithNullCheck(FileLine* flp, AstNodeExpr* triggerp,
                                                   AstNodeExpr* exprp, bool unconditional) {
    AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp, unconditional);
    if (!checkp) return triggerp;
    AstNodeExpr* const falsep = new AstConst{flp, AstConst::BitFalse{}};
    // Don't use AstNullCheck here: it reports a null pointer error, while a
    // trigger with a null base must not fire.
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
                                                   exprp->cloneTree(false)};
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
        return {wrapExprWithNullCheck(flp, new AstNeq{flp, currp(), prevp()}, senp), fireAtInit};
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

        // Clear 'fired' state when done (guarded if through a nullable reference)
        // The event is modified, so the select (e.g. assoc array) must be an lvalue
        AstNodeExpr* const clearFromp = currp();
        AstNodeExpr* const targetp = clearFromp->getVAccessTargetRecurse();
        if (AstNodeVarRef* const refp = VN_CAST(targetp, NodeVarRef)) {
            refp->access(VAccess::WRITE);
        } else if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef)) {
            // An event member itself is not written, only the container selected from
            if (refp != clearFromp) refp->access(VAccess::WRITE);
        }
        AstCMethodHard* const clearp
            = new AstCMethodHard{flp, clearFromp, VCMethod::EVENT_CLEAR_FIRED};
        clearp->dtypeSetVoid();
        // The fired state of an event a selecting expression reads is cleared on a copy of
        // it, so as when every operand is evaluated, all its references are checked
        AstNodeStmt* const clearStmtp
            = wrapStmtWithNullCheck(flp, clearp->makeStmt(), senp, /* unconditional: */ true);
        m_results.m_postUpdates.push_back(clearStmtp);
        m_results.m_destructivePostUpdates.push_back(clearStmtp);

        // Get 'fired' state
        AstCMethodHard* const callp = new AstCMethodHard{flp, currp(), VCMethod::EVENT_IS_FIRED};
        callp->dtypeSetBit();
        AstNodeExpr* const firedp
            = wrapExprWithNullCheck(flp, callp, senp, /* unconditional: */ true);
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

std::pair<AstNodeExpr*, bool> SenExprBuilder::build(const AstSenItem* senItemp) {
    auto term = createTerm(senItemp);
    if (AstNodeExpr* const condp = senItemp->condp()) {
        term.first = new AstAnd{senItemp->fileline(), condp->cloneTreePure(false), term.first};
    }
    return term;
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
    m_nullHit.clear();
    m_hasPreUpdate.clear();
    m_hasPostUpdate.clear();
    return std::move(m_results);
}
