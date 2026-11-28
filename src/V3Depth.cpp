// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Prevent very deep expressions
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
// V3Depth's Transformations:
//
// Each module:
//      For each wide OP, assign a temporary variable.
//      For each deep expression, assign expression to temporary.
//      A deep expression that may fault or has side effects, in an operand that a
//      short-circuit expression ('&&', '||', '?:') evaluates only conditionally, is not
//      assigned before the statement: the outermost such short-circuit expression is lowered
//      to statements assigning a temporary, evaluating each operand only where it would be,
//      and the deep expression is assigned before the statement that then evaluates it.
// Each CFunc:
//      Any statements that need "this" are marked non-static
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Depth.h"

#include "V3Stats.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

class DepthVisitor final : public VNVisitor {
    // NODE STATE
    //  AstNodeExpr::user1()  -> bool. Short-circuit expression to lower to statements
    //  AstNodeExpr::user2()  -> bool. Deep expression to assign before the statement lowering
    //                           puts it in
    //  AstNodeExpr::user3()  -> bool. Expression holding one of the above, or one itself
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;

    // STATE - for current visit position (use VL_RESTORER)
    AstCFunc* m_cfuncp = nullptr;  // Current block
    AstNode* m_stmtp = nullptr;  // Current statement
    int m_depth = 0;  // How deep in an expression
    int m_maxdepth = 0;  // Maximum depth in an expression
    bool m_mayFault = false;  // Expression visited may fault, through a null class handle
    bool m_marked = false;  // Expression visited holds a user1 or user2 expression
    // Short-circuit expressions whose conditionally evaluated operands are being visited,
    // outermost first
    std::vector<AstNodeExpr*> m_condps;
    V3UniqueNames m_tempNames;  // For generating unique temporary variable names
    VDouble0 m_statLowered;  // Statistic tracking short-circuit expressions lowered

    // METHODS

    AstVar* newTempp(AstNodeExpr* nodep, const std::string& name) {
        AstVar* const varp
            = new AstVar{nodep->fileline(), VVarType::STMTTEMP, name, nodep->dtypep()};
        if (m_cfuncp) {
            m_cfuncp->addVarsp(varp);
        } else {
            nodep->v3fatalSrc("Deep expression not under a function");
        }
        return varp;
    }
    void createDeepTemp(AstNodeExpr* nodep, AstNode* stmtp, AstVar* guardVarp = nullptr) {
        UINFO(6, "  Deep  " << nodep);
        // UINFOTREE(9, nodep, "", "deep");
        AstVar* const varp = newTempp(nodep, m_tempNames.get(nodep));
        // Replace node tree with reference to var
        AstVarRef* const newp = new AstVarRef{nodep->fileline(), varp, VAccess::READ};
        nodep->replaceWith(newp);
        // Put assignment before the referencing statement
        AstAssign* const assp = new AstAssign{
            nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::WRITE}, nodep};
        addGuarded(assp, stmtp, guardVarp);
    }
    // Insert stmtp before beforep, run only where guardVarp, if any, holds
    static AstNode* addGuarded(AstNodeStmt* stmtp, AstNode* beforep, AstVar* guardVarp) {
        if (guardVarp) {
            FileLine* const fl = stmtp->fileline();
            stmtp = new AstIf{fl, new AstVarRef{fl, guardVarp, VAccess::READ}, stmtp};
        }
        beforep->addHereThisAsNext(stmtp);
        return stmtp;
    }
    // Insert before beforep a statement assigning detached condp, where guardVarp holds, to a
    // new temporary, which is returned
    AstVar* addGuard(AstNodeExpr* condp, AstVar* guardVarp, AstNode* beforep) {
        FileLine* const fl = condp->fileline();
        AstVar* const varp = newTempp(condp, m_tempNames.get("guard"));
        if (guardVarp)
            condp = new AstLogAnd{fl, new AstVarRef{fl, guardVarp, VAccess::READ}, condp};
        beforep->addHereThisAsNext(
            new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, condp});
        return varp;
    }
    // Insert before beforep statements setting varp to detached exprp, where guardVarp, if
    // any, holds, evaluating each operand only where exprp does. They are not nested, as the
    // C++ compiler limits nesting: each operand evaluated conditionally gets a guard of its own.
    void addAssigns(AstNodeExpr* exprp, AstVar* varp, AstNode* beforep, AstVar* guardVarp) {
        FileLine* const fl = exprp->fileline();
        if (!exprp->user1()) {
            AstNode* const stmtp
                = addGuarded(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, exprp},
                             beforep, guardVarp);
            lowerMarks(exprp, stmtp, guardVarp);
            return;
        }
        if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            AstVar* const selVarp = newTempp(condp->condp(), m_tempNames.get("sel"));
            addAssigns(condp->condp()->unlinkFrBack(), selVarp, beforep, guardVarp);
            AstVar* const thenGuardp
                = addGuard(new AstVarRef{fl, selVarp, VAccess::READ}, guardVarp, beforep);
            AstVar* const elseGuardp = addGuard(
                new AstLogNot{fl, new AstVarRef{fl, selVarp, VAccess::READ}}, guardVarp, beforep);
            addAssigns(condp->thenp()->unlinkFrBack(), varp, beforep, thenGuardp);
            addAssigns(condp->elsep()->unlinkFrBack(), varp, beforep, elseGuardp);
            VL_DO_DANGLING(pushDeletep(condp), condp);
            return;
        }
        // An operand of '&&' is evaluated where the operands left of it are true, of '||' where
        // they are false
        AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
        addAssigns(biopp->lhsp()->unlinkFrBack(), varp, beforep, guardVarp);
        AstNodeExpr* contp = new AstVarRef{fl, varp, VAccess::READ};
        if (VN_IS(biopp, LogOr)) contp = new AstLogNot{fl, contp};
        addAssigns(biopp->rhsp()->unlinkFrBack(), varp, beforep,
                   addGuard(contp, guardVarp, beforep));
        VL_DO_DANGLING(pushDeletep(biopp), biopp);
    }
    // Replace short-circuit expression nodep, evaluated at stmtp where guardVarp, if any,
    // holds, with a temporary, set by statements before stmtp
    void lowerShortCircuit(AstNodeExpr* nodep, AstNode* stmtp, AstVar* guardVarp) {
        UINFO(6, "  Lower  " << nodep);
        ++m_statLowered;
        FileLine* const fl = nodep->fileline();
        AstVar* const varp = newTempp(nodep, m_tempNames.get("sc"));
        nodep->replaceWith(new AstVarRef{fl, varp, VAccess::READ});
        addAssigns(nodep, varp, stmtp, guardVarp);
    }
    void lowerMarksp(AstNode* nodep, AstNode* stmtp, AstVar* guardVarp) {
        if (AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr))
            lowerMarks(exprp, stmtp, guardVarp);
    }
    // Lower the marked expressions in exprp, evaluated at stmtp where guardVarp, if any, holds,
    // innermost first, visiting only those holding one
    void lowerMarks(AstNodeExpr* exprp, AstNode* stmtp, AstVar* guardVarp) {
        if (!exprp->user3()) return;
        if (exprp->user1()) {
            lowerShortCircuit(exprp, stmtp, guardVarp);
            return;
        }
        for (AstNode* opp : {exprp->op1p(), exprp->op2p(), exprp->op3p(), exprp->op4p()}) {
            for (AstNode* childp = opp; childp; childp = childp->nextp())
                lowerMarksp(childp, stmtp, guardVarp);
        }
        if (exprp->user2() && !VN_IS(exprp->backp(), NodeStmt)) {
            createDeepTemp(exprp, stmtp, guardVarp);
        }
    }
    // Iterate children of nodep, conditionally evaluated operands condp and cond2p in m_condps
    void iterateShortCircuit(AstNodeExpr* nodep, AstNodeExpr* firstp, AstNodeExpr* condp,
                             AstNodeExpr* cond2p) {
        iterateAndNextNull(firstp);
        m_condps.push_back(nodep);
        iterateAndNextNull(condp);
        iterateAndNextNull(cond2p);
        m_condps.pop_back();
    }
    void visitExpr(AstNodeExpr* nodep, AstNodeExpr* firstp = nullptr, AstNodeExpr* condp = nullptr,
                   AstNodeExpr* cond2p = nullptr) {
        // Reads through a class handle, which V3Cast null checks
        bool mayFault = VN_IS(nodep, MemberRef) || VN_IS(nodep, CMethodCall);
        bool marked = false;
        // We have some operator defines that use 2 parens, so += 2.
        {
            VL_RESTORER(m_depth);
            VL_RESTORER(m_mayFault);
            VL_RESTORER(m_marked);
            m_depth += 2;
            if (m_depth > m_maxdepth) m_maxdepth = m_depth;
            m_mayFault = false;
            m_marked = false;
            if (condp) {
                iterateShortCircuit(nodep, firstp, condp, cond2p);
            } else {
                iterateChildren(nodep);
            }
            mayFault |= m_mayFault;
            marked = m_marked;
        }
        if (nodep->user1() && m_condps.empty()) {
            m_maxdepth = m_depth;
            lowerShortCircuit(nodep, m_stmtp, nullptr);
            return;
        }
        if (m_stmtp && (v3Global.opt.compLimitParens() >= 1)  // Else compiler doesn't need it
            && (m_maxdepth - m_depth) > v3Global.opt.compLimitParens()
            && !VN_IS(nodep->backp(), NodeStmt)  // Not much point if we're about to use it
        ) {
            m_maxdepth = m_depth;
            if (m_condps.empty() || (!mayFault && nodep->isPure())) {
                createDeepTemp(nodep, m_stmtp);
                return;
            }
            // Evaluated before the statement, it would be unconditionally (IEEE 1800-2023
            // 11.4.7, 11.4.11): mark the short-circuit expressions to lower instead, innermost
            // first, as those outside one already marked are
            nodep->user2(true);
            marked = true;
            size_t i = m_condps.size();
            while (i && !m_condps[i - 1]->user1()) m_condps[--i]->user1(true);
        }
        nodep->user3(marked);
        m_marked |= marked;
        m_mayFault |= mayFault;
    }

    // VISITORS
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_cfuncp);
        VL_RESTORER(m_depth);
        VL_RESTORER(m_maxdepth);
        m_cfuncp = nodep;
        m_depth = 0;
        m_maxdepth = 0;
        m_tempNames.reset();
        iterateChildren(nodep);
    }
    void visitStmt(AstNodeStmt* nodep) {
        VL_RESTORER(m_stmtp);
        VL_RESTORER(m_depth);
        VL_RESTORER(m_maxdepth);
        VL_RESTORER_CLEAR(m_condps);
        m_stmtp = nodep;
        m_depth = 0;
        m_maxdepth = 0;
        iterateChildren(nodep);
    }
    void visit(AstNodeStmt* nodep) override { visitStmt(nodep); }
    void visit(AstSFormatArg* nodep) override { iterateChildren(nodep); }  // Don't split
    // Operators
    void visit(AstNodeTermop* nodep) override {}
    void visit(AstNodeExpr* nodep) override { visitExpr(nodep); }
    void visit(AstLogAnd* nodep) override { visitExpr(nodep, nodep->lhsp(), nodep->rhsp()); }
    void visit(AstLogOr* nodep) override { visitExpr(nodep, nodep->lhsp(), nodep->rhsp()); }
    void visit(AstCond* nodep) override {
        visitExpr(nodep, nodep->condp(), nodep->thenp(), nodep->elsep());
    }

    //--------------------
    // Marking of non-static functions (because they might need "this")
    // (Here instead of new visitor after V3Descope just to avoid another visitor)
    void needNonStaticFunc(AstNode* nodep) {
        UASSERT_OBJ(m_cfuncp, nodep, "Non-static accessor not under a function");
        // DPI export implementations are always invoked via the generic DPI dispatcher,
        // which can only ever supply the symbol table pointer, never a scope-specific
        // "this", so they must remain static regardless of what they contain.
        if (m_cfuncp->isStatic() && !m_cfuncp->dpiExportImpl()) {
            UINFO(5, "Mark non-public due to " << nodep);
            m_cfuncp->isStatic(false);
        }
    }
    void visit(AstCExprUser* nodep) override {
        needNonStaticFunc(nodep);
        iterateChildren(nodep);
    }
    void visit(AstCStmtUser* nodep) override {
        needNonStaticFunc(nodep);
        visitStmt(nodep);
    }

    //--------------------
    // Default: Just iterate
    void visit(AstVar*) override {}  // Don't hit varrefs under vars
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit DepthVisitor(AstNetlist* nodep)
        : m_tempNames{"__Vdeeptemp"} {
        iterate(nodep);
        // Extracting expressions can effect purity
        VIsCached::clearCacheTree();
    }
    ~DepthVisitor() override {
        V3Stats::addStat("Optimizations, Depth short-circuit expressions lowered", m_statLowered);
    }
};

//######################################################################
// Depth class functions

void V3Depth::depthAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { DepthVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("depth", 0, dumpTreeEitherLevel() >= 6);
}
