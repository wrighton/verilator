// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Reorder statements within always blocks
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
// V3Reorder transformations:
//
//  reorderAll() reorders statements within individual blocks to avoid
//  shwdow variables use by non-blocking assignments when possible.
//  For exmaple, the left side needs a shadow variable for 'b', the
//  right side does not:
//      Bad:            Good:
//          b <= a;         c <= b;
//          c <= b;         b <= a;
//
// The scoreboard tracks data deps as follows:
//
//      ALWAYS
//              ASSIGN ({var} <= {cons})
//              Record as generating var_DLY (independent of use of var), consumers
//              ASSIGN ({var} = {cons}
//              Record generator and consumer
//      Any var that is only consumed can be ignored.
//      Then we split into separate ALWAYS blocks.
//
// The scoreboard includes innards of if/else nodes also.  Splitting is no
// longer limited to top-level statements, we can split within if-else
// blocks. We want to be able to split this:
//
// The optional reorder routine can optimize this:
//      NODEASSIGN/NODEIF/WHILE
//              S1: ASSIGN {v1} <= 0.   // Duplicate of below
//              S2: ASSIGN {v1} <= {v0}
//              S3: IF (...,
//                      X1: ASSIGN {v2} <= {v1}
//                      X2: ASSIGN {v3} <= {v2}
//      We'd like to swap S2 and S3, and X1 and X2.
//
//  Create a graph in split assignment order.
//      v3 -breakable-> v3Dly --> X2 --> v2 -brk-> v2Dly -> X1 -> v1
//      Likewise on each "upper" statement vertex
//              v3Dly & v2Dly -> S3 -> v1 & v2
//              v1 -brk-> v1Dly -> S2 -> v0
//                        v1Dly -> S1 -> {empty}
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Reorder.h"

#include "V3EmitV.h"
#include "V3Graph.h"
#include "V3Sched.h"
#include "V3Stats.h"

#include <string>
#include <unordered_map>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

namespace {

//######################################################################
// Support classes

class ReorderNodeVertex VL_NOT_FINAL : public V3GraphVertex {
    VL_RTTI_IMPL(ReorderNodeVertex, V3GraphVertex)
    AstNode* const m_nodep;  // Node this vertex represents

protected:
    ReorderNodeVertex(V3Graph* graphp, AstNode* nodep)
        : V3GraphVertex{graphp}
        , m_nodep{nodep} {}
    ~ReorderNodeVertex() override = default;
    // ACCESSORS
    // Do not make accessor for nodep(),  It may change due to
    // reordering a lower block, but we don't repair it
    std::string name() const override {
        std::string str = cvtToHex(m_nodep) + '\n';
        if (AstVarScope* const vscp = VN_CAST(m_nodep, VarScope)) {
            str += vscp->prettyName();
        } else {
            str += V3EmitV::debugVerilogForTree(m_nodep);
            str = VString::quoteBackslash(str);
            str = VString::quoteAny(str, '"', '\\');
            str = VString::replaceSubstr(str, "\n", "\\l");
        }
        return str;
    }
    FileLine* fileline() const override { return nodep()->fileline(); }
    std::string dotShape() const override { return VN_IS(m_nodep, VarScope) ? "ellipse" : "box"; }

public:
    virtual AstNode* nodep() const { return m_nodep; }
};

class ReorderImpureVertex final : public ReorderNodeVertex {
    VL_RTTI_IMPL(ReorderImpureVertex, ReorderNodeVertex)
public:
    explicit ReorderImpureVertex(V3Graph* graphp, AstNode* nodep)
        : ReorderNodeVertex{graphp, nodep} {}
    ~ReorderImpureVertex() override = default;
    string name() const override VL_MT_STABLE { return "*IMPURE*"; }
    string dotColor() const override { return "red"; }
};

class ReorderLogicVertex final : public ReorderNodeVertex {
    VL_RTTI_IMPL(ReorderLogicVertex, ReorderNodeVertex)
public:
    ReorderLogicVertex(V3Graph* graphp, AstNode* nodep)
        : ReorderNodeVertex{graphp, nodep} {}
    ~ReorderLogicVertex() override = default;
    string dotColor() const override { return "black"; }
};

class ReorderVarStdVertex final : public ReorderNodeVertex {
    VL_RTTI_IMPL(ReorderVarStdVertex, ReorderNodeVertex)
public:
    ReorderVarStdVertex(V3Graph* graphp, AstVarScope* nodep)
        : ReorderNodeVertex{graphp, nodep} {}
    ~ReorderVarStdVertex() override = default;
    string dotColor() const override { return "blue"; }
};

class ReorderVarPostVertex final : public ReorderNodeVertex {
    VL_RTTI_IMPL(ReorderVarPostVertex, ReorderNodeVertex)
public:
    ReorderVarPostVertex(V3Graph* graphp, AstVarScope* nodep)
        : ReorderNodeVertex{graphp, nodep} {}
    ~ReorderVarPostVertex() override = default;
    string name() const override { return "POST "s + ReorderNodeVertex::name(); }
    string dotColor() const override { return "green"; }
};

//######################################################################
// Edge types

class ReorderEdge VL_NOT_FINAL : public V3GraphEdge {
    VL_RTTI_IMPL(ReorderEdge, V3GraphEdge)
    uint32_t m_ignoreInStep = 0;  // Step number that if set to, causes this edge to be ignored
    static uint32_t s_stepNum;  // Global step number
protected:
    static constexpr int WEIGHT_NORMAL = 10;
    ReorderEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top, bool cutable)
        : V3GraphEdge{graphp, fromp, top, WEIGHT_NORMAL, cutable} {}
    ~ReorderEdge() override = default;

    virtual bool followScoreboard() const = 0;

    std::string dotStyle() const override {
        return ignoreThisStep() ? "dotted" : V3GraphEdge::dotStyle();
    }

public:
    // Iterator for graph functions
    static void incrementStep() { ++s_stepNum; }
    bool ignoreThisStep() const { return m_ignoreInStep == s_stepNum; }
    void setIgnoreThisStep() { m_ignoreInStep = s_stepNum; }

    static bool followScoreboard(const V3GraphEdge* edgep) {
        const ReorderEdge& edge = *edgep->as<ReorderEdge>();
        return !edge.ignoreThisStep() && edge.followScoreboard();
    }
    static bool followCyclic(const V3GraphEdge* edgep) {
        const ReorderEdge& edge = *edgep->as<ReorderEdge>();
        return !edge.ignoreThisStep();
    }
};
uint32_t ReorderEdge::s_stepNum = 0;

class ReorderPostEdge final : public ReorderEdge {
    VL_RTTI_IMPL(ReorderPostEdge, ReorderEdge)
public:
    ReorderPostEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top)
        : ReorderEdge{graphp, fromp, top, CUTABLE} {}
    ~ReorderPostEdge() override = default;
    bool followScoreboard() const override { return false; }
    string dotColor() const override { return "khaki"; }
};

class ReorderLVEdge final : public ReorderEdge {
    VL_RTTI_IMPL(ReorderLVEdge, ReorderEdge)
public:
    ReorderLVEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top)
        : ReorderEdge{graphp, fromp, top, CUTABLE} {}
    ~ReorderLVEdge() override = default;
    bool followScoreboard() const override { return true; }
    string dotColor() const override { return "yellowGreen"; }
};

class ReorderRVEdge final : public ReorderEdge {
    VL_RTTI_IMPL(ReorderRVEdge, ReorderEdge)
public:
    ReorderRVEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top)
        : ReorderEdge{graphp, fromp, top, CUTABLE} {}
    ~ReorderRVEdge() override = default;
    bool followScoreboard() const override { return true; }
    string dotColor() const override { return "green"; }
};

class ReorderScorebdEdge final : public ReorderEdge {
    VL_RTTI_IMPL(ReorderScorebdEdge, ReorderEdge)
public:
    ReorderScorebdEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top)
        : ReorderEdge{graphp, fromp, top, CUTABLE} {}
    ~ReorderScorebdEdge() override = default;
    bool followScoreboard() const override { return true; }
    string dotColor() const override { return "blue"; }
};

class ReorderStrictEdge final : public ReorderEdge {
    VL_RTTI_IMPL(ReorderStrictEdge, ReorderEdge)
    // A strict order, based on the original statement order in the graph
    // The only non-cutable edge type
public:
    ReorderStrictEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top)
        : ReorderEdge{graphp, fromp, top, NOT_CUTABLE} {}
    ~ReorderStrictEdge() override = default;
    bool followScoreboard() const override { return true; }
    string dotColor() const override { return "blue"; }
};

//######################################################################
// Reorder class functions

class ReorderVisitor final : public VNVisitor {
    // NODE STATE - Only under AstAlways
    // Ast*::user3p         -> ReorderLogicVertex*.  Statement (temporary only)
    // Ast*::user4          -> uint64_t.  Order of the statement in its block (cleanupBlockGraph,
    //                                     reorderBlock)

    // The scoreboard of one block: its statements, and the variables they and the statements under
    // them access, so reordering a block visits only its own graph
    struct BlockGraph final {
        V3Graph m_graph;  // Variable usages and dependencies
        std::unordered_map<const AstVarScope*, ReorderVarStdVertex*> m_stdps;  // Usage vars
        std::unordered_map<const AstVarScope*, ReorderVarPostVertex*> m_postps;  // Delayed vars
        ReorderImpureVertex* m_impurep = nullptr;  // Element specifying PLI ordering
    };
    // A statement being tracked, and the scoreboard of its block
    struct StackEntry final {
        ReorderLogicVertex* m_vtxp;  // The vertex of the statement
        BlockGraph* m_blockp;  // The scoreboard holding it
    };

    // STATE
    bool m_inAlways = false;  // Under AstAlways
    bool m_inDly = false;  // Inside ASSIGNDLY
    const char* m_noReorderWhy = nullptr;  // Reason we can't reorder
    std::vector<StackEntry> m_stmtStackps;  // Current statements being tracked
    VDouble0 m_statIgnoredEdges;  // Edges into writers ahead of the last reader ignored
    VDouble0 m_statIgnoredCrossEdges;  // Edges into writers of another color in cycles ignored
    // The variables a fire of each event variable reads, see V3Sched::eventIffReads
    const std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>> m_eventIffReads;

    // METHODS
    void cleanupBlockGraph(AstNode* nodep, V3Graph* graphp) {
        // Transform the graph into what we need
        UINFO(5, "ReorderBlock " << nodep);

        // Simplify graph by removing redundant edges
        graphp->removeRedundantEdgesMax(&V3GraphEdge::followAlwaysTrue);
        if (dumpGraphLevel() >= 9) graphp->dumpDotFilePrefixed("reorderg_nodup", false);

        // New step
        ReorderEdge::incrementStep();

        // If a var vertex has only inputs, it's a input-only node,
        // and can be ignored for coloring **this block only**
        for (V3GraphVertex& vtx : graphp->vertices()) {
            if (!vtx.outEmpty()) continue;
            if (!vtx.is<ReorderVarStdVertex>()) continue;
            for (V3GraphEdge& edge : vtx.inEdges()) edge.as<ReorderEdge>()->setIgnoreThisStep();
        }

        // Weak coloring to determine what needs to remain in order
        // This follows all step-relevant edges excluding PostEdges, which are done later
        graphp->weaklyConnected(&ReorderEdge::followScoreboard);

        // The statements of one color keep their order (see below), and statements of different
        // colors share no variable they must be ordered by, so any order of the statements that
        // keeps that of each color is legal. An edge from a variable, or from its delayed
        // assignment, into a writer ahead of a statement of the same color reading the variable
        // can only close a cycle with that order, which acyclic() would cut one at a time,
        // taking time quadratic in the number of such writers. Ignore these edges instead; this
        // changes only how statements of different colors interleave.
        uint64_t order = 0;
        for (AstNode* const currp : VNList<AstNode>{nodep}) currp->user4(++order);
        // Reordering lower blocks keeps the nodes of the statements of this block
        const auto orderOf = [](const V3GraphVertex* vtxp) {
            return vtxp->as<ReorderLogicVertex>()->nodep()->user4();
        };
        // Edges from a delayed assignment into writers of another color than its variable
        std::vector<ReorderEdge*> crossps;
        for (V3GraphVertex& vtx : graphp->vertices()) {
            // The variable, whose readers all have its color
            const V3GraphVertex* varp = nullptr;
            if (vtx.is<ReorderVarStdVertex>()) {
                varp = &vtx;
            } else if (vtx.is<ReorderVarPostVertex>()) {
                // Its only in-edge, never ignored, is from the variable it is the delayed
                // assignment of
                UASSERT(vtx.inSize1(), "Delayed assignment vertex without one variable");
                varp = vtx.inEdges().frontp()->fromp();
            }
            if (!varp) continue;
            uint64_t lastRead = 0;
            for (const V3GraphEdge& edge : varp->inEdges()) {
                lastRead = std::max(lastRead, orderOf(edge.fromp()));
            }
            for (V3GraphEdge& edge : vtx.outEdges()) {
                ReorderEdge* const edgep = edge.as<ReorderEdge>();
                if (edgep->ignoreThisStep() || !edge.top()->is<ReorderLogicVertex>()) continue;
                if (edge.top()->color() != varp->color()) {
                    crossps.push_back(edgep);
                    continue;
                }
                if (orderOf(edge.top()) >= lastRead) continue;
                edgep->setIgnoreThisStep();
                ++m_statIgnoredEdges;
            }
        }

        // Add hard orderings between all nodes of same color, in the order they appeared
        std::unordered_map<uint32_t, ReorderLogicVertex*> lastOfColor;
        for (AstNode* const currp : VNList<AstNode>{nodep}) {
            ReorderLogicVertex* const vtxp = currp->user3u().to<ReorderLogicVertex*>();
            const uint32_t color = vtxp->color();
            if (lastOfColor[color]) new ReorderStrictEdge{graphp, lastOfColor[color], vtxp};
            lastOfColor[color] = vtxp;
        }

        // An edge from a delayed assignment into a writer of another color only asks for the
        // writer after the readers of the variable. Where these close cycles through statements
        // of several colors, ignore them all rather than let acyclic() cut them one at a time.
        if (!crossps.empty()) {
            graphp->stronglyConnected(&ReorderEdge::followCyclic);
            for (ReorderEdge* const edgep : crossps) {
                // Vertices in no cycle have color 0
                const uint32_t color = edgep->top()->color();
                if (!color || edgep->fromp()->color() != color) continue;
                edgep->setIgnoreThisStep();
                ++m_statIgnoredCrossEdges;
            }
        }

        // And a real ordering to get the statements into something reasonable
        // We don't care if there's cutable violations here...
        // Non-cutable violations should be impossible; as those edges are program-order
        if (dumpGraphLevel() >= 9) graphp->dumpDotFilePrefixed("reorderg_pre", false);
        graphp->acyclic(&ReorderEdge::followCyclic);
        graphp->rank(&ReorderEdge::followCyclic);  // Or order(), but that's more expensive
        if (dumpGraphLevel() >= 9) graphp->dumpDotFilePrefixed("reorderg_opt", false);
    }

    void reorderBlock(AstNode* nodep) {
        // Reorder statements in the completed graph

        // Map the rank numbers into nodes they associate with
        std::multimap<uint32_t, AstNode*> rankMap;
        int currOrder = 0;  // Existing sequence number of assignment
        for (AstNode* const currp : VNList<AstNode>{nodep}) {
            const ReorderLogicVertex* const vtxp = currp->user3u().to<ReorderLogicVertex*>();
            rankMap.emplace(vtxp->rank(), currp);
            currp->user4(++currOrder);  // Record current ordering
        }

        // Is the current ordering OK?
        bool leaveAlone = true;
        uint64_t newOrder = 0;  // New sequence number of assignment
        for (const auto& item : rankMap) {
            const AstNode* const nextp = item.second;
            if (++newOrder != nextp->user4()) leaveAlone = false;
        }
        if (leaveAlone) {
            UINFO(6, "   No changes");
            return;
        }

        VNRelinker replaceHandle;  // Where to add the list
        AstNode* newListp = nullptr;
        for (const auto& item : rankMap) {
            AstNode* const nextp = item.second;
            UINFO(6, "   New order: " << nextp);
            nextp->unlinkFrBack(nextp == nodep ? &replaceHandle : nullptr);
            newListp = AstNode::addNext(newListp, nextp);
        }
        replaceHandle.relink(newListp);
    }

    void processBlock(AstNode* nodep) {
        if (m_noReorderWhy) return;

        // Empty lists are ignorable
        if (!nodep) return;
        UASSERT_OBJ(nodep->firstAbovep(), nodep, "Node passed is in not head of list");
        UASSERT_OBJ(!nodep->user3p(), nodep, "Should not have a logic vertex");

        // It nothing to reorder with, just iterate
        if (!nodep->nextp()) {
            iterate(nodep);
            return;
        }

        // Process it
        UINFO(9, "  processBlock " << nodep);

        // Iterate across current block, making the scoreboard
        BlockGraph block;
        for (AstNode* const currp : VNList<AstNode>{nodep}) {
            // Create the logic vertex for this statement
            UASSERT_OBJ(!currp->user3p(), currp, "user3p should not be set");
            ReorderLogicVertex* const vtxp = new ReorderLogicVertex{&block.m_graph, currp};
            currp->user3p(vtxp);

            // Visit the statement - this can recursively reorder sub statements
            m_stmtStackps.push_back({vtxp, &block});
            iterate(currp);
            m_stmtStackps.pop_back();
        }

        if (m_noReorderWhy) {  // Jump or something nasty
            UINFO(9, "  NoReorderBlock because " << m_noReorderWhy);
            return;
        }

        // Reorder statements in this block
        cleanupBlockGraph(nodep, &block.m_graph);
        reorderBlock(nodep);
    }

    // The vertex of 'vscp' in the scoreboard of the block of 'entry'
    static ReorderVarStdVertex* stdVertex(const StackEntry& entry, AstVarScope* vscp) {
        ReorderVarStdVertex*& vstdpr = entry.m_blockp->m_stdps[vscp];
        if (!vstdpr) vstdpr = new ReorderVarStdVertex{&entry.m_blockp->m_graph, vscp};
        return vstdpr;
    }

    // Record the current statements as reading 'vscp', each in the scoreboard of its block. The
    // accesses of a statement are visited together, so an access the last edge of the variable
    // already records needs no edge of its own. Only the edge to its delayed assignment, added
    // once, can come between, leaving at most one duplicate.
    void addReadEdges(AstVarScope* vscp) {
        for (const StackEntry& entry : m_stmtStackps) {
            ReorderVarStdVertex* const vstdp = stdVertex(entry, vscp);
            const V3GraphEdge* const lastp = vstdp->inEdges().backp();
            if (lastp && lastp->fromp() == entry.m_vtxp) continue;
            new ReorderRVEdge{&entry.m_blockp->m_graph, entry.m_vtxp, vstdp};
        }
    }

    // VISITORS
    void visit(AstAlways* nodep) override {
        UASSERT_OBJ(!m_inAlways, nodep, "AstAlways should not nest");
        VL_RESTORER(m_inAlways);
        VL_RESTORER(m_inDly);
        VL_RESTORER(m_noReorderWhy);

        m_inAlways = true;
        m_inDly = false;
        m_noReorderWhy = nullptr;

        const VNUser3InUse user3InUse;
        const VNUser4InUse user4InUse;

        UINFOTREE(9, nodep, "", "alwIn:");
        processBlock(nodep->stmtsp());
        UINFOTREE(9, nodep, "", "alwOut");

        m_stmtStackps.clear();
    }

    void visit(AstIf* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        iterateAndNextNull(nodep->condp());
        processBlock(nodep->thensp());
        processBlock(nodep->elsesp());
    }

    void visit(AstJumpGo* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        m_noReorderWhy = "JumpGo";
        iterateChildren(nodep);
    }

    void visit(AstNodeCCall* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        // The callee is not inlined, so the variables it reads and writes carry no VarRef at
        // the call site, and the scoreboard would let assignments to them move across the
        // call. Treat any such call as a barrier.
        m_noReorderWhy = "CCall";
        iterateChildren(nodep);
    }

    void visit(AstExprStmt* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        VL_RESTORER(m_inDly);
        m_inDly = false;
        iterateChildren(nodep);
    }

    void visit(AstAssignDly* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        // An intra-assignment timing control does not block, but it reads variables when the NBA
        // executes, like the value
        if (AstNode* const controlp = nodep->timingControlp()) iterateChildren(controlp);
        iterate(nodep->rhsp());
        VL_RESTORER(m_inDly);
        m_inDly = true;
        iterate(nodep->lhsp());
    }

    void visit(AstFireEvent* nodep) override {
        // A fire latches the 'iff' conditions of the triggers on its event, so reads their
        // variables
        if (m_inAlways && !m_noReorderWhy && !m_stmtStackps.empty()) {
            if (const AstVarRef* const refp = VN_CAST(nodep->operandp(), VarRef)) {
                const auto it = m_eventIffReads.find(refp->varScopep());
                if (it != m_eventIffReads.end()) {
                    for (AstVarScope* const vscp : it->second) addReadEdges(vscp);
                }
            }
        }
        visit(static_cast<AstNode*>(nodep));
    }

    void visit(AstMemberRef* nodep) override {
        // A variable selected through a handle can be the same as one accessed otherwise, which
        // is not known here, so the accesses must be kept in order
        if (m_inAlways) m_noReorderWhy = "Handle";
        visit(static_cast<AstNode*>(nodep));
    }

    void visit(AstVarRef* nodep) override {
        if (!m_inAlways || m_noReorderWhy) return;
        if (m_stmtStackps.empty()) return;

        // Reads of constants can be ignored - TODO: This should be "constexpr", not run-time const
        if (nodep->varp()->isConst()) return;

        AstVarScope* const vscp = nodep->varScopep();

        if (nodep->access().isReadOnly()) {
            addReadEdges(vscp);
            return;
        }

        // Each statement being tracked writes the variable, in the scoreboard of its block, with
        // no edge for a write the last edge already records (see addReadEdges)
        for (const StackEntry& entry : m_stmtStackps) {
            V3Graph* const graphp = &entry.m_blockp->m_graph;
            ReorderVarStdVertex* const vstdp = stdVertex(entry, vscp);
            V3GraphVertex* writtenp = vstdp;
            if (m_inDly) {  // Written by NBA, into the delayed assignment
                ReorderVarPostVertex*& vpostpr = entry.m_blockp->m_postps[vscp];
                if (!vpostpr) {
                    vpostpr = new ReorderVarPostVertex{graphp, vscp};
                    new ReorderPostEdge{graphp, vstdp, vpostpr};
                }
                writtenp = vpostpr;
            }
            const V3GraphEdge* const lastp = writtenp->outEdges().backp();
            if (lastp && lastp->top() == entry.m_vtxp) continue;
            new ReorderLVEdge{graphp, writtenp, entry.m_vtxp};
        }
    }

    void visit(AstNode* nodep) override {
        // Outside AstAlways, just descend
        if (!m_inAlways) {
            iterateChildren(nodep);
            return;
        }

        // Early exit if decided not to reorder
        if (m_noReorderWhy) return;

        // Timing control prevents reordering
        if (nodep->isTimingControl()) {
            m_noReorderWhy = "TimingControl";
            return;
        }

        // Order all impure statements with other impure statements
        if (!nodep->isPure()) {
            // This edge is only used to find weakly connected components, so one edge is enough
            for (const StackEntry& entry : m_stmtStackps) {
                BlockGraph* const blockp = entry.m_blockp;
                if (!blockp->m_impurep) {
                    blockp->m_impurep = new ReorderImpureVertex{&blockp->m_graph, nodep};
                }
                const V3GraphEdge* const lastp = blockp->m_impurep->outEdges().backp();
                if (lastp && lastp->top() == entry.m_vtxp) continue;
                new ReorderScorebdEdge{&blockp->m_graph, blockp->m_impurep, entry.m_vtxp};
            }
        }

        iterateChildren(nodep);
    }

    // CONSTRUCTORS
public:
    explicit ReorderVisitor(AstNetlist* nodep)
        : m_eventIffReads{V3Sched::eventIffReads(nodep)} {
        iterate(nodep);
    }
    ~ReorderVisitor() override {
        V3Stats::addStat("Optimizations, Reorder, edges into writers ahead of readers",
                         m_statIgnoredEdges);
        V3Stats::addStat("Optimizations, Reorder, edges across colors in cycles",
                         m_statIgnoredCrossEdges);
    }
};

}  // namespace

//######################################################################
// V3Reorder class functions

void V3Reorder::reorderAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { ReorderVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("reorder", 0, dumpTreeEitherLevel() >= 3);
}
