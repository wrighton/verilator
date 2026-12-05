// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Handle SV classes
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
// V3CUse's Transformations:
//
// Each module:
//   Each cell:
//      Create CUse for cell forward declaration
//   Search for dtypes referencing class, and create CUse for forward declaration
//   Each class extends:
//      Create CUse for base class interface include
//      Create CUse for implementation include of classes used by base class members
//   Each function:
//      Create CUse for implementation include of classes used by its locals, statements
//      and parameters of called functions, and of modules the symbol table holds by pointer
//      whose members it references
//   Each node is visited at most twice, once for header and once for implementation uses
// Constant pool:
//   Create CUse for implementation include of classes used by variable types
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3CUse.h"

#include "V3EmitCBase.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

// Visit within a module all nodes and data types they reference, finding
// any classes so we can make sure they are defined when Verilated code
// compiles
class CUseVisitor final : public VNVisitorConst {
    // NODE STATE
    //  AstNode::user1()     -> VisitState.
    const VNUser1InUse m_inuser1;

    // TYPES
    enum VisitState : std::uint8_t {
        VS_NONE,  // Not visited
        VS_IMPL,  // Visited in implementation only
        VS_FULL,  // Visited fully
    };

    // MEMBERS
    AstNodeModule* const m_modp;  // Current module
    // The module of each variable and function of a module the symbol table holds by pointer
    const std::unordered_map<const AstNode*, const AstNodeModule*>& m_byPointerOf;
    std::map<std::string, std::pair<FileLine*, VUseType>> m_didUse;  // What we already used
    bool m_impOnly = false;  // Inside implementation, no need to include in header

    // METHODS
    bool alreadyVisited(AstNode* const nodep) const {
        const VisitState currVisitState = m_impOnly ? VS_IMPL : VS_FULL;
        if (nodep->user1() >= currVisitState) return true;
        nodep->user1(currVisitState);
        return false;
    }
    void addNewUse(const AstNode* const nodep, VUseType useType, const AstNodeModule* const modp) {
        if (modp == m_modp) return;
        if (m_impOnly) {
            // Implementation files include the Syms header, which includes every module but the
            // classes and the modules it holds by pointer (see
            // EmitCBaseVisitorConst::instByPointer)
            if (!VN_IS(modp, Class) && !EmitCBaseVisitorConst::instByPointer(modp)) return;
            useType = VUseType::IMP_INCLUDE;
        }
        auto e = m_didUse.emplace(modp->name(), std::make_pair(nodep->fileline(), useType));
        if (e.second || ((e.first->second.second & useType) != useType)) {
            e.first->second.second = e.first->second.second | useType;
        }
    }

    void addByPointerUse(const AstNode* const nodep, const AstNode* const targetp) {
        // A reference to a member of a module the symbol table holds by pointer needs its header
        const auto it = m_byPointerOf.find(targetp);
        if (it != m_byPointerOf.end()) addNewUse(nodep, VUseType::IMP_INCLUDE, it->second);
    }

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        if (m_impOnly) addByPointerUse(nodep, nodep->varp());
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstClassRefDType* nodep) override {
        addNewUse(nodep, VUseType::INT_FWD_CLASS | VUseType::IMP_INCLUDE, nodep->classp());
    }
    void visit(AstClassExtends* nodep) override {
        if (alreadyVisited(nodep)) return;
        addNewUse(nodep, VUseType::INT_INCLUDE, nodep->classp());
        // clone() in implementation file uses copy constructor, which copies base class members;
        // copying VlClassRef<T> needs T complete. Regular parent's member accesses are handled by
        // the regular visit
        VL_RESTORER(m_impOnly);
        m_impOnly = true;
        nodep->classp()->foreachMember(
            [&](AstClass*, AstVar* varp) { iterateConst(varp->dtypep()); });
    }
    void visit(AstCFunc* nodep) override {
        if (alreadyVisited(nodep)) return;
        iterateAndNextConstNull(nodep->argsp());
        VL_RESTORER(m_impOnly);
        m_impOnly = true;
        // Types of local variables are needed too
        iterateAndNextConstNull(nodep->varsp());
        iterateAndNextConstNull(nodep->stmtsp());
    }
    void visit(AstNodeCCall* nodep) override {
        UASSERT_OBJ(m_impOnly, nodep, "Call outside of implementation file");
        if (alreadyVisited(nodep)) return;
        addByPointerUse(nodep, nodep->funcp());
        // Parameter types are needed even if argument has other type.
        iterateAndNextConstNull(nodep->funcp()->argsp());
        iterateConstNull(nodep->dtypep());
        iterateChildrenConst(nodep);
    }
    void visit(AstCReturn* nodep) override {
        UASSERT_OBJ(m_impOnly, nodep, "Return outside of implementation file");
        UASSERT_OBJ(!alreadyVisited(nodep), nodep, "Visited same return twice");
        iterateConst(nodep->lhsp()->dtypep());
        // As for the members of modules the symbol table holds by pointer it references
        iterateConst(nodep->lhsp());
    }
    void visit(AstNodeDType* nodep) override {
        if (alreadyVisited(nodep)) return;  // Process once
        if (nodep->virtRefDTypep()) iterateConst(nodep->virtRefDTypep());
        if (nodep->virtRefDType2p()) iterateConst(nodep->virtRefDType2p());
        if (nodep->skipRefp() != nodep) iterateConst(nodep->skipRefp());

        // Add a CUse for every struct that requires a declaration
        AstNodeUOrStructDType* const stypep = VN_CAST(nodep, NodeUOrStructDType);
        if (stypep && stypep->classOrPackagep()) {
            addNewUse(nodep, VUseType::INT_INCLUDE, stypep->classOrPackagep());
            iterateChildrenConst(stypep);
        } else if (const AstIfaceRefDType* const ifacep = VN_CAST(nodep, IfaceRefDType)) {
            addNewUse(nodep, VUseType::INT_FWD_CLASS, ifacep->ifaceViaCellp());
        }
    }
    void visit(AstNode* nodep) override {
        if (alreadyVisited(nodep)) return;  // Process once
        if (nodep->dtypep()) iterateConst(nodep->dtypep());
        iterateChildrenConst(nodep);
    }
    void visit(AstCell* nodep) override {
        if (alreadyVisited(nodep)) return;  // Process once
        if (nodep->modp()->isConstPool()) return;  // Special emit rules
        // Currently no IMP_INCLUDE because we include __Syms which has them all
        addNewUse(nodep, VUseType::INT_FWD_CLASS, nodep->modp());
        iterateChildrenConst(nodep);
    }

public:
    // CONSTRUCTORS
    CUseVisitor(AstNodeModule* modp,
                const std::unordered_map<const AstNode*, const AstNodeModule*>& byPointerOf)
        : m_modp{modp}
        , m_byPointerOf{byPointerOf} {
        if (modp->isConstPool()) {
            // Constant pool has no header file, so all its uses are implementation includes
            VL_RESTORER(m_impOnly);
            m_impOnly = true;
            // Only variables' dtypes need visiting, values use the same types; avoids walking
            // large tables
            for (const AstNode* const nodep : modp->stmtspList()) {
                if (const AstVar* const varp = VN_CAST(nodep, Var)) iterateConst(varp->dtypep());
            }
        } else {
            iterateConst(modp);
        }
        uint64_t statFwdDeclarations = 0;
        uint64_t statIntIncludes = 0;
        uint64_t statImplIncludes = 0;
        for (const auto& used : m_didUse) {
            AstCUse* const newp = new AstCUse{used.second.first, used.second.second, used.first};
            m_modp->addStmtsp(newp);
            UINFO(8, "Insert " << newp);
            if (newp->useType().containsAny(VUseType::INT_FWD_CLASS)) ++statFwdDeclarations;
            if (newp->useType().containsAny(VUseType::INT_INCLUDE)) ++statIntIncludes;
            if (newp->useType().containsAny(VUseType::IMP_INCLUDE)) ++statImplIncludes;
        }

        V3Stats::addStatSum("CUse, Interface class forward declarations", statFwdDeclarations);
        V3Stats::addStatSum("CUse, Interface includes", statIntIncludes);
        V3Stats::addStatSum("CUse, Implementation includes", statImplIncludes);
    }
    ~CUseVisitor() override = default;
    VL_UNCOPYABLE(CUseVisitor);
};

//######################################################################
// Class class functions

void V3CUse::cUseAll() {
    UINFO(2, __FUNCTION__ << ":");
    std::unordered_map<const AstNode*, const AstNodeModule*> byPointerOf;
    for (const AstNodeModule* const modp : v3Global.rootp()->modulespList()) {
        if (!EmitCBaseVisitorConst::instByPointer(modp)) continue;
        for (const AstNode* const nodep : modp->stmtspList()) {
            if (VN_IS(nodep, Var) || VN_IS(nodep, CFunc)) byPointerOf.emplace(nodep, modp);
        }
    }
    // Call visitor separately for each module, so visitor state is cleared
    for (AstNodeModule* const modp : v3Global.rootp()->modulespList()) {
        // Insert under this module; someday we should e.g. make Ast
        // for each output file and put under that
        CUseVisitor{modp, byPointerOf};
    }
    V3Global::dumpCheckGlobalTree("cuse", 0, dumpTreeEitherLevel() >= 3);
}
