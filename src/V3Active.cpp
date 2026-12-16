// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Break always into sensitivity active domains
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
// V3Active's Transformations:
//
// Note this can be called multiple times.
//   Create a IACTIVE(initial), SACTIVE(combo)
//      ALWAYS: Remove any-edges from sense list
//          If no POS/NEG in senselist, Fold into SACTIVE(combo)
//          Else fold into SACTIVE(sequent).
//          OPTIMIZE: When support async clocks, fold into that active if possible
//      INITIAL: Move into IACTIVE
//      WIRE: Move into SACTIVE(combo)
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Active.h"

#include "V3CallTargets.h"
#include "V3Cfg.h"
#include "V3Const.h"
#include "V3Graph.h"
#include "V3SenExprBuilder.h"
#include "V3StaticPrefix.h"
#include "V3Stats.h"

#include <algorithm>
#include <functional>
#include <limits>
#include <unordered_map>
#include <unordered_set>

VL_DEFINE_DEBUG_FUNCTIONS;

//***** See below for main transformation engine

//######################################################################

// Extend V3GraphVertex class for use in latch detection graph

class LatchDetectGraphVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(LatchDetectGraphVertex, V3GraphVertex)
public:
    enum VertexType : uint8_t { VT_BLOCK, VT_BRANCH, VT_OUTPUT };

private:
    const string m_name;  // Only used for .dot file generation
    const VertexType m_type;  // Vertex type (BLOCK/BRANCH/OUTPUT)

    string typestr() const VL_MT_SAFE {  //   "
        switch (m_type) {
        case VT_BLOCK: return "(||)";  // basic block node
        case VT_BRANCH: return "(&&)";  // if/else branch mode
        case VT_OUTPUT: return "(out)";  // var assignment
        default: return "??";  // unknown
        }
    }

public:
    LatchDetectGraphVertex(V3Graph* graphp, const string& name, VertexType type = VT_BLOCK)
        : V3GraphVertex{graphp}
        , m_name{name}
        , m_type{type} {}
    string name() const override VL_MT_STABLE { return m_name + " " + typestr(); }
    string dotColor() const override { return user() ? "green" : "black"; }
    virtual int type() const { return m_type; }
};

//######################################################################
// Extend V3Graph class for use as a latch detection graph

class LatchDetectGraph final : public V3Graph {
protected:
    LatchDetectGraphVertex* m_curVertexp = nullptr;  // Current latch detection graph vertex
    std::vector<AstVarRef*> m_outputs;  // Vector of lvalues encountered on this pass

    static LatchDetectGraphVertex* castVertexp(void* vertexp) {
        return reinterpret_cast<LatchDetectGraphVertex*>(vertexp);
    }

    // Recursively traverse the graph to determine whether every control 'BLOCK' has an assignment
    // to the output we are currently analyzing (the output whose 'user() is set), if so return
    // true. Where a BLOCK contains a BRANCH, both the if and else sides of the branch must return
    // true for the BRANCH to evaluate to true. A BLOCK however needs only a single one of its
    // siblings to evaluate true in order to evaluate true itself. On output vertex only evaluates
    // true if it is the vertex we are analyzing on this check

    bool latchCheckInternal(LatchDetectGraphVertex* vertexp) {
        bool result = false;
        switch (vertexp->type()) {
        case LatchDetectGraphVertex::VT_OUTPUT:  // Base case
            result = vertexp->user();
            break;
        case LatchDetectGraphVertex::VT_BLOCK:  // (OR of potentially many siblings)
            // cppcheck-suppress constVariableReference
            for (V3GraphEdge& edge : vertexp->outEdges()) {
                if (latchCheckInternal(castVertexp(edge.top()))) {
                    result = true;
                    break;
                }
            }
            break;
        case LatchDetectGraphVertex::VT_BRANCH:  // (AND of both sibling)
                                                 // A BRANCH vertex always has exactly 2 siblings
            LatchDetectGraphVertex* const ifp = castVertexp(vertexp->outEdges().frontp()->top());
            LatchDetectGraphVertex* const elsp = castVertexp(vertexp->outEdges().backp()->top());
            result = latchCheckInternal(ifp) && latchCheckInternal(elsp);
            break;
        }
        vertexp->user(result);
        return result;
    }

public:
    LatchDetectGraph() { clear(); }
    ~LatchDetectGraph() override { clear(); }
    // ACCESSORS
    LatchDetectGraphVertex* currentp() { return m_curVertexp; }
    void currentp(LatchDetectGraphVertex* vertexp) { m_curVertexp = vertexp; }
    // METHODS
    void begin() {
        // Start a new if/else tracking graph
        m_curVertexp = new LatchDetectGraphVertex{this, "ROOT"};
    }
    // Clear out userp field of referenced outputs on destruction
    // (occurs at the end of each combinational always block)
    // cppcheck-suppress duplInheritedMember
    void clear() {
        m_outputs.clear();
        // Calling base class clear will unlink & delete all edges & vertices
        V3Graph::clear();
        m_curVertexp = nullptr;
    }
    // Add a new control path and connect it to its parent
    LatchDetectGraphVertex* addPathVertex(LatchDetectGraphVertex* parentp, const string& name,
                                          bool branch = false) {
        m_curVertexp = new LatchDetectGraphVertex{this, name,
                                                  branch ? LatchDetectGraphVertex::VT_BRANCH
                                                         : LatchDetectGraphVertex::VT_BLOCK};
        new V3GraphEdge{this, parentp, m_curVertexp, 1};
        return m_curVertexp;
    }
    // Add an infeasible control path (e.g. the absent else of a 'unique if' chain).  An output
    // vertex with user() set represents a path that assigns every output, which is what an
    // unreachable path must do.
    void addUnreachableVertex(LatchDetectGraphVertex* parentp) {
        LatchDetectGraphVertex* const vertexp
            = new LatchDetectGraphVertex{this, "UNREACHABLE", LatchDetectGraphVertex::VT_OUTPUT};
        vertexp->user(true);
        new V3GraphEdge{this, parentp, vertexp, 1};
    }
    // Add a new output variable vertex and store a pointer to it in the user1 field of the
    // variables AstNode
    LatchDetectGraphVertex* addOutputVertex(AstVarRef* nodep) {
        LatchDetectGraphVertex* const outVertexp
            = new LatchDetectGraphVertex{this, nodep->name(), LatchDetectGraphVertex::VT_OUTPUT};
        nodep->varp()->user1p(outVertexp);
        m_outputs.push_back(nodep);
        return outVertexp;
    }
    // Connect an output assignment to its parent control block
    void addAssignment(AstVarRef* nodep) {
        LatchDetectGraphVertex* outVertexp;
        if (!nodep->varp()->user1p()) {  // Not seen this output before
            outVertexp = addOutputVertex(nodep);
        } else {
            outVertexp = castVertexp(nodep->varp()->user1p());
        }
        new V3GraphEdge{this, m_curVertexp, outVertexp, 1};
    }
    // Run latchCheckInternal on each variable assigned by the always block to see if all control
    // paths make an assignment. Detected latches are flagged in the variables AstVar
    void latchCheck(AstNode* nodep, bool latch_expected) {
        bool latch_detected = false;
        for (const AstVarRef* const vrp : m_outputs) {
            LatchDetectGraphVertex* const vertp = castVertexp(vrp->varp()->user1p());
            vertp->user(true);  // Identify the output vertex we are checking paths _to_
            if (!latchCheckInternal(castVertexp(vertices().frontp()))) latch_detected = true;
            if (latch_detected && !latch_expected) {
                nodep->v3warn(
                    LATCH,
                    "Latch inferred for signal "
                        << vrp->prettyNameQ()
                        << " (not all control paths of combinational always assign a value)\n"
                        << nodep->warnMore()
                        << "... Suggest use of always_latch for intentional latches");
                if (dumpGraphLevel() >= 9) dumpDotFilePrefixed("latch_" + vrp->name());
            }
            vertp->user(false);  // Clear again (see above)
            vrp->varp()->isLatched(latch_detected);
        }
        // Should _all_ variables assigned in always_latch be latches? Probably, but this only
        // warns if none of them are
        if (latch_expected && !latch_detected)
            nodep->v3warn(NOLATCH, "No latches detected in always_latch block");
    }
};

//######################################################################
// Collect existing active names

class ActiveNamer final : public VNVisitor {
    // STATE
    AstScope* m_scopep = nullptr;  // Current scope to add statement to
    AstActive* m_sActivep = nullptr;  // For current scope, the Static active we're building
    AstActive* m_iActivep = nullptr;  // For current scope, the Initial active we're building
    AstActive* m_fActivep = nullptr;  // For current scope, the Final active we're building
    AstActive* m_cActivep = nullptr;  // For current scope, the Combo active we're building

    // Map from AstSenTree (equivalence) to the corresponding AstActive created.
    std::unordered_map<VNRef<AstSenTree>, AstActive*> m_activeMap;

    // METHODS
    void addActive(AstActive* nodep) {
        UASSERT_OBJ(m_scopep, nodep, "nullptr scope");
        m_scopep->addBlocksp(nodep);
    }

    // VISITORS
    void visit(AstScope* nodep) override {
        m_scopep = nodep;
        m_sActivep = nullptr;
        m_iActivep = nullptr;
        m_fActivep = nullptr;
        m_cActivep = nullptr;
        m_activeMap.clear();
        iterateChildren(nodep);
        // Don't clear scopep, the namer persists beyond this visit
    }
    void visit(AstSenTree* nodep) override {
        // Simplify sensitivity list
        VL_DO_DANGLING(V3Const::constifyExpensiveEdit(nodep), nodep);
    }
    //--------------------
    void visit(AstNodeStmt*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // Specialized below for the special sensitivity classes
    template <typename T_SenItemKind>
    AstActive*& getSpecialActive();

public:
    // METHODS
    AstScope* scopep() { return m_scopep; }

    // Make a new AstActive sensitive to the given sentree and return it
    AstActive* makeActive(FileLine* const fl, AstSenTree* const senTreep) {
        AstActive* const activep = new AstActive{fl, "", senTreep};
        activep->senTreeStorep(activep->sentreep());
        addActive(activep);
        return activep;
    }

    // Make a new AstActive sensitive to the given special sensitivity class and return it
    template <typename T_SenItemKind>
    AstActive* makeSpecialActive(FileLine* const fl) {
        AstSenTree* const senTreep = new AstSenTree{fl, new AstSenItem{fl, T_SenItemKind{}}};
        return makeActive(fl, senTreep);
    }

    // Return an AstActive sensitive to the given special sensitivity class (possibly pre-created)
    template <typename T_SenItemKind>
    AstActive* getSpecialActive(FileLine* fl) {
        AstActive*& cachep = getSpecialActive<T_SenItemKind>();
        if (!cachep) cachep = makeSpecialActive<T_SenItemKind>(fl);
        return cachep;
    }

    // Return an AstActive that is sensitive to a SenTree equivalent to the given sentreep.
    AstActive* getActive(FileLine* fl, AstSenTree* sentreep) {
        UASSERT(sentreep, "Must be non-null");

        auto it = m_activeMap.find(*sentreep);
        // If found matching AstActive, return it
        if (it != m_activeMap.end()) return it->second;

        // No such AstActive yet, creat it, and add to map.
        AstSenTree* const newsenp = sentreep->cloneTree(false);
        AstActive* const activep = new AstActive{fl, "sequent", newsenp};
        activep->senTreeStorep(activep->sentreep());
        addActive(activep);
        m_activeMap.emplace(*newsenp, activep);
        return activep;
    }

    // CONSTRUCTORS
    ActiveNamer() = default;
    ~ActiveNamer() override = default;
    void main(AstScope* nodep) { iterate(nodep); }
};

template <>
AstActive*& ActiveNamer::getSpecialActive<AstSenItem::Static>() {
    return m_sActivep;
}
template <>
AstActive*& ActiveNamer::getSpecialActive<AstSenItem::Initial>() {
    return m_iActivep;
}
template <>
AstActive*& ActiveNamer::getSpecialActive<AstSenItem::Final>() {
    return m_fActivep;
}
template <>
AstActive*& ActiveNamer::getSpecialActive<AstSenItem::Combo>() {
    return m_cActivep;
}

//######################################################################
// Latch checking visitor

class ActiveLatchCheckVisitor final : public VNVisitorConst {
    // NODE STATE
    // Input:
    //  AstVar::user1p // V2LatchGraphVertex* The vertex handling this node
    const VNUser1InUse m_inuser1;
    // STATE
    LatchDetectGraph m_graph;  // Graph used to detect latches in combo always
    bool m_uniqueIfChain = false;  // Traversing the else-if chain of a 'unique if'
    // VISITORS
    void visit(AstVarRef* nodep) override {
        const AstVar* const varp = nodep->varp();
        if (nodep->access().isWriteOrRW() && varp->isSignal() && !varp->isUsedLoopIdx()
            && !varp->isFuncLocalSticky() && !varp->lifetime().isAutomatic()) {
            m_graph.addAssignment(nodep);
        }
    }
    void visit(AstIf* nodep) override {
        if (nodep->isBoundsCheck()) {
            iterateChildrenConst(nodep);
            return;
        }

        // IEEE 1800-2023 12.4.2 requires a violation report if a 'unique if' has no matching
        // condition and no explicit else.  Treat that missing else as unreachable for latch
        // detection, consistent with the V3Assert check; 'unique0 if' permits no match and
        // therefore still has a potentially latching path.
        // Note: 'priority if' is omitted because V3Assert does not currently lower it to a
        // runtime check, so suppressing LATCH would hide a latch without a diagnostic.
        const bool exhaustive = m_uniqueIfChain || nodep->uniquePragma();

        LatchDetectGraphVertex* const parentp = m_graph.currentp();
        LatchDetectGraphVertex* const branchp = m_graph.addPathVertex(parentp, "BRANCH", true);

        m_graph.addPathVertex(branchp, "IF");
        {
            VL_RESTORER(m_uniqueIfChain);
            m_uniqueIfChain = false;
            iterateAndNextConstNull(nodep->thensp());
        }

        if (exhaustive && !nodep->elsesp()) {
            m_graph.addUnreachableVertex(branchp);
        } else {
            m_graph.addPathVertex(branchp, "ELSE");
            VL_RESTORER(m_uniqueIfChain);
            m_uniqueIfChain = exhaustive && VN_IS(nodep->elsesp(), If);
            iterateAndNextConstNull(nodep->elsesp());
        }
        m_graph.currentp(parentp);
    }
    //--------------------
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    ActiveLatchCheckVisitor(AstNode* nodep, bool expectLatch) {
        m_graph.begin();
        iterateConst(nodep);
        m_graph.latchCheck(nodep, expectLatch);
    }
    ~ActiveLatchCheckVisitor() override = default;
};

//######################################################################
// Replace unsupported non-blocking assignments with blocking assignments

class ActiveDlyVisitor final : public VNVisitor {
public:
    enum CheckType : uint8_t { CT_COMB, CT_CONT_ASSIGN, CT_LATCH, CT_FINAL };

private:
    // MEMBERS
    const CheckType m_check;  // Process type we are checking

    // METHODS
    void warnNonBlocking(AstNode* nodep, const char* what, const char* nbOp, const char* bOp) {
        if (m_check == CT_CONT_ASSIGN) {
            nodep->v3error("Non-blocking " << what << " '" << nbOp
                                           << "' in a function called from a continuous assignment"
                                              " (IEEE 1800-2023 13.4.4)");
            return;
        }
        const bool inFinal = m_check == CT_FINAL;
        const bool inLatch = m_check == CT_LATCH;
        nodep->v3warnCode(inFinal   ? V3ErrorCode::FINALDLY
                          : inLatch ? V3ErrorCode::LATCHDLY
                                    : V3ErrorCode::COMBDLY,
                          "Non-blocking " << what << " '" << nbOp << "' in "
                                          << (inFinal   ? "final block"
                                              : inLatch ? "always_latch"
                                                        : "combinational logic")
                                          << '\n'
                                          << nodep->warnMore()
                                          << "... This will be executed as a blocking " << what
                                          << " '" << bOp << "'!");
    }

    // VISITORS
    void visit(AstAssignDly* nodep) override {
        warnNonBlocking(nodep, "assignment", "<=", "=");

        // Convert to blocking assignment
        nodep->replaceWith(new AstAssign{
            nodep->fileline(),  //
            nodep->lhsp()->unlinkFrBack(),  //
            nodep->rhsp()->unlinkFrBack(),  //
            nodep->timingControlp() ? nodep->timingControlp()->unlinkFrBack() : nullptr});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstFireEvent* nodep) override {
        if (!nodep->isDelayed()) return;
        warnNonBlocking(nodep, "event trigger", "->>", "->");

        // Convert to blocking event trigger
        nodep->replaceWith(new AstFireEvent{
            nodep->fileline(), nodep->operandp()->unlinkFrBack(), false,
            nodep->timingControlp() ? nodep->timingControlp()->unlinkFrBack() : nullptr});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }

    //--------------------
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    ActiveDlyVisitor(AstNode* nodep, CheckType check)
        : m_check{check} {
        iterate(nodep);
    }
    ~ActiveDlyVisitor() override = default;
};

//######################################################################
// Whether the contents of an always procedure allow a combinational process

class ActiveCanBeCombVisitor final : public VNVisitorConst {
    // STATE
    bool m_canBeComb = true;  // Whether the contents allow a combinational process
    bool m_noExtRead = true;  // Whether it reads nothing but refrerenced vars, e.g. no $time

    // VISITORS
    void visit(AstAssignDly*) override { m_canBeComb = false; }
    void visit(AstFireEvent*) override { m_canBeComb = false; }
    void visit(AstAssignForce*) override { m_canBeComb = false; }
    void visit(AstRelease*) override { m_canBeComb = false; }
    void visit(AstAssignCont*) override { m_canBeComb = false; }
    void visit(AstDeassign*) override { m_canBeComb = false; }
    void visit(AstFork*) override { m_canBeComb = false; }
    // A body reading the time is not combinational (IEEE 1800-2023 9.4.2): it runs whenever its
    // event control triggers, though what it reads may not, e.g. 'always @(x) a = x + $time;'
    void visit(AstTime*) override { m_canBeComb = false; }
    void visit(AstTimeD*) override { m_canBeComb = false; }
    void visit(AstNode* nodep) override {
        if (!m_canBeComb) return;  // Accelerate, nothing left to find
        if (!nodep->isPure() || nodep->isTimingControl()) {
            m_canBeComb = false;
            return;
        }
        if (!nodep->isPredictOptimizable()) m_noExtRead = false;
        iterateChildrenConst(nodep);
    }

public:
    // CONSTRUCTORS
    explicit ActiveCanBeCombVisitor(AstAlways* nodep) { iterateConst(nodep); }
    ~ActiveCanBeCombVisitor() override = default;

    // ACCESSORS
    bool canBeComb() const { return m_canBeComb; }
    bool noExtRead() const { return m_noExtRead; }
};

//######################################################################
// Whether a process has a timing control of its own, outside the processes it forks

class ActiveHasTimingVisitor final : public VNVisitorConst {
    // STATE
    bool m_found = false;  // Found a timing control

    // VISITORS
    void visit(AstFork* nodep) override { m_found |= nodep->isTimingControl(); }
    void visit(AstNode* nodep) override {
        if (m_found) return;  // Accelerate, nothing left to find
        if (nodep->isTimingControl()) {
            m_found = true;
            return;
        }
        iterateChildrenConst(nodep);
    }

    // CONSTRUCTORS
    explicit ActiveHasTimingVisitor(AstNodeProcedure* nodep) {
        iterateAndNextConstNull(nodep->stmtsp());
    }
    ~ActiveHasTimingVisitor() override = default;

public:
    static bool apply(AstNodeProcedure* nodep) { return ActiveHasTimingVisitor{nodep}.m_found; }
};

//######################################################################
// Collect the procedures and functions of the netlist, in one pass not entering them

class ActiveCollectVisitor final : public VNVisitorConst {
public:
    std::vector<AstNodeProcedure*> m_procps;  // All procedures
    std::vector<AstCFunc*> m_funcps;  // All functions

private:
    void visit(AstNodeProcedure* nodep) override { m_procps.push_back(nodep); }
    void visit(AstCFunc* nodep) override { m_funcps.push_back(nodep); }
    void visit(AstNodeExpr*) override {}
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    explicit ActiveCollectVisitor(AstNetlist* nodep) { iterateConst(nodep); }
};

//######################################################################
// Active class functions

class ActiveVisitor final : public VNVisitor {
    // NODE STATE
    //  Entire netlist:
    //   AstNode::user2()               bool: Block whose writes are in m_written
    const VNUser2InUse m_user2InUse;
    //  Each call to canBeComb
    //   AstVarScope::user1()           bool: This VarScope is referenced in the sensitivity list
    //  Each call to V3Const::constify
    //   AstNode::user4()               Used by V3Const::constify, called by ActiveNamer

    // STATE
    ActiveNamer m_namer;  // Tracking of active names
    VDouble0 m_statComb;  // Number of always procedures made combinational
    VDouble0 m_statNbaTarget;  // Number of always procedures kept, as writing NBA targets
    mutable uint64_t m_statOverlapQueries = 0;  // Searches for parts overlapping a write
    mutable uint64_t m_statOverlapSteps = 0;  // Ranges examined by those searches
    // Writes and targets visited finding procedures writing a part another one also writes
    mutable uint64_t m_statMultiSteps = 0;
    // Call edges followed finding the functions a procedure keeping writers may call
    uint64_t m_statFfCallEdges = 0;
    // Call edges followed finding the functions combinational logic may call
    uint64_t m_statCombCallEdges = 0;
    // The blocks writing each variable, until mayChange adds their writes to m_written
    std::unordered_map<AstVarScope*, std::vector<AstNode*>> m_writerps;
    // Grains of each variable the analysed blocks might write
    std::unordered_map<AstVarScope*, VIntervalSet<uint64_t>> m_written;
    // Parts of a variable a write updates (see writeRange)
    struct WriteRange final {
        int m_lo;  // Lowest bit or element possibly updated
        int m_hi;  // Highest bit or element possibly updated
        bool m_exact;  // Updates exactly m_lo to m_hi, as not selected by a run-time index
        bool m_whole;  // Updates the whole variable
    };
    // Ranges of parts of a variable, for finding in logarithmic time whether any of them
    // intersects a given range
    class Intervals final {
        std::vector<std::pair<int, int>> m_ranges;  // Low and high ends, by low end once built
        std::vector<int> m_maxHis;  // The highest high end of each prefix of m_ranges

    public:
        void add(int lo, int hi) { m_ranges.emplace_back(lo, hi); }
        void build() {
            std::sort(m_ranges.begin(), m_ranges.end());
            int maxHi = std::numeric_limits<int>::min();
            for (const std::pair<int, int>& range : m_ranges) {
                maxHi = std::max(maxHi, range.second);
                m_maxHis.push_back(maxHi);
            }
        }
        // Whether any of the ranges intersects 'lo' to 'hi', adding the ranges examined to
        // 'steps'. Those starting at or below 'hi' do if any of them ends at or above 'lo'.
        bool intersects(int lo, int hi, uint64_t& steps) const {
            size_t n = 0;  // Number of ranges starting at or below 'hi', by binary search
            for (size_t count = m_ranges.size(); count > 0;) {
                ++steps;
                const size_t half = count / 2;
                if (m_ranges[n + half].first <= hi) {
                    n += half + 1;
                    count -= half + 1;
                } else {
                    count = half;
                }
            }
            return n > 0 && m_maxHis[n - 1] >= lo;
        }
    };
    // The parts of a variable nonblocking assignments write, by the writes they surely overlap
    // (see noteOverlaps)
    struct NbaRanges final {
        Intervals m_all;  // All of them, which a whole write overlaps
        Intervals m_whole;  // Whole writes, which any write overlaps
        Intervals m_exact;  // Exact writes, including whole ones, which an exact write overlaps
        void add(const WriteRange& range) {
            m_all.add(range.m_lo, range.m_hi);
            if (range.m_whole) m_whole.add(range.m_lo, range.m_hi);
            if (range.m_exact) m_exact.add(range.m_lo, range.m_hi);
        }
        void build() {
            for (Intervals* const intervalsp : {&m_all, &m_whole, &m_exact}) {
                intervalsp->build();
            }
        }
    };
    // Parts of variables written by nonblocking assignments via a variable reference
    std::unordered_map<const AstVarScope*, NbaRanges> m_nbaVscpRanges;
    // Parts of members written by nonblocking assignments via a handle, in any instance
    std::unordered_map<const AstVar*, NbaRanges> m_nbaHandleRanges;
    // Variables written by nonblocking assignments, in any instance
    std::unordered_set<const AstVar*> m_nbaVarps;
    // Parts of variables, and of members via a handle, that procedures keeping writers
    // combinational (see keepsWriters), or functions they may call, update by any write, and
    // that NBAs through a handle selected at a run-time index may update
    std::unordered_map<const AstVarScope*, Intervals> m_keptVscpRanges;
    std::unordered_map<const AstVar*, Intervals> m_keptHandleRanges;
    // The instances of each variable written by nonblocking assignments via a variable reference
    std::unordered_map<const AstVar*, std::vector<const AstVarScope*>> m_nbaVscpsOfVar;
    // For each such variable, the parts NBAs write in any of those instances
    std::unordered_map<const AstVar*, Intervals> m_nbaVscpUnions;
    // Whether each 'always' with an event control is to be combinational (see decideKept)
    std::unordered_map<const AstAlways*, bool> m_combAlwayss;
    // The 'always' procedures kept from being combinational, as writing NBA targets
    std::unordered_set<const AstAlways*> m_keptAlwayss;

    // METHODS
    // Whether the given grains of the variable might change during simulation
    bool mayChange(AstVarScope* vscp, const VIntervalSet<uint64_t>& grains) {
        const AstVar* const varp = vscp->varp();
        // Constants, and X randomization temporaries set once at initialization
        if (varp->valuep() || varp->isXTemp()) return false;
        // Written from outside the design, or through a virtual interface
        if ((varp->isPrimaryIO() && varp->isNonOutput()) || varp->isSigUserRWPublic()
            || varp->isForceable() || VN_IS(vscp->scopep()->modp(), Iface)) {
            return true;
        }
        // Otherwise only if some block might write them. Each block is analysed once, for all
        // the variables it writes.
        const auto writersIt = m_writerps.find(vscp);
        if (writersIt != m_writerps.end()) {
            for (AstNode* const blockp : writersIt->second) {
                if (blockp->user2SetOnce()) continue;
                const V3StaticPrefix prefixes{blockp};
                for (const auto& pair : prefixes.varRefs()) {
                    VIntervalSet<uint64_t>& written = m_written[pair.first];
                    written.add(pair.second.m_mayWr);
                    written.add(pair.second.m_mayRw);
                }
            }
            m_writerps.erase(writersIt);
        }
        return !(grains.minus(m_written[vscp]) == grains);
    }

    // Whether 'nodep' is the expression a selection selects a part of
    static bool selectedFrom(const AstNode* nodep) {
        const AstNode* const abovep = nodep->backp();
        return VN_IS(abovep, NodeExpr) && abovep->op1p() == nodep;
    }
    // The parts of variable 'varp' the write 'refp' updates: bits of a packed variable, or
    // elements of an unpacked array, selected by a constant, or the whole variable. Anything
    // else, as a part of an element or a member of a structure, which later passes may split
    // into variables of their own, is a part not exactly known, which surely overlaps only a
    // write of the whole variable.
    static WriteRange writeRange(const AstNodeExpr* refp, const AstVar* varp) {
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
        const int size = arrayp                         ? arrayp->elementsConst()
                         : dtypep->isIntegralOrPacked() ? varp->width()
                                                        : std::numeric_limits<int>::max();
        if (!selectedFrom(refp)) return {0, size - 1, true, true};
        const WriteRange partial{0, size - 1, false, false};
        if (selectedFrom(refp->backp())) return partial;  // A part of a part
        if (arrayp) {
            const AstArraySel* const selp = VN_CAST(refp->backp(), ArraySel);
            if (!selp || !VN_IS(selp->bitp(), Const)) return partial;
            const int idx = VN_AS(selp->bitp(), Const)->toSInt();
            return {idx, idx, true, size == 1};
        }
        if (!dtypep->isIntegralOrPacked()) return partial;
        const AstSel* const selp = VN_CAST(refp->backp(), Sel);
        if (!selp || !VN_IS(selp->lsbp(), Const)) return partial;
        const int lsb = selp->lsbConst();
        const int msb = selp->msbConst();
        return {lsb, msb, true, lsb == 0 && msb == size - 1};
    }
    // Whether 'range' surely overlaps any of 'ranges', also once V3Const resolved more indices:
    // their parts intersect, and either is whole, or both are exact
    bool surelyOverlaps(const WriteRange& range, const NbaRanges& ranges) const {
        const Intervals& intervals = range.m_whole   ? ranges.m_all
                                     : range.m_exact ? ranges.m_exact
                                                     : ranges.m_whole;
        return intervals.intersects(range.m_lo, range.m_hi, m_statOverlapSteps);
    }
    // Note in 'overlap' if 'range' surely overlaps any of the ranges of NBAs a lookup of 'keyp'
    // in 'nbaRanges' finds, and in 'keep' if it may overlap any of those a lookup in
    // 'keptRanges' finds (see m_keptVscpRanges). A part not exactly known is taken as the whole
    // variable, so may overlap any part.
    template <typename T_Key>
    void noteOverlaps(const WriteRange& range, const T_Key* keyp,
                      const std::unordered_map<const T_Key*, NbaRanges>& nbaRanges,
                      const std::unordered_map<const T_Key*, Intervals>& keptRanges, bool& overlap,
                      bool& keep) const {
        const auto nbaIt = nbaRanges.find(keyp);
        const auto keptIt = keptRanges.find(keyp);
        if (nbaIt != nbaRanges.end()) {
            ++m_statOverlapQueries;
            if (surelyOverlaps(range, nbaIt->second)) overlap = true;
        }
        if (keptIt != keptRanges.end()) {
            ++m_statOverlapQueries;
            if (keptIt->second.intersects(range.m_lo, range.m_hi, m_statOverlapSteps)) keep = true;
        }
    }
    // Whether the write 'refp' is by a nonblocking assignment
    static bool isNbaWrite(const AstNodeExpr* refp) {
        const AstNode* exprp = refp;
        while (VN_IS(exprp->backp(), NodeExpr)) exprp = exprp->backp();
        const AstAssignDly* const assignp = VN_CAST(exprp->backp(), AssignDly);
        return assignp && assignp->lhsp() == exprp;
    }
    // Whether the write 'refp' is of the handle a member is selected through, not a target
    static bool isHandleWrite(const AstNodeExpr* refp) {
        const AstNode* exprp = refp;
        while (true) {
            const AstNode* const abovep = exprp->backp();
            if (const AstNodeSel* const selp = VN_CAST(abovep, NodeSel)) {
                if (selp->fromp() != exprp) return false;
            } else if (const AstSel* const selp = VN_CAST(abovep, Sel)) {
                if (selp->fromp() != exprp) return false;
            } else {
                const AstMemberRef* const memberRefp = VN_CAST(abovep, MemberRef);
                return memberRefp && memberRefp->fromp() == exprp;
            }
            exprp = abovep;
        }
    }
    // Whether the handle 'exprp' selects the instance written through it in a way that NBAs
    // are lowered reliably for: a variable, a member, or an element at a constant index
    static bool simpleHandle(const AstNodeExpr* exprp) {
        while (true) {
            if (VN_IS(exprp, VarRef)) return true;
            if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
                exprp = refp->fromp();
            } else if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
                if (!VN_IS(selp->bitp(), Const)) return false;
                exprp = selp->fromp();
            } else {
                return false;
            }
        }
    }

    // The functions the code 'rootps' may call, maybe through other functions, as in V3Delayed's
    // call graph: through the possible targets of each call, each overrider followed once, and
    // from a context DPI import to any DPI export, adding the edges followed to 'edges'
    static std::unordered_set<const AstCFunc*>
    calledFuncs(const std::vector<AstNode*>& rootps,
                const std::function<const V3CallTargets&()>& callTargets,
                const std::vector<AstCFunc*>& dpiExportps, uint64_t& edges) {
        std::unordered_set<const AstCFunc*> funcps;
        std::unordered_set<const AstCFunc*> dispatchedps;  // Those whose overriders were added
        std::vector<const AstCFunc*> overriddenps;
        std::vector<AstCFunc*> workList;
        const auto addCallee = [&](AstCFunc* funcp) {
            if (funcps.insert(funcp).second) workList.push_back(funcp);
        };
        const auto addCallees = [&](AstNode* blockp) {
            blockp->foreach([&](const AstNodeCCall* callp) {
                ++edges;
                addCallee(callp->funcp());
                // A super call is statically dispatched (see V3CallTargets)
                if (callp->superReference()) return;
                if (!dispatchedps.insert(callp->funcp()).second) return;
                overriddenps.push_back(callp->funcp());
                while (!overriddenps.empty()) {
                    const AstCFunc* const basep = overriddenps.back();
                    overriddenps.pop_back();
                    for (AstCFunc* const overriderp : callTargets().getOverriders(basep)) {
                        ++edges;
                        addCallee(overriderp);
                        if (dispatchedps.insert(overriderp).second) {
                            overriddenps.push_back(overriderp);
                        }
                    }
                }
            });
        };
        for (AstNode* const rootp : rootps) addCallees(rootp);
        bool exportsAdded = false;  // Whether each DPI export was added
        while (!workList.empty()) {
            AstCFunc* const funcp = workList.back();
            workList.pop_back();
            if (funcp->dpiImportWrapper() && funcp->dpiContext() && !exportsAdded) {
                exportsAdded = true;
                for (AstCFunc* const exportp : dpiExportps) addCallee(exportp);
            }
            addCallees(funcp);
        }
        return funcps;
    }

    // Whether a procedure, or a function it may call, keeps combinational the writers of what its
    // NBAs may update: an 'always_ff', as no other process may write that (IEEE 1800-2023
    // 9.2.2.4), and an 'always' with no event control, which runs again whenever it finishes,
    // so not as the event control of a procedure kept from being combinational expects
    static bool keepsWriters(const AstNodeProcedure* procp) {
        const AstAlways* const alwaysp = VN_CAST(procp, Always);
        if (!alwaysp) return false;
        if (alwaysp->keyword() == VAlwaysKwd::ALWAYS_FF) return true;
        return alwaysp->keyword() == VAlwaysKwd::ALWAYS && !alwaysp->sentreep();
    }

    // Whether the procedure has a blocking write V3Delayed would report as BLKANDNBLK if the
    // procedure were combinational: one to parts of a variable a nonblocking assignment may
    // also update. Such a procedure must run only when its event control triggers: a
    // combinational process may run again with no change of its inputs, and overwrite the
    // update of the nonblocking assignment (IEEE 1800-2023 4.9.3, 4.9.4). Disjoint parts are
    // not affected.
    bool writesNbaTarget(AstNode* nodep) const {
        if (m_nbaVscpRanges.empty() && m_nbaHandleRanges.empty()) return false;
        // Not yet supported with multiple threads, where V3Order's edges might not order
        // the blocking writes before the commit
        if (v3Global.opt.threads() > 1) return false;
        // Blocking writes via a handle are not ordered against the commit by V3Order, so those
        // stay combinational, and are reported by V3Delayed. So do those that may overlap what
        // an NBA writes in a procedure that keeps writers combinational (see keepsWriters), or
        // through a handle selected at a run-time index, as such NBAs are not yet lowered
        // reliably.
        bool overlap = false;
        bool keep = false;
        nodep->foreach([&](const AstMemberRef* refp) {
            if (!refp->access().isReadOnly() && m_nbaVarps.count(refp->varp())) keep = true;
        });
        if (keep) return false;
        nodep->foreach([&](const AstVarRef* refp) {
            if (refp->access().isReadOnly() || isHandleWrite(refp)) return;
            const WriteRange range = writeRange(refp, refp->varp());
            noteOverlaps(range, refp->varScopep(), m_nbaVscpRanges, m_keptVscpRanges, overlap,
                         keep);
            noteOverlaps(range, refp->varp(), m_nbaHandleRanges, m_keptHandleRanges, overlap,
                         keep);
        });
        return overlap && !keep;
    }

    // Whether clocked logic can detect a change of each expression the sensitivity list of
    // 'nodep' has, as SenExprBuilder does for a procedure kept under its event control
    static bool senseSupported(const AstAlways* nodep) {
        for (const AstSenItem* const senItemp : nodep->sentreep()->sensespList()) {
            const AstNodeDType* const dtypep = senItemp->sensp()->dtypep();
            if (!dtypep || !SenExprBuilder::isSupportedDType(const_cast<AstNodeDType*>(dtypep))) {
                return false;
            }
        }
        return true;
    }

    // Whether an 'always' procedure can be turned into a combinational process
    bool canBeComb(AstAlways* nodep) {
        const VNUser1InUse user1InUse;
        size_t nSenVscps = 0;  // Number of distinct variables in the sensitivity list
        for (const AstSenItem* const senItemp : nodep->sentreep()->sensespList()) {
            UASSERT_OBJ(senItemp->sensp(), senItemp, "Sensitivity without an expression");
            // Only a process sensitive to value changes alone can be combinational
            if (senItemp->edgeType() != VEdgeType::ET_CHANGED) return false;
            senItemp->sensp()->foreach([&](const AstVarRef* refp) {
                if (!refp->varScopep()->user1SetOnce()) ++nSenVscps;
            });
        }
        const ActiveCanBeCombVisitor contents{nodep};
        if (!contents.canBeComb()) return false;
        // The variables the process might read before writing them must be in its sensitivity
        // list, unless the grains read never change. Only then does a combinational process run
        // on every change that matters.
        const std::unique_ptr<CfgGraph> cfgp = CfgGraph::build(nodep->stmtsp());
        // A process that may never finish is not combinational
        if (cfgp->infiniteLoop()) return false;
        size_t nLiveSenVscps = 0;
        for (const auto& pair : V3Cfg::liveVarScopes(*cfgp)) {
            if (pair.first->user1()) {
                ++nLiveSenVscps;
                continue;
            }
            if (mayChange(pair.first, pair.second)) return false;
        }
        // A change of a variable in the list that the process does not read also runs it. That
        // only matters if it reads something other than referenced variables, e.g. $time.
        if (nLiveSenVscps != nSenVscps && !contents.noExtRead()) return false;
        return true;
    }

    // A procedure or function, for deciding which procedures to keep from being combinational
    struct Unit final {
        bool m_exclusive = false;  // What it writes no other process may write, as in V3Delayed
        bool m_clocked = false;  // Logic not combinational, only a co-writer of the candidates
        bool m_comb = false;  // Combinational logic, as in V3Delayed
        bool m_kept = false;  // A procedure to keep from being combinational
        bool m_queued = false;  // Its writes and callees are being or have been visited
        bool m_multi = false;  // Writes a part another procedure writes by blocking assignment
        // Combinational logic whose nonblocking assignments ActiveDlyVisitor makes blocking, or a
        // function such logic may call
        bool m_nbasBlocking = false;
        // Is a function, or has a call, maybe inlined, so combinational logic it is may re-run
        // on changes to variables only the called code reads
        bool m_hasCall = false;
        std::vector<const AstNodeExpr*> m_wrps;  // Its write references
    };
    // The targets V3Delayed records the write 'refp' as updating, other than the instances of
    // a member a handle may select, which are summarized by the member: the variable written
    // by a variable reference, and its member if not 'exclusive', or the member written via a
    // handle
    static void writeTargets(const AstNodeExpr* refp, bool exclusive,
                             std::vector<const AstNode*>& targets) {
        targets.clear();
        if (const AstVarRef* const vrefp = VN_CAST(refp, VarRef)) {
            targets.push_back(vrefp->varScopep());
            if (!exclusive) targets.push_back(vrefp->varp());
        } else {
            targets.push_back(VN_AS(refp, MemberRef)->varp());
        }
    }
    // The variable the write 'refp' updates, or the member via a handle
    static const AstVar* writtenVarp(const AstNodeExpr* refp) {
        const AstVarRef* const vrefp = VN_CAST(refp, VarRef);
        return vrefp ? vrefp->varp() : VN_AS(refp, MemberRef)->varp();
    }
    // Whether the write 'refp' may overlap what 'intervals' holds
    bool mayOverlap(const AstNodeExpr* refp, const Intervals& intervals) const {
        const WriteRange range = writeRange(refp, writtenVarp(refp));
        ++m_statOverlapQueries;
        return intervals.intersects(range.m_lo, range.m_hi, m_statOverlapSteps);
    }
    // Whether the write 'refp' may overlap what NBAs to 'targetp' write, as V3Delayed's
    // BLKANDNBLK check considers them
    bool mayOverlap(const AstNodeExpr* refp, const AstNode* targetp) const {
        if (const AstVarScope* const vscp = VN_CAST(targetp, VarScope)) {
            const auto it = m_nbaVscpRanges.find(vscp);
            return it != m_nbaVscpRanges.end() && mayOverlap(refp, it->second.m_all);
        }
        const auto it = m_nbaHandleRanges.find(VN_AS(targetp, Var));
        return it != m_nbaHandleRanges.end() && mayOverlap(refp, it->second.m_all);
    }
    // Mark in Unit::m_multi the procedures and functions among 'unitBlocks' writing by a blocking
    // assignment a part of a variable another of them also writes, as V3Delayed may consider the
    // parts, in time n log n in the number of writes
    void markMultiWriters(const std::vector<std::pair<AstNode*, Unit*>>& unitBlocks) const {
        struct Write final {
            int m_lo;  // Lowest bit or element possibly written
            int m_hi;  // Highest bit or element possibly written
            Unit* m_unitp;  // The procedure writing it
        };
        std::unordered_map<const AstNode*, std::vector<Write>> writes;  // Writes of each target
        std::vector<const AstNode*> targets;
        for (const std::pair<AstNode*, Unit*>& block : unitBlocks) {
            Unit* const unitp = block.second;
            for (const AstNodeExpr* const refp : unitp->m_wrps) {
                if (!unitp->m_nbasBlocking && isNbaWrite(refp)) continue;
                const WriteRange range = writeRange(refp, writtenVarp(refp));
                writeTargets(refp, unitp->m_exclusive, targets);
                for (const AstNode* const targetp : targets) {
                    writes[targetp].push_back({range.m_lo, range.m_hi, unitp});
                }
            }
        }
        for (auto& pair : writes) {
            std::vector<Write>& ws = pair.second;
            if (ws.size() < 2) continue;
            // Combinational logic with a call may re-run when it should not (as on a change to a
            // variable only a task it calls reads, IEEE 1800-2023 9.2.2.2.2), so a variable it
            // writes is reported as before
            if (std::any_of(ws.begin(), ws.end(), [](const Write& w) {
                    return w.m_unitp->m_hasCall && !w.m_unitp->m_kept && !w.m_unitp->m_clocked;
                })) {
                for (const Write& w : ws) {
                    ++m_statMultiSteps;
                    w.m_unitp->m_multi = true;
                }
                continue;
            }
            std::stable_sort(ws.begin(), ws.end(),
                             [](const Write& a, const Write& b) { return a.m_lo < b.m_lo; });
            // Each write overlaps an earlier one by another procedure if the earlier one reaching
            // highest of those by another procedure reaches it
            const Write* highestp = nullptr;  // The earlier write reaching highest
            const Write* otherp = nullptr;  // That of those by another procedure than highestp's
            for (const Write& w : ws) {
                ++m_statMultiSteps;
                const Write* const earlierp
                    = highestp && highestp->m_unitp != w.m_unitp ? highestp : otherp;
                if (earlierp && earlierp->m_hi >= w.m_lo) w.m_unitp->m_multi = true;
                if (!highestp || w.m_hi > highestp->m_hi) {
                    if (highestp && highestp->m_unitp != w.m_unitp) otherp = highestp;
                    highestp = &w;
                } else if (w.m_unitp != highestp->m_unitp && (!otherp || w.m_hi > otherp->m_hi)) {
                    otherp = &w;
                }
            }
            // And a later one by another procedure if the first of those starts within it. The
            // first write after write i by another procedure is i + 1 if by another procedure,
            // else the first after i + 1 by another procedure than that of i + 1.
            size_t nextOther = ws.size();  // That for the write after the current one
            for (size_t i = ws.size() - 1; i-- > 0;) {
                ++m_statMultiSteps;
                if (ws[i + 1].m_unitp != ws[i].m_unitp) nextOther = i + 1;
                if (nextOther < ws.size() && ws[nextOther].m_lo <= ws[i].m_hi) {
                    ws[i].m_unitp->m_multi = true;
                }
            }
        }
    }
    // Decide which procedures that would be combinational to keep under their event control,
    // as their blocking writes surely overlap what NBAs write (see writesNbaTarget), and record
    // whether each of those is combinational in m_combAlwayss. A procedure is kept only if no
    // logic that stays combinational, nor a function it calls, writes a variable it writes in
    // a way V3Delayed reports. Otherwise BLKANDNBLK is reported for that variable as before,
    // so all its writers stay as they were, for the same report as before.
    void decideKept(const ActiveCollectVisitor& blocks,
                    const std::function<const V3CallTargets&()>& callTargets,
                    const std::vector<AstCFunc*>& dpiExportps, bool funcNbas) {
        std::unordered_map<const AstNode*, Unit> units;  // Procedures and functions
        std::vector<Unit*> combps;  // Procedures that stay combinational
        std::vector<AstNode*> combBlockps;  // Those procedures
        std::vector<std::pair<AstNode*, Unit*>> unitBlocks;  // Units by procedure or function
        bool anyKept = false;  // Whether any procedure might be kept
        for (AstNodeProcedure* const procp : blocks.m_procps) {
            // A process run in the Postponed region, as an assertion's action or a clocking block
            // drive, which V3Delayed takes as combinational logic, as it is under a combinational
            // event control (see visit(AstAlwaysPostponed))
            if (VN_IS(procp, AlwaysPostponed)) {
                Unit& unit = units[procp];
                combps.push_back(&unit);
                combBlockps.push_back(procp);
                unitBlocks.emplace_back(procp, &unit);
                continue;
            }
            // An initial procedure, timed or not, or a process run in the Reactive or Observed
            // region, as an assertion's action or a clocking block drive: as clocked logic, its
            // blocking writes of a part a candidate also writes stop it from being kept
            if (VN_IS(procp, Initial) || VN_IS(procp, AlwaysReactive)
                || VN_IS(procp, AlwaysObserved)) {
                Unit& unit = units[procp];
                unit.m_clocked = true;
                unitBlocks.emplace_back(procp, &unit);
                continue;
            }
            AstAlways* const alwaysp = VN_CAST(procp, Always);
            if (!alwaysp || !alwaysp->stmtsp()) continue;
            const VAlwaysKwd kwd = alwaysp->keyword();
            bool comb = false;
            bool kept = false;
            if (kwd == VAlwaysKwd::ALWAYS_COMB || kwd == VAlwaysKwd::ALWAYS_LATCH
                || kwd == VAlwaysKwd::CONT_ASSIGN || kwd == VAlwaysKwd::COVER_TOGGLE) {
                comb = true;
            } else if (kwd == VAlwaysKwd::ALWAYS_STAR) {
                comb = !ActiveHasTimingVisitor::apply(alwaysp);
            } else if (kwd == VAlwaysKwd::ALWAYS && alwaysp->sentreep()) {
                comb = canBeComb(alwaysp);
                kept = comb && senseSupported(alwaysp) && writesNbaTarget(alwaysp);
                comb = comb && !kept;
                m_combAlwayss.emplace(alwaysp, comb || kept);
            }
            if (!comb && !kept) {
                // Any other always procedure under an event control, as clocked logic: its
                // blocking writes of a part a candidate also writes stop it from being kept
                if (kwd == VAlwaysKwd::ALWAYS && alwaysp->sentreep()) {
                    Unit& unit = units[alwaysp];
                    unit.m_clocked = true;
                    unitBlocks.emplace_back(alwaysp, &unit);
                }
                continue;
            }
            anyKept |= kept;
            Unit& unit = units[alwaysp];
            unit.m_exclusive = kwd != VAlwaysKwd::ALWAYS && kwd != VAlwaysKwd::ALWAYS_STAR;
            unit.m_nbasBlocking = kwd == VAlwaysKwd::ALWAYS_COMB || kwd == VAlwaysKwd::ALWAYS_LATCH
                                  || kwd == VAlwaysKwd::ALWAYS_STAR
                                  || kwd == VAlwaysKwd::CONT_ASSIGN;
            unit.m_kept = kept;
            if (comb) {
                combps.push_back(&unit);
                combBlockps.push_back(alwaysp);
            }
            unitBlocks.emplace_back(alwaysp, &unit);
        }
        if (!anyKept) return;
        for (AstCFunc* const funcp : blocks.m_funcps) {
            Unit& unit = units[funcp];
            unit.m_hasCall = true;
            unitBlocks.emplace_back(funcp, &unit);
        }
        // The NBAs of a function combinational logic may call are executed as blocking
        // assignments (V3Delayed reports them as COMBDLYCALL), so are blocking writes
        if (funcNbas) {
            for (const AstCFunc* const funcp :
                 calledFuncs(combBlockps, callTargets, dpiExportps, m_statCombCallEdges)) {
                units.at(funcp).m_nbasBlocking = true;
            }
        }
        // The writes of each, and the writers of each target
        std::unordered_map<const AstNode*, std::vector<Unit*>> writerps;
        const auto addWriter = [](std::vector<Unit*>& writers, Unit* unitp) {
            if (writers.empty() || writers.back() != unitp) writers.push_back(unitp);
        };
        std::vector<const AstNode*> targets;
        for (const std::pair<AstNode*, Unit*>& block : unitBlocks) {
            Unit* const unitp = block.second;
            block.first->foreach([&](const AstNodeExpr* exprp) {
                if (!VN_IS(exprp, VarRef) && !VN_IS(exprp, MemberRef)) return;
                const AstNodeVarRef* const vrefp = VN_CAST(exprp, NodeVarRef);
                const AstMemberRef* const mrefp = VN_CAST(exprp, MemberRef);
                if (vrefp ? vrefp->access().isReadOnly() : mrefp->access().isReadOnly()) return;
                if (isHandleWrite(exprp)) return;
                unitp->m_wrps.push_back(exprp);
                writeTargets(exprp, unitp->m_exclusive, targets);
                for (const AstNode* const targetp : targets) addWriter(writerps[targetp], unitp);
            });
            // V3Task leaves a comment marked so where it inlined a call, or made a call
            unitp->m_hasCall |= block.first->exists(
                [](const AstComment* commentp) { return commentp->ftaskCall(); });
        }
        // Combinational logic reports the targets it writes overlapping NBAs, whose writers
        // are not kept. The calls are not followed: a variable a function writes is reported,
        // and so is not written by a kept procedure, already (see markMultiWriters), and a
        // kept procedure only calls functions that write nothing it shares (see canBeComb).
        std::vector<Unit*> workList;
        const auto makeComb = [&](Unit* unitp) {
            unitp->m_comb = true;
            unitp->m_kept = false;
            if (!unitp->m_queued) {
                unitp->m_queued = true;
                workList.push_back(unitp);
            }
        };
        std::unordered_set<const AstNode*> reported;  // Targets reported
        // Report 'targetp', so no writer of it is kept
        const auto report = [&](const AstNode* targetp) {
            if (!reported.insert(targetp).second) return;
            for (Unit* const writerp : writerps[targetp]) {
                if (writerp->m_kept) makeComb(writerp);
            }
        };
        // Members whose instances written via a handle have been considered, each once: all
        // of them are taken as reported if the write overlaps what an NBA writes in any
        std::unordered_set<const AstVar*> groupsReported;
        for (Unit* const unitp : combps) makeComb(unitp);
        // A procedure writing a part of a variable another one combinational, kept or clocked also
        // writes by a blocking assignment is not kept, so the variable is reported as before
        markMultiWriters(unitBlocks);
        for (const std::pair<AstNode*, Unit*>& block : unitBlocks) {
            Unit* const unitp = block.second;
            if (unitp->m_kept && unitp->m_multi) makeComb(unitp);
        }
        while (!workList.empty()) {
            const Unit* const unitp = workList.back();
            workList.pop_back();
            for (const AstNodeExpr* const refp : unitp->m_wrps) {
                writeTargets(refp, unitp->m_exclusive, targets);
                for (const AstNode* const targetp : targets) {
                    if (!reported.count(targetp) && mayOverlap(refp, targetp)) report(targetp);
                }
                const AstMemberRef* const mrefp = VN_CAST(refp, MemberRef);
                if (!mrefp || groupsReported.count(mrefp->varp())) continue;
                const auto unionIt = m_nbaVscpUnions.find(mrefp->varp());
                if (unionIt == m_nbaVscpUnions.end() || !mayOverlap(refp, unionIt->second)) {
                    continue;
                }
                groupsReported.insert(mrefp->varp());
                for (const AstVarScope* const vscp : m_nbaVscpsOfVar.at(mrefp->varp())) {
                    ++m_statMultiSteps;
                    report(vscp);
                }
            }
        }
        for (std::pair<const AstAlways* const, bool>& pair : m_combAlwayss) {
            const auto it = units.find(pair.first);
            if (it != units.end() && it->second.m_kept) {
                pair.second = false;
                m_keptAlwayss.insert(pair.first);
            }
        }
    }

    template <typename T>
    void moveUnderSpecial(AstNodeProcedure* nodep) {
        AstActive* const wantactivep = m_namer.getSpecialActive<T>(nodep->fileline());
        nodep->unlinkFrBack();
        wantactivep->addProcsp(nodep);
    }

    // VISITORS
    void visit(AstScope* nodep) override {
        m_namer.main(nodep);  // Clear last scope's names, and collect this scope's existing names
        iterateChildren(nodep);
    }
    void visit(AstActive* nodep) override {
        // Actives are being formed, so we can ignore any already made
    }

    void visit(AstInitialStatic* nodep) override {  //
        moveUnderSpecial<AstSenItem::Static>(nodep);
    }
    void visit(AstInitial* nodep) override {  //
        moveUnderSpecial<AstSenItem::Initial>(nodep);
    }
    void visit(AstFinal* nodep) override {
        const ActiveDlyVisitor dlyvisitor{nodep, ActiveDlyVisitor::CT_FINAL};
        moveUnderSpecial<AstSenItem::Final>(nodep);
    }
    void visit(AstAlways* nodep) override {
        if (!nodep->stmtsp()) {  // Empty always. Remove it now.
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }

        switch (nodep->keyword()) {
        case VAlwaysKwd::CONT_ASSIGN:
            moveUnderSpecial<AstSenItem::Combo>(nodep);
            // Functions inlined into a continuous assignment must not schedule events
            ActiveDlyVisitor{nodep, ActiveDlyVisitor::CT_CONT_ASSIGN};
            return;
        case VAlwaysKwd::COVER_TOGGLE: moveUnderSpecial<AstSenItem::Combo>(nodep); return;
        case VAlwaysKwd::ALWAYS_COMB:
            moveUnderSpecial<AstSenItem::Combo>(nodep);
            ActiveDlyVisitor{nodep, ActiveDlyVisitor::CT_COMB};
            ActiveLatchCheckVisitor{nodep, false};
            return;
        case VAlwaysKwd::ALWAYS_LATCH:
            moveUnderSpecial<AstSenItem::Combo>(nodep);
            ActiveDlyVisitor{nodep, ActiveDlyVisitor::CT_LATCH};
            ActiveLatchCheckVisitor{nodep, true};
            return;
        case VAlwaysKwd::ALWAYS_STAR:
            // A timing control that does not suspend, as a nonblocking update's in an inlined
            // task, still makes the process not combinational
            if (ActiveHasTimingVisitor::apply(nodep)) {
                moveUnderSpecial<AstSenItem::Initial>(nodep);
                break;
            }
            moveUnderSpecial<AstSenItem::Combo>(nodep);
            ActiveDlyVisitor{nodep, ActiveDlyVisitor::CT_COMB};
            return;
        case VAlwaysKwd::ALWAYS_FF: {
            AstSenTree* const sentreep = nodep->sentreep();
            if (!sentreep) {
                moveUnderSpecial<AstSenItem::Initial>(nodep);
                break;
            }
            m_namer.getActive(nodep->fileline(), sentreep)->addProcsp(nodep->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(sentreep->unlinkFrBack()), sentreep);
            break;
        }
        case VAlwaysKwd::ALWAYS: {
            // 'always' without a sensitivity list loops (IEEE 1800-2023 9.2.2.1)
            AstSenTree* const sentreep = nodep->sentreep();
            if (!sentreep) {
                moveUnderSpecial<AstSenItem::Initial>(nodep);
                break;
            }
            // Turn the process into a comb process if equivalent, e.g.: 'always @(a) b = a;'
            if (m_keptAlwayss.count(nodep)) ++m_statNbaTarget;
            if (m_combAlwayss.at(nodep)) {
                ++m_statComb;
                moveUnderSpecial<AstSenItem::Combo>(nodep);
            } else {
                m_namer.getActive(nodep->fileline(), sentreep)->addProcsp(nodep->unlinkFrBack());
            }
            VL_DO_DANGLING(pushDeletep(sentreep->unlinkFrBack()), sentreep);
            break;
        }
        case VAlwaysKwd::ASSERT_COVER:  // LCOV_EXCL_START
            nodep->v3fatalSrc("Assertion process should have been lowered by V3Assert");
            break;  // LCOV_EXCL_STOP
        }
    }
    void visit(AstAlwaysPostponed* nodep) override {
        // Might be empty with later optimizations, so this assertion can be removed,
        // but for now it is guaranteed to be not empty.
        UASSERT_OBJ(nodep->stmtsp(), nodep, "Should not be empty");
        // Make a new active for it, needs to be the only item under the active for V3Sched
        AstActive* const activep = m_namer.makeSpecialActive<AstSenItem::Combo>(nodep->fileline());
        activep->addProcsp(nodep->unlinkFrBack());
    }
    void visit(AstAlwaysObserved* nodep) override {
        UASSERT_OBJ(nodep->sentreep(), nodep, "Should have a sentree");
        // Make a new active for it, needs to be the only item under the active for V3Sched
        AstSenTree* const sentreep = nodep->sentreep()->unlinkFrBack();
        m_namer.makeActive(nodep->fileline(), sentreep)->addProcsp(nodep->unlinkFrBack());
    }
    void visit(AstAlwaysReactive* nodep) override {
        UASSERT_OBJ(nodep->sentreep(), nodep, "Should have a sentree");
        // Make a new active for it, needs to be the only item under the active for V3Sched
        AstSenTree* const sentreep = nodep->sentreep()->unlinkFrBack();
        m_namer.makeActive(nodep->fileline(), sentreep)->addProcsp(nodep->unlinkFrBack());
    }

    //--------------------
    void visit(AstCFunc*) override {}  // Accelerate
    void visit(AstVar*) override {}  // Accelerate
    void visit(AstVarScope*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit ActiveVisitor(AstNetlist* nodep) {
        const auto addWriters = [&](AstScope* scopep) {
            for (AstNode* const blockp : scopep->blockspList()) {
                blockp->foreach([&](AstVarRef* refp) {
                    if (refp->access().isReadOnly()) return;
                    std::vector<AstNode*>& writerps = m_writerps[refp->varScopep()];
                    if (writerps.empty() || writerps.back() != blockp) writerps.push_back(blockp);
                });
            }
        };
        // Record the targets of nonblocking assignments, except of those combinational logic
        // turns into blocking assignments (see ActiveDlyVisitor)
        const auto recordNbas = [&](AstNode* blockp) {
            blockp->foreach([&](const AstAssignDly* assignp) {
                assignp->lhsp()->foreach([&](const AstNodeExpr* exprp) {
                    if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                        if (refp->access().isReadOnly() || isHandleWrite(refp)) return;
                        const WriteRange range = writeRange(refp, refp->varp());
                        m_nbaVscpRanges[refp->varScopep()].add(range);
                        m_nbaVscpUnions[refp->varp()].add(range.m_lo, range.m_hi);
                        m_nbaVarps.insert(refp->varp());
                    } else if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
                        if (refp->access().isReadOnly() || isHandleWrite(refp)) return;
                        const WriteRange range = writeRange(refp, refp->varp());
                        m_nbaHandleRanges[refp->varp()].add(range);
                        // Such NBAs are not yet lowered reliably
                        if (!simpleHandle(refp->fromp())) {
                            m_keptHandleRanges[refp->varp()].add(range.m_lo, range.m_hi);
                        }
                        m_nbaVarps.insert(refp->varp());
                    }
                });
            });
        };
        // Record what any write of such a procedure or function updates, blocking ones too, also
        // through an output or 'ref' argument
        const auto recordWrites = [&](AstNode* blockp) {
            blockp->foreach([&](const AstNodeExpr* exprp) {
                if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                    if (refp->access().isReadOnly() || isHandleWrite(refp)) return;
                    if (!refp->varScopep()) return;  // A variable of the function itself
                    const WriteRange range = writeRange(refp, refp->varp());
                    m_keptVscpRanges[refp->varScopep()].add(range.m_lo, range.m_hi);
                } else if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
                    if (refp->access().isReadOnly() || isHandleWrite(refp)) return;
                    const WriteRange range = writeRange(refp, refp->varp());
                    m_keptHandleRanges[refp->varp()].add(range.m_lo, range.m_hi);
                }
            });
        };
        const ActiveCollectVisitor blocks{nodep};
        for (AstNodeProcedure* const procp : blocks.m_procps) {
            if (keepsWriters(procp)) recordWrites(procp);
        }
        for (AstNodeProcedure* const procp : blocks.m_procps) {
            if (VN_IS(procp, Final)) continue;
            if (const AstAlways* const alwaysp = VN_CAST(procp, Always)) {
                const VAlwaysKwd kwd = alwaysp->keyword();
                if (kwd == VAlwaysKwd::ALWAYS_COMB || kwd == VAlwaysKwd::ALWAYS_LATCH
                    || kwd == VAlwaysKwd::ALWAYS_STAR || kwd == VAlwaysKwd::CONT_ASSIGN) {
                    continue;
                }
            }
            recordNbas(procp);
        }
        // Those in functions such a procedure may call are its, as in V3Delayed's call graph
        std::unique_ptr<V3CallTargets> callTargetsp;  // Built when first needed
        const auto callTargets = [&]() -> const V3CallTargets& {
            if (!callTargetsp) callTargetsp = V3CallTargets::build();
            return *callTargetsp;
        };
        std::vector<AstCFunc*> dpiExportps;
        bool funcNbas = false;  // Whether any function has an NBA, or writes what one writes
        for (AstCFunc* const funcp : blocks.m_funcps) {
            if (funcp->dpiExportImpl()) dpiExportps.push_back(funcp);
            funcNbas = funcNbas || funcp->exists([](const AstAssignDly*) {
                return true;
            }) || funcp->exists([&](const AstNodeVarRef* refp) {
                return !refp->access().isReadOnly() && m_nbaVarps.count(refp->varp());
            }) || funcp->exists([&](const AstMemberRef* refp) {
                return !refp->access().isReadOnly() && m_nbaVarps.count(refp->varp());
            });
        }
        std::unordered_set<const AstCFunc*> ffFuncps;
        if (funcNbas) {
            std::vector<AstNode*> rootps;
            for (AstNodeProcedure* const procp : blocks.m_procps) {
                if (keepsWriters(procp)) rootps.push_back(procp);
            }
            ffFuncps = calledFuncs(rootps, callTargets, dpiExportps, m_statFfCallEdges);
        }
        for (AstCFunc* const funcp : blocks.m_funcps) recordNbas(funcp);
        for (const AstCFunc* const funcp : ffFuncps) recordWrites(const_cast<AstCFunc*>(funcp));
        for (auto& pair : m_nbaVscpRanges) {
            pair.second.build();
            m_nbaVscpsOfVar[pair.first->varp()].push_back(pair.first);
        }
        for (auto& pair : m_nbaVscpUnions) pair.second.build();
        for (auto& pair : m_nbaHandleRanges) pair.second.build();
        for (auto& pair : m_keptVscpRanges) pair.second.build();
        for (auto& pair : m_keptHandleRanges) pair.second.build();
        // The top scope is under the AstTopScope, the others are under their modules
        addWriters(nodep->topScopep()->scopep());
        for (AstNodeModule* const modp : nodep->modulespList()) {
            for (AstNode* const stmtp : modp->stmtspList()) {
                if (AstScope* const scopep = VN_CAST(stmtp, Scope)) addWriters(scopep);
            }
        }
        decideKept(blocks, callTargets, dpiExportps, funcNbas);
        iterate(nodep);
    }
    ~ActiveVisitor() override {
        V3Stats::addStat("Optimizations, Active, always made combinational", m_statComb);
        V3Stats::addStat("Active, always not combinational, writes NBA target", m_statNbaTarget);
        V3Stats::addStat("Active, NBA target overlap queries", m_statOverlapQueries);
        V3Stats::addStat("Active, NBA target overlap search steps", m_statOverlapSteps);
        V3Stats::addStat("Active, steps finding writers of a shared part", m_statMultiSteps);
        V3Stats::addStat("Active, call edges finding what always_ff calls", m_statFfCallEdges);
        V3Stats::addStat("Active, call edges finding what combinational logic calls",
                         m_statCombCallEdges);
    }
};

//######################################################################
// Pass 1: collect sample CFuncs and sampling events from covergroup class scopes

class CovergroupCollectVisitor final : public VNVisitor {
    // NODE STATE
    // Netlist:
    //  AstClass::user1p()  -> AstCFunc*.    The sample() CFunc for this covergroup class
    //  AstClass::user2p()  -> AstSenTree*.  Owned sampling event template (if any)

    // STATE
    AstClass* m_classp = nullptr;  // Current covergroup class context, or nullptr

    // VISITORS
    void visit(AstClass* nodep) override {
        if (!nodep->isCovergroup()) return;
        VL_RESTORER(m_classp);
        m_classp = nodep;
        iterateChildren(nodep);
    }

    void visit(AstScope* nodep) override { iterateChildren(nodep); }

    void visit(AstCFunc* nodep) override {
        if (!m_classp) return;
        if (nodep->isCovergroupSample()) m_classp->user1p(nodep);
    }

    void visit(AstCovergroup* nodep) override {
        // V3Covergroup guarantees: only supported-event covergroups survive to V3Active,
        // and they are always inside a covergroup class (so m_classp is set).
        // Unlink eventp from cgp so it survives cgp's deletion,
        // then store it in user2p for use during the second pass.
        m_classp->user2p(nodep->eventp()->unlinkFrBack());
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit CovergroupCollectVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~CovergroupCollectVisitor() override = default;
};

//######################################################################
// Pass 2: inject automatic sample() calls for covergroup instances

class CovergroupEventBindVisitor final : public VNVisitor {
    AstVarScope* const m_instancep;  // Variable scope for the covergroup instance being sampled
    std::unordered_set<const AstVar*> m_memberps;  // Non-static variables in the covergroup class

    void visit(AstVarRef* nodep) override {
        if (!m_memberps.count(nodep->varp())) return;
        FileLine* const fl = nodep->fileline();
        AstMemberRef* const memberRefp
            = new AstMemberRef{fl, new AstVarRef{fl, m_instancep, VAccess::READ}, nodep->varp()};
        memberRefp->access(nodep->access());
        nodep->replaceWith(memberRefp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    CovergroupEventBindVisitor(AstSenTree* eventp, AstClass* classp, AstVarScope* instancep)
        : m_instancep{instancep} {
        classp->foreachMember([&](AstClass* const, AstVar* const varp) {  //
            m_memberps.emplace(varp);
        });
        iterate(eventp);
    }
    ~CovergroupEventBindVisitor() override = default;
};

class CovergroupInjectVisitor final : public VNVisitor {
    // NODE STATE  (set by CovergroupCollectVisitor, consumed here)
    //  AstClass::user1p()  -> AstCFunc*.    The sample() CFunc for this covergroup class
    //  AstClass::user2p()  -> AstSenTree*.  Owned sampling event template (if any)

    // STATE
    ActiveNamer m_namer;  // Reuse active naming infrastructure

    // VISITORS
    void visit(AstScope* nodep) override {
        m_namer.main(nodep);  // Initialize active naming for this scope
        iterateChildren(nodep);
    }

    void visit(AstVarScope* nodep) override {
        // Get the underlying var
        AstVar* const varp = nodep->varp();
        UASSERT_OBJ(varp, nodep, "AstVarScope must have non-null varp");

        // Check if the variable is of covergroup class type
        const AstNodeDType* const dtypep = varp->dtypep();
        UASSERT_OBJ(dtypep, nodep, "AstVar must have non-null dtypep after V3Width");

        const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
        if (!classRefp) return;

        AstClass* const classp = classRefp->classp();

        // Check if this covergroup has an automatic sampling event
        AstSenTree* const eventp = VN_CAST(classp->user2p(), SenTree);
        if (!eventp) return;  // No automatic sampling for this covergroup

        // A static process cannot sample an instance that is a member of each object
        if (varp->isClassMember() && !varp->lifetime().isStatic()) {
            varp->v3warn(COVERIGN, "Unsupported: 'covergroup' clocking event of an instance "
                                   "held in a class member; no coverage sampled");
            return;
        }

        // V3Covergroup guarantees every supported-event covergroup has a registered sample CFunc
        AstCFunc* const sampleCFuncp = VN_AS(classp->user1p(), CFunc);
        UASSERT_OBJ(sampleCFuncp, nodep,
                    "No sample() CFunc found for covergroup " << classp->name());

        // Create a VarRef to the covergroup instance for the method call
        FileLine* const fl = nodep->fileline();
        AstVarRef* const varrefp = new AstVarRef{fl, nodep, VAccess::READ};

        // Create the CMethodCall to sample()
        // Note: We don't pass arguments in argsp since vlSymsp is passed via argTypes
        AstCMethodCall* const cmethodCallp
            = new AstCMethodCall{fl, varrefp, sampleCFuncp, nullptr};

        cmethodCallp->dtypeSetVoid();
        cmethodCallp->argTypes("vlSymsp");

        // Clone the sensitivity for this active block. References to covergroup members need
        // to select through this particular instance; all other VarRefs retain the VarScopes
        // resolved by V3Scope.
        AstSenTree* senTreep = eventp->cloneTree(false);
        CovergroupEventBindVisitor{senTreep, classp, nodep};

        // Get or create the AstActive node for this sensitivity
        // senTreep is a template used by getActive() which clones it into the AstActive;
        // delete it afterwards as it is not added to the AST directly.
        AstActive* const activep = m_namer.getActive(fl, senTreep);
        VL_DO_DANGLING(pushDeletep(senTreep), senTreep);

        // Wrap the sample() call in an AstAlways so SchedPartition handles it
        // via visit(AstNodeProcedure*) like any other clocked always block.
        activep->addProcsp(
            new AstAlways{fl, VAlwaysKwd::ALWAYS_FF, nullptr, cmethodCallp->makeStmt()});
    }

    void visit(AstClass* nodep) override {
        iterateChildren(nodep);
        // Delete the owned sampling event template stored during collection
        if (AstSenTree* const eventp = VN_CAST(nodep->user2p(), SenTree)) {
            VL_DO_DANGLING(pushDeletep(eventp), eventp);
        }
    }

    void visit(AstActive*) override {}  // Don't iterate into actives
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit CovergroupInjectVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~CovergroupInjectVisitor() override = default;
};

//######################################################################
// Active class functions

void V3Active::activeAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { ActiveVisitor{nodep}; }  // Destruct before checking
    if (v3Global.useCovergroup()) {
        // Add automatic covergroup sampling in two focused passes.
        // user1p/user2p on AstClass span both passes; guards must outlive both visitors.
        const VNUser1InUse user1InUse;
        const VNUser2InUse user2InUse;
        CovergroupCollectVisitor{nodep};  // Pass 1: collect CFuncs and events into user#p
        CovergroupInjectVisitor{nodep};  // Pass 2: inject sample() calls, delete user2p events
    }
    V3Global::dumpCheckGlobalTree("active", 0, dumpTreeEitherLevel() >= 3);
}
