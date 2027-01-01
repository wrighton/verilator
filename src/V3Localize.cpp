// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Convert BLOCKTEMPs to local variables
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
// LOCALIZE TRANSFORMATIONS:
//      All modules:
//          VARSCOPE(BLOCKTEMP...
//             if only referenced in one CFUNC, make it local
//          VARSCOPE
//             if non-public, always written before used, make it local
//      All functions:
//          VAR local to the function
//             if only referenced in one C++ scope or 'if' branch, which writes it before
//             any other reference, make it local to that, with a C++ scope around a branch
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Localize.h"

#include "V3Graph.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

#include <deque>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// LocalizeVisitor

class LocalizeVisitor final : public VNVisitor {
    // NODE STATE
    //  AstVarScope::user1()    ->  bool.  VarScope is not optimizable
    //  AstCFunc::user1()       ->  bool.  CFunc is not a leaf function
    //  AstVarScope::user2()    ->  bool.  VarScope was fully assigned in current function
    //  AstVarScope::user3p()   ->  Set of CFuncs referencing this VarScope. (via m_accessors)
    //  AstCFunc::user4p()      ->  Multimap of 'VarScope -> VarRefs that reference that VarScope'
    //                              in this function. (via m_references)
    const VNUser1InUse m_user1InUse;
    const VNUser3InUse m_user3InUse;
    const VNUser4InUse m_user4InUse;

    VNUser3Allocator<AstVarScope, std::unordered_set<AstCFunc*>> m_accessors;
    VNUser4Allocator<AstCFunc, std::unordered_multimap<const AstVarScope*, AstVarRef*>>
        m_references;

    // STATE - across all visitors
    std::vector<AstVarScope*> m_varScopeps;  // List of variables to consider for localization
    std::vector<AstVarRef*> m_readOnceps;  // Reads of variables read only once after each write
    std::vector<AstAssign*> m_readOnceAssignps;  // Assignments of such variables
    V3Graph m_callGraph;  // Functions, with an edge from each to those it calls
    std::unordered_map<const AstCFunc*, V3GraphVertex*> m_callVtxps;  // Their vertices
    // Stands for a call that might reach any virtual method, DPI export or public function
    V3GraphVertex* const m_indirectVtxp = new V3GraphVertex{&m_callGraph};
    VDouble0 m_statLocVars;  // Statistic tracking
    VDouble0 m_statMoved;  // Statistic tracking

    // STATE - for current visit position (use VL_RESTORER)
    AstCFunc* m_cfuncp = nullptr;  // Current active function
    uint32_t m_nodeDepth = 0;  // Node depth under m_cfuncp
    bool m_inMemberWrite = false;  // Under the handle of a written AstMemberRef

    // METHODS
    bool isOptimizable(AstVarScope* nodep) {
        // Variables used in super constructor call can't be localized, because
        // in C++ there is no way to declare them before base class constructor call
        return !nodep->user1()  // Not marked as not optimizable, or ...
                                // .. a block temp used in a single CFunc
               || (nodep->varp()->varType() == VVarType::BLOCKTEMP
                   && m_accessors(nodep).size() == 1);
    }

    static bool existsNonSlow(const std::unordered_set<AstCFunc*>& funcps) {
        for (const AstCFunc* const funcp : funcps) {
            if (!funcp->slow()) return true;
        }
        return false;
    }

    static bool existsNonLeaf(const std::unordered_set<AstCFunc*>& funcps) {
        for (const AstCFunc* const funcp : funcps) {
            if (funcp->user1()) return true;
        }
        return false;
    }

    V3GraphVertex* callVertexp(const AstCFunc* funcp) {
        V3GraphVertex*& vtxpr = m_callVtxps[funcp];
        if (!vtxpr) vtxpr = new V3GraphVertex{&m_callGraph};
        return vtxpr;
    }

    // Whether any might run more than once at the same time
    bool existsReentrant(const std::unordered_set<AstCFunc*>& funcps) const {
        for (const AstCFunc* const funcp : funcps) {
            // Vertices not on a cycle of calls have no color
            if (funcp->isCoroutine() || m_callVtxps.at(funcp)->color()) return true;
        }
        return false;
    }

    void moveVarScopes() {
        for (AstVarScope* const nodep : m_varScopeps) {
            if (!isOptimizable(nodep)) continue;  // Not optimizable

            const std::unordered_set<AstCFunc*>& funcps = m_accessors(nodep);
            if (funcps.empty()) continue;  // No referencing functions at all

            // If more than one referencing function, but not all are leaf
            // functions, then don't localize, as one of the referencing
            // functions might be calling another, which the current analysis
            // cannot cope with. This should be rare (introduced by V3Depth).
            if (funcps.size() > 1 && existsNonLeaf(funcps)) continue;

            // All processes and recursive calls share a static variable (IEEE 1800-2023 6.21)
            if (nodep->varp()->lifetime().isStatic() && !nodep->varp()->isTemp()
                && existsReentrant(funcps)) {
                continue;
            }

            // Do not localize strings with both a hot and a non-class accessor. They result in
            // unnecessary initialization and bloated code size due to destructor calls when
            // unused. But member strings in e.g. UVM are often slow-path errors, and in cold code
            // the cost is negligible, while localizing saves a model member per temporary.
            if (nodep->varp()->dtypep()->skipRefp()->isString() && existsNonSlow(funcps)) {
                bool nonClassFuncs = false;
                for (AstCFunc* const funcp : funcps) {
                    if (!VN_IS(funcp->scopep()->modp(), Class)) {
                        nonClassFuncs = true;
                        break;
                    }
                }
                if (nonClassFuncs) continue;
            }

            UINFO(4, "Localizing " << nodep);
            ++m_statLocVars;

            // Yank the VarScope from it's parent and schedule them for deletion. Leave the Var
            // for now, as not all VarScopes referencing this Var might be localized.
            pushDeletep(nodep->unlinkFrBack());  // TODO nodep used past here

            // TODO: Local variables should be pushed into the narrowest scope rather
            // than emitted at the top of the function. See discussion in #6969.

            // In each referencing function, create a replacement local variable
            AstVar* const oldVarp = nodep->varp();
            for (AstCFunc* const funcp : funcps) {
                // Create the new local variable.
                const string newName
                    = nodep->scopep() == funcp->scopep()
                          ? oldVarp->name()
                          : nodep->scopep()->nameDotless() + "__DOT__" + oldVarp->name();
                AstVar* const newVarp
                    = new AstVar{oldVarp->fileline(), oldVarp->varType(), newName, oldVarp};
                newVarp->funcLocal(true);
                newVarp->noReset(oldVarp->noReset());
                newVarp->noSubst(oldVarp->noSubst());
                newVarp->readOnce(oldVarp->readOnce());
                funcp->addVarsp(newVarp);

                // Fix up all the references within this function
                const auto er = m_references(funcp).equal_range(nodep);
                for (auto it = er.first; it != er.second; ++it) {
                    AstVarRef* const refp = it->second;
                    refp->varScopep(nullptr);
                    refp->varp(newVarp);
                }
            }
        }
        m_varScopeps.clear();
    }

    // Move, rather than copy, the values of local variables that are read only once
    void moveValues() {
        std::unordered_map<const AstVar*, int> reads;
        for (const AstVarRef* const refp : m_readOnceps) ++reads[refp->varp()];
        for (AstAssign* const assignp : m_readOnceAssignps) {
            AstVarRef* const refp = VN_AS(assignp->rhsp(), VarRef);
            // The next call of a recursive function might use the variable, if it is not a local
            if (!refp->varp()->isFuncLocal() || reads[refp->varp()] != 1) continue;
            AstCExpr* const movep = new AstCExpr{refp->fileline(), "std::move("};
            movep->dtypeFrom(refp);
            refp->unlinkFrBack();
            refp->access(VAccess::READWRITE);
            movep->add(refp);
            movep->add(")");
            assignp->rhsp(movep);
            ++m_statMoved;
        }
        m_readOnceps.clear();
        m_readOnceAssignps.clear();
    }

    // VISITORS
    void visit(AstNetlist* nodep) override {
        iterateChildrenConst(nodep);
        m_callGraph.stronglyConnected(&V3GraphEdge::followAlwaysTrue);
        moveVarScopes();
        moveValues();
    }

    void visit(AstCAwait* nodep) override {
        m_cfuncp->user1(true);  // Mark caller as not a leaf function
        iterateChildrenConst(nodep);
    }

    void visit(AstCFunc* nodep) override {
        UINFO(4, "  CFUNC " << nodep);
        VL_RESTORER(m_cfuncp);
        VL_RESTORER(m_nodeDepth);
        m_cfuncp = nodep;
        m_nodeDepth = 0;
        const VNUser2InUse user2InUse;
        V3GraphVertex* const vtxp = callVertexp(nodep);
        if (nodep->isVirtual() || nodep->dpiExportImpl() || nodep->funcPublic()) {
            new V3GraphEdge{&m_callGraph, m_indirectVtxp, vtxp, 1};
        }
        if (nodep->dpiImportWrapper()) { new V3GraphEdge{&m_callGraph, vtxp, m_indirectVtxp, 1}; }
        iterateChildrenConst(nodep);
    }

    void visit(AstNodeCCall* nodep) override {
        m_cfuncp->user1(true);  // Mark caller as not a leaf function
        V3GraphVertex* const calleeVtxp
            = nodep->funcp()->isVirtual() ? m_indirectVtxp : callVertexp(nodep->funcp());
        new V3GraphEdge{&m_callGraph, callVertexp(m_cfuncp), calleeVtxp, 1};
        iterateChildrenConst(nodep);
    }

    void visit(AstAssign* nodep) override {
        if (const AstVarRef* const refp = VN_CAST(nodep->rhsp(), VarRef)) {
            if (refp->varp()->readOnce()) m_readOnceAssignps.push_back(nodep);
        }
        visit(static_cast<AstNodeAssign*>(nodep));
    }
    void visit(AstCStmtUser* nodep) override {
        new V3GraphEdge{&m_callGraph, callVertexp(m_cfuncp), m_indirectVtxp, 1};
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstCExprUser* nodep) override {
        new V3GraphEdge{&m_callGraph, callVertexp(m_cfuncp), m_indirectVtxp, 1};
        visit(static_cast<AstNode*>(nodep));
    }

    void visit(AstNodeAssign* nodep) override {
        // Analyze RHS first so "a = a + 1" is detected as a read before write
        iterate(nodep->rhsp());
        // For now we only consider an assignment that is directly under the function, (in
        // particular: not under an AstIf, or other kind of branch). This could be improved with
        // proper data flow analysis.
        if (m_nodeDepth == 0) {
            // Check if simple "VARREF = ..." assignment, i.e.: this assignment sets the whole
            // variable (and in particular, it is not assigned only in part).
            if (const AstVarRef* const refp = VN_CAST(nodep->lhsp(), VarRef)) {
                // Mark this VarScope as assigned in this function
                refp->varScopep()->user2(1);
            }
        }
        // Analyze LHS (in case it's not the above simple case
        iterate(nodep->lhsp());
    }

    void visit(AstVarScope* nodep) override {
        if (V3Localize::isCandidate(nodep)) {
            UINFO(4, "Consider for localization: " << nodep);
            m_varScopeps.push_back(nodep);
        }
        // No iterate; Don't want varrefs under it (e.g.: in child dtype?)
    }

    void visit(AstRtmdVar* nodep) override {
        // Descriptors read variables by address, so they cannot be localized
        if (!nodep->refp()) return;
        UINFO(4, "Not optimizable (rtmd): " << nodep);
        nodep->vscp()->user1(1);
    }
    void visit(AstMemberRef* nodep) override {
        VL_RESTORER(m_inMemberWrite);
        // Writing a member reads the handle, though an lvalue marks its VarRef as write only
        if (nodep->access().isWriteOrRW()) m_inMemberWrite = true;
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstVarRef* nodep) override {
        UASSERT_OBJ(m_cfuncp, nodep, "AstVarRef not under function");

        AstVarScope* const varScopep = nodep->varScopep();
        // Remember this function accesses this VarScope (we always need this as we might optimize
        // this VarScope into a local, even if it's not assigned. See 'isOptimizable')
        m_accessors(varScopep).insert(m_cfuncp);  // emplace performs a temporary malloc
        if (nodep->varp()->readOnce() && nodep->access().isReadOnly()) {
            m_readOnceps.push_back(nodep);
        }
        // Remember the reference so we can fix it up later (we always need this as well)
        m_references(m_cfuncp).emplace(varScopep, nodep);

        if (!varScopep->user1()) {  // Check if already marked as not optimizable
            // Note: we only check read variables, as it's ok to localize (and in fact discard)
            // any variables that are only written but never read.
            if ((nodep->access().isReadOrRW() || m_inMemberWrite) && !varScopep->user2()) {
                // Variable is read, but is not known to have been assigned in this function. Mark
                // as not optimizable.
                UINFO(4, "Not optimizable (not written): " << nodep);
                varScopep->user1(1);
            }
        }
        // No iterate; Don't want varrefs under it  (e.g.: in child dtype?)
    }

    void visit(AstNode* nodep) override {
        VL_RESTORER(m_nodeDepth);
        ++m_nodeDepth;
        iterateChildrenConst(nodep);
    }

public:
    // CONSTRUCTORS
    explicit LocalizeVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~LocalizeVisitor() override {
        V3Stats::addStat("Optimizations, Vars localized", m_statLocVars);
        V3Stats::addStat("Optimizations, Local values moved", m_statMoved);
    }
};

//######################################################################
// LocalizeScopeVisitor

class LocalizeScopeVisitor final : public VNVisitor {
    // Move a local of a function into the innermost C++ scope (AstCLocalScope, such as that of
    // an inlined call) or branch of an 'if' containing all its references, if a statement
    // directly there assigns the whole variable before any other reference to it. A value from
    // before is then never read, so the variable can be made each time the scope or branch
    // runs, rather than each time the function runs. A branch gets a C++ scope around it. For
    // each point that may throw, the C++ compiler then destroys only the variables of the
    // scopes around it, rather than all variables of the function. A branch is not used in a
    // loop inside the C++ scope or function around it, where the variable would be made for
    // each iteration rather than once.

    // TYPES
    // A C++ scope or branch of an 'if', in the current function
    struct Region final {
        Region* const m_abovep;  // Region it is in, nullptr for the function
        AstCLocalScope* m_cscopep;  // The C++ scope, nullptr for a branch until it needs one
        AstIf* const m_ifp;  // For a branch, its 'if'
        const bool m_else;  // For a branch, the 'else' branch, else the 'then' branch
        const bool m_inLoop;  // For a branch, in a loop inside the C++ scope around it
        // While the visit is in it, itself, else the region it is in, so following these finds
        // the innermost region containing it that the visit is in
        Region* m_upp = nullptr;
    };

    // NODE STATE
    //  AstVar::user1p()    ->  Region*. Innermost region containing all references so far
    //  AstVar::user2p()    ->  Region*. Region directly holding the first reference, if it
    //                          assigns the whole variable, else nullptr
    const VNUser1InUse m_user1InUse;
    const VNUser2InUse m_user2InUse;

    // STATE - for current visit position (use VL_RESTORER)
    Region* m_regionp = nullptr;  // Innermost region
    bool m_inLoop = false;  // In a loop inside the innermost C++ scope

    // STATE - across all visitors
    std::deque<Region> m_regions;  // Regions of the current function, the first one being it
    VDouble0 m_statScopeVars;  // Statistic tracking
    VDouble0 m_statScopes;  // Statistic tracking

    // METHODS
    // Visit a statement directly in the current region
    void visitRegionStmt(AstNode* stmtp) {
        // The statements that assign a whole variable: '=' and '$sformat'. Their right hand
        // side is evaluated before the variable is written, and is visited once, as it may hold
        // nested inlined calls.
        AstNodeExpr* lhsp = nullptr;
        AstNode* rhsp = nullptr;
        if (AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
            UASSERT_OBJ(!assignp->timingControlp(), assignp, "Timing control after V3Timing");
            lhsp = assignp->lhsp();
            rhsp = assignp->rhsp();
        } else if (AstSFormat* const sformatp = VN_CAST(stmtp, SFormat)) {
            lhsp = sformatp->lhsp();
            rhsp = sformatp->fmtp();
        }
        AstVarRef* const refp = VN_CAST(lhsp, VarRef);
        if (!refp) {
            iterate(stmtp);
            return;
        }
        iterateAndNextNull(rhsp);
        if (!refp->varp()->user1p()) refp->varp()->user2p(m_regionp);
        iterate(refp);
    }
    // Visit the statements 'stmtsp' of a new region
    void visitRegion(AstCLocalScope* cscopep, AstIf* ifp, bool isElse, AstNode* stmtsp) {
        VL_RESTORER(m_regionp);
        m_regions.push_back(Region{m_regionp, cscopep, ifp, isElse, m_inLoop});
        m_regionp = &m_regions.back();
        m_regionp->m_upp = m_regionp;
        for (AstNode *stmtp = stmtsp, *nextp; stmtp; stmtp = nextp) {
            nextp = stmtp->nextp();
            visitRegionStmt(stmtp);
        }
        m_regionp->m_upp = m_regionp->m_abovep;
    }
    // The innermost region containing 'regionp' and the current position, which is in the
    // regions the visit is in. Halving the paths followed keeps them short over all calls.
    static Region* common(Region* regionp) {
        while (regionp->m_upp != regionp) {
            regionp->m_upp = regionp->m_upp->m_upp;
            regionp = regionp->m_upp;
        }
        return regionp;
    }
    // The C++ scope of 'regionp', made around its branch if needed
    AstCLocalScope* makeCScope(Region* regionp) {
        if (regionp->m_cscopep) return regionp->m_cscopep;
        AstIf* const ifp = regionp->m_ifp;
        AstNode* const stmtsp = regionp->m_else ? ifp->elsesp() : ifp->thensp();
        regionp->m_cscopep = new AstCLocalScope{stmtsp->fileline(),
                                                VN_AS(stmtsp->unlinkFrBackWithNext(), NodeStmt)};
        if (regionp->m_else) {
            ifp->addElsesp(regionp->m_cscopep);
        } else {
            ifp->addThensp(regionp->m_cscopep);
        }
        ++m_statScopes;
        return regionp->m_cscopep;
    }

    // VISITORS
    void visit(AstCFunc* nodep) override {
        // The regions of the previous function are gone
        VNUser1InUse::clear();
        VNUser2InUse::clear();
        VL_RESTORER(m_regionp);
        VL_RESTORER(m_inLoop);
        m_regions.push_back(Region{nullptr, nullptr, nullptr, false, false});
        m_regionp = &m_regions.back();
        m_regionp->m_upp = m_regionp;
        m_inLoop = false;
        iterateChildren(nodep);
        for (AstVar *varp = nodep->varsp(), *nextp; varp; varp = nextp) {
            nextp = VN_AS(varp->nextp(), Var);
            Region* const regionp = varp->user1u().to<Region*>();
            if (!regionp || !regionp->m_abovep || regionp->m_inLoop
                || varp->user2u().to<Region*>() != regionp) {
                continue;
            }
            makeCScope(regionp)->addVarsp(varp->unlinkFrBack());
            ++m_statScopeVars;
        }
        m_regions.clear();
    }
    void visit(AstCLocalScope* nodep) override {
        VL_RESTORER(m_inLoop);
        m_inLoop = false;
        visitRegion(nodep, nullptr, false, nodep->stmtsp());
    }
    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_inLoop);
        m_inLoop = true;
        iterateChildren(nodep);
    }
    void visit(AstIf* nodep) override {
        iterateAndNextNull(nodep->condp());
        visitRegion(nullptr, nodep, false, nodep->thensp());
        visitRegion(nullptr, nodep, true, nodep->elsesp());
    }
    void visit(AstRtmdVar*) override {}  // Not a reference in a function
    void visit(AstVarRef* nodep) override {
        UASSERT_OBJ(m_regionp, nodep, "AstVarRef not under function");
        AstVar* const varp = nodep->varp();
        Region* const regionp = varp->user1u().to<Region*>();
        varp->user1p(regionp ? common(regionp) : m_regionp);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit LocalizeScopeVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~LocalizeScopeVisitor() override {
        V3Stats::addStat("Optimizations, C++ scopes made for localized vars", m_statScopes);
        V3Stats::addStat("Optimizations, Vars localized to C++ scopes", m_statScopeVars);
    }
};

//######################################################################
// Localize class functions

bool V3Localize::isCandidate(const AstVarScope* vscp) {
    const AstVar* const varp = vscp->varp();
    if (varp->isPrimaryIO()  // An IO the user wants to interact with
        || varp->isSigPublic()  // Something the user wants to interact with
        || varp->isFuncLocal()  // Already a function local (e.g.: argument)
        || varp->isClassMember()  // Statically exists in design hierarchy
        || varp->sensIfacep()  // Sensitive to an interface
        || varp->isVirtIface()  // Interface pointer
        || varp->isEvent()  // An event; the runtime retains its address once fired
        || varp->constPoolEntry()  // A const pool entry
        || varp == v3Global.rootp()->activityp()  // Read by the runtime
        || varp->valuep()) {  // Has an initializer
        return false;
    }
    // Don't want to malloc/free the backing store all the time
    if (varp->basicp() && varp->basicp()->isNbaGenericQueue()) return false;
    if (VN_IS(vscp->dtypep()->skipRefp(), ClosurePoolDType)) return false;
    // Under size limit
    return varp->dtypep()->widthTotalBytes() <= v3Global.opt.localizeMaxSize();
}

void V3Localize::localizeAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { LocalizeVisitor{nodep}; }  // Destruct before checking
    { LocalizeScopeVisitor{nodep}; }
    V3Global::dumpCheckGlobalTree("localize", 0, dumpTreeEitherLevel() >= 6);
}
