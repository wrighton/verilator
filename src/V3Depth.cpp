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
    //  AstNodeExpr::user4()  -> bool. Location written through: a written reference, or a select
    //                           from such a location
    const VNUser4InUse m_inuser4;

    // STATE - for current visit position (use VL_RESTORER)
    AstCFunc* m_cfuncp = nullptr;  // Current block
    AstNode* m_stmtp = nullptr;  // Current statement
    int m_depth = 0;  // How deep in an expression
    int m_maxdepth = 0;  // Maximum depth in an expression
    V3UniqueNames m_tempNames;  // For generating unique temporary variable names
    VDouble0 m_statTemps;  // Statistic tracking deep expressions assigned to temporaries
    VDouble0 m_statSteps;  // Statistic tracking selects passed looking for where to split
    // Top of the last written location under the current statement found not to split, which
    // later searches from above stop at
    AstNodeExpr* m_unsplitp = nullptr;

    // METHODS

    void createDeepTemp(AstNodeExpr* nodep) {
        UINFO(6, "  Deep  " << nodep);
        ++m_statTemps;
        // UINFOTREE(9, nodep, "", "deep");
        AstVar* const varp = new AstVar{nodep->fileline(), VVarType::STMTTEMP,
                                        m_tempNames.get(nodep), nodep->dtypep()};
        if (m_cfuncp) {
            m_cfuncp->addVarsp(varp);
        } else {
            nodep->v3fatalSrc("Deep expression not under a function");
        }
        // Replace node tree with reference to var
        AstVarRef* const newp = new AstVarRef{nodep->fileline(), varp, VAccess::READ};
        newp->user4(nodep->user4());
        nodep->replaceWith(newp);
        // Put assignment before the referencing statement
        AstAssign* const assp = new AstAssign{
            nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::WRITE}, nodep};
        m_stmtp->addHereThisAsNext(assp);
    }

    // The operand a select, or a method of the value it is called on, selects from, which is a
    // location written through when the select is
    static AstNodeExpr* selectFromp(AstNodeExpr* nodep) {
        if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) return selp->fromp();
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) return selp->fromp();
        if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) return selp->fromp();
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) return refp->fromp();
        if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) return callp->fromp();
        return nullptr;
    }
    // Whether a copy of the expression would not alias the location written through it
    static bool isWrittenValue(const AstNodeExpr* nodep) {
        return nodep->user4() && !VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType);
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
        VL_RESTORER(m_unsplitp);
        VL_RESTORER(m_depth);
        VL_RESTORER(m_maxdepth);
        m_stmtp = nodep;
        m_unsplitp = nullptr;
        m_depth = 0;
        m_maxdepth = 0;
        iterateChildren(nodep);
    }
    void visit(AstNodeStmt* nodep) override { visitStmt(nodep); }
    void visit(AstSFormatArg* nodep) override { iterateChildren(nodep); }  // Don't split
    // Operators
    void visit(AstNodeTermop* nodep) override {}
    void visit(AstNodeExpr* nodep) override {
        // We have some operator defines that use 2 parens, so += 2.
        {
            VL_RESTORER(m_depth);
            m_depth += 2;
            if (m_depth > m_maxdepth) m_maxdepth = m_depth;
            iterateChildren(nodep);
        }
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            nodep->user4(refp->access().isWriteOrRW());
        } else if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
            nodep->user4(refp->access().isWriteOrRW());
        } else if (const AstNodeExpr* const fromp = selectFromp(nodep)) {
            nodep->user4(fromp->user4());
        }
        if (m_stmtp && (v3Global.opt.compLimitParens() >= 1)  // Else compiler doesn't need it
            && (m_maxdepth - m_depth) > v3Global.opt.compLimitParens()
            && !VN_IS(nodep->backp(), NodeStmt)  // Not much point if we're about to use it
        ) {
            m_maxdepth = m_depth;
            // A temporary holding a copy of a value written through would lose the write, so
            // split below it instead, at the class handle or the value not written through that
            // the location selects from. Selecting from a value emits no parentheses.
            AstNodeExpr* splitp = nodep;
            while (splitp != m_unsplitp && isWrittenValue(splitp)) {
                ++m_statSteps;
                splitp = selectFromp(splitp);
                if (!splitp) break;
            }
            if (!splitp || splitp == m_unsplitp || VN_IS(splitp, NodeVarRef)) {
                m_unsplitp = nodep;
            } else {
                createDeepTemp(splitp);
            }
        }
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
        V3Stats::addStat("Optimizations, Depth temporaries", m_statTemps);
        V3Stats::addStat("Optimizations, Depth split search steps", m_statSteps);
    }
};

//######################################################################
// Depth class functions

void V3Depth::depthAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { DepthVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("depth", 0, dumpTreeEitherLevel() >= 6);
}
