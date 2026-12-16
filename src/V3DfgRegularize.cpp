// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Convert DfgGraph to AstModule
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
// - Ensures intermediate values (other than simple memory references or
//   constants) with multiple uses are assigned to variables
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Cfg.h"
#include "V3Dfg.h"
#include "V3DfgPasses.h"
#include "V3StaticPrefix.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Order the reads and writes in a process

class DfgRegularizeOrderVisitor final : public VNVisitorConst {
    // NODE STATE
    // AstVarScope::user3() -> uint32_t: position after its last write
    // AstVarScope::user4() -> uint32_t: position after its last write other than of an element
    // AstVarRef::user4() -> uint32_t: position of the read
    // Statements get increasing positions in execution order. A read is at the position of its
    // statement, or of its outermost enclosing loop, which can run it again after any statement
    // in the loop. A write is after the position of its statement and any statement before it.

    // STATE
    uint32_t& m_position;  // The last position given
    // Position after the last write of each element written at a constant index
    std::unordered_map<const AstVarScope*, std::unordered_map<uint32_t, uint32_t>>& m_elemWrites;
    std::vector<AstVarScope*>& m_writtenps;  // Variables written
    uint32_t m_readPosition = 0;  // Position of reads here
    bool m_inLoop = false;  // Inside an AstLoop

    // METHODS
    void write(AstVarScope* vscp) {
        if (!vscp->user3()) m_writtenps.push_back(vscp);
        vscp->user3(m_position + 1);
    }

    // VISITORS
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_readPosition);
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
        iterateChildrenConst(nodep);
    }
    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_readPosition);
        VL_RESTORER(m_inLoop);
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
        m_inLoop = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstArraySel* nodep) override {
        const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
        const AstConst* const indexp = VN_CAST(nodep->bitp(), Const);
        if (!refp || !indexp || !refp->access().isWriteOnly() || !indexp->num().fitsInUInt()) {
            iterateChildrenConst(nodep);
            return;
        }
        write(refp->varScopep());
        m_elemWrites[refp->varScopep()][indexp->toUInt()] = m_position + 1;
    }
    void visit(AstVarRef* nodep) override {
        if (nodep->access().isWriteOrRW()) {
            write(nodep->varScopep());
            nodep->varScopep()->user4(m_position + 1);
        }
        if (nodep->access().isReadOrRW()) nodep->user4(m_readPosition);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTOR
    DfgRegularizeOrderVisitor(
        AstAlways* nodep, uint32_t& position,
        std::unordered_map<const AstVarScope*, std::unordered_map<uint32_t, uint32_t>>& elemWrites,
        std::vector<AstVarScope*>& writtenps)
        : m_position{position}
        , m_elemWrites{elemWrites}
        , m_writtenps{writtenps} {
        iterateChildrenConst(nodep);
    }
};

//######################################################################
// Find whether a process or a function can keep state from one run to the next other than in
// the variables the process writes, e.g. by a $random, a call of a DPI import that is not pure,
// or reading what a function reads outside it, or what is read through a class object, if that
// can be written while the simulation runs (see DataflowRunWritesVisitor), as the scheduler does
// not run the process again when it changes. The functions called are found, not visited.

class DfgRegularizeStateVisitor final : public VNVisitorConst {
    // STATE
    const bool m_inFunc;  // Visiting a function, not a process
    bool m_impure = false;  // Some node visited is impure
    bool m_keepsState = false;  // Some node visited keeps state
    std::vector<const AstCFunc*> m_calleeps;  // Functions called

    // METHODS
    // Visit the children of the node, return whether one of them is impure
    bool iterateChildrenImpure(AstNode* nodep) {
        VL_RESTORER(m_impure);
        m_impure = false;
        iterateChildrenConst(nodep);
        return m_impure;
    }

    // VISITORS
    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        // A pure DPI import keeps no state
        if (nodep->isPure()) return;
        m_impure = true;
        // A DPI import that is not pure is called by a wrapper whose C code keeps state
        m_calleeps.push_back(nodep->funcp());
    }
    // The variables the process references are in its sensitivity
    void visit(AstVarRef* nodep) override {
        if (m_inFunc && !nodep->varp()->isFuncLocal()
            && DfgVertexVar::hasRunWrRefs(nodep->varp())) {
            m_keepsState = true;
        }
    }
    void visit(AstMemberRef* nodep) override {
        if (DfgVertexVar::hasRunWrRefs(nodep->varp())) m_keepsState = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        // A method of a variable whose writes do not count, e.g. queueing a deferred report
        if (const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef)) {
            if (refp->varp()->ignoreSchedWrite()) {
                iterateChildrenConst(nodep);
                m_impure = true;
                return;
            }
        }
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstNode* nodep) override {
        if (m_keepsState) return;
        const bool impureChild = iterateChildrenImpure(nodep);
        if (nodep->isPure()) return;
        m_impure = true;
        // Output, e.g. of an assertion, keeps no state
        if (VN_IS(nodep, Display) || VN_IS(nodep, SFormatF) || VN_IS(nodep, Stop)) return;
        // Nor does an operation impure only as an operand is. Those impure otherwise, e.g. as
        // they write a seed or create a container element, write a variable, seen as such.
        if (impureChild
            && (VN_IS(nodep, NodeUniop) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop)
                || VN_IS(nodep, JumpBlock) || VN_IS(nodep, StmtExpr))) {
            return;
        }
        m_keepsState = true;
    }

public:
    // CONSTRUCTOR
    DfgRegularizeStateVisitor(AstNode* stmtsp, bool inFunc)
        : m_inFunc{inFunc} {
        iterateAndNextConstNull(stmtsp);
    }
    bool keepsState() const { return m_keepsState; }
    const std::vector<const AstCFunc*>& calleeps() const { return m_calleeps; }
};

class DfgRegularize final {
    // STATE
    DfgGraph& m_dfg;  // The graph being processed
    V3DfgRegularizeContext& m_ctx;  // The optimization context for stats
    VNDeleter m_deleter;  // Deletes replacement nodes at the end
    // The functions, and the names of the virtual methods, that keep state, including by a
    // function they call, see DfgRegularizeStateVisitor; found at first use
    std::unordered_set<const AstCFunc*> m_statefulFuncps;
    std::unordered_set<std::string> m_statefulVirtuals;
    bool m_statefulKnown = false;

    // METHODS

    // For all operation vetices, if they drive multiple variables, pick
    // a "canonical" one and uninline the logic through that variable.
    void uninlineVariables() {
        // Variable vertices, would have been inlined if equivalent,
        // so no need to process them here, they are where they must be.
        for (DfgVertex& vtx : m_dfg.opVertices()) {
            // Don't process LValue operations
            if (vtx.is<DfgVertexSplice>()) continue;
            if (vtx.is<DfgUnitArray>()) continue;

            // The prefered result variable is the canonical one if exists
            DfgVertexVar* const varp = vtx.getResultVar();
            if (!varp) continue;

            // Relink all other sinks reading this vertex to read 'varp'
            varp->srcp(nullptr);
            vtx.replaceWith(varp);
            varp->srcp(&vtx);
        }
    }

    static bool isUnused(const DfgVertex& vtx) {
        if (vtx.hasSinks()) return false;
        if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
            // There is only one Dfg when running this pass
            UASSERT_OBJ(!varp->hasDfgRefs(), varp, "Should not have refs in other DfgGraph");
            if (varp->hasModWrRefs()) return false;
            if (varp->hasExtRefs()) return false;
            if (varp->hasPrev()) return false;
        }
        return true;
    }

    // Whether 'vtx' is a branch of a condition, or a part or extension of it is, as unsafe()
    // follows them. Each of those has 'vtx' as its only non-constant operand, so this visits a
    // tree of vertices.
    static bool usedInBranch(const DfgVertex& vtx) {
        return vtx.foreachSink([&](const DfgVertex& sink) {
            if (const DfgCond* const condp = sink.cast<DfgCond>()) return condp->condp() != &vtx;
            if (sink.is<DfgSel>()) return usedInBranch(sink);
            if (const DfgConcat* const concatp = sink.cast<DfgConcat>()) {
                if (concatp->lhsp()->is<DfgConst>() || concatp->rhsp()->is<DfgConst>()) {
                    return usedInBranch(sink);
                }
            }
            return false;
        });
    }

    // Predicate to determine if a temporary should be inserted or if a variable
    // should be preserved. The given vertices are either the same, or aVtxp is
    // the sole driver of bVtx, or aVtxp is cheaper to recompute and might have
    // multiple sinks. In either case, bVtx can be used to check sinks, and aVtx
    // can be used to check the operation.
    bool needsTemporary(DfgVertex& aVtx, DfgVertex& bVtx) {
        UASSERT_OBJ(&aVtx == &bVtx || aVtx.isCheaperThanLoad() || aVtx.singleSink() == &bVtx,
                    &aVtx, "Mismatched vertices");
        UASSERT_OBJ(!aVtx.is<DfgVertexVar>(), &aVtx, "Should be an operation vertex");

        // Prev is just a variable reference
        if (aVtx.is<DfgPrev>()) return false;

        if (bVtx.hasMultipleSinks()) {
            // A temporary is computed unconditionally, so recompute a vertex unsafe to evaluate,
            // as a select at a position out of range, used in a branch of a condition
            if (aVtx.unsafe() && usedInBranch(aVtx)) return false;
            // Add a temporary if it's cheaper to store and load from memory than recompute
            if (!aVtx.isCheaperThanLoad()) return true;

            // Not adding temporary
            return false;
        }

        DfgVertex& sink = *bVtx.singleSink();

        // No need to add a temporary if the single sink is a variable already
        if (sink.is<DfgVertexVar>()) return false;

        // CReset always needs to be driving a variable
        if (aVtx.is<DfgCReset>()) return true;

        // Do not inline expressions into a loop body
        if (const DfgAstRd* const astRdp = sink.cast<DfgAstRd>()) { return astRdp->inLoop(); }

        // Make sure roots of wide concatenation trees are written to variables,
        // this enables V3FuncOpt to split them which can be a big speed gain
        // without expanding them.
        if (aVtx.is<DfgConcat>()) {
            if (sink.is<DfgConcat>()) return false;  // Not root of tree
            return VL_WORDS_I(static_cast<int>(aVtx.width())) > v3Global.opt.expandLimit();
        }

        // No need for a temporary otherwise
        return false;
    }

    void eliminateVars() {
        // Worklist based algoritm
        DfgWorklist workList{m_dfg};

        // Add all variables and all vertices with no sinks to the worklist
        m_dfg.forEachVertex([&](DfgVertex& vtx) {
            if (vtx.is<DfgVertexAst>()) return;
            if (vtx.is<DfgVertexVar>() || !vtx.hasSinks()) workList.push_front(vtx);
        });

        // Remove vertex, enqueue it's sources
        const auto removeVertex = [&](DfgVertex& vtx) {
            // Add sources of removed vertex to work list
            vtx.foreachSource([&](DfgVertex& src) {
                workList.push_front(src);
                return false;
            });
            // Delete corresponsing Ast variable at the end
            if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
                if (!varp->hasPrev()) m_ctx.m_deleteps.push_back(varp->vscp());
            }
            // Remove the unused vertex
            vtx.unlinkDelete(m_dfg);
        };

        // Process the work list
        workList.foreach([&](DfgVertex& vtx) {
            // Remove unused vertices
            if (isUnused(vtx)) {
                ++m_ctx.m_unusedRemoved;
                removeVertex(vtx);
                return;
            }

            // Consider eliminating variables
            DfgVertexVar* const varp = vtx.cast<DfgVertexVar>();
            if (!varp) return;

            // If it has no driver (in this Dfg), there is nothing further we can optimize
            DfgVertex* const srcp = varp->srcp();
            if (!srcp) return;

            // Can't eliminate if referenced external to the module - can't replace those refs
            if (varp->hasExtRefs()) return;
            // Can't eliminate if written in the module - the write needs to go somewhere, and
            // we need to observe the write in this graph if the variable has sinks
            if (varp->hasModWrRefs()) return;
            // There is only one Dfg when running this pass
            UASSERT_OBJ(!varp->hasDfgRefs(), varp, "Should not have refs in other DfgGraph");

            // Do not eliminate circular variables - need to preserve UNOPTFLAT traces
            if (varp->hasPrev()) return;

            // Do not inline if partially driven (the partial driver network can't be fed into
            // arbitrary logic. TODO: we should peeophole these away entirely)
            if (varp->defaultp()) return;
            if (srcp->is<DfgVertexSplice>()) return;
            if (srcp->is<DfgUnitArray>()) return;

            // Do not eliminate variables that are driven from a vertex that needs a temporary
            if (!srcp->is<DfgVertexVar>() && needsTemporary(*srcp, *varp)) return;

            // Inline this variable into its single sink
            ++m_ctx.m_usedVarsInlined;
            varp->replaceWith(varp->srcp());
            removeVertex(*varp);
            return;
        });
    }

    void insertTemporaries() {
        // Insert a temporary variable for all vertices that have multiple non-variable sinks

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        // Build map from fanout to list of vertices with that fanout
        std::vector<std::vector<DfgVertex*>> fanout2Vtxps;
        for (DfgVertex& vtx : m_dfg.opVertices()) {
            // LValue vertices feed into variables eventually and need no temporaries
            if (vtx.is<DfgVertexSplice>()) continue;
            if (vtx.is<DfgUnitArray>()) continue;
            // Add to map
            const uint32_t fanout = vtx.fanout();
            if (!fanout) continue;
            if (fanout >= fanout2Vtxps.size()) fanout2Vtxps.resize(2 * fanout);
            fanout2Vtxps[fanout].push_back(&vtx);
        }
        if (fanout2Vtxps.empty()) return;

        // Ensure intermediate values used multiple times are written to variables
        for (size_t fanout = fanout2Vtxps.size() - 1; fanout > 0; --fanout) {
            for (DfgVertex* const vtxp : fanout2Vtxps[fanout]) {
                if (!needsTemporary(*vtxp, *vtxp)) continue;
                // Need to create an intermediate variable
                ++m_ctx.m_temporariesIntroduced;
                FileLine* const flp = vtxp->fileline();
                AstScope* const scopep = vtxp->scopep(scopeCache);
                DfgVertexVar* const newp
                    = m_dfg.makeNewVar(flp, "Regularize", vtxp->dtype(), scopep);
                // Replace vertex with the variable, make it drive the variable
                vtxp->replaceWith(newp);
                newp->srcp(vtxp);
            }
        }
    }

    // Insert temporaries so no expression built from the graph is deeper than
    // 'MAX_DEPTH' operation vertices. Later passes recurse along expression
    // trees, so a long chain of single use operations, e.g. from
    // 'x[i] = (x[i - 1] & y[i]) | C' for tens of thousands of 'i', inlined into
    // one expression would overflow the stack.
    void limitDepth() {
        static constexpr uint32_t MAX_DEPTH = 1000;

        enum class Visit : uint8_t { NONE, STARTED, DONE };
        struct State final {
            uint32_t m_depth = 0;  // Depth of the expression computing it, in operation vertices
            bool m_afterPrev = false;  // Computed from a previous value of a variable
            Visit m_visit = Visit::NONE;  // Visiting state
        };
        DfgUserMap<State> states = m_dfg.makeUserMap<State>();

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        // Visit sources before sinks with an explicit stack, as the graph can be
        // deep. A vertex can be pushed more than once, only the first visit counts.
        // Variables are visited too, to follow previous values through them.
        std::vector<DfgVertex*> stack;
        for (DfgVertex& root : m_dfg.opVertices()) {
            stack.push_back(&root);
            while (!stack.empty()) {
                DfgVertex& vtx = *stack.back();
                State& state = states[vtx];
                if (state.m_visit == Visit::DONE) {
                    stack.pop_back();
                    continue;
                }
                if (state.m_visit == Visit::NONE) {
                    // Visit sources first
                    state.m_visit = Visit::STARTED;
                    bool pushed = false;
                    vtx.foreachSource([&](DfgVertex& src) {
                        if (src.is<DfgConst>()) return false;
                        if (states[src].m_visit != Visit::NONE) return false;
                        stack.push_back(&src);
                        pushed = true;
                        return false;
                    });
                    if (pushed) continue;
                }
                // All sources visited
                stack.pop_back();
                state.m_visit = Visit::DONE;
                uint32_t srcDepth = 0;
                state.m_afterPrev = vtx.is<DfgPrev>();
                vtx.foreachSource([&](const DfgVertex& src) {
                    if (src.is<DfgConst>()) return false;
                    const State& srcState = states[src];
                    if (srcState.m_visit != Visit::DONE) return false;
                    if (srcState.m_afterPrev) state.m_afterPrev = true;
                    // A variable starts a new expression
                    if (!src.is<DfgVertexVar>()) srcDepth = std::max(srcDepth, srcState.m_depth);
                    return false;
                });
                // Only operations add depth. LValue vertices feed into variables and
                // need no temporaries.
                if (vtx.is<DfgVertexVar>()) continue;
                if (vtx.is<DfgVertexSplice>() || vtx.is<DfgUnitArray>()) continue;
                state.m_depth = srcDepth + 1;
                if (state.m_depth < MAX_DEPTH) continue;
                // A temporary is computed unconditionally, so leave selects, which could
                // read out of range unless a condition guards them, and concatenations,
                // which could extend one, to their sinks
                if (vtx.is<DfgSel>() || vtx.is<DfgConcat>()) continue;
                if (vtx.is<DfgMux>() || vtx.is<DfgArraySel>()) continue;
                // A temporary computed from a previous value could be in a combinational
                // cycle, and then reported as circular, so leave it to its sink, as
                // circular variables are kept
                if (state.m_afterPrev) continue;
                // Only sinks that are not variables inline this vertex
                const bool inlined = vtx.foreachSink(
                    [](const DfgVertex& sink) { return !sink.is<DfgVertexVar>(); });
                if (!inlined) continue;
                // Write the vertex to a temporary, so its sinks start a new expression
                ++m_ctx.m_temporariesForDepth;
                FileLine* const flp = vtx.fileline();
                AstScope* const scopep = vtx.scopep(scopeCache);
                DfgVertexVar* const newp
                    = m_dfg.makeNewVar(flp, "Regularize", vtx.dtype(), scopep);
                vtx.replaceWith(newp);
                newp->srcp(&vtx);
            }
        }
    }

    // Whether the result of the process can depend on how many times it runs, as a variable
    // it writes is live on entry to it, or it can keep state otherwise. If so, each run counts.
    bool isRunDependent(AstAlways* procp) {
        const std::unique_ptr<CfgGraph> cfgp = CfgGraph::build(procp->stmtsp());
        if (cfgp->infiniteLoop()) return true;
        const V3StaticPrefix prefixes{procp};
        for (const auto& pair : V3Cfg::liveVarScopes(*cfgp)) {
            // Writes of these do not count
            if (pair.first->varp()->ignoreSchedWrite()) continue;
            const V3StaticPrefix::Refs& refs = prefixes.varRefs().at(pair.first);
            VIntervalSet<uint64_t> written = refs.m_mayWr;
            written.add(refs.m_mayRw);
            if (!(pair.second.minus(written) == pair.second)) return true;
        }
        const DfgRegularizeStateVisitor visitor{procp->stmtsp(), false};
        if (visitor.keepsState()) return true;
        if (visitor.calleeps().empty()) return false;
        if (!m_statefulKnown) findStatefulFuncs();
        return std::any_of(visitor.calleeps().begin(), visitor.calleeps().end(),
                           [this](const AstCFunc* funcp) { return callKeepsState(funcp); });
    }

    // Whether calling the function can keep state, any override of a virtual method included
    bool callKeepsState(const AstCFunc* funcp) const {
        return funcp->isVirtual() ? m_statefulVirtuals.count(funcp->name())
                                  : m_statefulFuncps.count(funcp);
    }

    // Find the functions that keep state: those that do by themselves, and their callers
    void findStatefulFuncs() {
        m_statefulKnown = true;
        // The callers of each function, and of a virtual method of each name
        std::unordered_map<const AstCFunc*, std::vector<const AstCFunc*>> funcCallerps;
        std::unordered_map<std::string, std::vector<const AstCFunc*>> virtualCallerps;
        std::vector<const AstCFunc*> queue;  // Functions found to keep state, to propagate
        for (const AstCFunc* const funcp : m_ctx.m_funcps) {
            const DfgRegularizeStateVisitor visitor{funcp->stmtsp(), true};
            if (visitor.keepsState()) {
                m_statefulFuncps.emplace(funcp);
                queue.push_back(funcp);
            }
            for (const AstCFunc* const calleep : visitor.calleeps()) {
                if (calleep->isVirtual()) {
                    virtualCallerps[calleep->name()].push_back(funcp);
                } else {
                    funcCallerps[calleep].push_back(funcp);
                }
            }
        }
        const auto markCallers = [&](const std::vector<const AstCFunc*>& callerps) {
            for (const AstCFunc* const callerp : callerps) {
                if (m_statefulFuncps.emplace(callerp).second) queue.push_back(callerp);
            }
        };
        while (!queue.empty()) {
            const AstCFunc* const funcp = queue.back();
            queue.pop_back();
            markCallers(funcCallerps[funcp]);
            // A call of a virtual method of its name can call it
            if (funcp->isVirtual() && m_statefulVirtuals.emplace(funcp->name()).second) {
                markCallers(virtualCallerps[funcp->name()]);
            }
        }
    }

    // A combinational process is not sensitive to the variables it writes (IEEE 1800-2023
    // 9.2.2.2.1). So it must not read an expression of such a variable in place of a variable
    // computed from it, as it could then miss a run that the change of that variable causes.
    // Read such expressions through a temporary computed outside the process.
    void insertSelfReadTemporaries() {
        // AstVarScope::user3() -> uint32_t: position after its last write
        // AstVarScope::user4() -> uint32_t: position after its last write other than of an element
        // AstVarRef::user4() -> uint32_t: position of the read
        const VNUser3InUse user3InUse;
        const VNUser4InUse user4InUse;

        // Group the references by the combinational process containing them
        std::vector<AstAlways*> procps;
        std::unordered_map<const AstAlways*, std::vector<DfgAstRd*>> procRdps;
        for (DfgVertexAst& vtx : m_dfg.astVertices()) {
            DfgAstRd* const rdp = vtx.cast<DfgAstRd>();
            if (!rdp || !rdp->combAlwaysp()) continue;
            std::vector<DfgAstRd*>& rdps = procRdps[rdp->combAlwaysp()];
            if (rdps.empty()) procps.push_back(rdp->combAlwaysp());
            rdps.push_back(rdp);
        }

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        struct State final {
            size_t m_procIndex = 0;  // Index of the process 'm_lastWrite' is computed for
            uint32_t m_lastWrite = 0;  // Position after the last write of what it reads
            DfgVertexVar* m_tmpp = nullptr;  // Temporary computing the expression, if any
        };
        DfgUserMap<State> states = m_dfg.makeUserMap<State>();

        uint32_t position = 0;
        std::unordered_map<const AstVarScope*, std::unordered_map<uint32_t, uint32_t>> elemWrites;
        std::vector<AstVarScope*> writtenps;
        // Whether the vertex is a variable, or an element of one at a constant index, and if so
        // the position after the last write of what it reads
        const auto leafLastWrite = [&](const DfgVertex& vtx) -> std::pair<bool, uint32_t> {
            if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
                return {true, varp->vscp()->user3()};
            }
            const DfgArraySel* const aselp = vtx.cast<DfgArraySel>();
            if (!aselp) return {false, 0};
            const DfgVertexVar* const varp = aselp->fromp()->cast<DfgVertexVar>();
            const DfgConst* const indexp = aselp->bitp()->cast<DfgConst>();
            if (!varp || !indexp || !indexp->num().fitsInUInt()) return {false, 0};
            uint32_t lastWrite = varp->vscp()->user4();
            const auto it = elemWrites.find(varp->vscp());
            if (it != elemWrites.end()) {
                const auto eit = it->second.find(indexp->toU32());
                if (eit != it->second.end()) lastWrite = std::max(lastWrite, eit->second);
            }
            return {true, lastWrite};
        };
        std::vector<DfgVertex*> stack;
        for (size_t procIndex = 1; procIndex <= procps.size(); ++procIndex) {
            AstAlways* const procp = procps[procIndex - 1];
            DfgRegularizeOrderVisitor{procp, position, elemWrites, writtenps};
            bool runDependenceKnown = false;  // 'runDependent' is computed, once needed
            bool runDependent = false;  // The result of the process depends on its run count
            for (DfgAstRd* const rdp : procRdps[procp]) {
                DfgVertex* const srcp = rdp->srcp();
                const AstVarRef* const refp = VN_AS(rdp->exprp(), VarRef);
                // A reference to the variable itself is not replaced
                if (const DfgVertexVar* const varp = srcp->cast<DfgVertexVar>()) {
                    if (varp->vscp() == refp->varScopep()) continue;
                }
                // Find the last write of a variable read by the expression replacing the
                // reference. It stops at variables, as DfgToAst renders it. Visit sources
                // before sinks with an explicit stack, as expressions can be deep.
                stack.push_back(srcp);
                while (!stack.empty()) {
                    DfgVertex& vtx = *stack.back();
                    State& state = states[vtx];
                    if (state.m_procIndex == procIndex) {
                        stack.pop_back();
                        continue;
                    }
                    const std::pair<bool, uint32_t> leaf = leafLastWrite(vtx);
                    if (leaf.first) {
                        stack.pop_back();
                        state.m_procIndex = procIndex;
                        state.m_lastWrite = leaf.second;
                        continue;
                    }
                    bool pushed = false;
                    vtx.foreachSource([&](DfgVertex& src) {
                        if (states[src].m_procIndex == procIndex) return false;
                        stack.push_back(&src);
                        pushed = true;
                        return false;
                    });
                    if (pushed) continue;
                    // All sources visited
                    stack.pop_back();
                    state.m_procIndex = procIndex;
                    state.m_lastWrite = 0;
                    vtx.foreachSource([&](const DfgVertex& src) {
                        state.m_lastWrite = std::max(state.m_lastWrite, states[src].m_lastWrite);
                        return false;
                    });
                }
                // Unless the process can depend on how many times it runs, a read after the
                // last write of what it reads sees the value it would see in its last run
                State& srcState = states[*srcp];
                if (!srcState.m_lastWrite) continue;
                if (srcState.m_lastWrite <= refp->user4()) {
                    if (!runDependenceKnown) {
                        runDependent = isRunDependent(procp);
                        runDependenceKnown = true;
                    }
                    if (!runDependent) continue;
                }
                // Compute the expression in a temporary, and read that in the process
                if (!srcState.m_tmpp) {
                    ++m_ctx.m_temporariesForSelfReads;
                    FileLine* const flp = srcp->fileline();
                    AstScope* const scopep = srcp->scopep(scopeCache);
                    srcState.m_tmpp = m_dfg.makeNewVar(flp, "Regularize", srcp->dtype(), scopep);
                    srcState.m_tmpp->srcp(srcp);
                }
                rdp->srcp(srcState.m_tmpp);
            }
            // Writes of this process are not writes of the next one
            for (AstVarScope* const vscp : writtenps) {
                vscp->user3(0);
                vscp->user4(0);
            }
            writtenps.clear();
            elemWrites.clear();
        }
    }

    // Insert intermediate variables for vertices with multiple sinks (or use an existing one)
    DfgRegularize(DfgGraph& dfg, V3DfgRegularizeContext& ctx)
        : m_dfg{dfg}
        , m_ctx{ctx} {

        uninlineVariables();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-uninlined");

        eliminateVars();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-eliminate");

        insertTemporaries();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-inserttmp");

        limitDepth();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-limitdepth");

        insertSelfReadTemporaries();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-selfread");
    }

public:
    static void apply(DfgGraph& dfg, V3DfgRegularizeContext& ctx) { DfgRegularize{dfg, ctx}; }
};

void V3DfgPasses::regularize(DfgGraph& dfg, V3DfgRegularizeContext& ctx) {
    DfgRegularize::apply(dfg, ctx);
}
