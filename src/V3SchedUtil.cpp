// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Utility functions used by code scheduling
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
//
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3CallTargets.h"
#include "V3EmitCBase.h"
#include "V3EmitV.h"
#include "V3Graph.h"
#include "V3Order.h"
#include "V3Sched.h"
#include "V3SenExprBuilder.h"
#include "V3SenTree.h"
#include "V3Stats.h"

#include <array>
#include <map>
#include <memory>
#include <set>

VL_DEFINE_DEBUG_FUNCTIONS;

namespace V3Sched {
namespace util {

AstCFunc* makeSubFunction(AstNetlist* netlistp, const string& name, bool slow) {
    AstScope* const scopeTopp = netlistp->topScopep()->scopep();
    AstCFunc* const funcp = new AstCFunc{netlistp->fileline(), name, scopeTopp, ""};
    funcp->dontCombine(true);
    funcp->isStatic(false);
    funcp->isLoose(true);
    funcp->slow(slow);
    funcp->isConst(false);
    funcp->declPrivate(true);
    scopeTopp->addBlocksp(funcp);
    return funcp;
}

AstVarScope* newArgument(AstCFunc* funcp, AstNodeDType* dtypep, const string& name,
                         VDirection direction) {
    FileLine* const flp = funcp->fileline();
    AstScope* const scopep = funcp->scopep();
    AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP, name, dtypep};
    varp->funcLocal(true);
    varp->direction(direction);
    funcp->addArgsp(varp);
    AstVarScope* const vscp = new AstVarScope{flp, scopep, varp};
    scopep->addVarsp(vscp);
    return vscp;
}

AstNodeStmt* setVar(AstVarScope* vscp, uint32_t val) {
    FileLine* const flp = vscp->fileline();
    AstVarRef* const refp = new AstVarRef{flp, vscp, VAccess::WRITE};
    AstConst* const valp = new AstConst{flp, AstConst::DTyped{}, vscp->dtypep()};
    valp->num().setLong(val);
    return new AstAssign{flp, refp, valp};
}

AstNodeStmt* incrementVar(AstVarScope* vscp) {
    FileLine* const flp = vscp->fileline();
    AstVarRef* const wrefp = new AstVarRef{flp, vscp, VAccess::WRITE};
    AstVarRef* const rrefp = new AstVarRef{flp, vscp, VAccess::READ};
    AstConst* const onep = new AstConst{flp, AstConst::DTyped{}, vscp->dtypep()};
    onep->num().setLong(1);
    return new AstAssign{flp, wrefp, new AstAdd{flp, rrefp, onep}};
}

AstNodeStmt* callVoidFunc(AstCFunc* funcp) {
    if (!funcp) return nullptr;
    AstCCall* const callp = new AstCCall{funcp->fileline(), funcp};
    callp->dtypeSetVoid();
    return callp->makeStmt();
}

static AstCFunc* splitCheckCreateNewSubFunc(AstCFunc* ofuncp) {
    static std::map<AstCFunc*, uint32_t> s_funcNums;  // What split number to attach to a function
    const uint32_t funcNum = s_funcNums[ofuncp]++;
    const std::string name = ofuncp->name() + "__" + cvtToStr(funcNum);
    AstScope* const scopep = ofuncp->scopep();
    AstCFunc* const subFuncp = new AstCFunc{ofuncp->fileline(), name, scopep};
    scopep->addBlocksp(subFuncp);
    // Combinable if the original is, so instances of a module share the parts of their code
    subFuncp->dontCombine(ofuncp->dontCombine());
    subFuncp->isStatic(ofuncp->isStatic());
    subFuncp->isLoose(true);
    subFuncp->slow(ofuncp->slow());
    subFuncp->ifdef(ofuncp->ifdef());
    subFuncp->declPrivate(ofuncp->declPrivate());
    if (ofuncp->needsVlProcess()) subFuncp->setNeedsVlProcess();
    for (AstVar* const argp : ofuncp->argspList()) {
        AstVar* const clonep = argp->cloneTree(false);
        subFuncp->addArgsp(clonep);
        AstVarScope* const vscp = new AstVarScope{clonep->fileline(), scopep, clonep};
        scopep->addVarsp(vscp);
        argp->user3p(vscp);
    }
    return subFuncp;
};

void splitCheckFinishSubFunc(AstCFunc* ofuncp, AstCFunc* subFuncp,
                             const std::unordered_map<const AstVar*, AstVarScope*>& argVscps) {
    FileLine* const flp = subFuncp->fileline();
    AstCCall* const callp = new AstCCall{subFuncp->fileline(), subFuncp};
    callp->dtypeSetVoid();
    // Pass arguments through to subfunction
    for (AstVar* const argp : ofuncp->argspList()) {
        UASSERT_OBJ(argp->direction() == VDirection::CONSTREF, argp, "Unexpected direction");
        callp->addArgsp(new AstVarRef{flp, argVscps.at(argp), VAccess::READ});
    }

    bool containsAwait = false;
    subFuncp->foreach([&](AstNode* nodep) {
        // Record if it has a CAwait
        if (VN_IS(nodep, CAwait)) containsAwait = true;
        // Redirect references to arguments to the clone in the sub-function
        if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            if (AstVarScope* const vscp = VN_AS(refp->varp()->user3p(), VarScope)) {
                refp->varp(vscp->varp());
                refp->varScopep(vscp);
            }
        }
    });

    if (ofuncp->isCoroutine() && containsAwait) {  // Wrap call with co_await
        subFuncp->rtnType("VlCoroutine");
        ofuncp->addStmtsp(new AstCAwait{flp, callp});
    } else {
        ofuncp->addStmtsp(callp->makeStmt());
    }
}

// Compute, for each top level statement of 'ofuncp', whether a new sub-function may begin there.
// Sub-functions are emitted as separate C++ functions, so they cannot see each other's automatic
// storage. A function-local AstVar declared among the top level statements must therefore end up
// in the same sub-function as every reference to it, otherwise the emitted C++ refers to an
// undeclared identifier (and the AstVar can be deleted from under the still-live references).
static std::vector<bool> splitCheckBreakable(const AstCFunc* ofuncp) {
    // Gather the top level statements, and where each locally declared variable is declared
    std::vector<const AstNode*> stmtps;
    std::unordered_map<const AstVar*, size_t> declIdx;  // Local var -> index it is declared at
    for (const AstNode* const nodep : ofuncp->stmtspList()) {
        if (const AstVar* const varp = VN_CAST(nodep, Var)) declIdx.emplace(varp, stmtps.size());
        stmtps.push_back(nodep);
    }

    // Find the last statement referencing each locally declared variable
    std::vector<size_t> lastUse(stmtps.size());
    for (size_t i = 0; i < stmtps.size(); ++i) {
        lastUse[i] = i;  // A declaration is live at least where it is declared
        stmtps[i]->foreach([&](const AstNodeVarRef* refp) {
            const auto it = declIdx.find(refp->varp());  // 'end()' if not one of our locals
            if (it != declIdx.end()) lastUse[it->second] = std::max(lastUse[it->second], i);
        });
    }

    // A break before statement 'i' is allowed only if no local declared before 'i' is still live
    std::vector<bool> breakable(stmtps.size(), true);
    size_t liveEnd = 0;  // Last index any so far declared local is referenced at
    for (size_t i = 0; i < stmtps.size(); ++i) {
        breakable[i] = liveEnd < i;
        if (VN_IS(stmtps[i], Var)) liveEnd = std::max(liveEnd, lastUse[i]);
    }
    return breakable;
}

size_t emittedNodeSizeEstimate(const AstNode* nodep) {
    // EmitC tests each word of the trigger vector a trigger test reads with a term of its own
    if (const AstTriggered* const trigp = VN_CAST(nodep, Triggered)) return trigp->nWords();
    if (!nodep->isWide()) return 1;
    // V3Expand evaluates a concatenation, an extension or a constant select of a wide value by
    // taking the words of its operands, which are counted themselves, so it is not counted per
    // word, as a chain of them, each wider than the one under it, would be at each level. It
    // inserts a narrow operand of a concatenation into each word it spans, of at most one more
    // than its own words, with a shift, a mask and an OR.
    if (const AstConcat* const catp = VN_CAST(nodep, Concat)) {
        size_t size = 1;
        for (const AstNodeExpr* const opp : {catp->lhsp(), catp->rhsp()}) {
            if (!opp->isWide()) size += 3 * (VL_WORDS_I(opp->width()) + 1);
        }
        return size;
    }
    if (VN_IS(nodep, Extend) || VN_IS(nodep, ExtendS)) return 1;
    if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
        if (VN_IS(selp->lsbp(), Const)) return 1;
    }
    return nodep->widthWords();
}

size_t emittedSizeEstimate(const AstNode* nodep) {
    size_t size = 0;
    nodep->foreach([&](const AstNode* itemp) { size += emittedNodeSizeEstimate(itemp); });
    return size;
}

// Split large function according to --output-split-cfuncs
void splitCheck(AstCFunc* const ofuncp) {
    if (!ofuncp) return;
    UASSERT_OBJ(!ofuncp->varsp(), ofuncp, "Can't split function with local variables");
    if (!v3Global.opt.outputSplitCFuncs() || !ofuncp->stmtsp()) return;
    if (emittedSizeEstimate(ofuncp) < static_cast<size_t>(v3Global.opt.outputSplitCFuncs()))
        return;

    // Statement boundaries that would separate a local declaration from a reference to it
    const std::vector<bool> breakable = splitCheckBreakable(ofuncp);

    // Need to find the AstVarScopes for the function arguments. They should be in the same Scope.
    std::unordered_map<const AstVar*, AstVarScope*> argVscps;
    for (AstVar* const argp : ofuncp->argspList()) {
        UASSERT_OBJ(argVscps.size() < 2, argp, "There should be at most 2 arguments, or O(n^2)");
        bool found = false;
        for (AstVarScope* const vscp : ofuncp->scopep()->varspList()) {
            if (vscp->varp() != argp) continue;
            argVscps[argp] = vscp;
            found = true;
            break;
        }
        UASSERT_OBJ(found, argp, "Can't find VarScope for function argument");
    }

    // AstVar::user3p(): AstVarScope for function argument in clone
    const VNUser3InUse user3InUse;

    size_t size = 0;
    AstCFunc* subFuncp = nullptr;

    // Move statements one by one to the new sub-functions
    AstNodeStmt* stmtsp = ofuncp->stmtsp()->unlinkFrBackWithNext();
    for (size_t index = 0; AstNodeStmt* const itemp = stmtsp; ++index) {
        stmtsp = VN_AS(stmtsp->nextp(), NodeStmt);
        if (stmtsp) stmtsp->unlinkFrBackWithNext();
        const size_t itemSize = emittedSizeEstimate(itemp);
        size += itemSize;

        if (size > static_cast<size_t>(v3Global.opt.outputSplitCFuncs()) && breakable[index]) {
            if (subFuncp) splitCheckFinishSubFunc(ofuncp, subFuncp, argVscps);
            subFuncp = nullptr;
            size = itemSize;
        }

        if (!subFuncp) subFuncp = splitCheckCreateNewSubFunc(ofuncp);
        subFuncp->addStmtsp(itemp);
    }
    if (subFuncp) splitCheckFinishSubFunc(ofuncp, subFuncp, argVscps);
}

//######################################################################
// Visit the variable accesses of logic, following calls into the called functions

template <typename T_Func>
class SchedLogicAccessVisitor final : public VNVisitorConst {
    // STATE
    const T_Func& m_f;  // Called on each access, as a LogicActionRefFunc
    std::unordered_set<const AstCFunc*> m_calledps;  // Functions already followed
    std::unordered_set<const AstCFunc*> m_calledActionps;  // Followed only from action blocks
    bool m_inCallee = false;  // Under a called function
    bool m_readsOnly = false;  // Under a called static class method
    bool m_inAction = false;  // Under a call in an assertion action block

    // VISITORS
    void visit(AstVarRef* nodep) override {
        // Variables declared in a called function are excluded (IEEE 1800-2023 9.2.2.2.1)
        if (m_inCallee && nodep->varp()->isFuncLocal()) return;
        const bool inAction = m_inAction || nodep->inAssertAction();
        if (!m_readsOnly) {
            m_f(nodep, nodep->access(), inAction);
        } else if (nodep->access().isReadOrRW()) {
            m_f(nodep, VAccess::READ, inAction);
        }
    }
    void visit(AstCCall* nodep) override {
        iterateChildrenConst(nodep);
        followCall(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    explicit SchedLogicAccessVisitor(const T_Func& f)
        : m_f{f} {}

    // METHODS
    void iterateLogic(AstNode* nodep) { iterateConst(nodep); }
    void followCall(const AstCCall* callp) {
        AstCFunc* const funcp = callp->funcp();
        if (!isLogicCallee(funcp)) return;
        VL_RESTORER(m_inAction);
        m_inAction = m_inAction || callp->inAssertAction();
        // Each function is visited once per logic, like a once-inlined body: linear in the
        // total size of the called functions, as inlining all calls would be. One called from
        // an action block is visited again if also called from elsewhere.
        if (m_calledps.count(funcp)) return;
        if (m_inAction ? !m_calledActionps.emplace(funcp).second
                       : !m_calledps.emplace(funcp).second) {
            return;
        }
        VL_RESTORER(m_inCallee);
        VL_RESTORER(m_readsOnly);
        m_inCallee = true;
        // Static class methods often update static state shared by all callers, such as call
        // counters, which as writes of every caller would make them combinational loops
        if (VN_IS(funcp->scopep()->modp(), ClassPackage)) m_readsOnly = true;
        iterateChildrenConst(funcp);
    }
};

// The visitor calls the lambdas adapting the callbacks directly, not through another
// std::function, as it does on every access
void foreachLogicAccess(AstNode* nodep, const LogicAccessFunc& f) {
    const auto actionf
        = [&f](const AstVarRef* refp, VAccess access, bool) { f(refp->varScopep(), access); };
    SchedLogicAccessVisitor<decltype(actionf)>{actionf}.iterateLogic(nodep);
}

void foreachLogicRef(AstNode* nodep, const LogicRefFunc& f) {
    const auto actionf = [&f](const AstVarRef* refp, VAccess access, bool) { f(refp, access); };
    SchedLogicAccessVisitor<decltype(actionf)>{actionf}.iterateLogic(nodep);
}

void foreachLogicActionRef(AstNode* nodep, const LogicActionRefFunc& f) {
    SchedLogicAccessVisitor<LogicActionRefFunc>{f}.iterateLogic(nodep);
}

void foreachCallAccess(const AstCCall* callp, const LogicAccessFunc& f) {
    const auto actionf
        = [&f](const AstVarRef* refp, VAccess access, bool) { f(refp->varScopep(), access); };
    SchedLogicAccessVisitor<decltype(actionf)>{actionf}.followCall(callp);
}

namespace {

// Whether the function is one of the wrapper of a library, whose DPI imports call no exports,
// and whose exports only the library calls, between evaluations
bool inLibrary(const AstCFunc* funcp) {
    return funcp->scopep() && funcp->scopep()->modp()->verilatorLib();
}

// Finds what logic accesses in the functions it calls, and through class handles, as far as it
// matters to schedule the logic. Clocked logic is only triggered by its explicit sensitivities, so
// may be ordered before anything reading what it writes, and before all nonblocking updates.
class CalleeAccessFinder final {
    // TYPES
    // Which accesses of a function its caller is ordered for already
    enum Ordered : uint8_t {
        NONE,
        LOGIC_CALLEE,  // All its own (see foreachLogicAccess)
        VIRT_IFACE,  // Its reads of interface variables, as it is called through a virtual
                     // interface (see VirtIfaceReads)
        _ORDERED_END
    };
    // Function in the call graph of those that logic may call
    class FuncVertex final : public V3GraphVertex {
        VL_RTTI_IMPL(FuncVertex, V3GraphVertex)
    public:
        AstCFunc* const m_funcp;  // The function, nullptr if it stands for copying an object
        const Ordered m_ordered;  // Its accesses ordered already
        VarScopes m_updates;  // Updated variables it accesses itself, if not ordered already
        std::vector<const AstVar*> m_members;  // Members with such it accesses through a handle
        // Whether it, or a function it may call, has any of these
        bool m_mayAccessUpdates = false;
        FuncVertex(V3Graph* graphp, AstCFunc* funcp, Ordered ordered)
            : V3GraphVertex{graphp}
            , m_funcp{funcp}
            , m_ordered{ordered} {}

        // LCOV_EXCL_START // Debug code
        string name() const override VL_MT_STABLE { return m_funcp ? m_funcp->name() : ""; }
        // LCOV_EXCL_STOP
    };
    // Logic with the functions it calls
    struct Caller final {
        Process* m_processp;  // The logic
        std::vector<FuncVertex*> m_calleeps;  // The functions it calls itself
    };
    using AccessSet = std::shared_ptr<const VarScopes>;
    enum VarFlag : uint8_t {
        UPDATED_NBA = 0x1,  // Updated by a nonblocking assignment
        UPDATED_COMB = 0x2,  // Updated by combinational logic
        UPDATED = UPDATED_NBA | UPDATED_COMB
    };

    // NODE STATE
    //  AstVarScope::user1()   -> VarFlag: How the variable is used
    //  V3GraphVertex::color() -> Its group of functions connected by calls
    const VNUser1InUse m_inuser1;

    // STATE
    LogicClasses& m_logicClasses;
    const std::unique_ptr<V3CallTargets> m_callTargetsp = V3CallTargets::build();
    V3Graph m_graph;  // Call graph of the functions that logic may call
    // Stands for copying an object
    FuncVertex* const m_copyVtxp = new FuncVertex{&m_graph, nullptr, NONE};
    // Function -> its vertex in the call graph, for each Ordered
    std::array<std::unordered_map<const AstCFunc*, FuncVertex*>, _ORDERED_END> m_funcVtxps;
    std::vector<Caller> m_clocked;  // Clocked logic
    std::vector<Caller> m_comb;  // Combinational logic
    // The variables of each member of a class, or of an interface, in all its instances
    std::unordered_map<const AstVar*, VarScopes> m_memberVscps;
    // The updated ones of each member accessed through a handle, nullptr if none
    std::unordered_map<const AstVar*, AccessSet> m_memberSets;

    // METHODS
    // The member the node accesses through a handle, nullptr if none. Reads through a virtual
    // interface are ordered already (see VirtIfaceReads).
    static const AstVar* accessedMember(const AstNode* nodep) {
        const AstMemberRef* const refp = VN_CAST(nodep, MemberRef);
        if (!refp) return nullptr;
        const bool ordered = refp->access().isReadOnly()
                             && !VN_IS(refp->fromp()->dtypep()->skipRefp(), ClassRefDType);
        return ordered ? nullptr : refp->varp();
    }
    // The updated variables of the member, nullptr if none
    const AccessSet& memberSet(const AstVar* varp) {
        const auto pair = m_memberSets.emplace(varp, nullptr);
        AccessSet& setr = pair.first->second;
        if (pair.second) {
            VarScopes updates;
            for (AstVarScope* const vscp : m_memberVscps[varp]) {
                if (vscp->user1() & UPDATED) updates.push_back(vscp);
            }
            if (!updates.empty()) setr = std::make_shared<const VarScopes>(std::move(updates));
        }
        return setr;
    }
    FuncVertex* getVertex(AstCFunc* funcp, Ordered ordered) {
        FuncVertex*& vtxpr = m_funcVtxps[ordered][funcp];
        if (!vtxpr) vtxpr = new FuncVertex{&m_graph, funcp, ordered};
        return vtxpr;
    }
    // The vertex of the function called, by logic or by a function with 'callerOrdered'
    FuncVertex* getVertex(const AstNodeCCall* callp, Ordered callerOrdered) {
        AstCFunc* const funcp = callp->funcp();
        if (const AstCMethodCall* const methodCallp = VN_CAST(callp, CMethodCall)) {
            const AstMemberRef* const fromp = VN_CAST(methodCallp->fromp(), MemberRef);
            const bool virtIface = fromp && VirtIfaceReads::isVirtIfaceRead(fromp);
            return getVertex(funcp, virtIface ? VIRT_IFACE : NONE);
        }
        // Nothing else orders the accesses of constructors
        if (VN_IS(callp, CNew)) return getVertex(funcp, NONE);
        // Functions of an interface call others of the same instance
        if (callerOrdered == VIRT_IFACE) return getVertex(funcp, VIRT_IFACE);
        // Of a static class method, only the reads are ordered already
        return getVertex(funcp, callerOrdered == LOGIC_CALLEE && isLogicCallee(funcp)
                                        && !VN_IS(funcp->scopep()->modp(), ClassPackage)
                                    ? LOGIC_CALLEE
                                    : NONE);
    }

    // Set the flags of the variables
    void markVariables(AstNetlist* netlistp) {
        std::vector<AstVarScope*> members;  // Of all classes
        foreachScope(netlistp, [&](AstScope* scopep) {
            const bool classScope = VN_IS(scopep->modp(), Class);
            const AstIface* const ifacep = VN_CAST(scopep->modp(), Iface);
            if (!classScope && !(ifacep && ifacep->hasVirtualRef())) return;
            for (AstVarScope* const vscp : scopep->varspList()) {
                m_memberVscps[vscp->varp()].push_back(vscp);
                if (classScope) members.push_back(vscp);
            }
        });
        for (const ProcessList* const listp :
             {&m_logicClasses.m_comb, &m_logicClasses.m_hybrid, &m_logicClasses.m_changed,
              &m_logicClasses.m_clocked, &m_logicClasses.m_observed, &m_logicClasses.m_reactive}) {
            for (const Process& process : *listp) {
                const bool post = VN_IS(process.m_procp, AlwaysPost);
                if (!post && process.m_senTreep->hasClocked()) continue;
                foreachLogicAccess(process.m_procp, [&](AstVarScope* vscp, VAccess access) {
                    if (!access.isWriteOrRW() || vscp->varp()->ignoreSchedWrite()) return;
                    vscp->user1Or(post ? UPDATED_NBA : UPDATED_COMB);
                });
            }
        }
        // Copying an object accesses all members
        for (AstVarScope* const vscp : members) {
            if (vscp->user1() & UPDATED) m_copyVtxp->m_updates.push_back(vscp);
        }
        m_copyVtxp->m_mayAccessUpdates = !m_copyVtxp->m_updates.empty();
    }

    // Find the functions the process calls, and what it accesses through class handles itself
    void findCalls(Process& process) {
        if (VN_IS(process.m_procp, AlwaysPre) || VN_IS(process.m_procp, AlwaysPost)) return;
        const bool clocked = process.m_senTreep->hasClocked();
        Caller caller{&process, {}};
        std::unordered_set<const AstVar*> seenps;
        process.m_procp->foreach([&](const AstNodeExpr* nodep) {
            if (const AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall)) {
                caller.m_calleeps.push_back(getVertex(callp, LOGIC_CALLEE));
            } else if (VN_IS(nodep, NewCopy)) {
                caller.m_calleeps.push_back(m_copyVtxp);
            } else if (const AstVar* const memberp = accessedMember(nodep)) {
                if (!seenps.insert(memberp).second) return;
                if (const AccessSet& setr = memberSet(memberp)) {
                    process.m_indirectAccesses.push_back(setr);
                }
            }
        });
        if (!caller.m_calleeps.empty()) {
            (clocked ? m_clocked : m_comb).push_back(std::move(caller));
        }
    }

    // Build the call graph of the functions logic calls
    void buildGraph() {
        FuncVertex* importVtxp
            = nullptr;  // The first context DPI import, with the calls of exports
        // This adds vertices while iterating them
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            FuncVertex* const vtxp = vtx.as<FuncVertex>();
            AstCFunc* const funcp = vtxp->m_funcp;
            if (!funcp) continue;
            const auto addCall = [&](FuncVertex* calleep) {
                if (calleep != vtxp) new V3GraphEdge{&m_graph, vtxp, calleep, 1};
            };
            if (funcp->dpiImportWrapper()) {
                // C code called may call any exported function
                if (!funcp->dpiContext() || inLibrary(funcp)) continue;
                if (importVtxp) {
                    addCall(importVtxp);
                    continue;
                }
                importVtxp = vtxp;
                v3Global.rootp()->foreach([&](AstCFunc* exportp) {
                    if (exportp->dpiExportImpl() && !inLibrary(exportp)) {
                        addCall(getVertex(exportp, NONE));
                    }
                });
                continue;
            }
            // Any call of a function may call those overriding it, or for one through a virtual
            // interface, those of the instances
            const Ordered targetOrdered = vtxp->m_ordered == VIRT_IFACE ? VIRT_IFACE : NONE;
            for (AstCFunc* const targetp : m_callTargetsp->getTargets(funcp, false)) {
                if (targetp != funcp) addCall(getVertex(targetp, targetOrdered));
            }
            std::unordered_set<const AstVarScope*> seenps;
            const auto addUpdate = [&](AstVarScope* vscp) {
                if ((vscp->user1() & UPDATED) && seenps.insert(vscp).second) {
                    vtxp->m_updates.push_back(vscp);
                }
            };
            funcp->foreach([&](const AstNodeExpr* nodep) {
                if (const AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall)) {
                    addCall(getVertex(callp, vtxp->m_ordered));
                } else if (VN_IS(nodep, NewCopy)) {
                    addCall(m_copyVtxp);
                } else if (const AstVar* const memberp = accessedMember(nodep)) {
                    if (memberSet(memberp)) vtxp->m_members.push_back(memberp);
                } else if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                    const bool ordered
                        = vtxp->m_ordered == LOGIC_CALLEE
                          || (vtxp->m_ordered == VIRT_IFACE && refp->access().isReadOnly()
                              && VN_IS(refp->varScopep()->scopep()->modp(), Iface));
                    if (!ordered) addUpdate(refp->varScopep());
                }
            });
            vtxp->m_mayAccessUpdates = !vtxp->m_updates.empty() || !vtxp->m_members.empty();
        }
    }
    // Set 'm_mayAccessUpdates' of the functions that may call one with it set
    void propagateToCallers() {
        std::vector<const V3GraphVertex*> stack;
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            if (vtx.as<FuncVertex>()->m_mayAccessUpdates) stack.push_back(&vtx);
        }
        while (!stack.empty()) {
            const V3GraphVertex* const vtxp = stack.back();
            stack.pop_back();
            for (const V3GraphEdge& edge : vtxp->inEdges()) {
                FuncVertex* const callerp = edge.fromp()->as<FuncVertex>();
                if (callerp->m_mayAccessUpdates) continue;
                callerp->m_mayAccessUpdates = true;
                stack.push_back(callerp);
            }
        }
    }

    // Find the updated variables the functions logic calls may access. All those of functions
    // connected by calls make one set, so the size of the sets is linear in the accesses. That a
    // set also has variables the called functions do not access only costs parallelism.
    void findUpdateAccesses() {
        propagateToCallers();
        m_graph.weaklyConnected([](const V3GraphEdge* edgep) {
            return edgep->fromp()->as<FuncVertex>()->m_mayAccessUpdates
                   && edgep->top()->as<FuncVertex>()->m_mayAccessUpdates;
        });
        std::unordered_map<uint32_t, std::shared_ptr<VarScopes>> sets;  // By color
        std::set<std::pair<uint32_t, const AstVarScope*>> seen;
        std::set<std::pair<uint32_t, const AstVar*>> seenMembers;
        for (const V3GraphVertex& vtx : m_graph.vertices()) {
            const auto add = [&](AstVarScope* vscp) {
                if (!seen.emplace(vtx.color(), vscp).second) return;
                std::shared_ptr<VarScopes>& setr = sets[vtx.color()];
                if (!setr) setr = std::make_shared<VarScopes>();
                setr->push_back(vscp);
            };
            for (AstVarScope* const vscp : vtx.as<FuncVertex>()->m_updates) add(vscp);
            for (const AstVar* const varp : vtx.as<FuncVertex>()->m_members) {
                if (!seenMembers.emplace(vtx.color(), varp).second) continue;
                for (AstVarScope* const vscp : *memberSet(varp)) add(vscp);
            }
        }
        for (const std::vector<Caller>* const callersp : {&m_clocked, &m_comb}) {
            for (const Caller& caller : *callersp) {
                std::unordered_set<uint32_t> seenColors;
                for (const FuncVertex* const vtxp : caller.m_calleeps) {
                    if (!vtxp->m_mayAccessUpdates || !seenColors.insert(vtxp->color()).second) {
                        continue;
                    }
                    caller.m_processp->m_indirectAccesses.push_back(sets.at(vtxp->color()));
                }
            }
        }
        V3Stats::addStat("Scheduling, sets of updated variables functions access", sets.size());
        V3Stats::addStat("Scheduling, updated variables in those sets", seen.size());
    }

public:
    // CONSTRUCTORS
    CalleeAccessFinder(AstNetlist* netlistp, LogicClasses& logicClasses)
        : m_logicClasses{logicClasses} {
        markVariables(netlistp);
        for (ProcessList* const listp :
             {&m_logicClasses.m_comb, &m_logicClasses.m_hybrid, &m_logicClasses.m_changed,
              &m_logicClasses.m_clocked, &m_logicClasses.m_observed, &m_logicClasses.m_reactive}) {
            for (Process& process : *listp) findCalls(process);
        }
        buildGraph();
        findUpdateAccesses();
    }
};

}  // namespace

void findCalleeAccesses(AstNetlist* netlistp, LogicClasses& logicClasses) {
    CalleeAccessFinder{netlistp, logicClasses};
}

namespace {

// The largest value an expression of a select position can have, or -1 if not known to be small
int64_t maxPositionOf(const AstNodeExpr* nodep) {
    constexpr int64_t LIMIT = std::numeric_limits<int32_t>::max();
    if (const AstConst* const constp = VN_CAST(nodep, Const)) {
        if (constp->isWide() || constp->num().isFourState()) return -1;
        const uint64_t value = constp->toUQuad();
        return value <= static_cast<uint64_t>(LIMIT) ? static_cast<int64_t>(value) : -1;
    }
    if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
        return maxPositionOf(extendp->lhsp());
    }
    if (const AstAdd* const addp = VN_CAST(nodep, Add)) {
        const int64_t lhs = maxPositionOf(addp->lhsp());
        const int64_t rhs = maxPositionOf(addp->rhsp());
        if (lhs < 0 || rhs < 0 || lhs + rhs > LIMIT) return -1;
        // The sum must not wrap around in the width of the addition
        if (nodep->width() < 31 && lhs + rhs >= (int64_t{1} << nodep->width())) return -1;
        return lhs + rhs;
    }
    if (nodep->width() < 31) return (int64_t{1} << nodep->width()) - 1;
    return -1;
}

// The smallest value an expression of a select position can have, with a known largest value
int64_t minPositionOf(const AstNodeExpr* nodep) {
    if (const AstConst* const constp = VN_CAST(nodep, Const)) return maxPositionOf(constp);
    if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
        return minPositionOf(extendp->lhsp());
    }
    if (const AstAdd* const addp = VN_CAST(nodep, Add)) {
        return minPositionOf(addp->lhsp()) + minPositionOf(addp->rhsp());
    }
    return 0;
}

// The number of bits of a value of the data type, with those of the elements of an unpacked
// array in order, or 0 if it is of another, unpacked type
int flatWidthOf(const AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefp();
    if (const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType)) {
        const int64_t width = int64_t{flatWidthOf(arrayp->subDTypep())} * arrayp->elementsConst();
        return width <= std::numeric_limits<int32_t>::max() ? static_cast<int>(width) : 0;
    }
    return dtypep->isIntegralOrPacked() ? dtypep->width() : 0;
}

// Call 'f' on each part of bits [lo, hi) of a value of the data type (see flatWidthOf), with
// the indices of the elements of unpacked arrays holding it, and its data type and bits: a
// whole value, or bits of a packed value
void foreachBitsPart(
    const AstNodeDType* dtypep, int lo, int hi, std::vector<int>& indices,
    const std::function<void(const std::vector<int>&, const AstNodeDType*, int, int)>& f) {
    dtypep = dtypep->skipRefp();
    const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
    const int elemWidth = arrayp ? flatWidthOf(arrayp->subDTypep()) : 0;
    if (elemWidth && (lo != 0 || hi != flatWidthOf(dtypep))) {
        for (int index = lo / elemWidth; index * elemWidth < hi; ++index) {
            const int elemLo = index * elemWidth;
            indices.push_back(index);
            foreachBitsPart(arrayp->subDTypep(), std::max(lo, elemLo) - elemLo,
                            std::min(hi, elemLo + elemWidth) - elemLo, indices, f);
            indices.pop_back();
        }
        return;
    }
    f(indices, dtypep, lo, hi);
}

// The number of parts foreachBitsPart calls its function on, counted up to just over 'limit'
size_t countBitsParts(const AstNodeDType* dtypep, int lo, int hi, size_t limit) {
    dtypep = dtypep->skipRefp();
    const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
    const int elemWidth = arrayp ? flatWidthOf(arrayp->subDTypep()) : 0;
    if (!elemWidth || (lo == 0 && hi == flatWidthOf(dtypep))) return 1;
    size_t count = 0;
    for (int index = lo / elemWidth; index * elemWidth < hi && count <= limit; ++index) {
        const int elemLo = index * elemWidth;
        count += countBitsParts(arrayp->subDTypep(), std::max(lo, elemLo) - elemLo,
                                std::min(hi, elemLo + elemWidth) - elemLo, limit - count);
    }
    return count;
}

}  // namespace

BitRange accessedBits(const AstVarRef* refp, bool* exactp) {
    if (exactp) *exactp = true;
    const AstNodeDType* dtypep = refp->varScopep()->dtypep()->skipRefp();
    const int width = flatWidthOf(dtypep);
    if (!width) {
        // A value without a flat bit layout, such as an unpacked structure: the grains of it (see
        // AstNodeDType::grains()) that constant selects of elements and members of it access
        const uint64_t grains = dtypep->grains();
        // One grain other than an aggregate, such as a dynamic array: any access is of it whole
        if (grains == 1 && !VN_IS(dtypep, StructDType) && !VN_IS(dtypep, UnpackArrayDType)) {
            return {0, 1};
        }
        if (grains > static_cast<uint64_t>(std::numeric_limits<int>::max())) {
            if (exactp) *exactp = false;
            return {0, 1};  // As a whole
        }
        uint64_t lo = 0;
        uint64_t hi = grains;
        const auto select = [&](uint64_t offset, uint64_t count) {
            lo = std::min(lo + offset, hi);
            hi = std::min(lo + count, hi);
        };
        const AstNode* fromp = refp;
        while (true) {
            const AstNode* const backp = fromp->backp();
            if (const AstArraySel* const selp = VN_CAST(backp, ArraySel)) {
                const AstConst* const idxp = VN_CAST(selp->bitp(), Const);
                if (selp->fromp() != fromp || !idxp || !idxp->num().fitsInUInt()
                    || !VN_IS(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType)) {
                    break;
                }
                const uint64_t elemGrains = selp->dtypep()->grains();
                select(idxp->num().toUInt() * elemGrains, elemGrains);
            } else if (const AstStructSel* const selp = VN_CAST(backp, StructSel)) {
                const AstMemberDType* const memberp = selp->memberp();
                if (selp->fromp() != fromp || !VN_IS(memberp->parentp(), StructDType)) break;
                select(memberp->firstGrain(), memberp->grains());
            } else {
                break;
            }
            fromp = backp;
        }
        // All of what is selected only if assigned as a whole, not at an unknown position,
        // through a further select or method, or as an argument
        if (exactp) {
            const AstNodeAssign* const assignp = VN_CAST(fromp->backp(), NodeAssign);
            *exactp = lo < hi && assignp && assignp->lhsp() == fromp;
        }
        if (lo >= hi) return {0, static_cast<int>(grains)};  // Out of range: anywhere
        return {static_cast<int>(lo), static_cast<int>(hi)};
    }
    int64_t lo = 0;
    int64_t hi = width;
    const AstNode* fromp = refp;
    // Elements of unpacked arrays: each index selects an element of 'elemWidth' bits
    while (const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType)) {
        const AstArraySel* const aselp = VN_CAST(fromp->backp(), ArraySel);
        if (!aselp || aselp->fromp() != fromp) {
            // A slice selects some of the elements
            if (exactp && VN_IS(fromp->backp(), SliceSel)) *exactp = false;
            return {lo, hi};
        }
        if (exactp) *exactp = false;
        const int64_t maxIndex = maxPositionOf(aselp->bitp());
        const int64_t minIndex = minPositionOf(aselp->bitp());
        const int64_t elemWidth = flatWidthOf(arrayp->subDTypep());
        if (maxIndex < 0 || minIndex >= arrayp->elementsConst()) return {lo, hi};
        hi = lo + std::min<int64_t>(maxIndex + 1, arrayp->elementsConst()) * elemWidth;
        lo += minIndex * elemWidth;
        if (minIndex != maxIndex) return {lo, hi};
        if (exactp) *exactp = true;
        dtypep = arrayp->subDTypep()->skipRefp();
        fromp = aselp;
    }
    // Zero extensions of the value keep the positions of its bits
    while (const AstExtend* const extendp = VN_CAST(fromp->backp(), Extend)) {
        if (extendp->lhsp() != fromp) break;
        fromp = extendp;
    }
    const AstSel* const selp = VN_CAST(fromp->backp(), Sel);
    if (!selp || selp->fromp() != fromp) return {lo, hi};
    // Positions not known to be small may be anywhere in the value
    const int64_t valueWidth = hi - lo;
    const int64_t maxLsb = maxPositionOf(selp->lsbp());
    const int64_t minLsb = maxLsb < 0 ? 0 : minPositionOf(selp->lsbp());
    const int64_t selLo = std::min<int64_t>(std::max<int64_t>(minLsb, 0), valueWidth);
    const int64_t selHi
        = maxLsb < 0 ? valueWidth : std::min<int64_t>(maxLsb + selp->widthConst(), valueWidth);
    if (selLo >= selHi) {
        if (exactp) *exactp = false;
        return {lo, hi};
    }
    if (exactp) *exactp = *exactp && maxLsb >= 0 && minLsb == maxLsb;
    return {static_cast<int>(lo + selLo), static_cast<int>(lo + selHi)};
}

bool writeCoversReads(const AstVarRef* refp, bool exact) {
    return exact || flatWidthOf(refp->varScopep()->dtypep());
}

size_t bitsSenItemCount(const AstVarScope* vscp, const std::vector<BitRange>& ranges,
                        size_t limit) {
    size_t count = 0;
    for (const BitRange& bits : ranges) {
        if (count > limit) break;
        count += countBitsParts(vscp->dtypep(), bits.first, bits.second, limit - count);
    }
    return count;
}

const AstVar* VirtIfaceSetVars::assigned(const AstNode* nodep) {
    if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
        if (refp->access().isWriteOrRW() && !selectsVirtIface(refp)) return refp->varp();
    } else if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
        if (refp->access().isWriteOrRW() && !selectsVirtIface(refp)) return refp->varp();
    }
    return nullptr;
}

void VirtIfaceSetVars::add(const AstNode* nodep) {
    if (const AstVar* const varp = assigned(nodep)) {
        ++m_counts[varp];
    } else if (const AstNodeProcedure* const procp = VN_CAST(nodep, NodeProcedure)) {
        if (VN_IS(procp, InitialStatic) || (VN_IS(procp, Initial) && !procp->isSuspendable())) {
            m_firstps.push_back(procp);
        }
    }
}

void VirtIfaceSetVars::finish() {
    // Not when initialized, or at time zero, before any combinational logic runs
    for (const AstNodeProcedure* const procp : m_firstps) {
        procp->foreach([&](const AstNodeExpr* nodep) {
            const AstVar* const varp = assigned(nodep);
            if (varp && !--m_counts[varp]) m_counts.erase(varp);
        });
    }
    m_firstps.clear();
}

std::vector<AstNodeExpr*> assignedThrough(AstNodeProcedure* procp,
                                          const VirtIfaceSetVars& setVars) {
    std::vector<AstNodeExpr*> resultps;
    if (setVars.empty()) return resultps;
    std::unordered_set<VNRef<AstNode>> added;
    procp->foreach([&](const AstMemberRef* refp) {
        if (!refp->access().isWriteOrRW() || !VirtIfaceReads::isVirtIfaceRead(refp)) return;
        bool isSet = false;
        const bool known = refp->fromp()->forall([&](const AstNodeExpr* nodep) {
            if (const AstVarRef* const varrefp = VN_CAST(nodep, VarRef)) {
                isSet |= setVars.isSet(varrefp->varp());
                return !varrefp->varp()->isFuncLocal();
            } else if (const AstMemberRef* const memberp = VN_CAST(nodep, MemberRef)) {
                isSet |= setVars.isSet(memberp->varp());
                return true;
            }
            return VN_IS(nodep, ArraySel) || VN_IS(nodep, StructSel) || VN_IS(nodep, Const);
        });
        if (!known || !isSet) return;
        AstNodeExpr* const newp = refp->fromp()->cloneTree(false);
        newp->foreach([](AstMemberRef* np) {
            np->access(VAccess::READ);
            np->inFTask(false);
        });
        newp->foreach([](AstVarRef* np) { np->access(VAccess::READ); });
        if (added.emplace(*newp).second) {
            resultps.push_back(newp);
        } else {
            VL_DO_DANGLING(newp->deleteTree(), newp);
        }
    });
    return resultps;
}

AstSenTree* changeSenTree(SenTreeFinder& finder, AstNodeProcedure* procp,
                          const std::unordered_set<const AstVarScope*>& vscps,
                          const ReadRangesList& triggers, VEdgeType edge,
                          const std::vector<AstNodeExpr*>& exprps) {
    FileLine* const flp = procp->fileline();
    AstSenItem* senItemsp = nullptr;
    std::unordered_set<const AstVarScope*> added;
    foreachLogicAccess(procp, [&](AstVarScope* vscp, VAccess) {
        if (!vscps.count(vscp) || !added.emplace(vscp).second) return;
        AstVarRef* const newRefp = new AstVarRef{flp, vscp, VAccess::READ};
        senItemsp = AstNode::addNext(senItemsp, new AstSenItem{flp, edge, newRefp});
    });
    std::vector<int> indices;
    for (const auto& pair : triggers) {
        AstVarScope* const vscp = pair.first;
        for (const BitRange& bits : pair.second) {
            foreachBitsPart(vscp->dtypep(), bits.first, bits.second, indices,
                            [&](const std::vector<int>& elemIndices, const AstNodeDType* dtypep,
                                int lo, int hi) {
                                AstNodeExpr* exprp = new AstVarRef{flp, vscp, VAccess::READ};
                                for (const int index : elemIndices) {
                                    exprp = new AstArraySel{flp, exprp, index};
                                }
                                if (lo != 0 || hi != flatWidthOf(dtypep)) {
                                    exprp = new AstSel{flp, exprp, lo, hi - lo};
                                }
                                senItemsp = AstNode::addNext(senItemsp,
                                                             new AstSenItem{flp, edge, exprp});
                            });
        }
    }
    for (AstNodeExpr* const exprp : exprps) {
        senItemsp = AstNode::addNext(senItemsp, new AstSenItem{flp, edge, exprp});
    }
    AstSenTree* const senTreep = new AstSenTree{flp, senItemsp};
    AstSenTree* const resultp = finder.getSenTree(senTreep);
    // SenTreeFinder::getSenTree clones, so clean up
    VL_DO_DANGLING(senTreep->deleteTree(), senTreep);
    return resultp;
}

SoleWriterMap computeSoleWriters(AstNetlist* netlistp) {
    // As foreachLogicAccess, but walking the body of each called function once, rather than once
    // per process calling it: a function reached from more than one process, or from code other
    // than logic, makes what it writes written by more than one process. Writes in a static
    // class method, and in what it calls, are not counted (see SchedLogicAccessVisitor).
    struct FuncInfo final {
        std::vector<const AstVarScope*> writes;  // Written by its own body
        std::vector<AstCFunc*> calleeps;  // Logic callees its own body calls
        const AstNode* reacherp = nullptr;  // The first process reaching it
        bool many = false;  // Also reached from another process, or from other code
        bool scanned = false;
    };
    // The sole writer is only asked for of a variable a user's always_comb both writes and reads
    // (see computeImplicitSensitivities), so only those are tracked, and with none, nothing is
    std::unordered_set<const AstVarScope*> tracked;
    size_t searchSteps = 0;  // Nodes examined to find the logic, for complexity
    foreachScope(netlistp, [&](AstScope* scopep) {
        for (AstNode* const blockp : scopep->blockspList()) {
            ++searchSteps;
            AstActive* const activep = VN_CAST(blockp, Active);
            if (!activep) continue;
            for (AstNodeProcedure* const procp : activep->procspList()) {
                ++searchSteps;
                AstAlways* const alwaysp = VN_CAST(procp, Always);
                if (!alwaysp || !alwaysp->userComb()) continue;
                std::unordered_set<const AstVarScope*> reads;
                std::vector<const AstVarScope*> writes;
                foreachLogicAccess(alwaysp, [&](const AstVarScope* vscp, VAccess access) {
                    if (access.isReadOrRW()) reads.emplace(vscp);
                    if (access.isWriteOrRW()) writes.push_back(vscp);
                });
                for (const AstVarScope* const vscp : writes) {
                    if (reads.count(vscp)) tracked.emplace(vscp);
                }
            }
        }
    });
    if (tracked.empty()) {
        V3Stats::addStatSum("Scheduling, logic search steps", searchSteps);
        return {};
    }
    std::unordered_map<const AstCFunc*, FuncInfo> funcInfos;
    // The tracked writes and the calls to logic callees of the body 'nodep', not those under the
    // calls
    const auto scan
        = [&tracked](const AstNode* nodep, bool inCallee, std::vector<const AstVarScope*>& writesr,
                     std::vector<AstCFunc*>& calleepsr) {
              nodep->foreach([&](const AstNode* np) {
                  if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                      if (inCallee && refp->varp()->isFuncLocal()) return;
                      if (refp->access().isWriteOrRW() && tracked.count(refp->varScopep())) {
                          writesr.push_back(refp->varScopep());
                      }
                  } else if (const AstCCall* const callp = VN_CAST(np, CCall)) {
                      if (isLogicCallee(callp->funcp())) calleepsr.push_back(callp->funcp());
                  }
              });
          };
    const auto infoOf = [&](AstCFunc* funcp) -> FuncInfo& {
        FuncInfo& info = funcInfos[funcp];
        if (!info.scanned) {
            info.scanned = true;
            if (!VN_IS(funcp->scopep()->modp(), ClassPackage)) {
                scan(funcp, true, info.writes, info.calleeps);
            }
        }
        return info;
    };
    // Mark the functions 'reacherp' reaches through 'calleeps'. One already reached from two
    // reachers has had what it calls marked so too, so is not walked again.
    std::vector<AstCFunc*> stack;
    const auto reach
        = [&](const AstNode* reacherp, const std::vector<AstCFunc*>& calleeps, bool other) {
              stack.assign(calleeps.begin(), calleeps.end());
              while (!stack.empty()) {
                  AstCFunc* const funcp = stack.back();
                  stack.pop_back();
                  FuncInfo& info = infoOf(funcp);
                  if (info.many || info.reacherp == reacherp) continue;
                  if (other || info.reacherp) {
                      info.many = true;
                  } else {
                      info.reacherp = reacherp;
                  }
                  stack.insert(stack.end(), info.calleeps.begin(), info.calleeps.end());
              }
          };
    SoleWriterMap soleWriters;
    const auto noteWrite = [&](const AstVarScope* vscp, const AstNodeProcedure* procp) {
        const auto it = soleWriters.find(vscp);
        if (it == soleWriters.end()) {
            soleWriters.emplace(vscp, procp);
        } else if (it->second != procp) {
            it->second = nullptr;
        }
    };
    std::vector<const AstVarScope*> writes;
    std::vector<AstCFunc*> calleeps;
    foreachScope(netlistp, [&](AstScope* scopep) {
        for (AstNode* const blockp : scopep->blockspList()) {
            ++searchSteps;
            if (const AstActive* const activep = VN_CAST(blockp, Active)) {
                // Static initializers run before any process, so do not count as writers
                if (activep->sentreep()->hasStatic()) continue;
                for (const AstNodeProcedure* const procp : activep->procspList()) {
                    writes.clear();
                    calleeps.clear();
                    scan(procp, false, writes, calleeps);
                    for (const AstVarScope* const vscp : writes) noteWrite(vscp, procp);
                    reach(procp, calleeps, false);
                }
            } else if (AstCFunc* const funcp = VN_CAST(blockp, CFunc)) {
                // Writes in functions called other than as logic, and outside the model, are
                // other writers
                if (isLogicCallee(funcp)) continue;  // Of the processes calling it
                writes.clear();
                calleeps.clear();
                scan(funcp, false, writes, calleeps);
                for (const AstVarScope* const vscp : writes) soleWriters[vscp] = nullptr;
                reach(funcp, calleeps, true);
            }
        }
    });
    for (const auto& pair : funcInfos) {
        const FuncInfo& info = pair.second;
        if (!info.reacherp && !info.many) continue;
        for (const AstVarScope* const vscp : info.writes) {
            if (info.many) {
                soleWriters[vscp] = nullptr;
            } else {
                noteWrite(vscp, VN_AS(info.reacherp, NodeProcedure));
            }
        }
    }
    for (auto& pair : soleWriters) {
        const AstVar* const varp = pair.first->varp();
        if (varp->isForceable() || varp->isSigPublic() || varp->isWrittenByDpi()
            || varp->isInout()) {
            pair.second = nullptr;
        }
    }
    V3Stats::addStatSum("Scheduling, logic search steps", searchSteps);
    return soleWriters;
}

//============================================================================
// Find variables that combinational logic only reads where it has written them

// Runs through the statements in order of execution, evaluating what depends only on constants,
// such as the variables of loops, and collects the elements of the variables written so far. So
// it can tell that a loop filling an array from elements filled before does not depend on what
// the array held, though the read may come first in the source. If this depends on other values,
// all variables stay possibly read before written.
class SchedReadFirstVisitor final : public VNVisitorConst {
    // TYPES
    using Grains = VIntervalSet<uint64_t>;
    using ValueMap = std::unordered_map<const AstVarScope*, V3Number>;
    using GrainsMap = std::unordered_map<const AstVarScope*, Grains>;

    // CONSTANTS
    // Statements and expressions outside loops to visit, for each node of the process
    static constexpr size_t MAX_STEPS_PER_NODE = 100;
    // Same in loops, besides the part of the steps left for all processes that one may use, so one
    // with a very long loop leaves enough for others
    static constexpr size_t MAX_LOOP_STEPS_PER_NODE = 50;
    static constexpr size_t LOOP_STEPS_DIVISOR = 4;

    // STATE
    std::unordered_set<const AstVarScope*>& m_varps;  // Variables not read before written so far
    std::unordered_set<const AstNode*> m_relevant;  // Nodes reading those, writing, or with calls
    GrainsMap m_written;  // Of the variables above, the grains written for sure
    GrainsMap m_mayWrite;  // Same, all grains that may be written
    GrainsMap& m_openReads;  // Same, the grains read before surely written
    ValueMap m_values;  // Variables with a known value
    const AstNode* m_leavingp = nullptr;  // Block or loop being left, so skip statements until it
    const AstLoop* m_anyIterp = nullptr;  // Loop whose body is run through for any iteration
    bool m_newWritten = false;  // Whether variables above were written where not written before
    bool m_inLoop = false;  // Under a loop
    size_t m_steps = 0;  // Statements and expressions left to visit outside loops
    size_t m_loopSteps = 0;  // Same in loops
    bool m_outOfSteps = false;  // Gave up for lack of these

    // METHODS
    void giveUp() { m_varps.clear(); }
    void countStep() {
        size_t& stepsr = m_inLoop ? m_loopSteps : m_steps;
        if (stepsr) {
            --stepsr;
        } else {
            m_outOfSteps = true;
            giveUp();
        }
    }
    bool skip() {
        countStep();
        return m_leavingp || m_varps.empty();
    }
    // Evaluate an expression, return if its value is known
    bool evaluate(AstNodeExpr* exprp, V3Number& result) {
        countStep();
        if (m_varps.empty()) return false;
        if (const AstConst* const constp = VN_CAST(exprp, Const)) {
            result = constp->num();
            return !result.isAnyXZ();
        }
        if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            const auto it = m_values.find(refp->varScopep());
            if (it == m_values.end()) return false;
            result = it->second;
            return true;
        }
        if (!exprp->dtypep()->skipRefp()->isIntegralOrPacked()) return false;
        if (!exprp->isPredictOptimizable()) return false;
        result = V3Number{exprp, exprp->width()};
        if (AstNodeUniop* const uniopp = VN_CAST(exprp, NodeUniop)) {
            V3Number lhs{exprp};
            if (!evaluate(uniopp->lhsp(), lhs)) return false;
            uniopp->numberOperate(result, lhs);
        } else if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            V3Number cond{exprp};
            if (!evaluate(condp->condp(), cond)) return false;
            return evaluate(cond.isNeqZero() ? condp->thenp() : condp->elsep(), result);
        } else if (AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop)) {
            V3Number lhs{exprp};
            V3Number rhs{exprp};
            if (!evaluate(biopp->lhsp(), lhs) || !evaluate(biopp->rhsp(), rhs)) return false;
            biopp->numberOperate(result, lhs, rhs);
        } else {
            return false;
        }
        return !result.isAnyXZ();
    }
    // Same, and visit the expression if not known. Otherwise it only reads what was written
    // before.
    bool evaluateOrVisit(AstNodeExpr* exprp, V3Number& result) {
        if (evaluate(exprp, result)) return true;
        visitExpr(exprp);
        return false;
    }
    void visitOperands(AstNode* nodep) {
        for (AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* np = childp; np; np = np->nextp()) {
                if (m_relevant.count(np)) iterateConst(np);
            }
        }
    }
    void visitExpr(AstNodeExpr* exprp) {
        if (m_relevant.count(exprp)) iterateConst(exprp);
    }
    // The variable and the grains an expression selects, nullptr if no select of a variable.
    // Sets 'exactr' to if they are known to be all of those selected. Visits the indices.
    const AstVarRef* selected(AstNodeExpr* exprp, Grains& grains, bool& exactr) {
        uint64_t lo = 0;
        uint64_t hi = std::numeric_limits<uint64_t>::max();
        exactr = true;
        // Given the 'width' grains at 'offset' are selected, or at an unknown one
        const auto select = [&](AstNodeExpr* indexp, uint64_t scale, uint64_t width) {
            V3Number index{exprp};
            const bool known = evaluateOrVisit(indexp, index);
            if (exactr && known && index.fitsInUInt()) {
                const uint64_t offset = index.toUInt() * scale;
                lo = offset + std::min(lo, width);
                hi = offset + std::min(hi, width);
            } else {
                exactr = false;
                lo = 0;
                hi = std::numeric_limits<uint64_t>::max();
            }
        };
        while (true) {
            if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                const uint64_t size = refp->varScopep()->dtypep()->grains();
                grains = Grains{std::min(lo, size), std::min(hi, size)};
                return refp;
            } else if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                select(selp->lsbp(), 1, selp->widthConst());
                exprp = selp->fromp();
            } else if (AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
                const uint64_t size = selp->dtypep()->grains();
                select(selp->bitp(), size, size);
                exprp = selp->fromp();
            } else if (AstCond* const condp = VN_CAST(exprp, Cond)) {
                // As V3Unknown guards a select
                V3Number cond{exprp};
                if (!evaluate(condp->condp(), cond)) return nullptr;
                exprp = cond.isNeqZero() ? condp->thenp() : condp->elsep();
            } else if (AstExtend* const extendp = VN_CAST(exprp, Extend)) {
                // The bits above are zero
                const uint64_t width = extendp->lhsp()->width();
                lo = std::min(lo, width);
                hi = std::min(hi, width);
                exprp = extendp->lhsp();
            } else if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
                // Only of the operand selected, if all of the selection is of one
                const uint64_t rhsWidth = concatp->rhsp()->width();
                if (hi <= rhsWidth) {
                    exprp = concatp->rhsp();
                } else if (lo >= rhsWidth && hi != std::numeric_limits<uint64_t>::max()) {
                    lo -= rhsWidth;
                    hi -= rhsWidth;
                    exprp = concatp->lhsp();
                } else {
                    return nullptr;
                }
            } else {
                return nullptr;
            }
        }
    }
    void readOf(AstNodeExpr* nodep) {
        if (skip()) return;
        Grains grains;
        bool exact;
        const AstVarRef* const refp = selected(nodep, grains, exact);
        if (!refp) {
            visitOperands(nodep);
            return;
        }
        if (refp->access().isWriteOrRW()) return giveUp();
        if (!m_varps.count(refp->varScopep())) return;
        const Grains open = grains.minus(m_written[refp->varScopep()]);
        if (open.empty()) return;
        m_openReads[refp->varScopep()].add(open);
        checkOpenReads(refp->varScopep());
    }
    // A variable is read before written if this is so for any bit the process ever writes
    void checkOpenReads(const AstVarScope* vscp) {
        const Grains& open = m_openReads[vscp];
        if (open.minus(m_mayWrite[vscp]) == open) return;
        m_varps.erase(vscp);
    }
    // Run through the body of the loop once, for any iteration, so not knowing what the loop
    // writes. Return if this shows that no iteration reads anything before written, and that they
    // write nothing new, so there is no need to run through each. Otherwise changes nothing.
    bool anyIteration(AstLoop* nodep) {
        const std::unordered_set<const AstVarScope*> varpsBefore = m_varps;
        const GrainsMap writtenBefore = m_written;
        const GrainsMap mayWriteBefore = m_mayWrite;
        const GrainsMap openReadsBefore = m_openReads;
        const ValueMap valuesBefore = m_values;
        nodep->foreach([this](const AstVarRef* refp) {
            countStep();
            if (refp->access().isWriteOrRW()) m_values.erase(refp->varScopep());
        });
        const ValueMap valuesAfter = m_values;
        bool newWritten;
        {
            VL_RESTORER(m_anyIterp);
            VL_RESTORER(m_newWritten);
            m_anyIterp = nodep;
            m_newWritten = false;
            iterateAndNextConstNull(nodep->stmtsp());
            newWritten = m_newWritten;
        }
        const bool left = m_leavingp && m_leavingp != nodep;
        m_leavingp = nullptr;
        const bool shown = !left && !newWritten && m_varps.size() == varpsBefore.size();
        m_written = writtenBefore;
        if (!shown) {
            m_mayWrite = mayWriteBefore;
            m_openReads = openReadsBefore;
        }
        m_values = shown ? valuesAfter : valuesBefore;
        m_varps = varpsBefore;
        return shown;
    }
    // Keep only what is also in the other maps
    void intersect(const GrainsMap& written, const ValueMap& values) {
        for (auto& pair : m_written) {
            const auto it = written.find(pair.first);
            const Grains other = it == written.end() ? Grains{} : it->second;
            pair.second = pair.second.minus(pair.second.minus(other));
        }
        for (auto it = m_values.begin(); it != m_values.end();) {
            const auto otherIt = values.find(it->first);
            if (otherIt != values.end() && otherIt->second.isCaseEq(it->second)) {
                ++it;
            } else {
                it = m_values.erase(it);
            }
        }
    }

    // VISITORS - statements
    void visit(AstNodeStmt* nodep) override {
        if (skip()) return;
        // Of others with statements, or that write variables, not known what runs in which order
        const bool simple = nodep->forall([&](const AstNode* childp) {
            if (childp != nodep && VN_IS(childp, NodeStmt)) return false;
            const AstVarRef* const refp = VN_CAST(childp, VarRef);
            return !refp || refp->access().isReadOnly();
        });
        if (!simple) return giveUp();
        iterateChildrenConst(nodep);
    }
    void visit(AstAssign* nodep) override {
        if (skip()) return;
        V3Number value{nodep};
        const bool known = evaluateOrVisit(nodep->rhsp(), value);
        Grains grains;
        bool exact;
        const AstVarRef* const refp = selected(nodep->lhsp(), grains, exact);
        if (!refp) return giveUp();
        const AstVarScope* const vscp = refp->varScopep();
        m_values.erase(vscp);
        if (known && VN_IS(nodep->lhsp(), VarRef)) m_values.emplace(vscp, value);
        if (!m_varps.count(vscp)) return;
        Grains& written = m_written[vscp];
        if (exact && grains.minus(written).empty()) return;
        m_newWritten = true;
        if (exact) written.add(grains);
        m_mayWrite[vscp].add(grains);
        checkOpenReads(vscp);
    }
    void visit(AstIf* nodep) override {
        if (skip()) return;
        V3Number cond{nodep};
        if (evaluateOrVisit(nodep->condp(), cond)) {
            iterateAndNextConstNull(cond.isNeqZero() ? nodep->thensp() : nodep->elsesp());
            return;
        }
        const GrainsMap writtenBefore = m_written;
        const ValueMap valuesBefore = m_values;
        iterateAndNextConstNull(nodep->thensp());
        if (m_leavingp) return giveUp();
        const GrainsMap written = std::move(m_written);
        const ValueMap values = std::move(m_values);
        m_written = writtenBefore;
        m_values = valuesBefore;
        iterateAndNextConstNull(nodep->elsesp());
        if (m_leavingp) return giveUp();
        intersect(written, values);
    }
    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_inLoop);
        m_inLoop = true;
        if (skip() || anyIteration(nodep)) return;
        while (!skip()) iterateAndNextConstNull(nodep->stmtsp());
        if (m_leavingp == nodep) m_leavingp = nullptr;
    }
    void visit(AstLoopTest* nodep) override {
        if (skip()) return;
        V3Number cond{nodep};
        if (!evaluate(nodep->condp(), cond)) {
            if (m_anyIterp != nodep->loopp()) return giveUp();
            iterateConst(nodep->condp());
            return;
        }
        if (cond.isEqZero()) m_leavingp = nodep->loopp();
    }
    void visit(AstJumpBlock* nodep) override {
        iterateAndNextConstNull(nodep->stmtsp());
        if (m_leavingp == nodep) m_leavingp = nullptr;
    }
    void visit(AstJumpGo* nodep) override {
        if (!skip()) m_leavingp = nodep->blockp();
    }
    // VISITORS - expressions
    void visit(AstCond* nodep) override {
        if (skip()) return;
        V3Number cond{nodep};
        const bool known = evaluateOrVisit(nodep->condp(), cond);
        if (!known || cond.isNeqZero()) visitExpr(nodep->thenp());
        if (!known || cond.isEqZero()) visitExpr(nodep->elsep());
    }
    void visit(AstVarRef* nodep) override { readOf(nodep); }
    void visit(AstSel* nodep) override { readOf(nodep); }
    void visit(AstArraySel* nodep) override { readOf(nodep); }
    // These might reference variables
    void visit(AstNodeCCall* nodep) override { giveUp(); }
    void visit(AstCExprUser*) override { giveUp(); }
    void visit(AstExprStmt* nodep) override {
        if (skip()) return;
        iterateAndNextConstNull(nodep->stmtsp());
        iterateConst(nodep->resultp());
    }
    void visit(AstNode* nodep) override {
        if (!skip()) visitOperands(nodep);
    }

    // CONSTRUCTORS
    SchedReadFirstVisitor(AstNodeProcedure* procp, std::unordered_set<const AstVarScope*>& varps,
                          GrainsMap& openReads, LoopSteps& loopStepsr)
        : m_varps{varps}
        , m_openReads{openReads} {
        m_relevant.emplace(procp);
        procp->foreach([this](const AstNode* nodep) {
            m_steps += MAX_STEPS_PER_NODE;
            m_loopSteps += MAX_LOOP_STEPS_PER_NODE;
            const AstVarRef* const refp = VN_CAST(nodep, VarRef);
            if (refp ? refp->access().isReadOnly() && !m_varps.count(refp->varScopep())
                     : !VN_IS(nodep, NodeCCall) && !VN_IS(nodep, CExprUser)
                           && !VN_IS(nodep, ExprStmt)) {
                return;
            }
            // Marks also what is before those in a list, which only costs time
            while (m_relevant.emplace(nodep).second) nodep = nodep->backp();
        });
        const size_t ownSteps = m_loopSteps;
        const size_t sharedSteps = loopStepsr.m_left / LOOP_STEPS_DIVISOR;
        m_loopSteps += sharedSteps;
        iterateAndNextConstNull(procp->stmtsp());
        const size_t usedSteps = ownSteps + sharedSteps - m_loopSteps;
        if (usedSteps > ownSteps) loopStepsr.m_left -= usedSteps - ownSteps;
        if (m_outOfSteps) ++loopStepsr.m_exceeded;
    }
    ~SchedReadFirstVisitor() override = default;

public:
    // Remove from 'varps' the variables of which the process might read a bit it writes before
    // writing it. Return those of the others of which it also reads bits it never writes.
    static std::unordered_set<const AstVarScope*>
    apply(AstNodeProcedure* procp, std::unordered_set<const AstVarScope*>& varps,
          LoopSteps& loopStepsr) {
        std::unordered_set<const AstVarScope*> othersRead;
        if (varps.empty()) return othersRead;
        GrainsMap openReads;
        { SchedReadFirstVisitor{procp, varps, openReads, loopStepsr}; }
        for (const AstVarScope* const vscp : varps) {
            if (!openReads[vscp].empty()) othersRead.emplace(vscp);
        }
        return othersRead;
    }
};

int flatWidth(const AstNodeDType* dtypep) { return flatWidthOf(dtypep); }

bool selectsVirtIface(const AstNodeExpr* refp) {
    const AstNode* nodep = refp;
    while (true) {
        const AstNode* const backp = nodep->backp();
        if (const AstMemberRef* const memberp = VN_CAST(backp, MemberRef)) {
            if (memberp->fromp() != nodep) return false;
            if (VirtIfaceReads::isVirtIfaceRead(memberp)) return true;
        } else if (const AstArraySel* const selp = VN_CAST(backp, ArraySel)) {
            if (selp->fromp() != nodep) return false;
        } else if (!VN_IS(backp, StructSel)) {
            return false;
        }
        nodep = backp;
    }
}

void keepOnlyWrittenFirst(AstNodeProcedure* procp, std::unordered_set<const AstVarScope*>& varps,
                          LoopSteps& loopStepsr) {
    const std::unordered_set<const AstVarScope*> othersRead
        = SchedReadFirstVisitor::apply(procp, varps, loopStepsr);
    for (const AstVarScope* const vscp : othersRead) varps.erase(vscp);
}

std::unordered_set<const AstVarScope*>
computeImplicitSensitivities(AstNodeProcedure* procp, const SoleWriterMap& soleWriters,
                             size_t& excludedr, ReadRangesList& triggersr, LoopSteps* loopStepsp,
                             const VirtIfaceReads* vifReadsp) {
    // Dangerous assumption:
    // A variable read after the process assigned it earlier (in tree order, with a read-write
    // reference counting as an assignment) is not an implicit sensitivity, considering it
    // something like:
    //      foo = 1
    //      foo = foo + 1
    // Note this will break though:
    //      if (sometimes) foo = 1
    //      foo = foo + 1
    // TODO: Do this properly with liveness analysis (i.e.: if live, it's an implicit sensitivity)
    // The assignment covers only the bits it may write, so a read of other bits of the variable,
    // such as of another member of a packed structure written by another process, still is one.
    const AstAlways* const alwaysp = VN_CAST(procp, Always);
    const bool userComb = alwaysp && alwaysp->userComb();
    // An 'always @*' also runs once per change of what it reads (IEEE 1800-2023 9.4.2.2)
    const bool changeRun = userComb || (alwaysp && alwaysp->comboStar());
    std::unordered_set<const AstVarScope*> implicitSensitivities;
    std::unordered_map<const AstVarScope*, BitRanges> assigned;  // Bits it may assign so far
    std::unordered_map<const AstVarScope*, BitRanges> exactAssigned;  // Bits it assigns all of
    std::unordered_map<const AstVarScope*, BitRanges> covered;  // Bits covering later reads
    std::unordered_map<const AstVarScope*, BitRanges> readFirst;  // Bits read, unassigned
    std::vector<AstVarScope*> readOrder;  // Variables in 'readFirst', in order
    std::unordered_set<const AstVarScope*> readBeforeAssigned;  // Read before assigning any bit
    constexpr size_t MAX_BITS_SENSITIVITIES = 64;  // Of a variable, see below
    // "Expressions used in assertion action blocks do not contribute to the implicit sensitivity
    // list of an always_comb" (IEEE 1800-2023 9.2.2.2.1). Variables read only there:
    std::unordered_set<const AstVarScope*> actionReads;
    // Bits in 'readFirst' also read as another variable than the process writes, such as an input
    // port connected to the same net as an output port it writes
    std::unordered_map<const AstVarScope*, BitRanges> foreignReads;
    // Bits in 'readFirst' not only read to copy them to an 'inout' argument. As upstream, a
    // process reading what it writes only by that does not settle.
    std::unordered_map<const AstVarScope*, BitRanges> settlingReads;
    // As such, read after all of them were written, so only if the process may write them again
    std::unordered_map<const AstVarScope*, BitRanges> settledReads;
    // Internal variables whose writes scheduling ignores, such as the pending reports of a
    // deferred assertion, wake no combinational logic. What they hold is the process's own state
    // between runs, so an always_comb reading one is not idempotent. Not so one of a C++ type,
    // such as the cache of a DPI import reusing its results, which keeps no state of what the
    // process does.
    std::unordered_set<const AstVarScope*> internalReads;
    const size_t excludedBefore = excludedr;
    // A process with timing controls, even if only in forked processes, is not run on changes
    // (see below), so for one keep considering whole variables
    const bool precise = !procp->isSuspendable() && !procp->exists([](const AstNode* nodep) {
        return VN_IS(nodep, Fork) || VN_IS(nodep, CAwait);
    });
    const BitRange wholeBits{0, std::numeric_limits<int>::max()};
    std::unordered_set<const AstVarRef*> loopReads;  // Foreign reads in loops
    if (userComb) {
        procp->foreach([&](const AstLoop* loopp) {
            loopp->foreach([&](const AstVarRef* refp) {
                if (refp->foreignRead()) loopReads.emplace(refp);
            });
        });
    }
    const auto addForeign = [&](AstVarScope* vscp, const BitRanges& ranges) {
        if (implicitSensitivities.emplace(vscp).second) readOrder.push_back(vscp);
        for (const BitRange& range : ranges.ranges()) {
            readFirst[vscp].add(range);
            foreignReads[vscp].add(range);
        }
    };
    foreachLogicActionRef(procp, [&](const AstVarRef* refp, VAccess access, bool inAction) {
        AstVarScope* const vscp = refp->varScopep();
        // Assigning a member through a virtual interface leaves what selects that as it was
        if (access.isWriteOrRW() && selectsVirtIface(refp)) {
            if (!access.isReadOrRW()) return;
            access = VAccess::READ;
        }
        bool exact = true;
        const BitRange bits = precise ? accessedBits(refp, &exact) : wholeBits;
        if (access.isWriteOrRW() && !vscp->varp()->ignoreSchedWrite()) {
            const auto settledIt = settledReads.find(vscp);
            if (settledIt != settledReads.end()) {
                BitRanges writes;
                writes.add(bits);
                if (settledIt->second.intersects(writes)) {
                    addForeign(vscp, settledIt->second);
                    settledReads.erase(settledIt);
                }
            }
            assigned[vscp].add(bits);
            if (writeCoversReads(refp, exact)) covered[vscp].add(bits);
            if (exact) exactAssigned[vscp].add(bits);
        }
        if (userComb && access.isReadOrRW() && refp->foreignRead() && !inAction) {
            // The process is sensitive to it, unless it reads the value the process leaves it with
            BitRanges reads;
            reads.add(bits);
            if (loopReads.count(refp) || !exactAssigned[vscp].covers(bits)) {
                if (assigned[vscp].intersects(reads)) addForeign(vscp, reads);
            } else {
                settledReads[vscp].add(bits);
            }
        }
        if (access.isReadOrRW() && !covered[vscp].covers(bits)) {
            if (vscp->varp()->isInternal() && vscp->varp()->ignoreSchedWrite()
                && !VN_IS(vscp->dtypep()->skipRefp(), CDType)) {
                internalReads.emplace(vscp);
            } else if (userComb && inAction) {
                actionReads.emplace(vscp);
            } else {
                if (implicitSensitivities.emplace(vscp).second) readOrder.push_back(vscp);
                if (assigned[vscp].empty()) readBeforeAssigned.emplace(vscp);
                for (const BitRange& part : covered[vscp].uncovered(bits)) {
                    readFirst[vscp].add(part);
                    if (!refp->copyInRead()) settlingReads[vscp].add(part);
                    if (refp->foreignRead()) foreignReads[vscp].add(part);
                }
            }
        }
    });
    // Variables the process only reads after writing them are no sensitivities
    std::unordered_set<const AstVarScope*> othersRead;  // Also read bits others write
    if (loopStepsp) {
        std::unordered_set<const AstVarScope*> writtenFirst;
        for (const auto& pair : assigned) {
            if (!pair.second.empty() && implicitSensitivities.count(pair.first)) {
                writtenFirst.emplace(pair.first);
            }
        }
        othersRead = SchedReadFirstVisitor::apply(procp, writtenFirst, *loopStepsp);
        for (const AstVarScope* const vscp : othersRead) writtenFirst.erase(vscp);
        for (const AstVarScope* const vscp : writtenFirst) implicitSensitivities.erase(vscp);
        // If nothing else is left, these count as excluded, so the process still runs once, see
        // V3Sched
        if (implicitSensitivities.empty()) excludedr += writtenFirst.size();
    }
    for (const AstVarScope* const vscp : actionReads) {
        if (!implicitSensitivities.count(vscp)) ++excludedr;
    }
    excludedr += changeRun ? internalReads.size() : 0;
    std::unordered_set<const AstVarScope*> unexcluded;  // Before anything is left out
    if (changeRun) {
        unexcluded = implicitSensitivities;
        if (userComb) {
            unexcluded.insert(actionReads.begin(), actionReads.end());
            unexcluded.insert(internalReads.begin(), internalReads.end());
        }
    }
    // Whether the process may read a bit it writes, before it surely wrote it. An always_comb
    // then runs until its result settles. Of a variable without a flat layout it is only known
    // whether the process reads any of it before writing any.
    const auto settles = [&](const AstVarScope* vscp) {
        if (othersRead.count(vscp)) return false;
        // A static argument keeps its value between calls, so accumulating in it never settles
        if (vscp->varp()->isFuncStaticArg()) return false;
        if (!precise || !flatWidthOf(vscp->dtypep())) {
            return readBeforeAssigned.count(vscp) && settlingReads.count(vscp);
        }
        const auto it = settlingReads.find(vscp);
        return it != settlingReads.end()
               && it->second.intersects(assigned.at(const_cast<AstVarScope*>(vscp)));
    };
    // A user's always_comb is not sensitive to what it writes (IEEE 1800-2023 9.2.2.2.1), so does
    // not wake itself. Only the whole variables it alone writes are excluded, as another process
    // may drive other parts (IEEE 1800-2023 9.2.2.2). A task's writes count, being inlined. It is
    // sensitive to what it reads as another variable than it writes (see foreignReads). One that
    // may read what it writes before writing it settles.
    if (userComb) {
        // Changes of members read through a virtual interface only run combinational logic, not
        // logic run by changes of its other sensitivities, as one leaving variables out is. So
        // do not count those left out of which it only reads bits that nothing writes: it keeps
        // nothing in them, so what it computes does not depend on how often it runs.
        const bool readsVirtIface = vifReadsp && procp->exists([&](const AstNode* nodep) {
            if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                return refp->access().isReadOrRW() && !vifReadsp->forMemberRef(refp).empty();
            }
            if (const AstCMethodCall* const callp = VN_CAST(nodep, CMethodCall)) {
                return !vifReadsp->forMethodCall(callp->funcp()).empty();
            }
            const AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall);
            return callp && !vifReadsp->forCall(callp->funcp()).empty();
        });
        for (const auto& pair : assigned) {
            const AstVarScope* const vscp = pair.first;
            const auto it = soleWriters.find(vscp);
            if (!pair.second.empty() && it != soleWriters.end() && it->second == procp
                && !foreignReads.count(vscp) && !settles(vscp)
                && implicitSensitivities.erase(vscp)) {
                const bool keepsNothing = readsVirtIface && precise && flatWidthOf(vscp->dtypep())
                                          && !readFirst[vscp].intersects(pair.second);
                if (!keepsNothing) ++excludedr;
            }
        }
    }
    // An 'always @*' reading what it writes, a cycle reported as before, or reading nothing else
    // is left as it is
    if (!userComb && excludedr != excludedBefore
        && (implicitSensitivities.empty()
            || std::any_of(implicitSensitivities.begin(), implicitSensitivities.end(),
                           [&](const AstVarScope* vscp) {
                               const auto it = assigned.find(vscp);
                               return it != assigned.end() && !it->second.empty();
                           }))) {
        excludedr = excludedBefore;
        implicitSensitivities = std::move(unexcluded);
    }
    // A user's always_comb leaving a variable out is run only by changes of the rest (see
    // V3Sched). If a change of one of those cannot be detected, is of a variable whose writes
    // scheduling ignores, or is of a public variable, which may be written from outside the model
    // and whose readers the 'ico' region runs, leave nothing out: it then stays as before, a
    // cycle that is reported, rather than logic silently running more often than IEEE allows.
    if (excludedr != excludedBefore
        && !std::all_of(implicitSensitivities.begin(), implicitSensitivities.end(),
                        [](const AstVarScope* vscp) {
                            return SenExprBuilder::isSupportedDType(vscp->dtypep())
                                   && !vscp->varp()->ignoreSchedWrite()
                                   && !vscp->varp()->isSigPublic();
                        })) {
        excludedr = excludedBefore;
        implicitSensitivities = std::move(unexcluded);
    }
    // Reads through forced values the process computes itself do not trigger it either
    VarScopeSet forceReadEdgeIgnores;
    collectForceReadEdgeIgnores(procp, forceReadEdgeIgnores);
    for (const AstVarScope* const vscp : forceReadEdgeIgnores) implicitSensitivities.erase(vscp);
    // A variable the process also writes is a combinational cycle through the process, unless
    // the bits it reads are not ones it may write ('assigned' now has all of those): it then only
    // reads bits other processes write. Instead of being ordered after its writers, the process
    // is then run on changes of those bits. Not so for an unpacked array: processes each reading
    // elements before writing others are cheaper as the cycle they are when considering whole
    // variables, which is correct for them. A process that wrote bits of the variable before
    // reading any, so was not sensitive to it when considering whole variables, which is the
    // case this fixes, is run on changes of the bits it reads also if it may write some of them
    // at a position not known, which would otherwise newly be a cycle. It is run on changes of
    // the bits it reads other than those it writes at known positions, as it is not sensitive to
    // what it writes itself (IEEE 1800-2023 9.2.2.2.1), though it is to the bits a write at an
    // unknown position may write, unlike with the longest static prefix of IEEE, which changes
    // when it runs, not what it computes. All bits read as another variable than it writes count
    // (see foreignReads). Such processes in a cycle through bits of variables are not reported as
    // one, but fail to converge when run.
    for (AstVarScope* const vscp : readOrder) {
        const BitRanges& writtenBits = assigned[vscp];
        const BitRanges& readBits = readFirst[vscp];
        if (!precise || !implicitSensitivities.count(vscp) || writtenBits.empty()) continue;
        // One without a flat layout stays sensitive as a whole
        if (!flatWidthOf(vscp->dtypep())) continue;
        if (userComb && !foreignReads.count(vscp) && settles(vscp)) continue;
        if (readBeforeAssigned.count(vscp)
            && (writtenBits.intersects(readBits)
                || VN_IS(vscp->dtypep()->skipRefp(), UnpackArrayDType))) {
            continue;
        }
        BitRanges triggerBits = foreignReads[vscp];
        for (const BitRange& range : readBits.ranges()) {
            for (const BitRange& part : exactAssigned[vscp].uncovered(range)) {
                triggerBits.add(part);
            }
        }
        std::vector<BitRange> bits = triggerBits.ranges();
        implicitSensitivities.erase(vscp);
        if (bits.empty()) continue;
        // Too many to check one by one, as across many elements of an unpacked array: run it on
        // a change of any bit, so also again after a change it makes itself
        if (bitsSenItemCount(vscp, bits, MAX_BITS_SENSITIVITIES) > MAX_BITS_SENSITIVITIES) {
            bits = {{0, flatWidthOf(vscp->dtypep())}};
        }
        triggersr.emplace_back(vscp, std::move(bits));
    }
    return implicitSensitivities;
}

}  // namespace util

}  // namespace V3Sched
