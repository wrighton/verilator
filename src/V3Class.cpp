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
// V3Class's Transformations:
//
// Each class:
//      Move to be modules under AstNetlist
//
// Before that, separately (markOverrideImpure):
//      Mark the virtual methods that an impure override can replace
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Class.h"

#include "V3MemberMap.h"
#include "V3UniqueNames.h"

#include <queue>
#include <set>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

class ClassVisitor final : public VNVisitor {
    // NODE STATE
    //  AstClass::user1()       -> bool.  True if iterated already
    //  AstVar::user1p()        -> AstVarScope*  Scope used with this var
    const VNUser1InUse m_inuser1;

    // MEMBERS
    string m_prefix;  // String prefix to add to class name based on hier
    V3UniqueNames m_names;  // For unique naming of structs and unions
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeModule* m_classPackagep = nullptr;  // Package moving into
    const AstScope* m_classScopep = nullptr;  // Package moving scopes into
    AstScope* m_packageScopep = nullptr;  // Class package scope
    const AstNodeFTask* m_ftaskp = nullptr;  // Current task
    std::vector<std::pair<AstNode*, AstScope*>> m_toScopeMoves;
    std::vector<std::pair<AstNode*, AstNodeModule*>> m_toPackageMoves;
    std::set<AstTypedef*> m_typedefps;  // Contains all typedef nodes
    std::set<AstNodeUOrStructDType*> m_strDtypeps;  // Contains all packed structs and unions
    // Contains all public packed structs and unions, using a queue to
    // mark embedded struct / union public by BFS
    std::queue<AstNodeUOrStructDType*> m_pubStrDtypeps;

    // METHODS

    void recurseImplements(AstClass* nodep) {
        // In SystemVerilog, we have two inheritance chains:
        // - extends of concrete clasess: mapped to non-virtual C++ inheritance
        //   as there is only single ancestor allowed
        // - implements of concrete classes / extends of interface classes: mapped
        //   to virtual inheritance to allow diamond patterns with multiple ancestors
        if (nodep->useVirtualPublic()) return;  // Short-circuit to exit diamond cycles
        if (nodep->isInterfaceClass()) { nodep->useVirtualPublic(true); }
        for (const AstClassExtends* const extp : nodep->extendspList()) {
            recurseImplements(extp->classp());
        }
    }

    // VISITORS

    void visit(AstClass* nodep) override {
        if (nodep->user1SetOnce()) return;
        // Move this class
        nodep->name(m_prefix + nodep->name());
        nodep->unlinkFrBack();
        v3Global.rootp()->addModulesp(nodep);
        recurseImplements(nodep);
        // Make containing package
        // Note origName is the same as the class origName so errors look correct
        AstClassPackage* const packagep
            = new AstClassPackage{nodep->fileline(), nodep->origName(), nodep->libname()};
        packagep->name(AstClassPackage::nameFromClass(nodep->name()));
        nodep->editCountInc();
        nodep->classOrPackagep(packagep);
        packagep->classp(nodep);
        packagep->timeunit(nodep->timeunit());
        v3Global.rootp()->addModulesp(packagep);
        // Add package to hierarchy
        AstCell* const cellp = new AstCell{packagep->fileline(),
                                           packagep->fileline(),
                                           packagep->name(),
                                           packagep->name(),
                                           nullptr,
                                           nullptr,
                                           nullptr};
        cellp->modp(packagep);
        v3Global.rootp()->topModulep()->addStmtsp(cellp);
        // Find class's scope
        // Alternative would be to move this and related to V3Scope
        const AstScope* classScopep = nullptr;
        for (AstNode* const itp : nodep->memberspList()) {
            if ((classScopep = VN_CAST(itp, Scope))) break;
        }
        UASSERT_OBJ(classScopep, nodep, "No scope under class");

        // Add scope
        AstScope* const scopep
            = new AstScope{nodep->fileline(), packagep, classScopep->name(),
                           classScopep->aboveScopep(), classScopep->aboveCellp()};
        packagep->addStmtsp(scopep);
        // Iterate
        VL_RESTORER_CLEAR(m_prefix);
        VL_RESTORER(m_classPackagep);
        VL_RESTORER(m_classScopep);
        VL_RESTORER(m_packageScopep);
        VL_RESTORER(m_modp);
        m_modp = nodep;
        m_classPackagep = packagep;
        m_classScopep = classScopep;
        m_packageScopep = scopep;
        m_prefix = nodep->name() + "__02e";  // .
        iterateChildren(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        // Visit for NodeModules that are not AstClass (AstClass is-a AstNodeModule)
        // Classes are always under a Package (perhaps $unit) or a module
        VL_RESTORER_CLEAR(m_prefix);
        VL_RESTORER(m_modp);
        m_modp = nodep;
        // "::" in uppercase hex. encodeName() writes ':' as lowercase "__03a", so no user
        // identifier, alone or joined with "__", spells this prefix.
        m_prefix = nodep->name() + "__03A__03A";
        iterateChildren(nodep);
    }

    void visit(AstVar* nodep) override {
        iterateChildren(nodep);
        if (m_packageScopep) {
            if (m_ftaskp && m_ftaskp->isStatic()) {
                // Move later, or we wouldn't keep iterating the class
                // We're really moving the VarScope but we might not
                // have a pointer to it yet
                m_toScopeMoves.emplace_back(nodep, m_packageScopep);
            }
            if (!m_ftaskp && nodep->lifetime().isStatic()) {
                m_toPackageMoves.emplace_back(nodep, m_classPackagep);
                // We're really moving the VarScope but we might not
                // have a pointer to it yet
                m_toScopeMoves.emplace_back(nodep, m_packageScopep);
            }
        }
    }

    void visit(AstVarScope* nodep) override {
        iterateChildren(nodep);
        nodep->varp()->user1p(nodep);
    }

    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
        if (m_packageScopep && nodep->isStatic()) {
            m_toScopeMoves.emplace_back(nodep, m_packageScopep);
        }
    }
    void visit(AstCFunc* nodep) override {
        iterateChildren(nodep);
        // Don't move now, or wouldn't keep iterating the class
        // TODO move function statics only
        // if (m_classScopep) {
        //    m_toScopeMoves.emplace_back(nodep, m_classScopep);
        //}
    }
    void visit(AstNodeCoverDecl* nodep) override {
        // Need to declare coverage in package, where we have access to symbol table
        iterateChildren(nodep);
        if (m_classPackagep) m_classPackagep->addStmtsp(nodep->unlinkFrBack());
    }
    void visit(AstInitial* nodep) override {
        // But not AstInitialAutomatic, which remains under the class
        iterateChildren(nodep);
        if (m_packageScopep) m_toScopeMoves.emplace_back(nodep, m_packageScopep);
    }
    void visit(AstAlways* nodep) override {
        // Made for a class to update static state, such as the history of a sampled value
        // function, so it reads no property of an object (V3Assert reports those unsupported)
        iterateChildren(nodep);
        if (m_packageScopep) m_toScopeMoves.emplace_back(nodep, m_packageScopep);
    }
    void visit(AstAlwaysPostponed* nodep) override {
        // Made for a class to display at the end of the time step, as for $strobe, so it reads
        // no property of an object (V3Assert reports those unsupported)
        iterateChildren(nodep);
        if (m_packageScopep) m_toScopeMoves.emplace_back(nodep, m_packageScopep);
    }
    void visit(AstInitialStatic* nodep) override {
        // But not AstInitialAutomatic, which remains under the class
        iterateChildren(nodep);
        if (m_packageScopep) m_toScopeMoves.emplace_back(nodep, m_packageScopep);
    }

    void setStructModulep(AstNodeUOrStructDType* const dtypep) {
        // Give struct a pointer to its package and a final name
        dtypep->editCountInc();
        dtypep->classOrPackagep(m_classPackagep ? m_classPackagep : m_modp);
        dtypep->name(
            m_names.get(dtypep->name() + (VN_IS(dtypep, UnionDType) ? "__union" : "__struct")));
        if (dtypep->packed()) m_strDtypeps.insert(dtypep);

        for (AstMemberDType* const itemp : dtypep->memberspList()) {
            AstNodeUOrStructDType* const subp = itemp->getChildStructp();
            // Recurse only into anonymous structs inside this definition,
            // other structs will be reached from another typedefs
            if (subp && subp->name().empty()) setStructModulep(subp);
        }
    }
    void visit(AstTypedef* nodep) override {
        if (nodep->user1SetOnce()) return;
        AstNodeUOrStructDType* const dtypep = VN_CAST(nodep->dtypep(), NodeUOrStructDType);
        if (dtypep && dtypep->packed()) {
            m_typedefps.insert(nodep);
            if (nodep->attrPublic()) m_pubStrDtypeps.push(dtypep);
        }
        iterateChildren(nodep);
        if (m_classPackagep) m_classPackagep->addStmtsp(nodep->unlinkFrBack());

        if (dtypep) {
            dtypep->name(nodep->name());
            setStructModulep(dtypep);
        }
    }

    void visit(AstNodeExpr* nodep) override {}  // Short circuit
    void visit(AstNodeStmt* nodep) override {}  // Short circuit
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit ClassVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~ClassVisitor() override {
        for (auto moved : m_toScopeMoves) {
            AstNode* const nodep = moved.first;
            AstScope* const scopep = moved.second;
            UINFO(9, "moving " << nodep << " to " << scopep);
            if (VN_IS(nodep, NodeFTask)) {
                scopep->addBlocksp(nodep->unlinkFrBack());
            } else if (VN_IS(nodep, Var)) {
                AstVarScope* const vscp = VN_AS(nodep->user1p(), VarScope);
                vscp->scopep(scopep);
                vscp->unlinkFrBack();
                scopep->addVarsp(vscp);
            } else if (VN_IS(nodep, Initial) || VN_IS(nodep, InitialStatic) || VN_IS(nodep, Always)
                       || VN_IS(nodep, AlwaysPostponed)) {
                nodep->unlinkFrBack();
                scopep->addBlocksp(nodep);
            } else {
                nodep->v3fatalSrc("Bad case");
            }
        }
        for (auto moved : m_toPackageMoves) {
            AstNode* const nodep = moved.first;
            AstNodeModule* const modp = moved.second;
            UINFO(9, "moving " << nodep << " to " << modp);
            nodep->unlinkFrBack();
            modp->addStmtsp(nodep);
        }
        // BFS to mark public typedefs.
        std::set<const AstNodeUOrStructDType*> pubStrDtypeps;
        while (!m_pubStrDtypeps.empty()) {
            AstNodeUOrStructDType* const dtypep = m_pubStrDtypeps.front();
            m_pubStrDtypeps.pop();
            if (pubStrDtypeps.insert(dtypep).second) {
                for (AstMemberDType* const itemp : dtypep->memberspList()) {
                    if (AstNodeUOrStructDType* const subp = itemp->getChildStructp())
                        m_pubStrDtypeps.push(subp);
                }
            }
        }
        for (AstTypedef* typedefp : m_typedefps) {
            const AstNodeUOrStructDType* const sdtypep
                = VN_AS(typedefp->dtypep(), NodeUOrStructDType);
            if (pubStrDtypeps.count(sdtypep)) typedefp->attrPublic(true);
        }
        // Clear package pointer of non-public packed struct / union type, which will never be
        // exported.
        for (AstNodeUOrStructDType* sdtypep : m_strDtypeps) {
            if (!pubStrDtypeps.count(sdtypep)) sdtypep->classOrPackagep(nullptr);
        }
    }
};

//######################################################################
// Mark each virtual method that an impure override, or an override of one, can replace
// (overrideImpure), so a virtual call of it is impure (IEEE 1800-2023 8.20). Needs every override
// marked virtual (V3WidthCommit) and every body made (V3Randomize). Propagated from the functions
// impure on their own: an impure function makes its callers impure and the methods it overrides
// overrideImpure, and an overrideImpure method makes the functions calling it virtually impure.

class ClassOverrideImpureVisitor final : public VNVisitorConst {
    // NODE STATE
    //  AstNodeFTask::user1()    -> bool.  Known impure
    const VNUser1InUse m_inuser1;

    // TYPES
    using FTaskMap = std::unordered_map<const AstNodeFTask*, std::vector<AstNodeFTask*>>;

    // STATE
    AstClass* m_classp = nullptr;  // Current class
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    VMemberMap m_memberMap;  // Member names cached for fast lookup
    std::vector<AstNodeFTask*> m_ftasksp;  // All functions and tasks
    std::vector<std::pair<const AstClass*, AstNodeFTask*>> m_virtualps;  // Virtual methods
    std::unordered_map<std::string, int> m_virtualNames;  // Count of virtual methods by name
    FTaskMap m_basesp;  // Nearest methods of base classes each method overrides
    FTaskMap m_callersp;  // Functions calling each function
    FTaskMap m_virtCallersp;  // Functions calling each method, if virtual, by dispatch
    std::vector<AstNodeFTask*> m_impurep;  // Functions newly known impure
    std::vector<AstNodeFTask*> m_overrideImpurep;  // Methods newly impure through an override

    // METHODS
    void addBases(AstNodeFTask* nodep, const AstClass* classp,
                  std::unordered_set<const AstClass*>& visitedps) {
        // Each extended or implemented class, or its nearest base, declaring the name
        for (const AstClassExtends* const extendsp : classp->extendspList()) {
            const AstClass* const eclassp = extendsp->classp();
            if (!visitedps.emplace(eclassp).second) continue;  // Reached by another path
            if (AstNodeFTask* const basep
                = VN_CAST(m_memberMap.findMember(eclassp, nodep->name()), NodeFTask)) {
                // A call of a method that is not virtual runs only that method
                if (basep->isVirtual()) m_basesp[nodep].push_back(basep);
            } else {
                addBases(nodep, eclassp, visitedps);
            }
        }
    }
    static const std::vector<AstNodeFTask*>& edges(const FTaskMap& map,
                                                   const AstNodeFTask* nodep) {
        static const std::vector<AstNodeFTask*> s_none;
        const auto it = map.find(nodep);
        return it == map.end() ? s_none : it->second;
    }
    void markImpure(AstNodeFTask* nodep) {
        if (nodep->user1SetOnce()) return;
        m_impurep.push_back(nodep);
    }
    void markOverrideImpure(AstNodeFTask* nodep) {
        if (nodep->overrideImpure()) return;
        nodep->overrideImpure(true);
        m_overrideImpurep.push_back(nodep);
    }
    void propagate() {
        for (AstNodeFTask* const ftaskp : m_ftasksp) {
            if (!ftaskp->isPure()) markImpure(ftaskp);
        }
        while (!m_impurep.empty() || !m_overrideImpurep.empty()) {
            if (!m_impurep.empty()) {
                const AstNodeFTask* const ftaskp = m_impurep.back();
                m_impurep.pop_back();
                for (AstNodeFTask* const callerp : edges(m_callersp, ftaskp)) markImpure(callerp);
                for (AstNodeFTask* const basep : edges(m_basesp, ftaskp))
                    markOverrideImpure(basep);
            } else {
                const AstNodeFTask* const ftaskp = m_overrideImpurep.back();
                m_overrideImpurep.pop_back();
                for (AstNodeFTask* const callerp : edges(m_virtCallersp, ftaskp))
                    markImpure(callerp);
                for (AstNodeFTask* const basep : edges(m_basesp, ftaskp))
                    markOverrideImpure(basep);
            }
        }
    }

    // VISITORS
    void visit(AstClass* nodep) override {
        VL_RESTORER(m_classp);
        m_classp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        m_ftasksp.push_back(nodep);
        if (m_classp && nodep->isVirtual()) {
            m_virtualps.emplace_back(m_classp, nodep);
            ++m_virtualNames[nodep->name()];
        }
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (m_ftaskp && nodep->taskp()) {
            m_callersp[nodep->taskp()].push_back(m_ftaskp);
            if (!nodep->superReference()) m_virtCallersp[nodep->taskp()].push_back(m_ftaskp);
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit ClassOverrideImpureVisitor(AstNetlist* nodep) {
        iterateConst(nodep);
        for (const auto& pair : m_virtualps) {
            // Only a name declared more than once can be overridden
            if (m_virtualNames[pair.second->name()] > 1) {
                std::unordered_set<const AstClass*> visitedps;
                addBases(pair.second, pair.first, visitedps);
            }
        }
        propagate();
        VIsCached::clearCacheTree();  // Purity before overrideImpure was set
    }
    ~ClassOverrideImpureVisitor() override = default;
};

//######################################################################
// Class class functions

void V3Class::classAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { ClassVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("class", 0, dumpTreeEitherLevel() >= 3);
}

void V3Class::checkMemberAccess(AstNode* nodep, AstNode* defp, const AstClass* defClassp,
                                const AstClass* refClassp) {
    // Check local/protected status and complain
    UINFO(9, " checkMemberAccess: " << nodep);
    bool local = false;
    bool prot = false;
    if (!defp) {
        // rand_mode() / constraint_mode() handled in V3Randomize
        UASSERT_OBJ(nodep->name() == "rand_mode" || nodep->name() == "constraint_mode", nodep,
                    "Only rand_mode() and constraint_mode() can have no def");
        return;
    }
    if (const auto anodep = VN_CAST(defp, Var)) {
        local = anodep->isHideLocal();
        prot = anodep->isHideProtected();
    } else if (const auto anodep = VN_CAST(defp, NodeFTask)) {
        local = anodep->isHideLocal();
        prot = anodep->isHideProtected();
    } else if (const auto anodep = VN_CAST(defp, Typedef)) {
        local = anodep->isHideLocal();
        prot = anodep->isHideProtected();
    } else {
        nodep->v3fatalSrc("ref to unhandled definition type " << defp->prettyTypeNameQ());
    }
    if (local || prot) {
        // In case of covergroup, the reference is to the enclosing class, not the covergroup
        // itself
        if (refClassp && refClassp->isCovergroup())
            refClassp = refClassp->covergroupEnclosingClassp();
        if (defClassp) {
            // A nested class has the access rights of its lexical enclosing classes (8.23).
            for (const AstClass* scopep = refClassp; scopep;
                 scopep = VN_CAST(scopep->aboveLoopp(), Class)) {
                if (scopep == defClassp
                    || (prot && AstClass::isClassExtendedFrom(scopep, defClassp))) {
                    return;
                }
            }
            const char* const how = local ? "'local'" : "'protected'";
            UINFO(9, "refclass " << refClassp);
            UINFO(9, "defclass " << defClassp);
            // V3Width reports these (see WidthVisitor::mailboxInternalCheck)
            const AstVar* const varp = VN_CAST(defp, Var);
            UASSERT_OBJ(!varp || !varp->isInternal() || !varp->isHideLocal(), nodep,
                        "Internal member of std::mailbox or std::semaphore used outside it");
            nodep->v3warn(ENCAPSULATED, nodep->prettyNameQ()
                                            << " is hidden as " << how
                                            << " within this context (IEEE 1800-2023 8.18)\n"
                                            << nodep->warnContextPrimary() << "\n"
                                            << nodep->warnOther() << "... Location of definition\n"
                                            << defp->warnContextSecondary());
        }
    }
}

void V3Class::markOverrideImpure(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { ClassOverrideImpureVisitor{nodep}; }
    V3Global::dumpCheckGlobalTree("overrideimpure", 0, dumpTreeEitherLevel() >= 6);
}
