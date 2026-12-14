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

#include "V3Dfg.h"
#include "V3DfgPasses.h"

VL_DEFINE_DEBUG_FUNCTIONS;

class DfgRegularize final {
    // STATE
    DfgGraph& m_dfg;  // The graph being processed
    V3DfgRegularizeContext& m_ctx;  // The optimization context for stats
    VNDeleter m_deleter;  // Deletes replacement nodes at the end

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
    }

public:
    static void apply(DfgGraph& dfg, V3DfgRegularizeContext& ctx) { DfgRegularize{dfg, ctx}; }
};

void V3DfgPasses::regularize(DfgGraph& dfg, V3DfgRegularizeContext& ctx) {
    DfgRegularize::apply(dfg, ctx);
}
