// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: NFA-based multi-cycle SVA assertion evaluation
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2005-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
// V3AssertNfa's Transformations:
//
//  - Lower the local variable assignments of match items into temps read
//    through $past.
//  - Convert multi-cycle SVA sequences/properties into NFA graphs.
//  - Attach inherited assertion clocks before moving sampled-value functions.
//  - Emit module-level state registers driven by AstAlways blocks.
//  - Replace converted assertions with combinational match/reject checks
//    so V3AssertPre sees no multi-cycle SExpr (unsupported ones fall through).
//
//  Members marked OWNED hold an AST tree this pass allocated and must delete;
//  they are not linked into the netlist.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3AssertNfa.h"

#include "V3Assert.h"
#include "V3Const.h"
#include "V3ConstPool.h"
#include "V3Graph.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"

#include <bitset>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// NFA Graph Data Structures (V3Graph-derived per upstream convention)

namespace {

// A local variable read per attempt: a read of a value assigned on the single thread of fixed
// cycle delays from the attempt start, made after a range delay or in a composite operator, so
// a constant number of cycles from its assignment only for one attempt. The read is a reference
// to a marker variable until the lowering per attempt replaces it, for the attempt of each age,
// with $past of the temp computing the value (see AssertNfaMatchItemVisitor); a property not
// lowered per attempt reports it unsupported.
struct SvaAttemptLocal final {
    AstVar* tempp;  // Temp computing the value every cycle
    uint32_t cycle;  // Cycle of the attempt it is assigned in
    const AstNode* nodep;  // Where it became untimed, for the message
    std::string msg;  // The message reporting it unsupported
};
using SvaAttemptLocals = std::unordered_map<const AstVar*, SvaAttemptLocal>;
// Of the pass, null outside it
SvaAttemptLocals* s_attemptLocalsp = nullptr;
// Whether nodep reads a local variable per attempt
bool readsAttemptLocal(const AstNode* nodep) {
    if (!s_attemptLocalsp || s_attemptLocalsp->empty()) return false;
    return nodep->exists(
        [](const AstVarRef* refp) { return s_attemptLocalsp->count(refp->varp()) != 0; });
}

class SvaStateVertex;

// Per-vertex algorithm data, stored via V3GraphVertex::userp() during lowering
struct SvaVertexData final {
    AstVar* stateVarp = nullptr;  // NBA state register for this vertex
    AstVar* delayRingVarp = nullptr;  // Packed occupancy bits or per-slot match counts
    AstVar* delayRingHeadVarp
        = nullptr;  // Cached outgoing slot; isolates readers from in-place writes
    AstVar* delayRingIdxVarp = nullptr;  // Next slot written in delayRingVarp
    AstVar* delayRingLiveCountVarp = nullptr;  // Number of threads in delayRingVarp
    AstVar* delayRingWrappedVarp = nullptr;  // All slots written since the last clear
    AstVar* doneLVarp = nullptr;  // SAnd LHS done-latch
    AstVar* doneRVarp = nullptr;  // SAnd RHS done-latch
    AstNodeExpr* stateSigp = nullptr;  // Combinational state signal; OWNED during lowering
    AstNodeExpr* stateCountSigp = nullptr;  // Cover-sequence match count; OWNED during lowering
    AstNodeExpr* stateCountOverflowSigp = nullptr;  // Count overflow; OWNED during lowering
    std::vector<AstNodeExpr*> impliedGuardps;  // Guards holding whenever the vertex is active
    bool delayRingCounts = false;  // Ring slots hold thread counts
    bool stateCounts = false;  // stateVarp holds a thread count, not a bit
    bool needsReg = false;  // True if vertex has incoming clocked edge
};

// NFA state vertex -- one per NFA position in the sequence evaluation
class SvaStateVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(SvaStateVertex, V3GraphVertex)
public:
    // True if this is the sequence-match terminal vertex
    bool m_isMatch = false;
    // Temporal guards the vertex is checked against, owned by SvaGraph; IEEE 1800-2023 16.9.9
    std::vector<AstNodeExpr*> m_guardps;
    // OWNED; of a ring of buildConsRepRangeTail, the repetition's operand, on which its threads go
    // on, rather than the last of m_guardps, which also holds on the tick they match
    AstNodeExpr* m_repGuardp = nullptr;
    // Nonzero for a ring-buffer vertex for ## delays.
    bool m_isFixedDelayRing = false;
    unsigned m_delayRingSize = 0;  // Number of ring slots. Range: max-min+1.
    AstNodeExpr* m_delayRingClearCondp = nullptr;  // local RHS for pure-boolean range
    // OWNED; of the wait ring of `##[M:$] b` in a property, the boolean b ending its attempts
    AstNodeExpr* m_unboundedWaitCondp = nullptr;
    AstNodeExpr* m_delayRingAdvanceCondp = nullptr;  // Advance only when this condition holds
    bool m_replayAbortReject = false;  // Compressed repetition needs per-thread abort replay
    // OWNED; enclosing-abort fire condition clearing state or suppressing guard rejection
    AstNodeExpr* m_abortClearp = nullptr;
    // OWNED; reject-abort fire condition rejecting all represented live threads
    AstNodeExpr* m_abortRejectp = nullptr;
    // Liveness terminal (IEEE weak semantics): reject must not fire from this source
    bool m_isUnbounded = false;
    bool m_neverMatches = false;  // Terminal whose link to the match vertex is never taken
    // Implication antecedent vertex: a dropped throughout guard ends the attempt without
    // a verdict, as a non-matching antecedent is vacuously true (IEEE 1800-2023 16.12.7)
    bool m_isAntecedent = false;
    // Temporal sequence AND combiner; IEEE 1800-2023 16.9.5
    bool m_isAndCombiner = false;
    SvaStateVertex* m_andLhsTermp = nullptr;  // LHS sub-NFA terminal vertex
    SvaStateVertex* m_andRhsTermp = nullptr;  // RHS sub-NFA terminal vertex
    AstNodeExpr* m_andLhsCondp = nullptr;  // OWNED; LHS final condition (may be nullptr)
    AstNodeExpr* m_andRhsCondp = nullptr;  // OWNED; RHS final condition (may be nullptr)
    // Both operand matches of one attempt end on the same tick, so no done-latch is needed
    bool m_andAligned = false;
    // Reject sink for SAnd rejectOnFail wiring; not a state-signal source
    bool m_isRejectSink = false;
    bool m_isAcceptSink = false;  // Reached when an accept_on accepts, a match of its operand
    // Vertex of a strong s_always[m:n] attempt: if its state is still set at
    // end-of-simulation the universal-quantifier window never completed, which is
    // a liveness failure (IEEE 1800-2023 16.12.11 strong semantics).
    bool m_strongPending = false;
    // With m_strongPending, its threads are each of one match of the antecedent, so with an
    // antecedent of one match their count is the attempts pending at the end of simulation
    bool m_pendingAttemptThreads = false;

    // CONSTRUCTORS
    explicit SvaStateVertex(V3Graph* graphp)
        : V3GraphVertex{graphp} {}
    ~SvaStateVertex() override {
        if (m_repGuardp) VL_DO_DANGLING(m_repGuardp->deleteTree(), m_repGuardp);
        if (m_delayRingClearCondp)
            VL_DO_DANGLING(m_delayRingClearCondp->deleteTree(), m_delayRingClearCondp);
        if (m_unboundedWaitCondp)
            VL_DO_DANGLING(m_unboundedWaitCondp->deleteTree(), m_unboundedWaitCondp);
        if (m_delayRingAdvanceCondp)
            VL_DO_DANGLING(m_delayRingAdvanceCondp->deleteTree(), m_delayRingAdvanceCondp);
        if (m_abortClearp) VL_DO_DANGLING(m_abortClearp->deleteTree(), m_abortClearp);
        if (m_abortRejectp) VL_DO_DANGLING(m_abortRejectp->deleteTree(), m_abortRejectp);
        if (m_andLhsCondp) VL_DO_DANGLING(m_andLhsCondp->deleteTree(), m_andLhsCondp);
        if (m_andRhsCondp) VL_DO_DANGLING(m_andRhsCondp->deleteTree(), m_andRhsCondp);
    }
    // METHODS
    // LCOV_EXCL_START -- Graphviz dump only
    string name() const override {
        string name = "s" + cvtToStr(color());
        if (m_delayRingSize) {
            name += "\\n";
            name += m_isFixedDelayRing ? "fixed chain " : "range chain ";
            name += cvtToStr(m_delayRingSize) + " slots";
        }
        return name;
    }
    string dotColor() const override {
        if (m_isMatch) return "red";
        if (m_delayRingSize) return "blue";
        if (m_isAndCombiner) return "purple";
        return "black";
    }
    // LCOV_EXCL_STOP
    // Access per-vertex algorithm data (valid only during lowering phase)
    SvaVertexData* datap() const { return static_cast<SvaVertexData*>(userp()); }
};

// NFA transition edge -- clocked (##1) or combinational link (##0)
class SvaTransEdge final : public V3GraphEdge {
    VL_RTTI_IMPL(SvaTransEdge, V3GraphEdge)
public:
    AstNodeExpr* m_condp;  // Transition condition; nullptr = unconditional; OWNED
    // Temporal guards scoping this edge, owned by SvaGraph. Lowering ANDs into m_condp the
    // ones the source state does not already imply.
    std::vector<AstNodeExpr*> m_guardps;
    bool m_consumesCycle;  // true = clocked edge (##1), false = link (##0/boolean)
    // Reject when source is active and condp is false; set only on
    // outermost required-step Link
    bool m_rejectOnFail = false;
    // Optional dynamic condition vertex for m_rejectOnFail. Used when the
    // success condition is another NFA state rather than a static expression.
    SvaStateVertex* m_condVtxp = nullptr;
    bool m_abortReject = false;  // m_rejectOnFail edge rejecting a live thread on an abort
    // Acceptance of the threads of a delay ring not at its output, which the final condition
    // accepts, see SvaNfaBuilder::buildAbortOn
    bool m_acceptsRingInner = false;

    // CONSTRUCTORS
    SvaTransEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top, AstNodeExpr* condp,
                 bool consumesCycle)
        : V3GraphEdge{graphp, fromp, top, /*weight=*/1}
        , m_condp{condp}
        , m_consumesCycle{consumesCycle} {}
    ~SvaTransEdge() override {
        if (m_condp) VL_DO_DANGLING(m_condp->deleteTree(), m_condp);
    }
    // METHODS
    // AND condp, which may be nullptr, into the transition condition, taking ownership
    void andCond(FileLine* const flp, AstNodeExpr* const condp) {
        if (!condp) return;
        m_condp = m_condp ? new AstLogAnd{flp, m_condp, condp} : condp;
    }
    // LCOV_EXCL_START -- Graphviz dump only
    string dotLabel() const override { return m_consumesCycle ? "##1" : "link"; }
    string dotStyle() const override { return m_consumesCycle ? "" : "dashed"; }
    // LCOV_EXCL_STOP
    // Typed accessors for NFA vertices
    SvaStateVertex* fromVtxp() const { return static_cast<SvaStateVertex*>(fromp()); }
    SvaStateVertex* toVtxp() const { return static_cast<SvaStateVertex*>(top()); }
};

// NFA graph container
class SvaGraph final {
public:
    V3Graph m_graph;  // Owns all vertices and edges
    SvaStateVertex* m_startVertexp = nullptr;  // Trigger/start vertex
    SvaStateVertex* m_matchVertexp = nullptr;  // Sequence-match terminal vertex
    std::vector<SvaStateVertex*> m_vacuousVertices;  // Vacuous success terminal per implication
    // A repetition of a boolean after a ranged delay, checked by counting the attempts reaching
    // the delay; see SvaNfaLowering::newRepetitionCounterFailsp
    struct RepCounter final {
        SvaStateVertex* startp;  // Active on the tick an attempt starts its first candidate
        unsigned range;  // Its candidates start from 0 to range ticks after that tick
        unsigned count;  // Iterations of the boolean that match a candidate
        AstNodeExpr* exprp;  // The boolean, sampled; owned
        bool queued;  // Too long for a ring, see SvaNfaLowering::newRepetitionQueueFailsp
    };
    std::vector<RepCounter> m_repCounters;
    VNDeleter m_deleter;  // Deletes the temporal guard expressions
    bool m_lowered = false;  // Lowering folded the guards into the edge conditions

    SvaGraph() = default;
    VL_UNCOPYABLE(SvaGraph);
    ~SvaGraph() {
        for (RepCounter& counter : m_repCounters) {
            if (counter.exprp) VL_DO_DANGLING(counter.exprp->deleteTree(), counter.exprp);
        }
    }
    // Take ownership of a temporal guard
    AstNodeExpr* addGuard(AstNodeExpr* const guardp) {
        m_deleter.pushDeletep(guardp);
        return guardp;
    }

    // Create a new state vertex
    SvaStateVertex* createStateVertex() { return new SvaStateVertex{&m_graph}; }
    // Create the match terminal vertex
    SvaStateVertex* createMatchVertex() {
        SvaStateVertex* const vtxp = createStateVertex();
        vtxp->m_isMatch = true;
        m_matchVertexp = vtxp;
        return vtxp;
    }
    // Add a clocked transition edge (##1)
    SvaTransEdge* addClockedEdge(SvaStateVertex* fromp, SvaStateVertex* top,
                                 AstNodeExpr* condp = nullptr) {
        return new SvaTransEdge{&m_graph, fromp, top, condp, /*consumesCycle=*/true};
    }
    // Add a combinational link (##0 / boolean condition)
    SvaTransEdge* addLink(SvaStateVertex* fromp, SvaStateVertex* top,
                          AstNodeExpr* condp = nullptr) {
        return new SvaTransEdge{&m_graph, fromp, top, condp, /*consumesCycle=*/false};
    }
    // Collect all edges into a flat vector for iteration.
    // Used by the lowering phase which needs global edge scans.
    std::vector<const SvaTransEdge*> allEdges() const {
        std::vector<const SvaTransEdge*> result;
        for (const V3GraphVertex& vtxr : m_graph.vertices()) {
            for (const V3GraphEdge& edger : vtxr.outEdges()) {
                result.push_back(static_cast<const SvaTransEdge*>(&edger));
            }
        }
        return result;
    }
};

//######################################################################
// Builder result: terminal vertex + optional final condition (match Link condition).
struct BuildResult final {
    SvaStateVertex* termVertexp;  // Primary terminal; contributes to both match and reject
    AstNodeExpr* finalCondp;  // nullptr = unconditional
    // Mid-window sources for range delays (pure boolean RHS): match-only (isUnbounded)
    std::vector<SvaStateVertex*> midSources;
    bool errorEmitted = false;  // Builder already emitted specific error; skip generic
    // For cover_sequence: when true, midSources already enumerate every
    // end-of-match, so wireMatchAndMidSources must NOT add the main
    // termVtxp -> matchVertex Link (would double-count via the merge vertex).
    bool termIsMidMerge = false;
    bool valid() const { return termVertexp != nullptr; }
    static BuildResult fail(bool errored = false) { return {nullptr, nullptr, {}, errored}; }
    static BuildResult failWithError() { return {nullptr, nullptr, {}, true}; }
};

// A sequence of bounded length in a property lowered per attempt, see
// SvaNfaLowering::lowerAttemptSeq
struct SvaAttemptSeq final {
    enum class Kind : uint8_t { BOOL, CAT, REP, OR, AND, INTERSECT };
    Kind kind = Kind::BOOL;
    AstNodeExpr* condp = nullptr;  // Boolean, true if null
    std::unique_ptr<SvaAttemptSeq> lhsp;  // Operand, first operand of a concatenation if any
    std::unique_ptr<SvaAttemptSeq> rhsp;  // Second operand
    int minCount = 0;  // Concatenation: least delay; repetition: least iterations
    int maxCount = 0;  // Concatenation: most delay; repetition: most iterations
    int minLen = 0;  // Ticks from its start to its earliest match
    int maxLen = 0;  // Ticks from its start to its latest match
    bool pairs = false;  // Has an 'and' or 'intersect'
    bool varLenAnd = false;  // Has an 'and' or 'intersect' with an operand of variable length
    // Concatenation `lhs ##[0:K] 1` in an 'intersect' bounding its length below K: a match of
    // lhs holds on every later tick
    bool untilEnd = false;
    // Antecedent of an implication split by the lengths of its matches: the expression of it,
    // lowered once for all of them
    const AstNodeExpr* sharedp = nullptr;
};

// An operator tree of a property whose operands each resolve within a fixed number of ticks of
// the attempt start, so the attempts in flight differ by their start tick, see
// SvaNfaLowering::lowerAttempts
struct SvaAttemptNode final {
    enum class Kind : uint8_t { SEQUENCE, IMPLICATION, NOT, AND, OR, ACCEPT, REJECT };
    Kind kind = Kind::SEQUENCE;
    AstNodeExpr* condp = nullptr;  // Boolean antecedent of an implication, condition of an abort
    std::map<int, std::vector<AstNodeExpr*>> checks;  // Sequence: boolean checks by tick offset
    // Implication: checks by tick offset of an antecedent of more than one tick
    std::map<int, std::vector<AstNodeExpr*>> antChecks;
    // Implication: antecedent of variable length restricted to antLen ticks, instead of antChecks
    std::unique_ptr<SvaAttemptSeq> antSeqp;
    int antLen = 0;  // Implication: ticks from its start to the match of its antecedent
    std::unique_ptr<SvaAttemptSeq> seqp;  // Sequence not of fixed checks, instead of checks
    std::unique_ptr<SvaAttemptNode> lhsp;  // Operand, consequent of an implication
    std::unique_ptr<SvaAttemptNode> rhsp;  // Second operand of 'and' and 'or'
    int delay = 0;  // Implication: ticks from its start to the start of its consequent
    bool followedBy = false;  // Implication: a followed-by, failing without its antecedent
    // The 'and' or 'or' of the implications of the lengths of one antecedent, as one implication
    bool lengthsJoin = false;
    // Implication not split as its antecedent has more lengths, is longer, or makes more
    // ticks of implications, than an implication is split by: the implication, an error in
    // another property operator
    const AstImplication* overLimitp = nullptr;
    enum class OverLimit : uint8_t { LENGTHS, LATENCY, TICKS };
    OverLimit overLimit = OverLimit::LENGTHS;  // Implication not split: the limit exceeded
    int latency = 0;  // Ticks from its start to the last tick it can resolve on
    // Most ticks of latency of a property lowered per attempt, a vector bit for each
    static constexpr int MAX_LATENCY = 255;
};

// Parser-marked SAnd of overlapped implications: a property if/else/case.
static bool hasPropertyControlConjunction(const AstNodeExpr* nodep) {
    return nodep->exists([](const AstSAnd* andp) { return andp->propertyControl(); });
}

static AstConst* newTypedConstp(FileLine* const flp, const AstNodeDType* const dtypep,
                                const uint32_t value) {
    AstConst* const constp = new AstConst{flp, AstConst::DTyped{}, dtypep};
    constp->num().setLong(value);
    return constp;
}

static AstNodeExpr* sampled(AstNodeExpr* exprp) {
    return new AstSampled{exprp->fileline(), exprp, exprp->dtypep(), true};
}

// $sampled clone of condp, nullptr if condp is nullptr
static AstNodeExpr* sampledClone(AstNodeExpr* condp) {
    return condp ? sampled(condp->cloneTreePure(false)) : nullptr;
}

// AND of $sampled clones of condps[startIdx..], nullptr if there are none
static AstNodeExpr* sampledConjunction(FileLine* flp, const std::vector<AstNodeExpr*>& condps,
                                       size_t startIdx = 0) {
    AstNodeExpr* resultp = nullptr;
    for (size_t i = startIdx; i < condps.size(); ++i) {
        AstNodeExpr* const sp = sampledClone(condps[i]);
        resultp = resultp ? new AstLogAnd{flp, resultp, sp} : sp;
    }
    return resultp;
}

static VAssertCtlQuery assertPassOnQuery(bool vacuous) {
    return vacuous ? VAssertCtlQuery::PASS_VACUOUS : VAssertCtlQuery::PASS_NONVACUOUS;
}

static AstNodeExpr* assertOnCond(AstVar* statep, FileLine* flp, VAssertType type,
                                 VAssertDirectiveType directiveType) {
    if (!v3Global.opt.assertOn()) return new AstConst{flp, AstConst::BitFalse{}};
    return V3AssertCommon::newAssertCtlGetp(flp, VAssertCtlQuery::ON, type, directiveType, statep);
}

static AstNodeExpr* assertKillGet(AstVar* statep, FileLine* flp, VAssertType type,
                                  VAssertDirectiveType directiveType) {
    return V3AssertCommon::newAssertCtlGetp(flp, VAssertCtlQuery::KILL, type, directiveType,
                                            statep);
}

static AstNodeExpr* assertPassOnCond(AstVar* statep, FileLine* flp, VAssertType type,
                                     VAssertDirectiveType directiveType, bool vacuous) {
    UASSERT(static_cast<int>(directiveType) & VAssertDirectiveType::SV_MASK,
            "Non-directive NFA must not install assertion action controls");
    if (!v3Global.opt.assertOn()) return new AstConst{flp, AstConst::BitFalse{}};
    return V3AssertCommon::newAssertCtlGetp(flp, assertPassOnQuery(vacuous), type, directiveType,
                                            statep);
}

static AstNodeExpr* assertFailOnCond(AstVar* statep, FileLine* flp, VAssertType type,
                                     VAssertDirectiveType directiveType) {
    UASSERT(static_cast<int>(directiveType) & VAssertDirectiveType::SV_MASK,
            "Non-directive NFA must not install assertion action controls");
    if (!v3Global.opt.assertOn()) return new AstConst{flp, AstConst::BitFalse{}};
    return V3AssertCommon::newAssertCtlGetp(flp, VAssertCtlQuery::FAIL_ON, type, directiveType,
                                            statep);
}

// exprp, a copy of conditions the lowering of a property evaluates, without the sequence match
// items of its conditions (IEEE 1800-2023 16.10), so that evaluating the copy does not run them
// again. Takes ownership.
static AstNodeExpr* withoutMatchItemsp(AstNodeExpr* exprp) {
    if (!exprp) return nullptr;
    std::vector<AstExprStmt*> itemps;
    exprp->foreach([&](AstExprStmt* itemp) {
        if (itemp->matchItems()) itemps.push_back(itemp);
    });
    // Inner ones first, as an outer one's statements are deleted with it
    for (auto it = itemps.rbegin(); it != itemps.rend(); ++it) {
        AstExprStmt* const itemp = *it;
        AstNodeExpr* const resultp = itemp->resultp()->unlinkFrBack();
        if (itemp == exprp) {
            exprp = resultp;
        } else {
            itemp->replaceWith(resultp);
        }
        VL_DO_DANGLING(itemp->deleteTree(), itemp);
    }
    return exprp;
}

static AstNodeStmt* newIfAssertFailOn(AstVar* statep, AstNodeStmt* bodyp,
                                      VAssertDirectiveType directiveType, VAssertType type) {
    FileLine* const flp = bodyp->fileline();
    AstNodeExpr* const condp = assertFailOnCond(statep, flp, type, directiveType);
    AstIf* const ifp = new AstIf{flp, condp, bodyp};
    ifp->isBoundsCheck(true);
    ifp->user1(true);
    return ifp;
}

static AstAlways* newAssertAlways(FileLine* flp, VAlwaysKwd kwd, AstSenTree* sentreep,
                                  AstNodeStmt* bodyp) {
    AstAlways* const alwaysp = new AstAlways{flp, kwd, sentreep, bodyp};
    alwaysp->foreach([](AstNodeVarRef* nodep) {
        nodep->fileline()->modifyWarnOff(V3ErrorCode::SYNCASYNCNET, true);
    });
    return alwaysp;
}

// True if nodep is a global clocking future sampled value function (IEEE 1800-2023 16.9.4)
static bool isFutureValueFn(const AstNode* nodep) {
    return VN_IS(nodep, Future) || VN_IS(nodep, Rising) || VN_IS(nodep, Falling)
           || VN_IS(nodep, Steady);
}

// Return the fail action of an assertion without one
static AstNodeStmt* newDefaultFailp(FileLine* flp, AstNodeModule* modp, const string& message) {
    // V3Assert turns the DT_ERROR display into the standard "Assertion failed in %m"
    AstDisplay* const dispp
        = new AstDisplay{flp, VDisplayType::DT_ERROR, message, nullptr, nullptr};
    dispp->fmtp()->timeunit(modp->timeunit());
    AstNodeStmt* const stmtsp = dispp;
    if (v3Global.opt.stopFail()) stmtsp->addNext(new AstStop{flp, false});
    return stmtsp;
}

// Prepend stmtsp, the pass actions of attempts passing on a tick when another attempt fails, to
// the fail action, which finishDirective gave an assertion without 'else'
static void prependFailAction(AstAssert* assertp, AstNodeStmt* stmtsp) {
    UASSERT_OBJ(assertp->failsp(), assertp, "Assertion without a fail action");
    if (!assertp->failsGated()) {
        AstNodeStmt* const failsp = assertp->failsp()->unlinkFrBackWithNext();
        // The fail control applies to the fail action only (IEEE 1800-2023 20.11), so it is
        // gated here instead of by V3Assert
        assertp->addFailsp(newIfAssertFailOn(assertp->controlVarp(), failsp, assertp->directive(),
                                             assertp->userType()));
        assertp->failsGated(true);
    }
    assertp->prependFailsp(stmtsp);
}

//######################################################################
// NFA Builder

// True if a node has a multi-cycle sequence or property expression in it
static bool hasMultiCycleExpr(const AstNode* nodep) {
    return nodep->exists([](const AstNodeExpr* np) { return np->isMultiCycleSva(); });
}

class SvaNfaBuilder final {
    SvaGraph& m_graph;  // NFA graph being built
    AstNodeModule* const m_modp;  // Module to receive hoisted sampled-prop temps
    V3UniqueNames& m_propTempNames;  // Module-shared temp-var name source
    std::vector<AstNodeExpr*> m_temporalGuardStack;  // Guards active across nested temporal states
    // Of buildConsRepRangeTail, the repetition's operand, see SvaStateVertex::m_repGuardp
    AstNodeExpr* m_repGuardp = nullptr;
    // Outer abort conditions, AND-ed as !cond into inner abort edges
    // (IEEE 1800-2023 16.12.14 outer-wraps-inner).
    std::vector<AstNodeExpr*> m_outerAbortStack;
    // [i]: with its abort condition m_outerAbortStack[i], $sampled() that no abort of
    // m_outerAbortStack[0..i] fires, see sampledOuterQuiet
    std::vector<std::pair<const AstNodeExpr*, AstVar*>> m_abortQuietVarps;
    bool m_abortChainBody = false;  // Building the body of an abort that is itself an abort
    size_t m_abortsBuilt = 0;  // Aborts built, to tell if a body has one
    size_t m_statAbortCondNodes = 0;  // Nodes of abort conditions added to the NFA
    bool m_inUnboundedScope = false;  // Sticky: nodes created after inherit liveness
    bool m_inAndCombiner = false;  // Building an operand of buildAndCombiner
    // Sticky: a miss of one candidate rejects the attempt, after a ranged delay that does not
    // reject once all its candidates miss, or a repetition without a maximum. This may count an
    // attempt more than once, but never misses its failure.
    bool m_candidateMissRejects = false;
    // Sticky: after an unbounded cycle delay, whose later candidates can still match
    bool m_afterUnboundedDelay = false;
    // Body of the property, or consequent after an antecedent of a fixed length, so that each of
    // its attempts starts on a tick of its own
    const AstNodeExpr* m_attemptRootp = nullptr;
    // The whole sequence of the attempts, as `f[*m:$] ##1 g`, lowered by buildUnboundedRepTail
    const AstSExpr* m_repTailRootp = nullptr;
    bool m_markStrongPending = false;  // Mark new vertices as strong s_always in-window
    bool m_countsPasses = false;  // Its pass action runs, or its passes are failures
    bool m_variableAntecedent = false;  // After an antecedent of variable length
    bool m_countsThreads = false;  // `b or p` at the top, counting the threads of an attempt
    // A negated abort at the top, counting its acceptances at the end of its body by the final
    // condition, see buildAbortOn
    bool m_acceptsByFinal = false;
    // A cover only records matches, so a pending obligation at $finish is not a failure
    bool m_noEosFailure = false;
    // Negated: a strong obligation pending at end-of-simulation makes the property hold
    // (IEEE 1800-2023 16.12.3)
    bool m_isNegated = false;
    // IEEE 1800-2023 16.14.3 cover sequence: each end-of-match fires the action,
    // not just the first. Builder builds parallel-branch (no first-match-wins)
    // topology when true. Default false preserves cover_property semantics.
    bool m_isCoverSeq = false;
    // Unsupported endpoint topology must reject, not ignore, or the wait hangs
    bool m_isSeqEvent = false;
    bool m_inSequencePrefix = false;  // Prefix composition does not preserve every endpoint
    // The RepetitionFlags of the prefixes of the elements of a sequence, see prefixRepetitions,
    // handed by the building of an element to that of its prefix, see buildSExpr
    struct PrefixReps final {
        const AstSExpr* elemp = nullptr;  // The element handed to
        const std::vector<uint8_t>* flagsp = nullptr;  // Of the elements, the last first
        size_t index = 0;  // Of elemp in flagsp
    };
    PrefixReps m_handedPrefixReps;
    bool m_wantBoolLeaf = false;  // Building a |-> / |=> or top-level body (see buildOrMerge)
    bool m_isDeclarative = false;  // Directive outside any procedure
    // Building an implication antecedent, which cannot fail, and every match of which counts
    bool m_inAntecedent = false;
    // Building the consequent of an antecedent with a zero-minimum repetition, whose empty
    // match is not filtered (see buildImplicationEdges)
    bool m_inEmptyMatchConsequent = false;
    // Building a sequence 'or' that only records matches (see buildOrMerge)
    bool m_inMergeOr = false;
    bool m_atRootOr = false;  // Building the 'or' at the root of the property (see buildOrMerge)
    const AstNodeExpr* m_rootp = nullptr;  // Root of the property being built
    // Building the end of a property body, after any sequence concatenation or implication, and
    // inside no other property operator (see buildExpr)
    bool m_atSeqEnd = true;
    bool m_trackVacuous = false;  // Record vacuous successes (they fail a negated assertion)
    // Building the outer operand of a variable-length 'within', which needs a vertex on every
    // tick of each thread, so no delay ring (see buildVarLenWithin)
    bool m_perTickVertices = false;
    unsigned m_depth = 0;  // Nesting of buildExpr
    unsigned m_maxDepth = 0;  // Deepest nesting of buildExpr, summed over properties in V3Stats

    struct RangeDelayRejectInfo final {
        SvaStateVertex* startp = nullptr;
        unsigned range = 0;
        int rhsLen = 0;
        // For a consecutive repetition of a boolean, its minimum count and the boolean (not
        // owned); see addRepetitionMonitor
        unsigned repCount = 0;
        AstNodeExpr* repExprp = nullptr;
    };

    void warnEndpointUnsupported(FileLine* flp, const string& what) const {
        if (m_isSeqEvent) {
            flp->v3warn(E_UNSUPPORTED,
                        "Unsupported: sequence used as an event control with " << what);
        } else {
            flp->v3warn(COVERIGN, "Ignoring unsupported: cover sequence with " << what);
        }
    }

    // Scope an edge by all active temporal guards (supports nesting)
    SvaTransEdge* scopeEdge(SvaTransEdge* const edgep) {
        edgep->m_guardps = m_temporalGuardStack;
        return edgep;
    }

    static unsigned getConstUInt(AstNodeExpr* exprp) {
        AstNodeExpr* const constp = V3Const::constifyEdit(exprp->cloneTreePure(false));
        const AstConst* const cp = VN_CAST(constp, Const);
        const unsigned val = cp ? cp->toUInt() : 0;
        VL_DO_DANGLING(constp->deleteTree(), constp);
        return val;
    }

    // Lengths of subexpressions, kept by a pass asking for those of nested operands
    using LengthCache = std::unordered_map<const AstNode*, int>;
    // Static fixed-length analysis: clock ticks from entry to terminal, or -1.
    // Used by SIntersect to verify IEEE 1800-2023 16.9.6 equal-length precondition.
    //
    // Supported:
    //  - Boolean leaf (default)              -> 0
    //  - AstSExpr with fixed cycle delay     -> pre + N + body
    //  - AstSExpr with range delay M==N      -> pre + N + body
    //  - AstSThroughout                      -> length of rhsp (the seq)
    //  - AstSConsRep [*N], N > 0             -> N * (length of exprp + 1) - 1
    // Unsupported (returns -1):
    //  - Range delays with M != N            -> variable
    //  - Unbounded waits ##[M:$]             -> infinite/variable
    //  - Ranged or zero ConsRep / SGotoRep / SAnd -> defer (rare in intersect)
    //  - SIntersect nested in SIntersect     -> defer
    //  - Property operands such as implications
    static int fixedLengthOf(AstNodeExpr* nodep, LengthCache* cachep) {
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (!delayp || !delayp->isCycleDelay()) return -1;
            unsigned delayCycles;
            if (delayp->isRangeDelay()) {
                if (delayp->isUnbounded()) return -1;  // LCOV_EXCL_LINE
                const unsigned minD = getConstUInt(delayp->lhsp());
                const unsigned maxD = getConstUInt(delayp->rhsp());
                if (minD != maxD) return -1;
                delayCycles = minD;
            } else {
                delayCycles = getConstUInt(delayp->lhsp());
            }
            int preLen = 0;
            if (AstNodeExpr* const prep = sexprp->preExprp()) {
                preLen = fixedLength(prep, cachep);
                if (preLen < 0) return -1;  // LCOV_EXCL_LINE
            }
            const int bodyLen = fixedLength(sexprp->exprp(), cachep);
            if (bodyLen < 0) return -1;  // LCOV_EXCL_LINE
            return preLen + delayCycles + bodyLen;
        }
        if (AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            return fixedLength(throughp->rhsp(), cachep);
        }
        if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            // IEEE 1800-2023 16.9.2: N back-to-back iterations of exprp; -1 if N is 0 or the
            // length of exprp varies
            // cppcheck-suppress knownConditionTrueFalse
            if (repp->unbounded() || repp->maxCountp()) return -1;
            const int count = static_cast<int>(getConstUInt(repp->countp()));
            return count * (fixedLength(repp->exprp(), cachep) + 1) - 1;
        }
        if (VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect)) {
            // An 'and' matches when the longer operand does, an 'intersect' only if both
            // operands have the same length (IEEE 1800-2023 16.9.5, 16.9.6)
            const AstSAnd* const andp = VN_CAST(nodep, SAnd);
            if (andp && andp->propertyControl()) return -1;
            const int lhsLen = fixedLength(VN_AS(nodep, NodeBiop)->lhsp(), cachep);
            const int rhsLen = fixedLength(VN_AS(nodep, NodeBiop)->rhsp(), cachep);
            if (lhsLen < 0 || rhsLen < 0 || (!andp && lhsLen != rhsLen)) return -1;
            return std::max(lhsLen, rhsLen);
        }
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            // Alternatives must share one end cycle; buildSWithin relies on
            // this to pair the OR with an SIntersect.
            const int lhsLen = fixedLength(orp->lhsp(), cachep);
            const int rhsLen = fixedLength(orp->rhsp(), cachep);
            if (lhsLen < 0 || rhsLen < 0 || lhsLen != rhsLen) return -1;
            return lhsLen;
        }
        if (AstSWithin* const withinp = VN_CAST(nodep, SWithin)) {
            // `seq1 within seq2` ends at seq2's end cycle (IEEE 16.9.10).
            const int lhsLen = fixedLength(withinp->lhsp(), cachep);
            const int rhsLen = fixedLength(withinp->rhsp(), cachep);
            if (lhsLen < 0 || rhsLen < 0 || lhsLen > rhsLen) return -1;
            return rhsLen;
        }
        // Plain boolean expression (no SVA constructs) -- 0 cycles.
        return isPlainBoolean(nodep) ? 0 : -1;
    }
    // The length of every match of nodep, as fixedLengthOf, kept in *cachep if given
    static int fixedLength(AstNodeExpr* nodep, LengthCache* cachep = nullptr) {
        if (!cachep) return fixedLengthOf(nodep, nullptr);
        // Not one emplace: the operands' lengths are inserted first, which may rehash
        const auto it = cachep->find(nodep);
        if (it != cachep->end()) return it->second;
        const int length = fixedLengthOf(nodep, cachep);
        cachep->emplace(nodep, length);
        return length;
    }

    // Contiguous match-length range [lo,hi] for an operand whose length varies
    // from AT MOST ONE ranged cycle delay; {-1,-1} otherwise. Drives the
    // variable-length `intersect` lowering (IEEE 1800-2023 16.9.6): more than
    // one ranged delay would make the per-length realization ambiguous, so it
    // is reported unsupported rather than mis-paired.
    // True if the operands of an 'intersect' have no length in common, so it never matches
    static bool noCommonLength(const AstSIntersect* nodep) {
        const int lhsLen = fixedLength(nodep->lhsp());
        const int rhsLen = fixedLength(nodep->rhsp());
        if (lhsLen >= 0 && rhsLen >= 0) return lhsLen != rhsLen;
        const std::pair<int, int> lhsRange = lengthRange(nodep->lhsp());
        const std::pair<int, int> rhsRange = lengthRange(nodep->rhsp());
        return lhsRange.first >= 0 && rhsRange.first >= 0
               && std::max(lhsRange.first, rhsRange.first)
                      > std::min(lhsRange.second, rhsRange.second);
    }
    static std::pair<int, int> lengthRange(AstNodeExpr* nodep) {
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (!delayp || !delayp->isCycleDelay()) return {-1, -1};
            std::pair<int, int> delayRange;
            if (delayp->isRangeDelay()) {
                if (delayp->isUnbounded()) return {-1, -1};
                const unsigned minD = getConstUInt(delayp->lhsp());
                const unsigned maxD = getConstUInt(delayp->rhsp());
                delayRange = {minD, maxD};
            } else {
                const unsigned d = getConstUInt(delayp->lhsp());
                delayRange = {d, d};
            }
            std::pair<int, int> preRange{0, 0};
            if (AstNodeExpr* const prep = sexprp->preExprp()) {
                preRange = lengthRange(prep);
                if (preRange.first < 0) return {-1, -1};
            }
            const std::pair<int, int> bodyRange = lengthRange(sexprp->exprp());
            if (bodyRange.first < 0) return {-1, -1};
            const int variableParts = (preRange.first != preRange.second)
                                      + (delayRange.first != delayRange.second)
                                      + (bodyRange.first != bodyRange.second);
            if (variableParts > 1) return {-1, -1};
            return {preRange.first + delayRange.first + bodyRange.first,
                    preRange.second + delayRange.second + bodyRange.second};
        }
        if (AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            return lengthRange(throughp->rhsp());
        }
        if (nodep->isMultiCycleSva()) return {-1, -1};
        return {0, 0};  // plain boolean -- 0 cycles
    }

    // Clone `operand` with its sole variable ranged cycle delay pinned so the
    // total match length is exactly `len`. `lo` is the operand's minimum length
    // (lengthRange().first). A fixed operand has no such delay and is returned
    // as a plain clone (callers only request its single achievable length).
    static AstNodeExpr* realizeAtLength(AstNodeExpr* operandp, int len, int lo) {
        AstNodeExpr* const clonep = operandp->cloneTreePure(false);
        AstDelay* rangeDelayp = nullptr;
        clonep->foreach([&](AstDelay* dp) {
            if (!rangeDelayp && dp->isRangeDelay() && !dp->isUnbounded()
                && getConstUInt(dp->lhsp()) != getConstUInt(dp->rhsp())) {
                rangeDelayp = dp;
            }
        });
        if (rangeDelayp) {
            FileLine* const flp = rangeDelayp->fileline();
            const unsigned pinned = getConstUInt(rangeDelayp->lhsp()) + (len - lo);
            AstNodeExpr* const oldMinp = rangeDelayp->lhsp();
            oldMinp->replaceWith(new AstConst{flp, pinned});
            VL_DO_DANGLING(oldMinp->deleteTree(), oldMinp);
            // Drop the max bound so it lowers as a fixed `##d`, not `##[d:d]`.
            AstNode* const oldMaxp = rangeDelayp->rhsp()->unlinkFrBack();
            VL_DO_DANGLING(oldMaxp->deleteTree(), oldMaxp);
        }
        return clonep;
    }

    // Cuts AST size from O(N * sizeof(exprp)) to O(N) + O(sizeof(exprp)) by
    // sharing a single `VarRef` across N check edges. Hoist also matches the
    // IEEE 1800-2023 16.9.9 "single preponed-region snapshot" semantic for
    // any exprp -- even an impure one would now evaluate exactly once per
    // clock instead of N times. Orphan temps from failed builds are unused
    // MODULETEMPs and are removed by V3Dead.
    AstVar* tryHoistSampled(AstNodeExpr* exprp, FileLine* flp, unsigned cloneCount) {
        constexpr unsigned kHoistThreshold = 2;
        if (cloneCount < kHoistThreshold) return nullptr;
        return newCombTemp(sampledClone(exprp), flp);
    }
    // A temporary assigned exprp
    AstVar* newCombTemp(AstNodeExpr* exprp, FileLine* flp) {
        AstVar* const tempVarp
            = new AstVar{flp, VVarType::MODULETEMP, m_propTempNames.get(exprp), exprp->dtypep()};
        tempVarp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(tempVarp);
        AstAssign* const assignp
            = new AstAssign{flp, new AstVarRef{flp, tempVarp, VAccess::WRITE}, exprp};
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, assignp));
        return tempVarp;
    }

    static AstNodeExpr* sampledRefOrClone(AstVar* hoistVarp, AstNodeExpr* exprp, FileLine* flp) {
        if (hoistVarp) return new AstVarRef{flp, hoistVarp, VAccess::READ};
        return sampledClone(exprp);
    }

    // Create vertex and inherit temporal guards from the current scope.
    SvaStateVertex* scopedCreateVertex() {
        SvaStateVertex* const vtxp = m_graph.createStateVertex();
        vtxp->m_guardps = m_temporalGuardStack;
        if (m_repGuardp) vtxp->m_repGuardp = m_repGuardp->cloneTreePure(false);
        if (m_inUnboundedScope) vtxp->m_isUnbounded = true;
        if (m_markStrongPending) vtxp->m_strongPending = true;
        return vtxp;
    }

    // Scope every edge/link by the current temporal guards.
    SvaTransEdge* guardedLink(SvaStateVertex* fromp, SvaStateVertex* top,
                              AstNodeExpr* condp = nullptr) {
        return scopeEdge(m_graph.addLink(fromp, top, condp));
    }
    SvaTransEdge* guardedEdge(SvaStateVertex* fromp, SvaStateVertex* top,
                              AstNodeExpr* condp = nullptr) {
        return scopeEdge(m_graph.addClockedEdge(fromp, top, condp));
    }

    SvaStateVertex* addDelayChain(SvaStateVertex* startp, unsigned size, bool isFixed = true,
                                  AstNodeExpr* clearCondp = nullptr,
                                  AstNodeExpr* advanceCondp = nullptr) {
        if (isFixed && size == 0) return startp;
        UASSERT_OBJ(size > 0, startp, "Delay chain needs at least one slot");
        if (isFixed && size == 1 && !advanceCondp) {
            SvaStateVertex* const nextp = scopedCreateVertex();
            guardedEdge(startp, nextp);
            return nextp;
        }
        if (isFixed && !advanceCondp && m_perTickVertices) {
            SvaStateVertex* vtxp = startp;
            for (unsigned i = 0; i < size; ++i) vtxp = addDelayChain(vtxp, 1);
            return vtxp;
        }
        SvaStateVertex* const ringVtxp = scopedCreateVertex();
        ringVtxp->m_isFixedDelayRing = isFixed;
        ringVtxp->m_delayRingSize = size;
        if (clearCondp) {
            UASSERT_OBJ(!isFixed, startp, "Fixed delay cannot have a clear condition");
            ringVtxp->m_delayRingClearCondp = clearCondp->cloneTreePure(false);
        }
        ringVtxp->m_delayRingAdvanceCondp = advanceCondp;
        if (isFixed) {
            guardedEdge(startp, ringVtxp);
        } else {
            guardedLink(startp, ringVtxp);
        }
        return ringVtxp;
    }

    // Build NFA for an SExpr. finalCond = RHS (not yet added as a vertex).
    // isTopLevelStep: marks outermost required boolean check as rejectOnFail.
    // Apply a range delay `##[M:N]` to currentp. Returns true on success. On
    // failure, emits a diagnostic and returns false.
    bool applyRangeDelay(AstSExpr* sexprp, SvaStateVertex*& currentp,
                         std::vector<SvaStateVertex*>& midSources,
                         RangeDelayRejectInfo* rangeRejectInfop = nullptr) {
        FileLine* const flp = sexprp->fileline();
        AstDelay* const delayp = VN_AS(sexprp->delayp(), Delay);
        AstNodeExpr* const rhsExprp = sexprp->exprp();
        const unsigned minDelay = getConstUInt(delayp->lhsp());
        if (delayp->isUnbounded()) {
            // `##[M:$]`: wait M cycles, then retain every matured attempt in a
            // one-slot ring while also exposing the first eligible tick.
            currentp = addDelayChain(currentp, minDelay);
            SvaStateVertex* const waitRingp = addDelayChain(currentp, 1, false);
            // The ring's live count is updated in NBA, so this link retains the previous
            // tick's live attempts alongside new arrivals for the next tick.
            guardedLink(waitRingp, waitRingp);
            if (!m_isCoverSeq && !m_inAntecedent && !rhsExprp->isMultiCycleSva()) {
                waitRingp->m_unboundedWaitCondp = rhsExprp->cloneTreePure(false);
            }
            SvaStateVertex* const mergeVtxp = scopedCreateVertex();
            guardedLink(currentp, mergeVtxp);
            guardedLink(waitRingp, mergeVtxp);
            currentp = mergeVtxp;
            currentp->m_isUnbounded = true;  // Liveness, so no reject.
            m_inUnboundedScope = true;
            m_afterUnboundedDelay = true;
            return true;
        }
        const unsigned maxDelay = getConstUInt(delayp->rhsp());
        if (minDelay == maxDelay) {
            currentp = addDelayChain(currentp, minDelay);
            return true;
        }
        const unsigned range = maxDelay - minDelay;
        currentp = addDelayChain(currentp, minDelay);
        const bool multiCycleRhs = rhsExprp->isMultiCycleSva();
        const AstNodeExpr* const preExprp = sexprp->preExprp();
        // Prefix and nested-sequence composition can lose endpoints or their multiplicity
        // required by cover sequence (IEEE 1800-2023 16.14.3), regardless of the range width.
        if (m_isCoverSeq
            && (multiCycleRhs || m_inSequencePrefix
                || (preExprp && preExprp->isMultiCycleSva()))) {
            warnEndpointUnsupported(flp, "this ranged cycle delay");
            return false;
        }
        if (m_inSequencePrefix) {
            flp->v3warn(E_UNSUPPORTED,
                        "Unsupported: Bounded ranged cycle delay in a sequence prefix");
            return false;
        }
        if (multiCycleRhs) {
            // Launch a candidate at every eligible tick. Candidate-local misses are not
            // assertion rejects while a later position can still match.
            if (rangeRejectInfop) {
                AstSConsRep* const repp = VN_CAST(rhsExprp, SConsRep);
                if (repp && checksRepetition(sexprp, repp, range)) {
                    *rangeRejectInfop
                        = {currentp, range, 0, static_cast<unsigned>(getConstUInt(repp->countp())),
                           repp->exprp()};
                } else if (repp && getConstUInt(repp->countp()) > MAX_MONITOR_CHECKS) {
                    // Too long to monitor, and not counted. One of a fixed length is rejected
                    // once its last candidate could end; one of a variable length is not.
                    const int rhsLen = fixedLength(rhsExprp);
                    if (rhsLen >= 0) *rangeRejectInfop = {currentp, range, rhsLen};
                } else {
                    // Not for another repetition, as the reject of the range waits for the last
                    // end of the repetition, past its last candidate's miss. Its candidates
                    // reject on their own misses, see m_candidateMissRejects.
                    const int rhsLen = repp ? -1 : fixedLength(rhsExprp);
                    if (rhsLen >= 0) {
                        *rangeRejectInfop = {currentp, range, rhsLen};
                    } else {
                        m_candidateMissRejects = true;
                    }
                }
            }
            SvaStateVertex* const tailp = addDelayChain(currentp, range + 1U, false);
            SvaStateVertex* const mergeVtxp = scopedCreateVertex();
            mergeVtxp->m_isUnbounded = true;
            guardedLink(currentp, mergeVtxp);
            guardedLink(tailp, mergeVtxp);
            currentp = mergeVtxp;
            m_inUnboundedScope = true;
        } else {
            // The first eligible tick is explicit. The ring retains attempts for the
            // remaining ticks and exposes the final tick for rejection. Only properties
            // clear on success, since a cover sequence and an antecedent use every endpoint.
            midSources.push_back(currentp);
            currentp = addDelayChain(currentp, range + 1U, false,
                                     m_isCoverSeq || m_inAntecedent ? nullptr : rhsExprp);
        }
        return true;
    }

    // True if the repetition repp ending sexprp, after its ranged delay of range + 1 starts, is
    // checked by addRepetitionMonitor or addRepetitionCounter: a repetition of a boolean of at
    // least one iteration, in a sequence each attempt reaches on one tick
    // Most checks of addRepetitionMonitor, each a state of its own; a longer repetition is
    // counted
    static constexpr unsigned MAX_MONITOR_CHECKS = 32;
    // Most ticks of the attempts addRepetitionCounter keeps as bits of one variable; it keeps
    // those of a longer one in a queue
    static constexpr unsigned MAX_COUNTER_TICKS = 4096;
    bool checksRepetition(const AstSExpr* sexprp, AstSConsRep* repp, unsigned range) const {
        if (sexprp != m_attemptRootp) return false;
        if (sexprp->preExprp() && fixedLength(sexprp->preExprp()) < 0) return false;
        AstNodeExpr* const exprp = repp->exprp();
        if (!isPlainBoolean(exprp) || !exprp->isPure()) return false;
        if (exprp->exists([](const AstExprStmt*) { return true; })) return false;
        const unsigned count = getConstUInt(repp->countp());
        if (count <= MAX_MONITOR_CHECKS) return count > 0;
        return true;
    }

    // Check `##[m:n] x[*lo:hi]` as addRepetitionMonitor does, by counting the attempts of each
    // age rather than with a check of each; see SvaNfaLowering::newRepetitionCounterFailsp
    void addRepetitionCounter(const RangeDelayRejectInfo& info) {
        const bool queued
            = info.range >= MAX_COUNTER_TICKS || info.repCount >= MAX_COUNTER_TICKS - info.range;
        m_graph.m_repCounters.push_back({info.startp, info.range, info.repCount,
                                         sampled(info.repExprp->cloneTreePure(false)), queued});
    }

    // Fail an attempt of `##[m:n] x[*lo:hi]`, x a boolean, on the tick its last candidate,
    // starting n ticks after it, misses x while no candidate of it has matched
    // (IEEE 1800-2023 16.7, 16.9.2). A candidate alive on a tick from that start on has seen x
    // since its own start, so the last candidate is alive too. A match of the repetition
    // ending in [m + lo - 1, the tick] ends a shortest match from one of the starts of the
    // attempt, so it is the attempt's own. The candidates themselves do not reject.
    void addRepetitionMonitor(const RangeDelayRejectInfo& info, const BuildResult& result) {
        // Ticks on which a match of the repetition ends
        SvaStateVertex* const successNowp = scopedCreateVertex();
        std::vector<SvaStateVertex*> sources = result.midSources;
        sources.push_back(result.termVertexp);
        for (SvaStateVertex* const srcp : sources) {
            AstNodeExpr* const condp
                = result.finalCondp ? sampled(result.finalCondp->cloneTreePure(false)) : nullptr;
            guardedLink(srcp, successNowp, condp);
        }
        const unsigned lo = info.repCount;
        SvaStateVertex* checkp = addDelayChain(info.startp, info.range);
        // Active on a tick a match ended from m + lo - 1 ticks after the attempt to the tick.
        // The window of a check is that of the check before, a tick later, and its own tick.
        SvaStateVertex* matchedp = nullptr;
        for (unsigned j = 0; j < lo; ++j) {
            const int window = static_cast<int>(info.range + j) - static_cast<int>(lo) + 2;
            if (window > 0) {
                SvaStateVertex* const nextp = scopedCreateVertex();
                guardedLink(successNowp, nextp);
                if (matchedp) {
                    guardedLink(addDelayChain(matchedp, 1), nextp);
                } else if (window > 1) {
                    guardedLink(addDelayChain(successNowp, static_cast<unsigned>(window), false),
                                nextp);
                }
                matchedp = nextp;
            }
            SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
            sinkVtxp->m_isRejectSink = true;
            SvaTransEdge* const rejectp
                = m_graph.addLink(checkp, sinkVtxp, sampled(info.repExprp->cloneTreePure(false)));
            rejectp->m_rejectOnFail = true;
            rejectp->m_condVtxp = matchedp;
            if (j + 1 == lo) break;
            SvaStateVertex* const heldp = scopedCreateVertex();
            guardedLink(checkp, heldp, sampled(info.repExprp->cloneTreePure(false)));
            checkp = addDelayChain(heldp, 1);
        }
    }

    void addFiniteRangeReject(const RangeDelayRejectInfo& info, const BuildResult& result) {
        if (!info.startp) return;
        if (info.repExprp && info.repCount > MAX_MONITOR_CHECKS) {
            addRepetitionCounter(info);
            return;
        }
        if (info.repExprp) {
            // Each attempt has a chain of its own, also after a repetition without a maximum
            VL_RESTORER(m_inUnboundedScope);
            m_inUnboundedScope = false;
            addRepetitionMonitor(info, result);
            return;
        }

        SvaStateVertex* const expiryVtxp = addDelayChain(info.startp, info.range + info.rhsLen);
        SvaStateVertex* const expiryMatchp = scopedCreateVertex();
        std::vector<SvaStateVertex*> sources = result.midSources;
        sources.push_back(result.termVertexp);
        for (SvaStateVertex* const srcp : sources) {
            SvaStateVertex* const successNowp = scopedCreateVertex();
            guardedLink(srcp, successNowp, sampledClone(result.finalCondp));
            // Retain a success through the latest deadline it can satisfy.
            SvaStateVertex* const historyp = addDelayChain(successNowp, info.range + 1U, false);
            guardedLink(successNowp, expiryMatchp);
            guardedLink(historyp, expiryMatchp);
        }

        SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
        sinkVtxp->m_isRejectSink = true;
        SvaTransEdge* const rejectp = m_graph.addLink(expiryVtxp, sinkVtxp);
        rejectp->m_rejectOnFail = true;
        rejectp->m_condVtxp = expiryMatchp;
    }

    // Fold `g throughout x` or `g throughout x[*m:n]`, g and x plain booleans, after the ranged
    // delay of sexprp into `x && g` or `(x && g)[*m:n]`, which match on the same ticks
    // (IEEE 1800-2023 16.9.9). The guard then fails an attempt only when all its candidates
    // fail, as for a repetition (see monitorsRepetition), not once for each candidate.
    static void foldRangeThroughout(AstSExpr* sexprp) {
        AstSThroughout* const throughp = VN_CAST(sexprp->exprp(), SThroughout);
        if (!throughp || !isPlainBoolean(throughp->lhsp())) return;
        AstSConsRep* const repp = VN_CAST(throughp->rhsp(), SConsRep);
        AstNodeExpr* const boolp = repp ? repp->exprp() : throughp->rhsp();
        if (!isPlainBoolean(boolp)) return;
        FileLine* const flp = throughp->fileline();
        AstLogAnd* const andp = new AstLogAnd{flp, boolp->cloneTreePure(false),
                                              throughp->lhsp()->cloneTreePure(false)};
        andp->dtypeSetBit();
        boolp->replaceWith(andp);
        VL_DO_DANGLING(boolp->deleteTree(), boolp);
        throughp->replaceWith(throughp->rhsp()->unlinkFrBack());
        VL_DO_DANGLING(throughp->deleteTree(), throughp);
    }
    // The RepetitionFlags of the prefix of each element of the sequence ending with sexprp, the
    // last first, in one walk, as each element's is asked for, which would be quadratic in
    // nested elements
    static std::vector<uint8_t> prefixRepetitions(const AstSExpr* sexprp) {
        std::vector<const AstSExpr*> elementps;
        for (const AstSExpr* ep = sexprp; ep; ep = VN_CAST(ep->preExprp(), SExpr)) {
            elementps.push_back(ep);
        }
        RepetitionMemo memo;
        const AstNodeExpr* const firstPrep = elementps.back()->preExprp();
        uint8_t flags = firstPrep ? repetitionFlags(firstPrep, memo) : uint8_t{0};
        std::vector<uint8_t> result(elementps.size());
        for (size_t i = elementps.size(); i-- > 0;) {
            result[i] = flags;
            flags |= repetitionFlags(elementps[i]->exprp(), memo);
        }
        V3Stats::addStatSum("Assertions, NFA prefix repetition nodes walked", memo.walked);
        return result;
    }

public:
    // The repetitions under a node, see repetitionFlags
    enum RepetitionFlags : uint8_t {
        REP_GOTO = 1,  // A goto repetition
        REP_GOTO_MAX = 2,  // A goto repetition with a maximum count
        REP_GOTO_RANGE = 4,  // A goto repetition of more than one count
        REP_CONS_RANGE = 8,  // A consecutive repetition with a maximum count
        REP_NONCONS = 16  // A nonconsecutive repetition
    };
    // A memo of repetitionFlags, of a walk that changes no node
    struct RepetitionMemo final {
        std::unordered_map<const AstNode*, uint8_t> flags;
        uint64_t walked = 0;  // Nodes walked, see "NFA prefix repetition nodes walked"
    };
    // The RepetitionFlags of the repetitions under nodep. Memoized, as the prefix of each element
    // of a sequence is asked for, which would be quadratic in nested elements.
    static uint8_t repetitionFlags(const AstNode* nodep, RepetitionMemo& memo) {
        const auto it = memo.flags.find(nodep);
        if (it != memo.flags.end()) return it->second;
        ++memo.walked;
        uint8_t flags = 0;
        if (const AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            flags |= REP_GOTO;
            if (repp->maxCountp()) {
                flags |= REP_GOTO_MAX;
                if (getConstUInt(repp->maxCountp()) != getConstUInt(repp->countp())) {
                    flags |= REP_GOTO_RANGE;
                }
            }
        } else if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            if (repp->maxCountp()) flags |= REP_CONS_RANGE;
        } else if (VN_IS(nodep, SNonConsRep)) {
            flags |= REP_NONCONS;
        }
        for (const AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* np = childp; np; np = np->nextp()) {
                flags |= repetitionFlags(np, memo);
            }
        }
        memo.flags.emplace(nodep, flags);
        return flags;
    }
    // Whether nodep has a throughout over a sequence after a ranged delay, see
    // foldRangeThroughoutSeqs
    static bool hasRangeThroughoutSeq(const AstNode* nodep) {
        return nodep->exists([](const AstSExpr* sexprp) {
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            const AstSThroughout* const throughp = VN_CAST(sexprp->exprp(), SThroughout);
            return delayp && delayp->isRangeDelay() && throughp
                   && (VN_IS(throughp->rhsp(), SExpr) || isRepThroughout(throughp));
        });
    }
    // Whether throughp is `g throughout x[*m:n]` of plain booleans, see foldRangeThroughout
    static bool isRepThroughout(const AstSThroughout* throughp) {
        const AstSConsRep* const repp = VN_CAST(throughp->rhsp(), SConsRep);
        return repp && isPlainBoolean(throughp->lhsp()) && isPlainBoolean(repp->exprp());
    }
    // Most ticks of a sequence a throughout over it after a ranged delay is folded into
    static constexpr int MAX_THROUGHOUT_FOLD_TICKS = 32;
    // Fold each `g throughout s` after a ranged delay in nodep, with g a plain boolean and s a
    // fixed-length sequence of plain boolean checks of at most MAX_THROUGHOUT_FOLD_TICKS ticks
    // and no repetition, into s with g conjoined into the checks of each of its ticks, which
    // matches on the same ticks (IEEE 1800-2023 16.9.9), and each `g throughout x[*m:n]` there
    // into `(x && g)[*m:n]`, as the NFA builds it (see foldRangeThroughout). True if any was
    // folded.
    static bool foldRangeThroughoutSeqs(AstNode* nodep) {
        std::vector<AstSThroughout*> throughps;
        std::vector<AstSExpr*> repSexprps;
        nodep->foreach([&](AstSExpr* sexprp) {
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (!delayp || !delayp->isRangeDelay()) return;
            AstSThroughout* const throughp = VN_CAST(sexprp->exprp(), SThroughout);
            if (throughp && isRepThroughout(throughp)) {
                repSexprps.push_back(sexprp);
                return;
            }
            if (throughp && isPlainBoolean(throughp->lhsp()) && VN_IS(throughp->rhsp(), SExpr)
                && !throughp->rhsp()->exists([](const AstNode* np) {
                       return VN_IS(np, SConsRep) || VN_IS(np, SGotoRep) || VN_IS(np, SNonConsRep);
                   })) {
                throughps.push_back(throughp);
            }
        });
        bool folded = !repSexprps.empty();
        for (AstSExpr* const sexprp : repSexprps) foldRangeThroughout(sexprp);
        for (AstSThroughout* const throughp : throughps) {
            folded = foldRangeThroughoutSeq(throughp) || folded;
        }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
        return folded;
    }

private:
    // Fold one `g throughout s`, see foldRangeThroughoutSeqs; false if s does not fit
    static bool foldRangeThroughoutSeq(AstSThroughout* throughp) {
        std::map<int, std::vector<AstNodeExpr*>> checks;
        if (!flattenFixedSeq(throughp->rhsp(), 0, checks)) return false;
        for (const auto& offsetChecks : checks) {
            for (const AstNodeExpr* const leafp : offsetChecks.second) {
                if (!isPlainBoolean(leafp)) return false;
            }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
        }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
        const int length = fixedLength(throughp->rhsp());
        if (length < 0 || length >= MAX_THROUGHOUT_FOLD_TICKS) return false;
        FileLine* const flp = throughp->fileline();
        AstNodeExpr* seqp = nullptr;
        for (int offset = 0; offset <= length; ++offset) {
            AstNodeExpr* condp = throughp->lhsp()->cloneTreePure(false);
            const auto it = checks.find(offset);
            if (it != checks.end()) {
                for (AstNodeExpr* const leafp : it->second) {
                    condp = new AstLogAnd{flp, leafp->cloneTreePure(false), condp};
                    condp->dtypeSetBit();
                }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
            }
            if (!seqp) {
                seqp = condp;
                continue;
            }
            AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, 1U}, /*isCycle=*/true};
            seqp = new AstSExpr{flp, seqp, delayp, condp};
            seqp->dtypeSetBit();
        }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
        throughp->replaceWith(seqp);
        VL_DO_DANGLING(throughp->deleteTree(), throughp);
        return true;
    }

    BuildResult buildSExpr(AstSExpr* sexprp, SvaStateVertex* entryVtxp,
                           bool isTopLevelStep = false) {
        const PrefixReps handed = m_handedPrefixReps;
        VL_RESTORER(m_handedPrefixReps);
        m_handedPrefixReps = {};
        AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay()) return BuildResult::fail();

        if (delayp->isRangeDelay()) foldRangeThroughout(sexprp);
        AstNodeExpr* const exprp = sexprp->exprp();

        // An empty match of a zero-minimum repetition next to the delay takes a cycle off the
        // delay: `s ##n empty` is `s ##(n-1) 1` and `empty ##n s` is `##(n-1) s`, and neither
        // matches for n == 0 (IEEE 1800-2023 16.9.2.1). A zero-minimum repetition lowered from
        // a vertex has its empty match there, and its first repetition on the next tick.
        AstSConsRep* const preZeroMinp = zeroMinRep(sexprp->preExprp());
        AstSConsRep* const zeroMinp = zeroMinRep(exprp);
        if ((preZeroMinp || zeroMinp) && (delayp->isRangeDelay() || (preZeroMinp && zeroMinp))) {
            sexprp->v3warn(E_UNSUPPORTED, "Unsupported: zero-minimum consecutive repetition next"
                                          " to a ranged cycle delay or another zero-minimum"
                                          " repetition (IEEE 1800-2023 16.9.2.1)");
            return BuildResult::failWithError();
        }

        // Handle LHS (preExpr)
        SvaStateVertex* currentp = entryVtxp;
        if (AstNodeExpr* const preExprp = sexprp->preExprp()) {
            // Those of the elements of the sequence, unless handed, which a fold above keeps
            std::vector<uint8_t> prefixReps;
            PrefixReps reps;
            if (isTopLevelStep && !m_noEosFailure) {
                reps = handed;
                if (reps.elemp != sexprp) {
                    prefixReps = prefixRepetitions(sexprp);
                    reps = {sexprp, &prefixReps, 0};
                }
            }
            const uint8_t flags = reps.flagsp ? (*reps.flagsp)[reps.index] : uint8_t{0};
            // A goto repetition range ends at several occurrences. A later step failing after
            // one of them must not reject while another may still match, which the merged
            // threads cannot tell apart, so the later steps would never reject.
            if (flags & REP_GOTO_RANGE) {
                sexprp->v3warn(E_UNSUPPORTED, "Unsupported: goto repetition range followed by"
                                              " a later sequence element in a property"
                                              " (IEEE 1800-2023 16.9.2)");
                return BuildResult::failWithError();
            }
            if (flags & REP_CONS_RANGE) return buildConsRepRangeTail(sexprp, entryVtxp);
            if (sexprp == m_repTailRootp) return buildUnboundedRepTail(sexprp, entryVtxp);
            VL_RESTORER(m_inSequencePrefix);
            m_inSequencePrefix = true;
            // The empty match is added after the delay, so the first repetition is not required
            if (reps.flagsp && reps.index + 1 < reps.flagsp->size()) {
                m_handedPrefixReps = {VN_AS(preExprp, SExpr), reps.flagsp, reps.index + 1};
            }
            const BuildResult pre = preZeroMinp ? buildConsRep(preZeroMinp, currentp, false, true)
                                                : buildExpr(preExprp, currentp, isTopLevelStep);
            m_handedPrefixReps = {};
            if (!pre.valid()) return BuildResult::fail(pre.errorEmitted);  // LCOV_EXCL_LINE
            if (pre.finalCondp) {
                SvaStateVertex* const condVtxp = scopedCreateVertex();
                SvaTransEdge* const edgep
                    = guardedLink(pre.termVertexp, condVtxp, sampledClone(pre.finalCondp));
                if (isTopLevelStep && !pre.termVertexp->m_isUnbounded && !m_inUnboundedScope) {
                    // Do not mark liveness sources: first boolean check is deferred.
                    edgep->m_rejectOnFail = true;
                }
                freeUnlinkedCondp(pre.finalCondp);
                currentp = condVtxp;
            } else {
                currentp = pre.termVertexp;
            }
        }

        // Handle delay
        std::vector<SvaStateVertex*> rangeMidSources;
        RangeDelayRejectInfo rangeRejectInfo;
        const bool addRangeReject = isTopLevelStep && !m_inUnboundedScope;
        if (delayp->isRangeDelay()) {
            if (!applyRangeDelay(sexprp, currentp, rangeMidSources,
                                 addRangeReject ? &rangeRejectInfo : nullptr)) {
                return BuildResult::failWithError();
            }
        } else {
            const unsigned delayCycles = getConstUInt(delayp->lhsp());
            if (zeroMinp) {
                if (!delayCycles) return buildConsRep(zeroMinp, currentp, isTopLevelStep, true);
                // Lowered from the tick of its empty match, see above
                currentp = addDelayChain(currentp, delayCycles - 1);
            } else {
                currentp = addDelayChain(currentp, delayCycles);
                if (preZeroMinp && delayCycles) {
                    // Empty match of the left repetition, see above
                    SvaStateVertex* const mergeVtxp = scopedCreateVertex();
                    guardedLink(currentp, mergeVtxp);
                    guardedLink(addDelayChain(entryVtxp, delayCycles - 1), mergeVtxp);
                    currentp = mergeVtxp;
                }
            }
        }

        // Multi-cycle RHS: recurse (only plain boolean is returned as finalCondp).
        if (exprp->isMultiCycleSva()) {
            // After a fixed delay and prefix, each attempt reaches the RHS on one tick too
            VL_RESTORER(m_attemptRootp);
            if (sexprp == m_attemptRootp && !delayp->isRangeDelay() && !zeroMinp && !preZeroMinp
                && (!sexprp->preExprp() || fixedLength(sexprp->preExprp()) >= 0)) {
                m_attemptRootp = exprp;
            }
            // The candidates of a monitored repetition do not reject on their own
            const bool candidateMissRejects = m_candidateMissRejects;
            const BuildResult result = buildExpr(exprp, currentp, isTopLevelStep);
            if (rangeRejectInfo.repExprp) m_candidateMissRejects = candidateMissRejects;
            if (result.valid()) addFiniteRangeReject(rangeRejectInfo, result);
            return result;
        }
        return {currentp, exprp, std::move(rangeMidSources)};
    }

    // Build the whole sequence of a property's attempts `f[*m:$] ##1 g` as the property
    // `f[*m] ##1 (f until g)`: from the end of f[*m], each tick matches on g, continues while f
    // holds, and fails otherwise, which no later match can undo (IEEE 1800-2023 16.9.2,
    // 16.12.13). Likewise `f[*m:$] ##0 g` is `f[*m-1] ##1 (f until_with (f && g))`. Each
    // attempt has one thread waiting, so its failure is its own.
    BuildResult buildUnboundedRepTail(AstSExpr* sexprp, SvaStateVertex* entryVtxp) {
        FileLine* const flp = sexprp->fileline();
        const AstSConsRep* const repp = VN_AS(sexprp->preExprp(), SConsRep);
        const bool fused = getConstUInt(VN_AS(sexprp->delayp(), Delay)->lhsp()) == 0;
        AstNodeExpr* const fp = repp->exprp();
        AstNodeExpr* const gp = sexprp->exprp();
        AstNodeExpr* const endp
            = fused ? new AstLogAnd{flp, fp->cloneTreePure(false), gp->cloneTreePure(false)}
                    : gp->cloneTreePure(false);
        endp->dtypeSetBit();
        AstNodeExpr* treep
            = new AstUntil{flp, fp->cloneTreePure(false), endp, /*strong=*/false, fused};
        treep->dtypeSetBit();
        const unsigned prefixN = getConstUInt(repp->countp()) - (fused ? 1 : 0);
        if (prefixN) {
            treep = new AstSExpr{
                flp, new AstSConsRep{flp, fp->cloneTreePure(false), new AstConst{flp, prefixN}},
                new AstDelay{flp, new AstConst{flp, 1U}, /*isCycle=*/true}, treep};
            treep->dtypeSetBit();
        }
        return buildFromLoweringTree(treep, entryVtxp, /*isTopLevelStep=*/true);
    }

    // Build a consecutive repetition range followed by a later step in a property
    BuildResult buildConsRepRangeTail(AstSExpr* sexprp, SvaStateVertex* entryVtxp) {
        // Each length is an alternative, and one failing the later step must not reject while
        // another may still match, which the merged threads of the plain lowering cannot tell
        // apart. With a boolean g, `f[*m:n] ##1 g` is `f[*m] ##1 ((f || g) throughout ##[0:n-m]
        // g)`: from the end of f[*m] each tick matches on g, continues while f holds, and fails
        // otherwise. Likewise `f[*m:n] ##0 g` is `f[*m-1] ##1 (f throughout ##[0:n-m] (f && g))`
        // (m >= 1).
        FileLine* const flp = sexprp->fileline();
        // A leading fixed delay just starts the range later: `##k f[*m:n] ##1 g`
        AstNodeExpr* preExprp = sexprp->preExprp();
        SvaStateVertex* startp = entryVtxp;
        if (const AstSExpr* const leadp = VN_CAST(preExprp, SExpr)) {
            const AstDelay* const leadDelayp = VN_AS(leadp->delayp(), Delay);
            if (!leadp->preExprp() && !leadDelayp->isRangeDelay()) {
                // Start from a plain vertex, as a delay ring end cannot carry the throughout
                startp = scopedCreateVertex();
                guardedLink(addDelayChain(entryVtxp, getConstUInt(leadDelayp->lhsp())), startp);
                preExprp = leadp->exprp();
            }
        }
        AstSConsRep* const repp = VN_CAST(preExprp, SConsRep);
        const AstDelay* const delayp = VN_AS(sexprp->delayp(), Delay);
        if (!repp || repp->exprp()->isMultiCycleSva() || delayp->isRangeDelay()
            || getConstUInt(delayp->lhsp()) > 1 || sexprp->exprp()->isMultiCycleSva()) {
            sexprp->v3warn(E_UNSUPPORTED, "Unsupported: consecutive repetition range followed by"
                                          " a later sequence element in a property, other than"
                                          " '##0' or '##1' and a boolean"
                                          " (IEEE 1800-2023 16.9.2)");
            return BuildResult::failWithError();
        }
        const bool fused = getConstUInt(delayp->lhsp()) == 0;
        AstNodeExpr* const fp = repp->exprp();
        AstNodeExpr* const gp = sexprp->exprp();
        // An empty match fused with g does not match (IEEE 1800-2023 16.9.2.1)
        const unsigned minN = std::max(getConstUInt(repp->countp()), fused ? 1U : 0U);
        const unsigned prefixN = fused ? minN - 1 : minN;
        // The guard runs none of the match items of g, which run where it matches, nor, unless
        // fused, of f, which run on the threads of the ring
        AstNodeExpr* const guardp
            = fused ? fp->cloneTreePure(false)
                    : new AstLogOr{flp, withoutMatchItemsp(fp->cloneTreePure(false)),
                                   withoutMatchItemsp(gp->cloneTreePure(false))};
        AstNodeExpr* const endp
            = fused ? new AstLogAnd{flp, fp->cloneTreePure(false), gp->cloneTreePure(false)}
                    : gp->cloneTreePure(false);
        guardp->dtypeSetBit();
        endp->dtypeSetBit();
        AstDelay* const rangep = new AstDelay{flp, new AstConst{flp, 0U}, /*isCycle=*/true};
        rangep->rhsp(new AstConst{flp, getConstUInt(repp->maxCountp()) - minN});
        AstNodeExpr* treep = new AstSThroughout{flp, guardp, new AstSExpr{flp, rangep, endp}};
        if (prefixN) {
            treep = new AstSExpr{
                flp, new AstSConsRep{flp, fp->cloneTreePure(false), new AstConst{flp, prefixN}},
                new AstDelay{flp, new AstConst{flp, 1U}, /*isCycle=*/true}, treep};
        }
        treep->dtypeSetBit();
        VL_RESTORER(m_repGuardp);
        if (!fused) m_repGuardp = fp;
        return buildFromLoweringTree(treep, startp, /*isTopLevelStep=*/true);
    }

    static AstSConsRep* zeroMinRep(AstNodeExpr* nodep) {
        AstSConsRep* const repp = VN_CAST(nodep, SConsRep);
        return repp && getConstUInt(repp->countp()) == 0 ? repp : nullptr;
    }

    // Join count copies of exprp by ##1 as a balanced tree, so building it nests O(log count)
    // deep, and scans of the sequence before each step visit O(count log count) nodes
    static AstNodeExpr* newConcatTree(AstNodeExpr* exprp, unsigned count, FileLine* flp) {
        if (count == 1) return exprp->cloneTree(false);
        AstNodeExpr* const lhsp = newConcatTree(exprp, count / 2, flp);
        AstNodeExpr* const rhsp = newConcatTree(exprp, count - count / 2, flp);
        AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, 1U}, /*isCycle=*/true};
        AstSExpr* const sexprp = new AstSExpr{flp, lhsp, delayp, rhsp};
        sexprp->dtypeSetBit();
        return sexprp;
    }

    // nonEmpty: Drop the empty match of a zero-minimum repetition
    BuildResult buildConsRep(AstSConsRep* repp, SvaStateVertex* entryVtxp,
                             bool isTopLevelStep = false, bool nonEmpty = false) {
        // With nonEmpty the first repetition is on the entry tick.
        FileLine* const flp = repp->fileline();
        AstNodeExpr* const exprp = repp->exprp();
        if (exprp->isMultiCycleSva() && !repp->maxCountp() && !repp->unbounded()) {
            // `s[*n]` is `s ##1 s ##1 ... ##1 s` (IEEE 1800-2023 16.9.2)
            const unsigned count = getConstUInt(repp->countp());
            UASSERT_OBJ(count >= 1, repp, "[*0] is removed by V3Width");
            return buildFromLoweringTree(newConcatTree(exprp, count, flp), entryVtxp,
                                         isTopLevelStep);
        }
        // Other multi-cycle expr in ConsRep not yet supported; bail to avoid invalid AST.
        if (exprp->isMultiCycleSva()) {
            repp->v3warn(E_UNSUPPORTED, "Unsupported: multi-cycle sequence expression inside"
                                        " consecutive repetition (IEEE 1800-2023 16.9.2)");
            return BuildResult::failWithError();
        }
        const unsigned minN = std::max(getConstUInt(repp->countp()), nonEmpty ? 1U : 0U);

        // Sum sites across prefix + unbounded/range tail so one hoist covers
        // every check edge of this repetition.
        unsigned totalSites = minN;
        if (repp->unbounded()) {
            totalSites += 1;
        } else if (repp->maxCountp()) {
            totalSites += getConstUInt(repp->maxCountp()) - minN;
        }
        AstVar* const hoistVarp = tryHoistSampled(exprp, flp, totalSites);

        // Cover-sequence (IEEE 1800-2023 16.14.3): collect each end-of-match
        // position so they all fire the action, not just the merged terminal.
        std::vector<SvaStateVertex*> consMidSources;

        // Only an outermost required step rejects the property. After an unbounded wait a
        // miss is local to one candidate, as a later one can still match.
        const bool rejectsOnMiss
            = isTopLevelStep
              && (!m_inUnboundedScope || (m_candidateMissRejects && !m_afterUnboundedDelay));
        SvaStateVertex* currentp = entryVtxp;
        for (unsigned i = 0; i < minN; ++i) {
            // Keep the first repetition explicit, collapse all remaining checks into the ring.
            if (i == 1 && !m_perTickVertices) {
                currentp = addDelayChain(currentp, minN - 1);
                currentp->m_delayRingClearCondp
                    = new AstLogNot{flp, sampledRefOrClone(hoistVarp, exprp, flp)};
                currentp->m_replayAbortReject = true;
                if (rejectsOnMiss) {
                    currentp->m_guardps.push_back(
                        m_graph.addGuard(sampledRefOrClone(hoistVarp, exprp, flp)));
                }
                i = minN - 1;
            } else if (i) {
                // Per tick, so no ring; without m_perTickVertices i == 1 above already jumped
                // to the last repetition, so this is not reached
                currentp = addDelayChain(currentp, 1);
            }
            // Every repetition in the minimum prefix is required.
            SvaStateVertex* const condVtxp = scopedCreateVertex();
            SvaTransEdge* const linkp
                = guardedLink(currentp, condVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
            // The first check rejects explicitly, later required checks reject through the
            // ring's throughout guard.
            if (rejectsOnMiss && i == 0) linkp->m_rejectOnFail = true;
            currentp = condVtxp;
        }
        // After minN: currentp is the first valid end-of-match position for [*m:n].
        if (m_isCoverSeq && (repp->unbounded() || repp->maxCountp())) {
            consMidSources.push_back(currentp);
        }

        if (repp->unbounded()) {
            if (minN == 0) {
                SvaStateVertex* const waitVtxp = scopedCreateVertex();
                guardedEdge(currentp, waitVtxp);
                SvaStateVertex* const checkVtxp = scopedCreateVertex();
                guardedLink(waitVtxp, checkVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
                guardedEdge(checkVtxp, waitVtxp);
                guardedLink(currentp, checkVtxp);
                currentp = checkVtxp;
            } else {
                SvaStateVertex* const loopBackVtxp = scopedCreateVertex();
                guardedEdge(currentp, loopBackVtxp);
                SvaStateVertex* const reCheckVtxp = scopedCreateVertex();
                guardedLink(loopBackVtxp, reCheckVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
                guardedEdge(reCheckVtxp, loopBackVtxp);
                guardedLink(reCheckVtxp, currentp);
            }
            currentp->m_isUnbounded = true;
            m_inUnboundedScope = true;
            m_candidateMissRejects = true;
        } else if (repp->maxCountp()) {
            const unsigned maxN = getConstUInt(repp->maxCountp());
            SvaStateVertex* const mergeVtxp = scopedCreateVertex();
            guardedLink(currentp, mergeVtxp);
            unsigned tailMinN = minN;
            SvaStateVertex* tailStartp = currentp;
            // Build the first optional iteration explicitly. Feeding the empty endpoint
            // directly into a range ring would incorrectly keep that match alive. Without
            // rings, build every optional iteration so.
            while (tailMinN == 0 || (m_perTickVertices && tailMinN < maxN)) {
                SvaStateVertex* const nextVtxp = scopedCreateVertex();
                guardedEdge(tailStartp, nextVtxp);
                SvaStateVertex* const checkVtxp = scopedCreateVertex();
                guardedLink(nextVtxp, checkVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
                guardedLink(checkVtxp, mergeVtxp);
                if (m_isCoverSeq) consMidSources.push_back(checkVtxp);
                tailStartp = checkVtxp;
                ++tailMinN;
            }
            if (maxN > tailMinN) {
                // Add tail-ring only if the tail is non-empty.
                SvaStateVertex* const nextVtxp
                    = addDelayChain(tailStartp, maxN - tailMinN + 1, false);
                nextVtxp->m_delayRingClearCondp
                    = new AstLogNot{flp, sampledRefOrClone(hoistVarp, exprp, flp)};
                nextVtxp->m_replayAbortReject = true;
                SvaStateVertex* const checkVtxp = scopedCreateVertex();
                guardedLink(nextVtxp, checkVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
                guardedLink(checkVtxp, mergeVtxp);
                if (m_isCoverSeq) consMidSources.push_back(checkVtxp);
            }
            currentp = mergeVtxp;
        }
        // finalCond = nullptr (already checked via Links)
        BuildResult res;
        res.termVertexp = currentp;
        res.finalCondp = nullptr;
        res.midSources = std::move(consMidSources);
        // mergeVtxp is the OR of all the end-positions we already pushed to
        // midSources, so the main termVtxp -> matchVertex Link would duplicate.
        res.termIsMidMerge = m_isCoverSeq && !res.midSources.empty();
        return res;
    }

    // always[lo:hi] / s_always[lo:hi] (IEEE 1800-2023 16.12.11).
    BuildResult buildPropAlways(AstPropAlways* nodep, SvaStateVertex* entryVtxp,
                                bool isTopLevelStep = false) {
        AstNodeExpr* const propp = nodep->propp();
        const unsigned lo = getConstUInt(nodep->loBoundp());
        if (VN_IS(nodep->hiBoundp(), Unbounded)) {
            // Weak always [lo:$]: unbounded upper bound (IEEE 1800-2023 16.12.11).
            // p must hold at every clock tick at least lo cycles after the attempt
            // start; those ticks are not required to exist, so there is no
            // end-of-trace obligation (weak). Each observed cycle is a safety
            // obligation, so a false p rejects immediately and ends the attempt.
            // A registered vertex holds the attempt while p holds. It must only
            // have clocked edges into it, so with lo == 0 the entry, which may be
            // reached by a link, checks the first tick itself.
            UASSERT_OBJ(!nodep->isStrong(), nodep, "Unbounded always must be weak (V3Width)");
            if (!isTopLevelStep) {
                // Only a top-level step rejects, so an enclosing operator would never see it fail
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: unbounded 'always' in complex property expression");
                return BuildResult::failWithError();
            }
            SvaStateVertex* const sinkp = m_graph.createStateVertex();
            sinkp->m_isRejectSink = true;
            const auto addCheck = [&](SvaStateVertex* fromp) {
                SvaTransEdge* const rejEdgep = guardedLink(fromp, sinkp, sampledClone(propp));
                rejEdgep->m_rejectOnFail = true;
            };
            SvaStateVertex* const holdp = scopedCreateVertex();
            if (lo == 0) {
                addCheck(entryVtxp);
                guardedEdge(entryVtxp, holdp, sampled(propp->cloneTreePure(false)));
            } else {
                guardedEdge(addDelayChain(entryVtxp, lo - 1), holdp);
            }
            guardedEdge(holdp, holdp, sampled(propp->cloneTreePure(false)));
            addCheck(holdp);
            holdp->m_isUnbounded = true;
            // The always holds only if p holds at every later tick, which is not known before
            // the end of simulation, so an attempt never matches (IEEE 1800-2023 16.12.11,
            // 16.14.1)
            holdp->m_neverMatches = true;
            return {holdp, nullptr, {}};
        }
        const unsigned hi = getConstUInt(nodep->hiBoundp());
        // Strong s_always[m:n]: mark every vertex of the attempt so an attempt
        // still before or in its window at end-of-simulation is reported as a liveness
        // failure (IEEE strong: the n+1 ticks must exist). An attempt that has
        // completed earlier in the trace has already cleared its state, so it is
        // not flagged; an attempt whose final tick coincides with $finish is still
        // flagged, matching the strong reference. Weak always[m:n] is not marked.
        VL_RESTORER(m_markStrongPending);
        m_markStrongPending = nodep->isStrong() && !m_noEosFailure && !m_isNegated;
        // Check the first in-window tick, then reuse a guarded fixed-delay ring
        // for the remaining ticks instead of creating one state per cycle.
        SvaStateVertex* currentp = addDelayChain(entryVtxp, lo);
        SvaStateVertex* const checkp = scopedCreateVertex();
        SvaTransEdge* const linkp = guardedLink(currentp, checkp, sampledClone(propp));
        if (isTopLevelStep) linkp->m_rejectOnFail = true;
        currentp = checkp;
        m_temporalGuardStack.push_back(m_graph.addGuard(propp->cloneTreePure(false)));
        currentp = addDelayChain(currentp, hi - lo);
        m_temporalGuardStack.pop_back();
        return {currentp, propp, {}};
    }

    template <typename T_Rep>
    BuildResult buildGotoRep(T_Rep* repp, SvaStateVertex* entryVtxp) {
        FileLine* const flp = repp->fileline();
        AstNodeExpr* const exprp = repp->exprp();
        const unsigned minN = getConstUInt(repp->countp());
        if (minN == 0) return BuildResult::fail();
        const unsigned maxN = repp->maxCountp() ? getConstUInt(repp->maxCountp()) : minN;
        if (m_isCoverSeq) {
            // Several attempts may coalesce in the one-bit wait vertex before reaching the ring,
            // so a cover sequence action block could run too few times.
            warnEndpointUnsupported(flp, "a goto repetition");
            return BuildResult::failWithError();
        }

        AstVar* const hoistVarp = tryHoistSampled(exprp, flp, 2);

        // The first occurrence may be on the entry tick (IEEE 1800-2023 16.9.2). From the
        // entry and from the wait state, false takes a clocked edge to the wait state, while
        // true takes the zero-delay guardedLink on that tick.
        SvaStateVertex* const waitVtxp = scopedCreateVertex();
        SvaStateVertex* currentp = scopedCreateVertex();
        for (SvaStateVertex* const fromp : {entryVtxp, waitVtxp}) {
            guardedEdge(fromp, waitVtxp,
                        new AstLogNot{flp, sampledRefOrClone(hoistVarp, exprp, flp)});
            guardedLink(fromp, currentp, sampledRefOrClone(hoistVarp, exprp, flp));
        }

        if (minN > 1) {
            SvaStateVertex* const ringVtxp = addDelayChain(
                currentp, minN - 1, true, nullptr, sampledRefOrClone(hoistVarp, exprp, flp));
            ringVtxp->m_replayAbortReject = true;
            SvaStateVertex* const checkVtxp = scopedCreateVertex();
            guardedLink(ringVtxp, checkVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
            currentp = checkVtxp;
        }
        // Waiting for an occurrence never rejects. [->N] then has exactly one match, at the
        // Nth occurrence, so later steps are required and may reject
        if (maxN == minN) return {currentp, nullptr, {}};

        // [->M:N]: the range ring holds matches from M through N and advances
        // only on expr, preserving arbitrarily long gaps between occurrences.
        SvaStateVertex* const mergeVtxp = scopedCreateVertex();
        guardedLink(currentp, mergeVtxp);  // accept at match_M
        SvaStateVertex* const ringVtxp = addDelayChain(currentp, maxN - minN + 1, false, nullptr,
                                                       sampledRefOrClone(hoistVarp, exprp, flp));
        ringVtxp->m_replayAbortReject = true;
        SvaStateVertex* const checkVtxp = scopedCreateVertex();
        guardedLink(ringVtxp, checkVtxp, sampledRefOrClone(hoistVarp, exprp, flp));
        guardedLink(checkVtxp, mergeVtxp);
        mergeVtxp->m_isUnbounded = true;  // [->M:N] still has unbounded waits between matches
        m_inUnboundedScope = true;
        return {mergeVtxp, nullptr, {}};
    }

    // Build a nonconsecutive repetition b[=M:N]
    BuildResult buildNonConsRep(AstSNonConsRep* repp, SvaStateVertex* entryVtxp) {
        FileLine* const flp = repp->fileline();
        if (m_isCoverSeq) {  // As for a goto repetition
            warnEndpointUnsupported(flp, "a nonconsecutive repetition");
            return BuildResult::failWithError();
        }
        // A nonconsecutive repetition has several matches. A later step failing after one of
        // them must not reject while another may still match, which the merged threads cannot
        // tell apart, so the later steps would never reject.
        if (m_inSequencePrefix && !m_inAntecedent && !m_noEosFailure) {
            repp->v3warn(E_UNSUPPORTED, "Unsupported: nonconsecutive repetition followed by"
                                        " a later sequence element outside an implication"
                                        " antecedent (IEEE 1800-2023 16.9.2)");
            return BuildResult::failWithError();
        }
        // Only attempt groups lower the empty match of a range of a zero minimum count
        if (!getConstUInt(repp->countp())) {
            repp->v3warn(E_UNSUPPORTED, "Unsupported: zero min count in nonconsecutive"
                                        " repetition range (IEEE 1800-2023 16.9.2).");
            return BuildResult::failWithError();
        }
        const BuildResult gotoResult = buildGotoRep(repp, entryVtxp);
        UASSERT_OBJ(gotoResult.valid(), repp, "V3Width rejects a zero repetition count");
        // b[=M:N] is b[->M:N] ##1 !b[*0:$] (IEEE 1800-2023 16.9.2), so it also matches at each
        // later tick until b holds again. As it has several matches, later steps never reject.
        m_inUnboundedScope = true;
        SvaStateVertex* const endVtxp = scopedCreateVertex();
        guardedLink(gotoResult.termVertexp, endVtxp);
        SvaStateVertex* const waitVtxp = scopedCreateVertex();
        guardedEdge(endVtxp, waitVtxp);
        guardedLink(waitVtxp, endVtxp,
                    new AstLogNot{flp, sampled(repp->exprp()->cloneTreePure(false))});
        return {endVtxp, nullptr, {}};
    }

    // True if the sequence has a zero-minimum consecutive repetition, which may match empty
    static bool hasZeroMinRep(const AstNodeExpr* seqp) {
        return seqp->exists(
            [](const AstSConsRep* repp) { return getConstUInt(repp->countp()) == 0; });
    }

    // True if a leaf's condition has no implication, s_eventually or multi-cycle sequence in it
    // (a leaf can be e.g. 'not (x |-> y)')
    static bool isPlainBoolean(const AstNodeExpr* condp) {
        return !condp->exists([](const AstNodeExpr* np) {
            return np->isMultiCycleSva() || VN_IS(np, Implication) || VN_IS(np, Eventually);
        });
    }
    // Whether an implication decides its vacuous pass on its first tick, with a boolean
    // antecedent and no other implication
    static bool isVacuousAtEntry(const AstImplication* implp) {
        return implp && !implp->isFollowedBy() && isPlainBoolean(implp->lhsp())
               && !implp->rhsp()->exists([](const AstImplication*) { return true; });
    }
    // Whether each attempt of nodep is decided on its first tick, as of aborts of a boolean or of
    // an implication of booleans, so that no two attempts of it end on one tick
    static bool decidedOnEntry(const AstNodeExpr* nodep) {
        if (const AstAbortOn* const abortp = VN_CAST(nodep, AbortOn)) {
            return decidedOnEntry(abortp->propp());
        }
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return implp->isOverlapped() && !implp->isFollowedBy() && isPlainBoolean(implp->lhsp())
                   && isPlainBoolean(implp->rhsp());
        }
        return isPlainBoolean(nodep);
    }
    // Build `b or p` at the end of an asserted property, with b boolean
    BuildResult buildBoolOrProp(AstNodeExpr* boolp, AstNodeExpr* propp, SvaStateVertex* entryVtxp,
                                FileLine* flp) {
        // It holds at once when b holds and otherwise exactly when p does (IEEE 1800-2023
        // 16.12.4). So p is evaluated only when b is false, with the rejections of a top-level
        // property.
        // In a negated property, a success through b would not be counted with the vacuous
        // successes of an implication in p, which fail it too.
        const AstImplication* implp = nullptr;
        if (m_trackVacuous) {
            propp->exists([&implp](const AstImplication* np) {
                if (!np->isFollowedBy()) implp = np;
                return implp != nullptr;
            });
        }
        if (implp) {
            implp->v3warn(E_UNSUPPORTED, "Unsupported: implication inside another property "
                                         "operator in a negated property");
            return BuildResult::failWithError();
        }
        SvaStateVertex* const propEntryp = scopedCreateVertex();
        guardedLink(entryVtxp, propEntryp,
                    new AstLogNot{flp, sampled(boolp->cloneTreePure(false))});
        VL_RESTORER(m_wantBoolLeaf);
        m_wantBoolLeaf = true;
        // An implication passes vacuously when its antecedent does not match (IEEE 1800-2023
        // 16.12.7), which is a pass of the 'or' too. Only a boolean antecedent decides that on
        // the first tick. The vacuous passes of other implications, and of one with another
        // implication in it, are not seen.
        const AstImplication* const implicationp = VN_CAST(propp, Implication);
        const bool vacuousAtEntry = isVacuousAtEntry(implicationp);
        const BuildResult prop = buildExpr(propp, propEntryp, /*isTopLevelStep=*/true);
        if (!prop.valid()) return prop;
        SvaStateVertex* const propTermp = prop.termVertexp;
        // The acceptance of an accept_on in p is a match of p of its own (see buildAbortOn). A
        // ranged end rejects through its ring at the match vertex, which p does not reach
        std::vector<SvaStateVertex*> acceptps;
        for (SvaStateVertex* const midp : prop.midSources) {
            if (!midp->m_isAcceptSink) {
                flp->v3warn(E_UNSUPPORTED,
                            "Unsupported: property 'or' with an operand ending in a ranged delay");
                freeUnlinkedCondp(prop.finalCondp);
                return BuildResult::failWithError();
            }
            acceptps.push_back(midp);
        }
        // After an antecedent of variable length, the threads of several attempts would reach
        // the acceptance together and fail once
        if (!acceptps.empty() && m_variableAntecedent) {
            flp->v3warn(E_UNSUPPORTED, "Unsupported: property 'or' with an accept_on operand "
                                       "after an antecedent of variable length.");
            freeUnlinkedCondp(prop.finalCondp);
            return BuildResult::failWithError();
        }
        // Attempts passing together would pass once, as the merge vertex does not count them,
        // also as failures of a negated property, unless each attempt is decided on its first
        // tick
        if (!acceptps.empty() && m_countsPasses && !decidedOnEntry(propp)) {
            flp->v3warn(E_UNSUPPORTED, "Unsupported: property 'or' with an accept_on operand, "
                                       "negated or with a pass action.");
            freeUnlinkedCondp(prop.finalCondp);
            return BuildResult::failWithError();
        }
        UASSERT_OBJ(!propTermp->m_delayRingSize || propTermp->m_isFixedDelayRing, propTermp,
                    "Ranged delay ring ends a property without mid-window sources");
        // Otherwise reach the merge vertex as p would reach the match vertex
        SvaStateVertex* const mergeVtxp = scopedCreateVertex();
        guardedLink(entryVtxp, mergeVtxp, sampled(boolp->cloneTreePure(false)));
        for (SvaStateVertex* const acceptp : acceptps) guardedLink(acceptp, mergeVtxp);
        if (vacuousAtEntry) {
            guardedLink(propEntryp, mergeVtxp,
                        new AstLogNot{flp, sampled(implicationp->lhsp()->cloneTreePure(false))});
        }
        // Where threads are counted, an attempt an accept_on accepts reaches the merge vertex
        // from its acceptance only, not also from the end of p; one ending on the tick of an
        // abort is decided by the abort, through the acceptance or the reject sink (see
        // buildAbortOn)
        AstNodeExpr* noFirep = nullptr;
        AstNodeExpr* noAcceptp = nullptr;
        for (const AstAbortOn* abortp = m_countsThreads ? VN_CAST(propp, AbortOn) : nullptr;
             abortp; abortp = VN_CAST(abortp->propp(), AbortOn)) {
            AstNodeExpr* const notFirep
                = new AstLogNot{flp, sampled(abortp->condp()->cloneTreePure(false))};
            if (abortp->kind().isAccept()) {
                AstNodeExpr* const clonep = notFirep->cloneTreePure(false);
                noAcceptp = noAcceptp ? new AstLogAnd{flp, noAcceptp, clonep} : clonep;
            }
            noFirep = noFirep ? new AstLogAnd{flp, noFirep, notFirep} : notFirep;
        }
        if (!prop.finalCondp) {
            if (noFirep) {
                guardedLink(propTermp, mergeVtxp, noFirep);
            } else {
                guardedLink(propTermp, mergeVtxp);
            }
            if (noAcceptp) VL_DO_DANGLING(noAcceptp->deleteTree(), noAcceptp);
            return {mergeVtxp, nullptr, {}};
        }
        if (noFirep) VL_DO_DANGLING(noFirep->deleteTree(), noFirep);
        AstNodeExpr* termCondp = sampled(prop.finalCondp->cloneTreePure(false));
        if (noAcceptp) termCondp = new AstLogAnd{flp, termCondp, noAcceptp};
        guardedLink(propTermp, mergeVtxp, termCondp);
        if (!propTermp->m_isUnbounded) {
            SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
            sinkVtxp->m_isRejectSink = true;
            AstNodeExpr* holdsp = sampled(prop.finalCondp->cloneTreePure(false));
            // The abort of a reject_on, at any level, rejects the attempt on its own, counting
            // its threads
            for (const AstAbortOn* abortp = m_countsThreads ? VN_CAST(propp, AbortOn) : nullptr;
                 abortp; abortp = VN_CAST(abortp->propp(), AbortOn)) {
                if (abortp->kind().isAccept()) continue;
                holdsp = new AstLogOr{flp, holdsp, sampled(abortp->condp()->cloneTreePure(false))};
            }
            SvaTransEdge* const edgep = m_graph.addLink(propTermp, sinkVtxp, holdsp);
            edgep->m_rejectOnFail = true;
        }
        freeUnlinkedCondp(prop.finalCondp);
        return {mergeVtxp, nullptr, {}};
    }

    // Collect the operands of nested sequence 'or's
    static void collectOrOperands(AstNodeExpr* nodep, std::vector<AstNodeExpr*>& out) {
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            collectOrOperands(orp->lhsp(), out);
            collectOrOperands(orp->rhsp(), out);
        } else {
            out.push_back(nodep);
        }
    }
    // Operand of a sequence 'or' of fixed-length sequences of boolean leaves
    struct FixedOrOperand final {
        std::map<int, std::vector<AstNodeExpr*>> checks;  // Leaf checks by clock offset
        int length = 0;  // Offset of its last clock tick
    };
    static constexpr size_t MAX_FIXED_OR_OPERANDS = 4;  // Limits the 2^n operand sets tracked
    static constexpr size_t MAX_FIXED_OR_TRANSITIONS = 1024;  // Limits their transitions
    // Sampled checks of an operand at clock offset 'offset', true if it has none there
    static AstNodeExpr* newOperandCondp(const FixedOrOperand& op, int offset, FileLine* flp) {
        const auto it = op.checks.find(offset);
        if (it == op.checks.end()) return new AstConst{flp, AstConst::BitTrue{}};
        AstNodeExpr* condp = nullptr;
        for (AstNodeExpr* const leafp : it->second) {
            AstNodeExpr* const clonep = sampled(newLeafCondp(leafp));
            condp = condp ? new AstLogAnd{flp, condp, clonep} : clonep;
        }
        return condp;
    }
    // Whether any operand in 'mask' holds at clock offset 'offset'
    static AstNodeExpr* newAnyHoldsp(const std::vector<FixedOrOperand>& ops, unsigned mask,
                                     int offset, FileLine* flp) {
        AstNodeExpr* condp = nullptr;
        for (size_t i = 0; i < ops.size(); ++i) {
            if (!(mask & (1U << i))) continue;
            AstNodeExpr* const opp = newOperandCondp(ops[i], offset, flp);
            condp = condp ? new AstLogOr{flp, condp, opp} : opp;
        }
        return condp;
    }
    // Whether every operand in 'mask' holds at clock offset 'offset', or fails if not 'holds'
    static AstNodeExpr* newAllHoldp(const std::vector<FixedOrOperand>& ops, unsigned mask,
                                    int offset, bool holds, FileLine* flp) {
        AstNodeExpr* condp = nullptr;
        for (size_t i = 0; i < ops.size(); ++i) {
            if (!(mask & (1U << i))) continue;
            AstNodeExpr* opp = newOperandCondp(ops[i], offset, flp);
            if (!holds) opp = new AstLogNot{flp, opp};
            condp = condp ? new AstLogAnd{flp, condp, opp} : opp;
        }
        return condp;
    }
    // `s ##N (s1 or s2 ...)` with a fixed cycle delay distributed over the operands of the 'or',
    // or nullptr for other sequences. The caller owns the result.
    static AstNodeExpr* newDistributedOrp(AstSExpr* sexprp) {
        AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay() || delayp->isRangeDelay()) return nullptr;
        if (!VN_IS(sexprp->exprp(), SOr)) return nullptr;
        std::vector<AstNodeExpr*> opps;
        collectOrOperands(sexprp->exprp(), opps);
        AstNodeExpr* resultp = nullptr;
        for (AstNodeExpr* const opp : opps) {
            FileLine* const flp = opp->fileline();
            AstNodeExpr* const preExprp = sexprp->preExprp();
            AstNodeExpr* const termp
                = new AstSExpr{flp, preExprp ? preExprp->cloneTreePure(false) : nullptr,
                               delayp->cloneTree(false), opp->cloneTreePure(false)};
            resultp = resultp ? new AstSOr{sexprp->fileline(), resultp, termp} : termp;
        }
        return resultp;
    }
    // Build `s1 or s2 ...` at the end of an asserted property, with fixed-length sequences of
    // boolean leaves as operands, or return an invalid result for other operands
    BuildResult buildFixedSeqOrProp(AstNodeExpr* lhsp, AstNodeExpr* rhsp,
                                    SvaStateVertex* entryVtxp, FileLine* flp) {
        // It holds when any operand matches, and fails once all have failed (IEEE 1800-2023
        // 16.9.7, 16.12.2). The operands of an attempt start together and have fixed lengths, so
        // at each clock offset track the set of operands of the attempt still matching. Offsets
        // with no check and no end leave the set unchanged, so a delay ring skips them.
        std::vector<AstNodeExpr*> opps;
        collectOrOperands(lhsp, opps);
        collectOrOperands(rhsp, opps);
        if (opps.size() > MAX_FIXED_OR_OPERANDS) return BuildResult::fail();
        std::vector<FixedOrOperand> ops(opps.size());
        std::set<int> offsets{0};  // Offsets of the start, and where an operand checks or ends
        // A strong always also fails at the end of simulation before its last tick (IEEE
        // 1800-2023 16.12.11)
        unsigned strongMask = 0;
        for (size_t i = 0; i < opps.size(); ++i) {
            if (const AstPropAlways* const alwaysp = VN_CAST(opps[i], PropAlways)) {
                // A bounded always of a boolean checks it on each tick of its range
                if (VN_IS(alwaysp->hiBoundp(), Unbounded) || !isPlainBoolean(alwaysp->propp())) {
                    return BuildResult::fail();
                }
                ops[i].length = static_cast<int>(getConstUInt(alwaysp->hiBoundp()));
                for (int k = getConstUInt(alwaysp->loBoundp()); k <= ops[i].length; ++k) {
                    ops[i].checks[k].push_back(alwaysp->propp());
                }
                // cppcheck-suppress knownConditionTrueFalse
                if (alwaysp->isStrong() && !m_noEosFailure && !m_isNegated) {
                    strongMask |= 1U << i;
                }
            } else {
                if (!flattenFixedSeq(opps[i], 0, ops[i].checks)) return BuildResult::fail();
                ops[i].length = fixedLength(opps[i]);
            }
            for (const auto& offsetChecks : ops[i].checks) offsets.insert(offsetChecks.first);
            offsets.insert(ops[i].length);
        }
        SvaStateVertex* const matchVtxp = scopedCreateVertex();
        SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
        sinkVtxp->m_isRejectSink = true;
        // The operand sets an attempt can move to number up to 3^n per checked offset, so their
        // transitions are bounded
        size_t transitions = 0;
        // Vertices of the current offset, by the set of operands still matching
        std::map<unsigned, SvaStateVertex*> livep;
        livep[(1U << ops.size()) - 1] = entryVtxp;
        for (auto it = offsets.begin(); !livep.empty(); ++it) {
            const int offset = *it;
            unsigned checkedMask = 0;
            for (size_t i = 0; i < ops.size(); ++i) {
                if (ops[i].checks.count(offset)) checkedMask |= 1U << i;
            }
            // Vertices entering the delay to the next offset, by the set of operands holding
            std::map<unsigned, SvaStateVertex*> holdp;
            for (const auto& maskVtx : livep) {
                const unsigned mask = maskVtx.first;
                SvaStateVertex* const fromp = maskVtx.second;
                // The attempt fails when no operand still matching holds
                m_graph.addLink(fromp, sinkVtxp, newAnyHoldsp(ops, mask, offset, flp))
                    ->m_rejectOnFail
                    = true;
                // It matches when an operand ending here holds
                unsigned endedMask = 0;
                for (size_t i = 0; i < ops.size(); ++i) {
                    if ((mask & (1U << i)) && ops[i].length == offset) endedMask |= 1U << i;
                }
                if (endedMask) {
                    guardedLink(fromp, matchVtxp, newAnyHoldsp(ops, endedMask, offset, flp));
                }
                // Otherwise it continues with the operands that hold. An operand with no check
                // here holds.
                const unsigned contMask = mask & ~endedMask;
                const unsigned uncheckedMask = contMask & ~checkedMask;
                for (unsigned checkedSub = contMask & checkedMask;;
                     checkedSub = (checkedSub - 1) & contMask & checkedMask) {
                    const unsigned sub = checkedSub | uncheckedMask;
                    if (sub) {
                        if (++transitions > MAX_FIXED_OR_TRANSITIONS) {
                            flp->v3warn(E_UNSUPPORTED,
                                        "Unsupported: sequence 'or' with more than "
                                            << MAX_FIXED_OR_TRANSITIONS
                                            << " transitions between the sets of operands still"
                                               " matching in an asserted property"
                                               " (IEEE 1800-2023 16.9.7)");
                            return BuildResult::failWithError();
                        }
                        AstNodeExpr* condp = newAllHoldp(ops, sub, offset, true, flp);
                        if (const unsigned failMask = (contMask & ~sub) | endedMask) {
                            condp = new AstLogAnd{flp, condp,
                                                  newAllHoldp(ops, failMask, offset, false, flp)};
                        }
                        SvaStateVertex*& toVtxp = holdp[sub];
                        if (!toVtxp) toVtxp = scopedCreateVertex();
                        guardedLink(fromp, toVtxp, condp);
                    }
                    if (!checkedSub) break;
                }
            }
            std::map<unsigned, SvaStateVertex*> nextp;
            for (const auto& subVtx : holdp) {
                const unsigned gap = static_cast<unsigned>(*std::next(it) - offset);
                // The attempt fails at the end of simulation while only strong operands remain
                VL_RESTORER(m_markStrongPending);
                m_markStrongPending = !(subVtx.first & ~strongMask);
                subVtx.second->m_strongPending = m_markStrongPending;
                nextp[subVtx.first] = addDelayChain(subVtx.second, gap);
            }
            livep = std::move(nextp);
        }
        V3Stats::addStatSum("Assertions, NFA 'or' operand set transitions", transitions);
        return {matchVtxp, nullptr, {}};
    }

    // The conjunction of the checks of a sequence of boolean leaves with no cycle delay, or
    // nullptr for other sequences
    static AstNodeExpr* newZeroLengthCondp(AstNodeExpr* nodep, FileLine* flp) {
        std::map<int, std::vector<AstNodeExpr*>> checks;
        if (!flattenFixedSeq(nodep, 0, checks) || checks.size() != 1 || checks.count(0) != 1) {
            return nullptr;
        }
        AstNodeExpr* condp = nullptr;
        for (AstNodeExpr* const leafp : checks[0]) {
            AstNodeExpr* const clonep = newLeafCondp(leafp);
            condp = condp ? new AstLogAnd{flp, condp, clonep} : clonep;
        }
        return condp;
    }

public:
    // Whether an operand of 'or' is a property rather than a sequence (IEEE 1800-2023 16.12)
    static bool isPropertyOperand(const AstNode* const nodep) {
        return nodep->exists([](const AstNodeExpr* const np) {
            const AstLogNot* const notp = VN_CAST(np, LogNot);
            return VN_IS(np, Implication) || VN_IS(np, Until) || VN_IS(np, PropAlways)
                   || VN_IS(np, Eventually) || VN_IS(np, AbortOn)
                   || (notp && hasMultiCycleExpr(notp->lhsp()));
        });
    }

private:
    // Describe an asserted 'or' that buildFixedSeqOrProp does not handle
    static std::string orUnsupportedContext(AstNodeExpr* lhsp, AstNodeExpr* rhsp,
                                            bool wantBoolLeaf) {
        if (!wantBoolLeaf) {
            return "sequence 'or' with a multi-cycle operand inside another operator of an"
                   " asserted property (IEEE 1800-2023 16.9.7)";
        }
        if (isPropertyOperand(lhsp) || isPropertyOperand(rhsp)) {
            return "property 'or' with a property operand in an asserted property"
                   " (IEEE 1800-2023 16.12.4)";
        }
        std::vector<AstNodeExpr*> opps;
        collectOrOperands(lhsp, opps);
        collectOrOperands(rhsp, opps);
        if (opps.size() > MAX_FIXED_OR_OPERANDS) {
            return "sequence 'or' with more than " + std::to_string(MAX_FIXED_OR_OPERANDS)
                   + " operands in an asserted property (IEEE 1800-2023 16.9.7)";
        }
        return "sequence 'or' with an operand that is not a fixed-length sequence of boolean"
               " expressions in an asserted property (IEEE 1800-2023 16.9.7)";
    }

    // Whether an operand of a sequence 'or' holds only booleans, cycle delays, concatenation,
    // nested 'or's and repetitions of booleans, whose matches the merge vertex records exactly
    static bool isMergeableOperand(const AstNodeExpr* nodep) {
        if (isPlainBoolean(nodep)) return true;
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return isMergeableOperand(orp->lhsp()) && isMergeableOperand(orp->rhsp());
        }
        if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            return (!sexprp->preExprp() || isMergeableOperand(sexprp->preExprp()))
                   && isMergeableOperand(sexprp->exprp());
        }
        if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            return isPlainBoolean(repp->exprp());
        }
        if (const AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            return isPlainBoolean(repp->exprp());
        }
        return false;
    }
    // Whether an operand reports its own form in a negated property, by its top-level node only:
    // an implication other than followed-by, or s_eventually, which is not a top-level step there
    static bool reportsOwnNegated(const AstNodeExpr* nodep) {
        const AstImplication* const implp = VN_CAST(nodep, Implication);
        return (implp && !implp->isFollowedBy()) || VN_IS(nodep, Eventually);
    }
    // Whether `lhsp or rhsp` is a sequence 'or' of mergeable operands, some multi-cycle, with
    // more operands than buildFixedSeqOrProp tracks
    static bool isMergeOr(AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        std::vector<AstNodeExpr*> opps;
        collectOrOperands(lhsp, opps);
        collectOrOperands(rhsp, opps);
        if (opps.size() <= MAX_FIXED_OR_OPERANDS) return false;
        bool multiCycle = false;
        for (const AstNodeExpr* const opp : opps) {
            if (!isMergeableOperand(opp)) return false;
            multiCycle |= !isPlainBoolean(opp);
        }
        return multiCycle;
    }
    // Whether nodep is a sequence 'or' with more operands than buildFixedSeqOrProp tracks
    static bool hasManyOrOperands(AstNodeExpr* nodep) {
        if (!VN_IS(nodep, SOr)) return false;
        std::vector<AstNodeExpr*> opps;
        collectOrOperands(nodep, opps);
        return opps.size() > MAX_FIXED_OR_OPERANDS;
    }
    // Build merge vertex for SOr / LogOr: both branches feed into one vertex.
    BuildResult buildOrMerge(AstNodeExpr* lhsp, AstNodeExpr* rhsp, SvaStateVertex* entryVtxp,
                             FileLine* flp, bool wantBoolLeaf) {
        // A sequence 'or' with more operands than buildFixedSeqOrProp tracks, and every 'or'
        // and '||' nested in it, only records matches: an attempt in which every operand fails
        // is not reported, and each matching operand end passes. It is a merge only at the end
        // of a property body, as a sequence prefix a later step would reject after one operand
        // matched while another may still match, and another operator would see every operand
        // end. A plain boolean operand is first split off by buildBoolOrProp, which fails
        // exactly. Quadratic in the length of a source 'or' chain that is not a merge, as each
        // nesting level rescans its operands, like isPropertyOperand and newZeroLengthCondp.
        VL_RESTORER(m_inMergeOr);
        m_inMergeOr = m_inMergeOr
                      || (m_atSeqEnd && !m_inSequencePrefix && !m_noEosFailure && !m_inAntecedent
                          && !(wantBoolLeaf && (isPlainBoolean(lhsp) || isPlainBoolean(rhsp)))
                          && isMergeOr(lhsp, rhsp));
        // An attempt fails when every operand fails, which the merge vertex does not see
        const bool canFail = !m_noEosFailure && !m_inAntecedent && !m_inMergeOr;
        if (wantBoolLeaf || (canFail && !m_inEmptyMatchConsequent)) {
            // Operands with no cycle delay hold or fail at once, as the boolean OR-fold below
            if (AstNodeExpr* const lhsCondp = newZeroLengthCondp(lhsp, flp)) {
                if (AstNodeExpr* const rhsCondp = newZeroLengthCondp(rhsp, flp)) {
                    return {entryVtxp, new AstLogOr{flp, lhsCondp, rhsCondp}, {}};
                }
                VL_DO_DANGLING(lhsCondp->deleteTree(), lhsCondp);
            }
        }
        if (canFail && wantBoolLeaf) {
            // A boolean and a fixed-length operand, such as a bounded always of a boolean, are
            // operands of the 'or' of fixed-length operands, which fails each attempt once
            if ((isPlainBoolean(lhsp) && hasMultiCycleExpr(rhsp))
                || (isPlainBoolean(rhsp) && hasMultiCycleExpr(lhsp))) {
                const BuildResult fixedOr = buildFixedSeqOrProp(lhsp, rhsp, entryVtxp, flp);
                if (fixedOr.valid() || fixedOr.errorEmitted) return fixedOr;
            }
            if (isPlainBoolean(lhsp) && hasMultiCycleExpr(rhsp)) {
                return buildBoolOrProp(lhsp, rhsp, entryVtxp, flp);
            }
            if (isPlainBoolean(rhsp) && hasMultiCycleExpr(lhsp)) {
                return buildBoolOrProp(rhsp, lhsp, entryVtxp, flp);
            }
            if (!isPlainBoolean(lhsp) && !isPlainBoolean(rhsp)) {
                const BuildResult fixedOr = buildFixedSeqOrProp(lhsp, rhsp, entryVtxp, flp);
                if (fixedOr.valid() || fixedOr.errorEmitted) return fixedOr;
                // A property operand reports its own unsupported forms when built
                if (!m_isNegated && !m_isSeqEvent && !isPropertyOperand(lhsp)
                    && !isPropertyOperand(rhsp)) {
                    // The merge vertex below would drop an attempt in which every operand fails
                    flp->v3warn(E_UNSUPPORTED,
                                "Unsupported: " << orUnsupportedContext(lhsp, rhsp, true));
                    return BuildResult::failWithError();
                }
            }
        }
        // Negated, each operand end the merge vertex below records fails the attempt again
        // (IEEE 1800-2023 16.12.3), unless every operand ends on the same tick. Quadratic in the
        // length of an 'or' chain, as each nesting level measures its operands.
        if (m_isNegated && !m_noEosFailure && !m_inAntecedent && !reportsOwnNegated(lhsp)
            && !reportsOwnNegated(rhsp)
            && (fixedLength(lhsp) < 0 || fixedLength(lhsp) != fixedLength(rhsp))) {
            flp->v3warn(E_UNSUPPORTED, "Unsupported: 'or' with operands of different or variable"
                                       " lengths in a negated property (IEEE 1800-2023 16.12.3)");
            return BuildResult::failWithError();
        }
        // A disjunction operand of a body disjunction is a body leaf too, e.g. x || y || z
        VL_RESTORER(m_wantBoolLeaf);
        m_wantBoolLeaf = wantBoolLeaf;
        const BuildResult lhs = buildExpr(lhsp, entryVtxp);
        const BuildResult rhs = buildExpr(rhsp, entryVtxp);
        if (!lhs.valid() || !rhs.valid()) {  // LCOV_EXCL_START -- sub-build fail bail
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return BuildResult::fail(lhs.errorEmitted || rhs.errorEmitted);
        }  // LCOV_EXCL_STOP
        // IEEE 1800-2023 16.14.3: a cover sequence counts every end-of-match. A
        // sequence operand of 'or' can end more than once, but only its final
        // end reaches the merge vertex below, so reject sequence operands rather
        // than under-count. Plain boolean disjunction has one end per cycle and
        // is handled by the OR-fold.
        const bool booleanOnly = lhs.termVertexp == entryVtxp && lhs.finalCondp
                                 && rhs.termVertexp == entryVtxp && rhs.finalCondp;
        if (m_isCoverSeq && !booleanOnly) {
            warnEndpointUnsupported(flp, "a sequence operand of 'or'");
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return BuildResult::failWithError();
        }
        if (booleanOnly && (wantBoolLeaf || (canFail && !m_inEmptyMatchConsequent))) {
            if (isPlainBoolean(lhs.finalCondp) && isPlainBoolean(rhs.finalCondp)) {
                // A disjunction of two plain booleans must be able to reject: return it as a
                // boolean finalCondp. The merge vertex below drops the attempt silently when
                // both operands are false.
                AstNodeExpr* const orCondp
                    = new AstLogOr{flp, lhs.finalCondp->cloneTreePure(false),
                                   rhs.finalCondp->cloneTreePure(false)};
                freeUnlinkedCondp(lhs.finalCondp);
                freeUnlinkedCondp(rhs.finalCondp);
                return {entryVtxp, orCondp, {}};
            }
        }
        // At the root of a property, two 'always' operands of the same strength reject on their
        // own, failing on the ticks upstream does; at the end of simulation two strong operands
        // can report differently from upstream, and neither is exact there
        const AstPropAlways* const lAlwaysp = VN_CAST(lhsp, PropAlways);
        const AstPropAlways* const rAlwaysp = VN_CAST(rhsp, PropAlways);
        const bool rootAlwaysOr
            = m_atRootOr && lAlwaysp && rAlwaysp && lAlwaysp->isStrong() == rAlwaysp->isStrong();
        if (canFail && !m_isNegated && !m_isSeqEvent && !booleanOnly && !rootAlwaysOr) {
            // The merge vertex below would drop an attempt in which every operand fails
            flp->v3warn(E_UNSUPPORTED,
                        "Unsupported: " << orUnsupportedContext(lhsp, rhsp, wantBoolLeaf));
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return BuildResult::failWithError();
        }
        SvaStateVertex* const mergeVtxp = scopedCreateVertex();
        if (booleanOnly) {
            UASSERT_OBJ(lhs.finalCondp && rhs.finalCondp, lhsp,
                        "Single-cycle SOr operands must have finalCondp");
            guardedLink(
                entryVtxp, mergeVtxp,
                new AstLogOr{flp, sampledClone(lhs.finalCondp), sampledClone(rhs.finalCondp)});
        } else {
            for (const BuildResult* const opp : {&lhs, &rhs}) {
                // The first eligible tick of a range delay is a separate source
                std::vector<SvaStateVertex*> endps = opp->midSources;
                endps.push_back(opp->termVertexp);
                for (SvaStateVertex* const endp : endps) {
                    guardedLink(endp, mergeVtxp, sampledClone(opp->finalCondp));
                }
            }
        }
        freeUnlinkedCondp(lhs.finalCondp);
        freeUnlinkedCondp(rhs.finalCondp);
        return {mergeVtxp, nullptr, {}};
    }

    // Build `b and p` at the end of a property, with b boolean
    BuildResult buildBoolAndProp(AstNodeExpr* boolp, AstNodeExpr* propp,
                                 SvaStateVertex* entryVtxp) {
        // It fails at once when b fails and otherwise exactly when p does (IEEE 1800-2023
        // 16.12.5).
        SvaStateVertex* const propEntryp = scopedCreateVertex();
        SvaTransEdge* const edgep
            = guardedLink(entryVtxp, propEntryp, sampled(boolp->cloneTreePure(false)));
        edgep->m_rejectOnFail = true;
        VL_RESTORER(m_wantBoolLeaf);
        m_wantBoolLeaf = true;
        return buildExpr(propp, propEntryp, /*isTopLevelStep=*/true);
    }

    // Vertex active the given number of ticks after the operand matched
    SvaStateVertex* delayedMatchVertex(const BuildResult& operand, unsigned ticks) {
        SvaStateVertex* const matchVtxp = scopedCreateVertex();
        if (operand.finalCondp) {
            guardedLink(operand.termVertexp, matchVtxp,
                        sampled(operand.finalCondp->cloneTreePure(false)));
        } else {
            guardedLink(operand.termVertexp, matchVtxp);
        }
        return addDelayChain(matchVtxp, ticks);
    }

    // Build combiner for SAnd/SIntersect (IEEE 1800-2023 16.9.5), with done-latches for
    // operands of variable length.
    BuildResult buildAndCombiner(AstNodeExpr* lhsExprp, AstNodeExpr* rhsExprp,
                                 SvaStateVertex* entryVtxp, FileLine* flp) {
        // An 'and' in an operand is built by the combiner too: one lowered by newConjoinedAndp
        // would change which failures the combiner reports
        VL_RESTORER(m_inAndCombiner);
        m_inAndCombiner = true;
        // Snapshot-restore scope so LHS liveness does not leak into RHS.
        const bool savedScope = m_inUnboundedScope;
        const bool savedAfterDelay = m_afterUnboundedDelay;
        const BuildResult lhs = buildExpr(lhsExprp, entryVtxp);
        const bool lhsScope = m_inUnboundedScope;
        const bool lhsAfterDelay = m_afterUnboundedDelay;
        m_inUnboundedScope = savedScope;
        m_afterUnboundedDelay = savedAfterDelay;
        const BuildResult rhs = buildExpr(rhsExprp, entryVtxp);
        const bool rhsScope = m_inUnboundedScope;
        m_inUnboundedScope = savedScope || lhsScope || rhsScope;
        m_afterUnboundedDelay = savedAfterDelay || lhsAfterDelay || m_afterUnboundedDelay;
        if (!lhs.valid() || !rhs.valid()) {  // LCOV_EXCL_START -- sub-build fail bail
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return BuildResult::fail(lhs.errorEmitted || rhs.errorEmitted);
        }  // LCOV_EXCL_STOP

        // Single-cycle operands: use boolean AND (done-latch would fire across cycles).
        // If both operands stayed at entry, they must be boolean leaves which
        // buildExpr returns with finalCondp=nodep (non-null).
        if (lhs.termVertexp == entryVtxp && rhs.termVertexp == entryVtxp) {
            UASSERT_OBJ(lhs.finalCondp && rhs.finalCondp, lhsExprp,
                        "Single-cycle SAnd operands must have finalCondp");
            AstNodeExpr* const condp = new AstLogAnd{flp, lhs.finalCondp->cloneTreePure(false),
                                                     rhs.finalCondp->cloneTreePure(false)};
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return {entryVtxp, condp, {}};
        }
        // Range-delay mid-window sources in either sub-branch would need
        // to be folded into the latch's match-now signal, which the
        // current combiner does not support.
        if (!lhs.midSources.empty() || !rhs.midSources.empty()) {
            flp->v3warn(E_UNSUPPORTED,
                        "Unsupported: ranged cycle delay in an operand of property 'and'");
            freeUnlinkedCondp(lhs.finalCondp);
            freeUnlinkedCondp(rhs.finalCondp);
            return BuildResult::failWithError();
        }
        SvaStateVertex* const combVtxp = scopedCreateVertex();
        combVtxp->m_isAndCombiner = true;
        // With fixed lengths, an operand match identifies the start of its attempt, so the
        // shorter operand's match delayed to the composite end pairs with the longer
        // operand's match of the same attempt. A done-latch is shared by overlapping attempts.
        const int lhsLen = fixedLength(lhsExprp);
        const int rhsLen = fixedLength(rhsExprp);
        combVtxp->m_andAligned = lhsLen >= 0 && rhsLen >= 0;
        if (combVtxp->m_andAligned && lhsLen < rhsLen) {
            combVtxp->m_andLhsTermp = delayedMatchVertex(lhs, rhsLen - lhsLen);
        } else {
            combVtxp->m_andLhsTermp = lhs.termVertexp;
            if (lhs.finalCondp) combVtxp->m_andLhsCondp = lhs.finalCondp->cloneTreePure(false);
        }
        if (combVtxp->m_andAligned && rhsLen < lhsLen) {
            combVtxp->m_andRhsTermp = delayedMatchVertex(rhs, lhsLen - rhsLen);
        } else {
            combVtxp->m_andRhsTermp = rhs.termVertexp;
            if (rhs.finalCondp) combVtxp->m_andRhsCondp = rhs.finalCondp->cloneTreePure(false);
        }
        if (lhs.termVertexp->m_isUnbounded || rhs.termVertexp->m_isUnbounded) {
            combVtxp->m_isUnbounded = true;
        }
        // Wire terminal-boolean rejects to a dedicated sink so each side can fail
        // the AND independently. Skip single-cycle operands (single-cycle
        // termVertexp == entryVtxp would fire every cycle) and unbounded ones.
        const bool lhsMultiCycle = (lhs.termVertexp != entryVtxp);
        const bool rhsMultiCycle = (rhs.termVertexp != entryVtxp);
        const bool lhsRejects = lhs.finalCondp && lhsMultiCycle && !lhs.termVertexp->m_isUnbounded;
        const bool rhsRejects = rhs.finalCondp && rhsMultiCycle && !rhs.termVertexp->m_isUnbounded;
        if (lhsRejects || rhsRejects) {
            SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
            sinkVtxp->m_isRejectSink = true;
            if (lhsRejects) {
                SvaTransEdge* const ep
                    = m_graph.addLink(lhs.termVertexp, sinkVtxp, sampledClone(lhs.finalCondp));
                ep->m_rejectOnFail = true;
            }
            if (rhsRejects) {
                SvaTransEdge* const ep
                    = m_graph.addLink(rhs.termVertexp, sinkVtxp, sampledClone(rhs.finalCondp));
                ep->m_rejectOnFail = true;
            }
        }
        freeUnlinkedCondp(lhs.finalCondp);
        freeUnlinkedCondp(rhs.finalCondp);
        return {combVtxp, nullptr, {}};
    }

    // Limits the vertices plus condition nodes a variable-length 'within' adds, which has a
    // vertex per tick of its operands and phase, where delay rings would have one per delay
    static constexpr uint64_t MAX_WITHIN_SIZE = 16384;

    // Whether boolean leafp requires boolean condp to be false: a conjunct of leafp is the
    // logical negation of condp, or condp of the conjunct
    static bool excludes(const AstNodeExpr* leafp, const AstNodeExpr* condp) {
        if (const AstLogAnd* const andp = VN_CAST(leafp, LogAnd)) {
            return excludes(andp->lhsp(), condp) || excludes(andp->rhsp(), condp);
        }
        return isNegationOf(leafp, condp) || isNegationOf(condp, leafp);
    }
    static bool isNegationOf(const AstNodeExpr* notp, const AstNodeExpr* exprp) {
        if (const AstLogNot* const lognotp = VN_CAST(notp, LogNot)) {
            return lognotp->lhsp()->sameTree(exprp);
        }
        const AstNot* const bitnotp = VN_CAST(notp, Not);
        return bitnotp && bitnotp->width() == 1 && bitnotp->lhsp()->sameTree(exprp);
    }

    // Whether nodep is booleans joined by fixed cycle delays
    static bool isBooleanChain(AstNodeExpr* nodep) {
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            return delayp && delayp->isCycleDelay() && !delayp->isRangeDelay()
                   && isUIntConst(delayp->lhsp())
                   && (!sexprp->preExprp() || isBooleanChain(sexprp->preExprp()))
                   && isBooleanChain(sexprp->exprp());
        }
        return isPlainBoolean(nodep);
    }
    // Ticks of the longest match of a sequence isBooleanChain accepts, with each
    // repetition at its maximum, or one more than its minimum if unbounded
    static uint64_t chainTicks(AstNodeExpr* nodep) {
        if (AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            const uint64_t minN = getConstUInt(repp->countp());
            if (repp->unbounded()) return minN + 1;
            return repp->maxCountp() ? getConstUInt(repp->maxCountp()) : minN;
        }
        AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        if (!sexprp) return 1;
        const uint64_t delay = getConstUInt(VN_AS(sexprp->delayp(), Delay)->lhsp());
        const uint64_t preTicks = sexprp->preExprp() ? chainTicks(sexprp->preExprp()) : 1;
        // A zero delay fuses the last tick of the prefix with the first of the rest
        return preTicks - 1 + delay + chainTicks(sexprp->exprp());
    }

    // Split a concatenation into its operands and the cycle delays between them
    static bool splitConcat(AstNodeExpr* nodep, std::vector<AstNodeExpr*>& operandps,
                            std::vector<AstDelay*>& delayps) {
        AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        if (!sexprp || !sexprp->preExprp()) {
            operandps.push_back(nodep);
            return true;
        }
        AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay() || delayp->isRangeDelay()
            || !isUIntConst(delayp->lhsp())) {
            return false;
        }
        if (!splitConcat(sexprp->preExprp(), operandps, delayps)) return false;
        delayps.push_back(delayp);
        return splitConcat(sexprp->exprp(), operandps, delayps);
    }

    // The consecutive repetition of an outer 'within' operand `P ##1 b[*m:n] ##1 Q` with
    // boolean b and boolean chains P and Q, or nullptr. Fills operandps/delayps, the operands
    // of the concatenation and the delays between them.
    static AstSConsRep* runRepetition(AstNodeExpr* outerp, std::vector<AstNodeExpr*>& operandps,
                                      std::vector<AstDelay*>& delayps, size_t& repIndex) {
        if (!splitConcat(outerp, operandps, delayps)) return nullptr;
        AstSConsRep* repp = nullptr;
        for (size_t i = 0; i < operandps.size(); ++i) {
            if (isBooleanChain(operandps[i])) continue;
            AstSConsRep* const runp = VN_CAST(operandps[i], SConsRep);
            if (repp || !runp || !isPlainBoolean(runp->exprp()) || !isUIntConst(runp->countp())
                || (runp->maxCountp() && !isUIntConst(runp->maxCountp()))) {
                return nullptr;
            }
            repp = runp;
            repIndex = i;
        }
        if (!repp || repIndex == 0 || repIndex + 1 == operandps.size()) return nullptr;
        if (getConstUInt(delayps[repIndex - 1]->lhsp()) != 1
            || getConstUInt(delayps[repIndex]->lhsp()) != 1) {
            return nullptr;
        }
        return repp;
    }

    // Whether boolean chain operandp checks a pure boolean requiring boolean condp to be false
    // on its last (else first) tick: its last (first) boolean, which is checked on that tick
    static bool edgeExcludes(AstNodeExpr* operandp, bool last, const AstNodeExpr* condp) {
        while (AstSExpr* const sexprp = VN_CAST(operandp, SExpr)) {
            // A leading delay leaves the first tick unchecked
            if (!last && !sexprp->preExprp()) return false;
            operandp = last ? sexprp->exprp() : sexprp->preExprp();
        }
        return operandp->isPure() && excludes(operandp, condp);
    }

    // Sampled checks of a fixed inner sequence at clock offset 'offset', or nullptr if none
    static AstNodeExpr* newInnerCheckp(const std::map<int, std::vector<AstNodeExpr*>>& checks,
                                       int offset, FileLine* flp) {
        const auto it = checks.find(offset);
        if (it == checks.end()) return nullptr;
        AstNodeExpr* condp = nullptr;
        for (AstNodeExpr* const leafp : it->second) {
            AstNodeExpr* const checkp = sampled(newLeafCondp(leafp));
            condp = condp ? new AstLogAnd{flp, condp, checkp} : checkp;
        }
        return condp;
    }

    // Whether constant expression exprp is a two-state value of at most 32 bits, as
    // getConstUInt reads it
    static bool isUIntConst(AstNodeExpr* exprp) {
        AstNodeExpr* const constp = V3Const::constifyEdit(exprp->cloneTreePure(false));
        const AstConst* const cp = VN_CAST(constp, Const);
        const bool fits = cp && !cp->num().isFourState() && cp->num().fitsInUInt();
        VL_DO_DANGLING(constp->deleteTree(), constp);
        return fits;
    }

    static BuildResult withinTooLarge(AstSWithin* nodep) {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'within' with a variable-length outer sequence"
                                     " needing more than "
                                         << MAX_WITHIN_SIZE << " states and conditions");
        return BuildResult::failWithError();
    }

    // New vertex of a later phase of a variable-length 'within', with the scope of outer vertex
    // fromp, which has no throughout guard (see buildVarLenWithin)
    SvaStateVertex* newPhaseVertex(const SvaStateVertex* fromp) {
        SvaStateVertex* const vtxp = m_graph.createStateVertex();
        vtxp->m_isUnbounded = fromp->m_isUnbounded;
        vtxp->m_strongPending = fromp->m_strongPending;
        return vtxp;
    }

    // Lower `seq1 within seq2` (IEEE 1800-2023 16.9.10) for seq2 = `P ##1 b[*m:n] ##1 Q`, where
    // the tick of P before the repetition and the tick of Q after it each require !b, and a
    // seq1 of booleans checking c_0 .. c_L at its clock offsets. The repetition is then the
    // maximal run of b after P, so each attempt of seq2 matches at most once, and as P requires
    // !b no two attempts end on one tick. So the per-tick result of the cover property whose
    // whole sequence this is reports each successful attempt once (IEEE 1800-2023 16.14.3),
    // however many placements of seq1 match. Returns an invalid result without an error if
    // seq1 and seq2 are not of that form.
    //
    // seq2 is built once, as phase 0, where seq1 has not started, with a vertex on each tick;
    // phases 1 .. L+1 copy it, where seq1 has checked that many offsets. Each thread of seq2
    // enters every tick at one arrival vertex: the entry, or a registered vertex, which a
    // clocked edge enters and no Link does. There a phase-q thread checks c_q and continues in
    // phase q+1 from the arrival's junction vertex, which has the arrival's outgoing edges; a
    // phase-0 thread also stays in phase 0, so seq1 can start on any later tick. seq2 matching
    // in phase L+1 is a match of seq1 within seq2.
    BuildResult buildVarLenWithin(AstSWithin* nodep, SvaStateVertex* entryVtxp) {
        FileLine* const flp = nodep->fileline();
        // Checked before fixedLength and flattenFixedSeq, as the bounds can be large
        std::vector<AstNodeExpr*> operandps;
        std::vector<AstDelay*> delayps;
        size_t repIndex = 0;
        AstSConsRep* const repp = isBooleanChain(nodep->lhsp())
                                      ? runRepetition(nodep->rhsp(), operandps, delayps, repIndex)
                                      : nullptr;
        if (!repp || !repp->exprp()->isPure()
            || !edgeExcludes(operandps[repIndex - 1], true, repp->exprp())
            || !edgeExcludes(operandps[repIndex + 1], false, repp->exprp())) {
            return BuildResult::fail();
        }
        // The conditions become module state shared by all attempts, and sampled temporaries
        // evaluated once per tick, so they may only be pure and read variables that live as
        // long as the module
        if (!nodep->isPure() || nodep->exists([](const AstNode* np) {
                // A class handle, through which a member would be read, or a call may read
                // other state
                if (np->dtypep() && VN_IS(np->dtypep()->skipRefp(), ClassRefDType)) return true;
                if (VN_IS(np, NodeFTaskRef) || VN_IS(np, CMethodHard)) return true;
                const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef);
                if (!refp) return false;
                const AstVar* const varp = refp->varp();
                return !varp || varp->isFuncLocal() || varp->lifetime().isAutomatic()
                       || varp->isClassMember();
            })) {
            return BuildResult::fail();
        }
        uint64_t outerTicks = 0;
        for (AstNodeExpr* const operandp : operandps) outerTicks += chainTicks(operandp);
        for (AstDelay* const delayp : delayps) outerTicks += getConstUInt(delayp->lhsp());
        const uint64_t innerTicks = chainTicks(nodep->lhsp());
        uint64_t concats = 0;
        nodep->rhsp()->foreach([&concats](const AstSExpr*) { ++concats; });
        const uint64_t innerNodes = nodep->lhsp()->nodeCount();
        const uint64_t outerNodes = nodep->rhsp()->nodeCount();
        // Each factor is checked first, so the products below cannot wrap
        for (const uint64_t factor : {innerTicks, outerTicks, concats, innerNodes, outerNodes}) {
            if (factor > MAX_WITHIN_SIZE) return withinTooLarge(nodep);
        }
        // Phase 0 has the entry, per tick at most a delay vertex and the two of a repetition
        // step, and per concatenation a check vertex and the merge of an empty repetition; each
        // vertex has at most three outgoing edges. Its conditions are sampled clones of the
        // booleans of seq2 and a condition per repetition step. Each of the innerTicks later
        // phases clones phase 0, adds at most a junction per vertex, and checks seq1's booleans
        // at one offset from each junction.
        const uint64_t phase0Vertices = 3 * outerTicks + 2 * concats + 2;
        const uint64_t phase0CondNodes = 2 * outerNodes + 2 * outerTicks;
        const uint64_t size = 4 * (2 * innerTicks + 1) * phase0Vertices
                              + (innerTicks + 1) * phase0CondNodes
                              + innerTicks * phase0Vertices * (2 * innerNodes + 1);
        if (size > MAX_WITHIN_SIZE) return withinTooLarge(nodep);
        std::map<int, std::vector<AstNodeExpr*>> innerChecks;
        flattenFixedSeq(nodep->lhsp(), 0, innerChecks);
        const int innerLen = fixedLength(nodep->lhsp());
        SvaStateVertex* const startp = scopedCreateVertex();
        guardedLink(entryVtxp, startp);
        BuildResult outer;
        {
            // In a cover property each match of seq2 counts, as one without seq1 does not end
            // the attempt, and none rejects
            VL_RESTORER(m_perTickVertices);
            m_perTickVertices = true;
            outer = buildExpr(nodep->rhsp(), startp);
        }
        if (!outer.valid()) return outer;
        UASSERT_OBJ(outer.midSources.empty() && !outer.termIsMidMerge, nodep,
                    "Variable-length within outer sequence with mid-window sources");
        // Phase 0 vertices, in creation order
        std::vector<SvaStateVertex*> vtxps;
        std::unordered_map<const SvaStateVertex*, size_t> indexes;
        for (V3GraphVertex& vtxr : m_graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            if (vtxps.empty() && vtxp != startp) continue;
            // A vertex on each tick has no ring, throughout guard, combiner, reject sink or
            // enclosing abort yet
            UASSERT_OBJ(!vtxp->m_isMatch && !vtxp->m_delayRingSize && !vtxp->m_isFixedDelayRing
                            && !vtxp->m_delayRingClearCondp && !vtxp->m_delayRingAdvanceCondp
                            && !vtxp->m_replayAbortReject && !vtxp->m_abortClearp
                            && !vtxp->m_abortRejectp && !vtxp->m_isAndCombiner
                            && !vtxp->m_andLhsTermp && !vtxp->m_andRhsTermp && !vtxp->m_andLhsCondp
                            && !vtxp->m_andRhsCondp && !vtxp->m_isRejectSink
                            && vtxp->m_guardps.empty(),
                        vtxp, "Variable-length within outer vertex not built per tick");
            indexes.emplace(vtxp, vtxps.size());
            vtxps.push_back(vtxp);
        }
        std::vector<bool> arrivals(vtxps.size());
        std::vector<const SvaTransEdge*> edgeps;
        for (size_t i = 0; i < vtxps.size(); ++i) {
            bool clocked = false;
            bool linked = false;
            for (const V3GraphEdge& edger : vtxps[i]->inEdges()) {
                (static_cast<const SvaTransEdge&>(edger).m_consumesCycle ? clocked : linked)
                    = true;
            }
            UASSERT_OBJ(!clocked || !linked, vtxps[i], "Registered vertex with an incoming Link");
            arrivals[i] = !i || clocked;
            for (const V3GraphEdge& edger : vtxps[i]->outEdges()) {
                const SvaTransEdge* const tedgep = static_cast<const SvaTransEdge*>(&edger);
                UASSERT_OBJ(indexes.count(tedgep->toVtxp()) && tedgep->toVtxp() != startp
                                && !tedgep->m_rejectOnFail && !tedgep->m_condVtxp
                                && !tedgep->m_abortReject,
                            vtxps[i], "Variable-length within outer edge not built per tick");
                edgeps.push_back(tedgep);
            }
        }
        // Copies by phase; the entry has none, and a junction only in phase 1
        const size_t lastPhase = static_cast<size_t>(innerLen) + 1;
        std::vector<std::vector<SvaStateVertex*>> copyps(lastPhase + 1);
        std::vector<std::vector<SvaStateVertex*>> junctionps(lastPhase + 1);
        for (size_t q = 1; q <= lastPhase; ++q) {
            copyps[q].resize(vtxps.size());
            junctionps[q].resize(vtxps.size());
            for (size_t i = 0; i < vtxps.size(); ++i) {
                if (i) copyps[q][i] = newPhaseVertex(vtxps[i]);
                if (arrivals[i] && (i || q == 1)) junctionps[q][i] = newPhaseVertex(vtxps[i]);
            }
        }
        for (const SvaTransEdge* const tedgep : edgeps) {
            const size_t from = indexes.at(tedgep->fromVtxp());
            const size_t to = indexes.at(tedgep->toVtxp());
            for (size_t q = 1; q <= lastPhase; ++q) {
                SvaStateVertex* const fromp
                    = arrivals[from] ? junctionps[q][from] : copyps[q][from];
                if (!fromp) continue;
                SvaTransEdge* const copyp = new SvaTransEdge{
                    &m_graph.m_graph, fromp, copyps[q][to],
                    tedgep->m_condp ? tedgep->m_condp->cloneTreePure(false) : nullptr,
                    tedgep->m_consumesCycle};
                copyp->m_guardps = tedgep->m_guardps;
            }
        }
        for (size_t i = 0; i < vtxps.size(); ++i) {
            if (!arrivals[i]) continue;
            m_graph.addLink(vtxps[i], junctionps[1][i], newInnerCheckp(innerChecks, 0, flp));
            if (!i) continue;
            for (size_t q = 1; q < lastPhase; ++q) {
                m_graph.addLink(copyps[q][i], junctionps[q + 1][i],
                                newInnerCheckp(innerChecks, static_cast<int>(q), flp));
            }
            m_graph.addLink(copyps[lastPhase][i], junctionps[lastPhase][i]);
        }
        const size_t term = indexes.at(outer.termVertexp);
        SvaStateVertex* const termp
            = arrivals[term] ? junctionps[lastPhase][term] : copyps[lastPhase][term];
        UASSERT_OBJ(termp, nodep, "Variable-length within outer sequence ends on its entry");
        // A thread can only be in a vertex reachable from the entry. Later phases have no copy of
        // the entry, so some of their vertices are not, and as their state would have no inputs,
        // remove them. Phase 0 is reachable, as it is built from the entry.
        std::unordered_set<const SvaStateVertex*> reachedps{startp};
        std::vector<const SvaStateVertex*> workps{startp};
        while (!workps.empty()) {
            const SvaStateVertex* const vtxp = workps.back();
            workps.pop_back();
            for (const V3GraphEdge& edger : vtxp->outEdges()) {
                const SvaStateVertex* const top = static_cast<const SvaTransEdge&>(edger).toVtxp();
                if (reachedps.emplace(top).second) workps.push_back(top);
            }
        }
        const bool termReached = reachedps.count(termp);
        for (size_t q = 1; q <= lastPhase; ++q) {
            for (std::vector<SvaStateVertex*>* const phasepsp : {&copyps[q], &junctionps[q]}) {
                for (SvaStateVertex*& vtxp : *phasepsp) {
                    if (vtxp && !reachedps.count(vtxp)) {
                        VL_DO_CLEAR(vtxp->unlinkDelete(&m_graph.m_graph), vtxp = nullptr);
                    }
                }
            }
        }
        // Ignoring conditions, a path reaches the last phase of the terminal exactly if seq2 has
        // a match of at least as many ticks as seq1, so otherwise seq1 is longer than every
        // match of seq2 (IEEE 1800-2023 16.9.10)
        if (!termReached) {
            for (size_t q = 1; q <= lastPhase; ++q) {
                for (SvaStateVertex* const vtxp : copyps[q]) {
                    if (vtxp) vtxp->unlinkDelete(&m_graph.m_graph);
                }
                for (SvaStateVertex* const vtxp : junctionps[q]) {
                    if (vtxp) vtxp->unlinkDelete(&m_graph.m_graph);
                }
            }
            for (size_t i = vtxps.size() - 1; i > 0; --i) {
                VL_DO_DANGLING(vtxps[i]->unlinkDelete(&m_graph.m_graph), vtxps[i]);
            }
            freeUnlinkedCondp(outer.finalCondp);
            return buildNeverMatchIntersect(
                nodep, startp, false, "the inner sequence is longer than the outer sequence");
        }
        return {termp, outer.finalCondp, {}};
    }

    // Lower `seq1 within seq2` (IEEE 1800-2023 16.9.10) as:
    //   (OR_{i in 0..slack} 1 ##i seq1 ##(slack-i) 1) intersect seq2
    // Both operands must have fixed length (no ranged cycle delays).
    // The OR lives inside a single SIntersect so one AndCombiner done-latch
    // serves all offsets; lifting it out would double-count matches where
    // multiple offsets accept on the same seq2 end cycle.
    BuildResult buildSWithin(AstSWithin* nodep, SvaStateVertex* entryVtxp,
                             bool isTopLevelStep = false) {
        const int innerLen = fixedLength(nodep->lhsp());
        const int outerLen = fixedLength(nodep->rhsp());
        if (innerLen < 0 || outerLen < 0) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: within with ranged cycle-delay operand");
            return BuildResult::failWithError();
        }
        if (innerLen > outerLen) {
            return buildNeverMatchIntersect(
                nodep, entryVtxp, isTopLevelStep,
                "the inner sequence is longer than the outer sequence");
        }
        FileLine* const flp = nodep->fileline();
        const int slack = outerLen - innerLen;
        // The alternative inner placements below form a sequence 'or', which drops an attempt
        // in which every placement fails
        if (slack && !m_noEosFailure && !m_inAntecedent && !m_isNegated && !m_isSeqEvent) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'within' with an inner sequence shorter"
                                         " than the outer sequence in an asserted property"
                                         " (IEEE 1800-2023 16.9.10)");
            return BuildResult::failWithError();
        }
        AstNodeExpr* innerOrp = nullptr;
        for (int i = 0; i <= slack; ++i) {
            const int postPad = slack - i;
            AstNodeExpr* branchp = nodep->lhsp()->cloneTreePure(false);
            if (i > 0) {
                AstConst* const prePadp = new AstConst{flp, AstConst::BitTrue{}};
                AstDelay* const delayp
                    = new AstDelay{flp, new AstConst{flp, static_cast<uint32_t>(i)}, true};
                AstSExpr* const wrappedp = new AstSExpr{flp, prePadp, delayp, branchp};
                wrappedp->dtypeSetBit();
                branchp = wrappedp;
            }
            if (postPad > 0) {
                AstConst* const postTruep = new AstConst{flp, AstConst::BitTrue{}};
                AstDelay* const delayp
                    = new AstDelay{flp, new AstConst{flp, static_cast<uint32_t>(postPad)}, true};
                AstSExpr* const wrappedp = new AstSExpr{flp, branchp, delayp, postTruep};
                wrappedp->dtypeSetBit();
                branchp = wrappedp;
            }
            innerOrp = innerOrp ? static_cast<AstNodeExpr*>(new AstSOr{flp, innerOrp, branchp})
                                : branchp;
        }
        AstNodeExpr* const outerClonep = nodep->rhsp()->cloneTreePure(false);
        AstNodeExpr* const combinedp = new AstSIntersect{flp, innerOrp, outerClonep};
        // Of operands of one tick, the final condition is their 'and', which an attempt fails
        // without (IEEE 1800-2023 16.9.10)
        return buildFromLoweringTree(combinedp, entryVtxp, isTopLevelStep);
    }

    // Collect the boolean leaf checks of a fixed-length sequence keyed by their
    // clock offset from the start. Returns false for anything other than nested
    // AstSExpr with fixed cycle delays over boolean leaves (e.g. throughout).
    static bool flattenFixedSeq(AstNodeExpr* nodep, int baseOffset,
                                std::map<int, std::vector<AstNodeExpr*>>& out) {
        return flattenFixedSeqLength(nodep, baseOffset, out) != FLATTEN_FAILED;
    }

public:
    // The boolean leaf checks of a fixed-length sequence by clock offset, and its length, if it is
    // a fixed-length sequence of boolean leaves
    static bool fixedChecks(AstNodeExpr* nodep, std::map<int, std::vector<AstNodeExpr*>>& out,
                            int& length) {
        if (!flattenFixedSeq(nodep, 0, out)) return false;
        length = fixedLength(nodep);
        return length >= 0;
    }

private:
    // flattenFixedSeq returning in the same pass fixedLength of the sequence, -1 if that has
    // none (an implication leaf), or FLATTEN_FAILED, so it is linear in the sequence
    static constexpr int FLATTEN_FAILED = -2;
    static int flattenFixedSeqLength(AstNodeExpr* nodep, int baseOffset,
                                     std::map<int, std::vector<AstNodeExpr*>>& out) {
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (!delayp || !delayp->isCycleDelay() || delayp->isUnbounded()) {
                return FLATTEN_FAILED;
            }
            const unsigned delayCycles = getConstUInt(delayp->lhsp());
            if (delayp->isRangeDelay() && getConstUInt(delayp->rhsp()) != delayCycles) {
                return FLATTEN_FAILED;
            }
            int preLen = 0;
            if (AstNodeExpr* const prep = sexprp->preExprp()) {
                preLen = flattenFixedSeqLength(prep, baseOffset, out);
                if (preLen < 0) return FLATTEN_FAILED;
            }
            const int bodyLen
                = flattenFixedSeqLength(sexprp->exprp(), baseOffset + preLen + delayCycles, out);
            if (bodyLen < 0) return bodyLen;
            return preLen + delayCycles + bodyLen;
        }
        if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            // N iterations, each starting on the tick after the previous one ends
            // (IEEE 1800-2023 16.9.2)
            const int count = repp->maxCountp() || repp->unbounded()
                                  ? 0
                                  : static_cast<int>(getConstUInt(repp->countp()));
            if (!count) return FLATTEN_FAILED;
            const int len = flattenFixedSeqLength(repp->exprp(), baseOffset, out);
            if (len < 0) return FLATTEN_FAILED;
            // The later iterations flatten as the first did
            for (int i = 1; i < count; ++i) {
                flattenFixedSeqLength(repp->exprp(), baseOffset + i * (len + 1), out);
            }
            return count * (len + 1) - 1;
        }
        if (VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect)) {
            // Both operands of fixed length hold their checks (IEEE 1800-2023 16.9.5, 16.9.6)
            const AstSAnd* const andp = VN_CAST(nodep, SAnd);
            if (andp && andp->propertyControl()) return FLATTEN_FAILED;
            const int lhsLen
                = flattenFixedSeqLength(VN_AS(nodep, NodeBiop)->lhsp(), baseOffset, out);
            if (lhsLen < 0) return FLATTEN_FAILED;
            const int rhsLen
                = flattenFixedSeqLength(VN_AS(nodep, NodeBiop)->rhsp(), baseOffset, out);
            if (rhsLen < 0 || (!andp && lhsLen != rhsLen)) return FLATTEN_FAILED;
            return std::max(lhsLen, rhsLen);
        }
        if (AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            // Over a single-cycle sequence, both conditions hold at that tick (IEEE 1800-2023
            // 16.9.9)
            if (!isPlainBoolean(throughp->lhsp())
                || flattenFixedSeqLength(throughp->rhsp(), baseOffset, out) != 0) {
                return FLATTEN_FAILED;
            }
            out[baseOffset].push_back(throughp->lhsp());
            return 0;
        }
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            // A boolean leaf if single-cycle, see newLeafCondp
            std::map<int, std::vector<AstNodeExpr*>> lhsChecks;
            std::map<int, std::vector<AstNodeExpr*>> rhsChecks;
            if (!implp->isOverlapped() || implp->isFollowedBy()
                || !flattenFixedSeq(implp->lhsp(), 0, lhsChecks)
                || !flattenFixedSeq(implp->rhsp(), 0, rhsChecks) || lhsChecks.size() != 1
                || !lhsChecks.count(0) || rhsChecks.size() != 1 || !rhsChecks.count(0)) {
                return FLATTEN_FAILED;
            }
            out[baseOffset].push_back(nodep);
            return -1;  // As fixedLength
        }
        if (!isPlainBoolean(nodep)) return FLATTEN_FAILED;
        out[baseOffset].push_back(nodep);
        return 0;
    }

public:
    // Condition of a leaf that flattenFixedSeq collected
    static AstNodeExpr* newLeafCondp(AstNodeExpr* leafp) {
        const AstImplication* const implp = VN_CAST(leafp, Implication);
        if (!implp) return leafp->cloneTreePure(false);
        // A single-cycle overlapped implication holds unless its antecedent holds and its
        // consequent does not (IEEE 1800-2023 16.12.7)
        FileLine* const flp = implp->fileline();
        AstNodeExpr* const notAntp = new AstLogNot{flp, newZeroLengthCondp(implp->lhsp(), flp)};
        notAntp->dtypeSetBit();
        AstNodeExpr* const condp
            = new AstLogOr{flp, notAntp, newZeroLengthCondp(implp->rhsp(), flp)};
        condp->dtypeSetBit();
        return condp;
    }

public:
    // Replace each largest 'and' subtree of fixed-length operands in the 'and' tree under
    // rootp by the conjunction of all its operands at once, so that a long chain is flattened
    // once instead of once per 'and' (see conjoinFixedSeqList)
    static void conjoinFixedAndTree(AstSAnd* rootp) {
        std::vector<AstNodeExpr*> leafps;
        if (conjoinFixedAndSubtree(rootp, leafps)) replaceByConjunction(rootp, leafps, 0);
    }

private:
    // Conjoin fixed-length sequences starting together into one sequence, or null
    static AstNodeExpr* conjoinFixedSeqList(const std::vector<AstNodeExpr*>& opps, FileLine* flp) {
        // At each clock offset AND the boolean checks of all operands, ending with the longest
        // operand, which is exact for 'and' (IEEE 1800-2023 16.9.5). Null if an operand is not a
        // fixed sequence of boolean leaves.
        std::map<int, std::vector<AstNodeExpr*>> checks;
        for (AstNodeExpr* const opp : opps) {
            if (!flattenFixedSeq(opp, 0, checks)) return nullptr;
        }
        AstNodeExpr* const resultp = newCheckSeqp(checks, flp);
        if (resultp) {
            V3Stats::addStatSum("Assertions, NFA conjoined sequence nodes cloned",
                                resultp->nodeCount());
        }
        return resultp;
    }
    // An operand of an 'and' tree, which an 'and' that is not a property operator continues
    static AstSAnd* andTreeNode(AstNode* nodep) {
        AstSAnd* const andp = VN_CAST(nodep, SAnd);
        return andp && !andp->propertyControl() ? andp : nullptr;
    }
    // Append the operands of the 'and' tree under nodep to leafps, and conjoin its largest
    // subtrees of fixed-length operands below it; true if all its operands are fixed-length
    static bool conjoinFixedAndSubtree(AstNodeExpr* nodep, std::vector<AstNodeExpr*>& leafps) {
        AstSAnd* const andp = andTreeNode(nodep);
        if (!andp) {
            // Not an operand with a match item, which a conjunction would clone
            std::map<int, std::vector<AstNodeExpr*>> checks;
            leafps.push_back(nodep);
            return !hasExprStmt(nodep) && flattenFixedSeq(nodep, 0, checks);
        }
        const size_t lhsBegin = leafps.size();
        const bool lhsFixed = conjoinFixedAndSubtree(andp->lhsp(), leafps);
        const size_t rhsBegin = leafps.size();
        const bool rhsFixed = conjoinFixedAndSubtree(andp->rhsp(), leafps);
        if (lhsFixed && rhsFixed) return true;
        // The operands of the other side stay as they are
        if (lhsFixed) replaceByConjunction(andp->lhsp(), leafps, lhsBegin, rhsBegin);
        if (rhsFixed) replaceByConjunction(andp->rhsp(), leafps, rhsBegin);
        return false;
    }
    // Replace nodep, an 'and' subtree whose operands are leafps[beginIdx, endIdx), by their
    // conjunction
    static void replaceByConjunction(AstNodeExpr* nodep, const std::vector<AstNodeExpr*>& leafps,
                                     size_t beginIdx, size_t endIdx = SIZE_MAX) {
        if (!andTreeNode(nodep)) return;
        if (endIdx == SIZE_MAX) endIdx = leafps.size();
        const std::vector<AstNodeExpr*> opps{leafps.begin() + beginIdx, leafps.begin() + endIdx};
        if (AstNodeExpr* const conjp = conjoinFixedSeqList(opps, nodep->fileline())) {
            nodep->replaceWith(conjp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
        }
    }
    // Conjoin two fixed-length sequences starting together into one sequence, or null
    static AstNodeExpr* conjoinFixedSeqs(AstNodeExpr* lhsp, AstNodeExpr* rhsp, FileLine* flp) {
        // At each clock offset AND the boolean checks of both operands. The result ends with the
        // longer operand, which is exact for 'and' (IEEE 1800-2023 16.9.5), and for 'intersect'
        // of equal lengths (16.9.6). Null if an operand is not a fixed sequence of boolean leaves.
        std::map<int, std::vector<AstNodeExpr*>> checks;
        if (!flattenFixedSeq(lhsp, 0, checks) || !flattenFixedSeq(rhsp, 0, checks)) return nullptr;
        return newCheckSeqp(checks, flp);
    }
    // A sequence of the boolean checks at each clock offset, or null if none
    static AstNodeExpr* newCheckSeqp(const std::map<int, std::vector<AstNodeExpr*>>& checks,
                                     FileLine* const flp) {
        if (checks.empty()) return nullptr;
        AstNodeExpr* resultp = nullptr;
        int prevOffset = 0;
        for (const auto& offsetChecks : checks) {
            const int offset = offsetChecks.first;
            AstNodeExpr* condp = nullptr;
            for (AstNodeExpr* const leafp : offsetChecks.second) {
                AstNodeExpr* const clonep = newLeafCondp(leafp);
                if (!condp) {
                    condp = clonep;
                } else {
                    condp = new AstLogAnd{flp, condp, clonep};
                    condp->dtypeSetBit();
                }
            }
            if (!resultp) {
                if (offset > 0) {
                    AstDelay* const delayp = new AstDelay{
                        flp, new AstConst{flp, static_cast<uint32_t>(offset)}, /*isCycle=*/true};
                    resultp
                        = new AstSExpr{flp, new AstConst{flp, AstConst::BitTrue{}}, delayp, condp};
                    resultp->dtypeSetBit();
                } else {
                    resultp = condp;
                }
            } else {
                AstDelay* const delayp = new AstDelay{
                    flp, new AstConst{flp, static_cast<uint32_t>(offset - prevOffset)},
                    /*isCycle=*/true};
                resultp = new AstSExpr{flp, resultp, delayp, condp};
                resultp->dtypeSetBit();
            }
            prevOffset = offset;
        }
        return resultp;
    }

    // A boolean equal to a single-cycle operand of 'and', or null
    static AstNodeExpr* newSingleCycleBoolp(AstNodeExpr* const nodep) {
        if (isPlainBoolean(nodep)) return nodep->cloneTreePure(false);
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* resultp = nullptr;
        if (const AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            // Over a single tick both conditions hold at it, the left one being a boolean
            // (IEEE 1800-2023 16.9.9)
            AstNodeExpr* const rhsp = newSingleCycleBoolp(throughp->rhsp());
            if (!rhsp) return nullptr;
            resultp = new AstLogAnd{flp, throughp->lhsp()->cloneTreePure(false), rhsp};
        } else if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            // Holds unless the antecedent holds and the consequent does not (16.12.7). Not an
            // OR, which a sequence prefix would build as a sequence 'or'.
            if (!implp->isOverlapped() || implp->isFollowedBy()) return nullptr;
            AstNodeExpr* const lhsp = newSingleCycleBoolp(implp->lhsp());
            AstNodeExpr* const rhsp = lhsp ? newSingleCycleBoolp(implp->rhsp()) : nullptr;
            if (!rhsp) {
                if (lhsp) VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
                return nullptr;
            }
            AstNodeExpr* const notRhsp = new AstLogNot{flp, rhsp};
            notRhsp->dtypeSetBit();
            AstNodeExpr* const failp = new AstLogAnd{flp, lhsp, notRhsp};
            failp->dtypeSetBit();
            resultp = new AstLogNot{flp, failp};
        } else {
            return nullptr;
        }
        resultp->dtypeSetBit();
        return resultp;
    }
    // Checks of the operands of an 'and' of fixed-length sequences of boolean checks
    struct AndChecks final {
        std::map<int, std::vector<AstNodeExpr*>> checks;  // Boolean checks by clock offset
        std::vector<AstNodeExpr*> ownedps;  // Checks made here, to delete after use
        // An operand is a sequence, so the 'and' is never a vacuous success, which an
        // implication operand made a boolean cannot tell (IEEE 1800-2023 16.12.5, 16.14.8)
        bool nonvacuous = false;
    };
    // Add the checks of an operand of 'and', false if it is not such a fixed-length sequence
    static bool addAndChecks(AstNodeExpr* const nodep, AndChecks& andChecksr) {
        if (const AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            return !andp->propertyControl() && addAndChecks(andp->lhsp(), andChecksr)
                   && addAndChecks(andp->rhsp(), andChecksr);
        }
        if (AstNodeExpr* const boolp = newSingleCycleBoolp(nodep)) {
            andChecksr.ownedps.push_back(boolp);
            andChecksr.checks[0].push_back(boolp);
            andChecksr.nonvacuous |= !VN_IS(nodep, Implication);
            return true;
        }
        if (!flattenFixedSeq(nodep, 0, andChecksr.checks)) return false;
        andChecksr.nonvacuous = true;
        return true;
    }
    // Whether all operands of an 'and', through nested ones, are implications, so it can be a
    // vacuous success, which a conjunction of their checks cannot tell (IEEE 1800-2023 16.14.8)
    static bool hasOnlyImplicationOperands(const AstNodeExpr* const nodep) {
        if (const AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            return hasOnlyImplicationOperands(andp->lhsp())
                   && hasOnlyImplicationOperands(andp->rhsp());
        }
        return VN_IS(nodep, Implication);
    }
    // A nonvacuous 'and' of fixed-length sequences of boolean checks as one sequence checking
    // both, or null
    static AstNodeExpr* newConjoinedAndp(AstSAnd* const andp) {
        // It matches at the later end of its operands (IEEE 1800-2023 16.9.5), and as a
        // property fails once per attempt, at its first failing check (16.12.5). A side effect
        // is left where the combiner evaluates it.
        if (andp->exists([](AstNodeExpr* np) { return !np->isPure(); })) return nullptr;
        AndChecks andChecks;
        AstNodeExpr* conjp = nullptr;
        if (addAndChecks(andp->lhsp(), andChecks) && addAndChecks(andp->rhsp(), andChecks)
            && andChecks.nonvacuous) {
            conjp = newCheckSeqp(andChecks.checks, andp->fileline());
        }
        for (AstNodeExpr* const ownedp : andChecks.ownedps) {
            VL_DO_DANGLING(ownedp->deleteTree(), ownedp);
        }
        return conjp;
    }

    // `seq` is a simple ranged sequence `start ##[m:n] end` (start/end boolean,
    // start may be absent). Used to collapse a both-variable intersect to one
    // ranged delay.
    struct SimpleRanged final {
        bool ok = false;
        AstNodeExpr* startp = nullptr;  // may be null (absent start)
        AstNodeExpr* endp = nullptr;
    };
    static SimpleRanged asSimpleRanged(AstNodeExpr* nodep) {
        AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        if (!sexprp) return {};
        AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay() || !delayp->isRangeDelay() || delayp->isUnbounded())
            return {};
        if (getConstUInt(delayp->lhsp()) == getConstUInt(delayp->rhsp())) return {};
        AstNodeExpr* const prep = sexprp->preExprp();
        if (prep && fixedLength(prep) != 0) return {};
        if (fixedLength(sexprp->exprp()) != 0) return {};
        return {true, prep, sexprp->exprp()};
    }

    // Build the NFA for a synthesized intersect lowering tree, then free it.
    // buildExpr returns the terminal condition (finalCondp) by reference into the
    // tree; detach a clone so the tree can be freed here. The graph already holds
    // clones/hoists of every edge condition, so nothing else dangles.
    BuildResult buildFromLoweringTree(AstNodeExpr* treep, SvaStateVertex* entryVtxp,
                                      bool isTopLevelStep) {
        BuildResult result = buildExpr(treep, entryVtxp, isTopLevelStep);
        // A final condition in the tree is deleted with it; a new one is already the result's
        if (result.valid() && result.finalCondp
            && (result.finalCondp == treep || result.finalCondp->backp())) {
            result.finalCondp = result.finalCondp->cloneTreePure(false);
        }
        VL_DO_DANGLING(treep->deleteTree(), treep);
        return result;
    }

    // Empty common-length intersection -- unequal fixed lengths, or disjoint
    // ranged lengths. IEEE 1800-2023 16.9.6 requires both operands to match
    // over a window of the same length, so with no common length the intersect
    // simply never matches. This is legal (matching nothing), not an error, so
    // lower to a constant false rather than rejecting legal code.
    BuildResult buildNeverMatchIntersect(AstNodeExpr* nodep, SvaStateVertex* entryVtxp,
                                         bool isTopLevelStep, const char* reason) {
        nodep->v3warn(NEVERMATCH, "Sequence can never match because " << reason << ".");
        AstNodeExpr* const falsep = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        return buildFromLoweringTree(falsep, entryVtxp, isTopLevelStep);
    }

    // Lower `seq1 intersect seq2` when an operand's match length varies
    // (IEEE 1800-2023 16.9.6: both match over one window, equal start and end).
    // The common length range is [lo,hi] = intersection of the two operands'
    // achievable lengths. The equal-length combiner is avoided -- it mis-handles
    // operands with an internal boolean check -- by lowering to plain sequences:
    //  - lo == hi (one shared length, e.g. one fixed + one ranged operand):
    //    pin each operand to that length and conjoin them cycle-by-cycle into a
    //    single fixed sequence.
    //  - lo < hi with simple `bool ##[m:n] bool` operands: collapse to one
    //    ranged delay `(start1 & start2) ##[lo:hi] (end1 & end2)`. (An OR of
    //    per-length branches cannot reject correctly -- a single missed length
    //    would fail the whole intersect, cf. Lesson 48.)
    //  - otherwise unsupported (clean error, not the legacy fall-through crash).
    BuildResult buildVarLenIntersect(AstSIntersect* nodep, SvaStateVertex* entryVtxp,
                                     bool isTopLevelStep) {
        const std::pair<int, int> lhsRange = lengthRange(nodep->lhsp());
        const std::pair<int, int> rhsRange = lengthRange(nodep->rhsp());
        if (lhsRange.first < 0 || rhsRange.first < 0) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: intersect with this variable-length operand");
            return BuildResult::failWithError();
        }
        const int lo = std::max(lhsRange.first, rhsRange.first);
        const int hi = std::min(lhsRange.second, rhsRange.second);
        if (lo > hi) {
            // Disjoint length ranges share no common length -> never matches.
            return buildNeverMatchIntersect(nodep, entryVtxp, isTopLevelStep,
                                            "intersect operands have no common length");
        }
        FileLine* const flp = nodep->fileline();
        if (lo == hi) {
            AstNodeExpr* const lp = realizeAtLength(nodep->lhsp(), lo, lhsRange.first);
            AstNodeExpr* const rp = realizeAtLength(nodep->rhsp(), lo, rhsRange.first);
            AstNodeExpr* const conjp = conjoinFixedSeqs(lp, rp, flp);
            VL_DO_DANGLING(lp->deleteTree(), lp);
            VL_DO_DANGLING(rp->deleteTree(), rp);
            if (!conjp) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: intersect operand is not a plain boolean sequence");
                return BuildResult::failWithError();
            }
            return buildFromLoweringTree(conjp, entryVtxp, isTopLevelStep);
        }
        const SimpleRanged sl = asSimpleRanged(nodep->lhsp());
        const SimpleRanged sr = asSimpleRanged(nodep->rhsp());
        if (!sl.ok || !sr.ok) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: intersect of two sequences that each vary in length over a"
                          " range with internal structure");
            return BuildResult::failWithError();
        }
        const auto andBool = [&](AstNodeExpr* ap, AstNodeExpr* bp) -> AstNodeExpr* {
            AstNodeExpr* const aClonep
                = ap ? ap->cloneTreePure(false) : new AstConst{flp, AstConst::BitTrue{}};
            AstNodeExpr* const bClonep
                = bp ? bp->cloneTreePure(false) : new AstConst{flp, AstConst::BitTrue{}};
            AstLogAnd* const andp = new AstLogAnd{flp, aClonep, bClonep};
            andp->dtypeSetBit();
            return andp;
        };
        AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, static_cast<uint32_t>(lo)},
                                              /*isCycle=*/true};
        delayp->rhsp(new AstConst{flp, static_cast<uint32_t>(hi)});
        AstSExpr* const reducedp
            = new AstSExpr{flp, andBool(sl.startp, sr.startp), delayp, andBool(sl.endp, sr.endp)};
        reducedp->dtypeSetBit();
        return buildFromLoweringTree(reducedp, entryVtxp, isTopLevelStep);
    }

    BuildResult buildThroughout(AstSThroughout* nodep, SvaStateVertex* entryVtxp,
                                bool isTopLevelStep = false) {
        // A delay ring also holds attempts that have not reached the start yet, which the
        // guard must neither clear nor reject, so start from a plain vertex after it
        if (entryVtxp->m_delayRingSize) {
            SvaStateVertex* const startp = scopedCreateVertex();
            guardedLink(entryVtxp, startp);
            entryVtxp = startp;
        }
        // The guard stack scopes what the operand creates. entryVtxp predates that scope, so
        // it is guarded explicitly to reject a guard that is false on the first tick.
        AstNodeExpr* const guardp = m_graph.addGuard(nodep->lhsp()->cloneTreePure(false));
        entryVtxp->m_guardps.push_back(guardp);
        m_temporalGuardStack.push_back(guardp);
        BuildResult result = buildExpr(nodep->rhsp(), entryVtxp, isTopLevelStep);
        m_temporalGuardStack.pop_back();
        if (AstNodeExpr* finalCondp = result.finalCondp) {
            // The guard must also hold on the tick of the final check
            if (finalCondp->backp()) finalCondp = finalCondp->cloneTreePure(false);
            result.finalCondp = new AstLogAnd{nodep->fileline(), finalCondp,
                                              sampled(nodep->lhsp()->cloneTreePure(false))};
        }
        return result;
    }

    // until / until_with per IEEE 1800-2023 16.12.12.
    // Topology: combinational wait vertex with self-feeding state register.
    //   entry  --link[T]--> waitC
    //   waitR  --link[T]--> waitC                          (back-loop)
    //   waitC  --edge[##1, sampled(p) && !sampled(q)]--> waitR  (continue)
    //   waitC  --link[REQUIRE, rejectOnFail]--> sink            (per-cycle fail)
    //   waitC  --link[T]--> match  (added by wireMatchAndMidSources;
    //                               accept condition rides via finalCondp)
    // waitC is m_isUnbounded so the terminal-match link contributes only to
    // terminalActive, not to rejectBase (which would otherwise spuriously fire
    // every cycle q is false). Per-cycle reject comes from the explicit
    // rejectOnFail link to the sink vertex.
    //
    // Non-overlapping (p until q):
    //   REQUIRE = sampled(p) || sampled(q)   accept = sampled(q)
    // Overlapping (p until_with q):
    //   REQUIRE = sampled(p)                 accept = sampled(p) && sampled(q)
    // Strong forms use the same checks and mark the registered wait state as
    // an end-of-simulation liveness obligation.
    BuildResult buildUntil(AstUntil* nodep, SvaStateVertex* entryVtxp, bool isTopLevelStep) {
        FileLine* const flp = nodep->fileline();
        if (!isTopLevelStep) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: '" << nodep->verilogKwd()
                                                          << "' in complex property expression");
            return BuildResult::failWithError();
        }
        AstNodeExpr* const lhsp = nodep->lhsp();
        AstNodeExpr* const rhsp = nodep->rhsp();
        const auto hasSeq = [](const AstNodeExpr* ep) {
            return ep->exists([](const AstNodeExpr* np) { return np->isMultiCycleSva(); });
        };
        if (hasSeq(lhsp) || hasSeq(rhsp)) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: '" << nodep->verilogKwd()
                                                          << "' in complex property expression");
            return BuildResult::failWithError();
        }

        const bool ov = nodep->isOverlapping();
        AstNodeExpr* const lhsBitp = nodep->lhsp();
        AstNodeExpr* const rhsBitp = nodep->rhsp();
        // p hoist count: continue, require (ov: 1 use; nov: 1 use). At least 2 uses.
        AstVar* const pHoistp = tryHoistSampled(lhsBitp, flp, 2);
        // q hoist count: continue (1) + require nov (1) = 2; ov: continue only (1).
        AstVar* const qHoistp = ov ? nullptr : tryHoistSampled(rhsBitp, flp, 2);

        SvaStateVertex* const waitCp = scopedCreateVertex();
        SvaStateVertex* const waitRp = scopedCreateVertex();
        waitCp->m_isUnbounded = true;
        // Pending at the end of simulation a strong until fails, and a weak one holds, which
        // fails a negation (IEEE 1800-2023 F.5.3)
        waitRp->m_strongPending = nodep->isStrong() != m_isNegated && !m_noEosFailure;
        // A match of the antecedent has one thread waiting, as both operands are booleans
        waitRp->m_pendingAttemptThreads = true;

        // Entry and back-loop Links carry no condition; throughout-folding still applies.
        guardedLink(entryVtxp, waitCp);
        guardedLink(waitRp, waitCp);

        // Continue clocked edge: p && !q advances to next-cycle wait.
        AstNodeExpr* const contCondp
            = new AstLogAnd{flp, sampledRefOrClone(pHoistp, lhsBitp, flp),
                            new AstLogNot{flp, sampledRefOrClone(qHoistp, rhsBitp, flp)}};
        guardedEdge(waitCp, waitRp, contCondp);

        // Reject sink: fires when require-condition is false.
        SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
        sinkVtxp->m_isRejectSink = true;
        AstNodeExpr* requireCondp;
        if (ov) {
            requireCondp = sampledRefOrClone(pHoistp, lhsBitp, flp);
        } else {
            requireCondp = new AstLogOr{flp, sampledRefOrClone(pHoistp, lhsBitp, flp),
                                        sampledRefOrClone(qHoistp, rhsBitp, flp)};
        }
        SvaTransEdge* const rejEdgep = m_graph.addLink(waitCp, sinkVtxp, requireCondp);
        rejEdgep->m_rejectOnFail = true;

        // Accept condition rides via finalCondp; assembleResult $sampled-wraps it.
        AstNodeExpr* acceptCondp;
        if (ov) {
            acceptCondp
                = new AstLogAnd{flp, lhsBitp->cloneTreePure(false), rhsBitp->cloneTreePure(false)};
        } else {
            acceptCondp = rhsBitp->cloneTreePure(false);
        }
        return {waitCp, acceptCondp, {}};
    }

    // s_eventually p per IEEE 1800-2023 16.12.13, built as the equivalent `1 s_until p`
    BuildResult buildSEventually(AstEventually* nodep, SvaStateVertex* entryVtxp,
                                 bool isTopLevelStep) {
        // s_eventually s_eventually p is s_eventually p
        AstNodeExpr* exprp = nodep->exprp();
        while (AstEventually* const innerp = VN_CAST(exprp, Eventually)) exprp = innerp->exprp();
        if (exprp->exists([](const AstNodeExpr* np) {
                return VN_IS(np, Until) || VN_IS(np, AbortOn) || VN_IS(np, PropAlways)
                       || VN_IS(np, Eventually) || VN_IS(np, Implication);
            })) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: property operand of 's_eventually'");
            return BuildResult::failWithError();
        }
        // Leave a sequence operand to V3AssertPre, which reports it
        if (exprp->exists([](const AstNodeExpr* np) { return np->isMultiCycleSva(); })) {
            return {entryVtxp, nodep, {}};
        }
        if (!isTopLevelStep) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: 's_eventually' in complex property expression");
            return BuildResult::failWithError();
        }
        // buildUntil only uses clones of the operands, so build from a temporary
        FileLine* const flp = nodep->fileline();
        AstUntil* const untilp
            = new AstUntil{flp, new AstConst{flp, AstConst::BitTrue{}},
                           exprp->cloneTreePure(false), /*strong=*/true, /*overlapping=*/false};
        untilp->dtypeSetBit();
        const BuildResult result = buildUntil(untilp, entryVtxp, isTopLevelStep);
        VL_DO_DANGLING(untilp->deleteTree(), untilp);
        return result;
    }

    // IEEE 1800-2023 16.12.14 property abort operators. Sync and async share
    // the same NFA encoding: AstSampled already gives matured values at every
    // maturing clocking event, and async firing "between clocks" is not
    // observable in a cycle-based model. VAbortKind selects accept vs reject
    // verdict (sync vs async only changes the user-visible spelling).

    // Build `condp && !outer_1 && !outer_2 ...` (unsampled).
    AstNodeExpr* abortFireExpr(AstNodeExpr* condp, FileLine* flp) {
        AstNodeExpr* resultp = condp->cloneTreePure(false);
        for (AstNodeExpr* const op : m_outerAbortStack)
            resultp = new AstLogAnd{flp, resultp, new AstLogNot{flp, op->cloneTreePure(false)}};
        return resultp;
    }
    // $sampled() that no abort enclosing the current one fires, or nullptr if none does. A
    // temporary per enclosing level, each from the one outside it, so that the firing of each
    // level of a nest adds one term instead of one per outer level.
    AstNodeExpr* sampledOuterQuiet(FileLine* flp) {
        size_t valid = 0;
        while (valid < m_abortQuietVarps.size() && valid < m_outerAbortStack.size()
               && m_abortQuietVarps[valid].first == m_outerAbortStack[valid]) {
            ++valid;
        }
        m_abortQuietVarps.resize(valid);
        while (m_abortQuietVarps.size() < m_outerAbortStack.size()) {
            const size_t idx = m_abortQuietVarps.size();
            AstNodeExpr* const outerp = m_outerAbortStack[idx];
            AstNodeExpr* quietp = new AstLogNot{flp, sampled(outerp->cloneTreePure(false))};
            if (idx) {
                quietp = new AstLogAnd{
                    flp, new AstVarRef{flp, m_abortQuietVarps[idx - 1].second, VAccess::READ},
                    quietp};
            }
            m_statAbortCondNodes += quietp->nodeCount();
            m_abortQuietVarps.emplace_back(outerp, newCombTemp(quietp, flp));
        }
        if (m_abortQuietVarps.empty()) return nullptr;
        return new AstVarRef{flp, m_abortQuietVarps.back().second, VAccess::READ};
    }
    // The firing of an abort in its final condition. As the body of an abort whose final
    // condition the enclosing one folds in turn, from the inside out, the outermost level
    // holding decides, so its condition alone suffices.
    AstNodeExpr* finalAbortFire(AstNodeExpr* condp, bool inAbortChain, FileLine* flp) {
        AstNodeExpr* const firep
            = inAbortChain ? condp->cloneTreePure(false) : abortFireExpr(condp, flp);
        m_statAbortCondNodes += firep->nodeCount();
        return firep;
    }
    // $sampled(abortFireExpr(condp)), as its temporary fireVarp if any
    AstNodeExpr* sampledAbortFire(AstNodeExpr* condp, AstVar* fireVarp, FileLine* flp) {
        if (fireVarp) return new AstVarRef{flp, fireVarp, VAccess::READ};
        AstNodeExpr* const firep = sampled(abortFireExpr(condp, flp));
        m_statAbortCondNodes += firep->nodeCount();
        return firep;
    }

    // True if every thread of srcp enters it on the tick from vertices of fromps, by links the
    // body built
    static bool enteredOnlyFrom(const SvaStateVertex* srcp,
                                const std::unordered_set<const SvaStateVertex*>& fromps,
                                const std::unordered_set<const V3GraphEdge*>& preEdges) {
        if (srcp->m_delayRingSize || srcp->inEdges().empty()) return false;
        for (const V3GraphEdge& edger : srcp->inEdges()) {
            if (preEdges.count(&edger)) return false;
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            if (tedger.m_consumesCycle) return false;
            if (!fromps.count(static_cast<const SvaStateVertex*>(tedger.fromVtxp()))) {
                return false;
            }
        }
        return true;
    }
    // True when unguarded ring-wide rejection or a same-tick Link chain already accounts the
    // attempt: a required-step Link covers both outcomes; followed-by pairs both edges.
    static bool chainAccountsSource(const SvaStateVertex* srcp,
                                    const std::unordered_set<const V3GraphEdge*>& preEdges) {
        if (srcp->m_delayRingSize && srcp->m_guardps.empty()) return true;
        for (const V3GraphEdge& edger : srcp->inEdges()) {
            if (preEdges.count(&edger)) continue;
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            if (tedger.m_consumesCycle) continue;
            const auto* const fromp = static_cast<const SvaStateVertex*>(tedger.fromVtxp());
            if (fromp->m_abortRejectp) return true;
        }
        bool plainNonSink = false;
        bool markedSink = false;
        for (const V3GraphEdge& edger : srcp->outEdges()) {
            if (preEdges.count(&edger)) continue;
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            // An inner abort's rejection does not fire as this abort does, see abortFireExpr
            if (tedger.m_consumesCycle || tedger.m_abortReject) continue;
            const bool sink = static_cast<const SvaStateVertex*>(tedger.toVtxp())->m_isRejectSink;
            if (tedger.m_rejectOnFail) {
                if (!sink) return true;
                markedSink = true;
            } else if (!sink) {
                if (srcp->m_abortRejectp) return true;
                plainNonSink = true;
            }
        }
        return plainNonSink && markedSink;
    }

    // Reject edge: fires when the source is live and the abort samples true.
    void addAbortRejectEdge(SvaStateVertex* srcp, SvaStateVertex* sinkp, AstNodeExpr* condp,
                            AstVar* fireVarp, FileLine* flp) {
        AstNodeExpr* const notFirep = new AstLogNot{flp, sampledAbortFire(condp, fireVarp, flp)};
        SvaTransEdge* const edgep = m_graph.addLink(srcp, sinkp, notFirep);
        edgep->m_rejectOnFail = true;
        edgep->m_abortReject = true;
    }

    // On the fire tick: kill body threads; accept kinds also forgive step misses.
    void gateBodyEdgesOnAbort(const std::unordered_set<const V3GraphEdge*>& preEdges,
                              AstNodeExpr* condp, AstVar* fireVarp, VAbortKind kind,
                              FileLine* flp) {
        for (V3GraphVertex& vtxr : m_graph.m_graph.vertices()) {
            for (V3GraphEdge& edger : vtxr.outEdges()) {
                if (preEdges.count(&edger)) continue;
                SvaTransEdge* const tedgep = static_cast<SvaTransEdge*>(&edger);
                if (tedgep->m_rejectOnFail) {
                    if (!kind.isAccept()) continue;
                    AstNodeExpr* const firep = sampledAbortFire(condp, fireVarp, flp);
                    // The fire satisfies the edge even when one of its guards is false
                    tedgep->andCond(flp, sampledConjunction(flp, tedgep->m_guardps));
                    tedgep->m_guardps.clear();
                    tedgep->m_condp
                        = tedgep->m_condp ? new AstLogOr{flp, tedgep->m_condp, firep} : firep;
                } else if (tedgep->m_consumesCycle) {
                    tedgep->andCond(flp,
                                    new AstLogNot{flp, sampledAbortFire(condp, fireVarp, flp)});
                }
            }
        }
    }

    BuildResult buildAbortOn(AstNodeExpr* condp, AstNodeExpr* bodyp, SvaStateVertex* entryVtxp,
                             VAbortKind kind, FileLine* flp, bool isTopLevelStep) {
        const bool inAbortChain = m_abortChainBody;
        VL_RESTORER(m_abortChainBody);
        // An abort with the condition of one enclosing it never fires, as the outer one fires
        // first (IEEE 1800-2023 16.12.14), so it is its body; asynchronous aborts are evaluated
        // at the clock ticks too (see ASYNCABORT). A scan of the levels enclosing it, so
        // quadratic only in the depth of a nest, of small conditions.
        for (const AstNodeExpr* const outerp : m_outerAbortStack) {
            if (!outerp->sameTree(condp)) continue;
            m_abortChainBody = inAbortChain && VN_IS(bodyp, AbortOn);
            return buildExpr(bodyp, entryVtxp, isTopLevelStep);
        }
        // Snapshot pre-body vertices/edges so post-build diff yields the body's sub-NFA.
        std::unordered_set<const V3GraphVertex*> preExisting;
        std::unordered_set<const V3GraphEdge*> preEdges;
        for (V3GraphVertex& vtxr : m_graph.m_graph.vertices()) {
            preExisting.insert(&vtxr);
            for (V3GraphEdge& edger : vtxr.outEdges()) preEdges.insert(&edger);
        }

        const size_t abortsBefore = m_abortsBuilt++;
        m_abortChainBody = VN_IS(bodyp, AbortOn);
        m_outerAbortStack.push_back(condp);
        const BuildResult bodyResult = buildExpr(bodyp, entryVtxp, isTopLevelStep);
        m_outerAbortStack.pop_back();
        if (!bodyResult.valid()) return bodyResult;
        // Nested aborts gate each body edge and source with each level's firing, so share it
        AstVar* fireVarp = nullptr;
        if (!m_outerAbortStack.empty() || m_abortsBuilt != abortsBefore + 1) {
            AstNodeExpr* firep = sampled(condp->cloneTreePure(false));
            if (AstNodeExpr* const quietp = sampledOuterQuiet(flp)) {
                firep = new AstLogAnd{flp, firep, quietp};
            }
            m_statAbortCondNodes += firep->nodeCount();
            fireVarp = newCombTemp(firep, flp);
        }

        gateBodyEdgesOnAbort(preEdges, condp, fireVarp, kind, flp);

        // Live-thread sources for the abort edge: entry + new body vertices,
        // minus reject sinks (they carry reject fuel, not live-thread fuel).
        std::vector<SvaStateVertex*> abortSources;
        abortSources.push_back(entryVtxp);
        for (V3GraphVertex& vtxr : m_graph.m_graph.vertices()) {
            if (preExisting.count(&vtxr)) continue;
            auto* const sp = static_cast<SvaStateVertex*>(&vtxr);
            // Every abort enclosing this one also adds to the vertex, so the OR of the levels'
            // firing, each without the levels outside it, is the OR of their conditions
            if (sp->m_delayRingSize || !sp->m_guardps.empty()) {
                AstNodeExpr* const firep = condp->cloneTreePure(false);
                m_statAbortCondNodes += firep->nodeCount();
                sp->m_abortClearp
                    = sp->m_abortClearp ? new AstLogOr{flp, sp->m_abortClearp, firep} : firep;
            }
            // The outermost level firing rejects if it is a reject_on: each level, outside the
            // ones it encloses, decides when it fires
            if ((sp->m_delayRingSize && sp->m_guardps.empty()) || sp->m_replayAbortReject) {
                if (!kind.isAccept()) {
                    AstNodeExpr* const firep = condp->cloneTreePure(false);
                    m_statAbortCondNodes += firep->nodeCount();
                    sp->m_abortRejectp = sp->m_abortRejectp
                                             ? new AstLogOr{flp, firep, sp->m_abortRejectp}
                                             : firep;
                } else if (sp->m_abortRejectp) {
                    AstNodeExpr* const notFirep = new AstLogNot{flp, condp->cloneTreePure(false)};
                    m_statAbortCondNodes += notFirep->nodeCount();
                    sp->m_abortRejectp = new AstLogAnd{flp, notFirep, sp->m_abortRejectp};
                }
            }
            // An attempt an inner accept_on accepts has ended: the acceptance requires that no
            // outer abort fires on that tick, so the transitions of the outer ones from it never
            // fire
            if (sp->m_isRejectSink || sp->m_isAcceptSink) continue;
            abortSources.push_back(sp);
        }

        if (kind.isAccept()) {
            // Match-only sink fed by $sampled(abort-fire) from every live source;
            // registered as midSource so it never contributes a reject.
            SvaStateVertex* const acceptSinkp = scopedCreateVertex();
            acceptSinkp->m_isAcceptSink = true;
            // Where threads are counted, a vertex entered on the same tick only from sources
            // already accepted holds their threads, which would be accepted twice. Only for an
            // abort not nested in another, as only such one counts threads (see
            // oneThreadPerAttempt).
            const bool alone = m_countsThreads && m_outerAbortStack.empty()
                               && !bodyp->exists([](const AstAbortOn*) { return true; });
            std::unordered_set<const SvaStateVertex*> acceptedps;
            for (SvaStateVertex* const srcp : abortSources) {
                // The thread at the end of the body is accepted by the final condition, which
                // holds as the abort fires, when counted so; of a delay ring there, the others
                const bool byFinal = alone && m_acceptsByFinal && bodyResult.finalCondp
                                     && srcp == bodyResult.termVertexp && srcp != entryVtxp;
                if (byFinal && srcp->m_delayRingSize) {
                    guardedLink(srcp, acceptSinkp, sampledAbortFire(condp, fireVarp, flp))
                        ->m_acceptsRingInner
                        = true;
                } else if (!byFinal
                           && (!alone || srcp == entryVtxp
                               || !enteredOnlyFrom(srcp, acceptedps, preEdges))) {
                    guardedLink(srcp, acceptSinkp, sampledAbortFire(condp, fireVarp, flp));
                }
                acceptedps.insert(srcp);
            }
            std::vector<SvaStateVertex*> midSources = bodyResult.midSources;
            midSources.push_back(acceptSinkp);
            AstNodeExpr* finalCondp = bodyResult.finalCondp;
            if (finalCondp) {
                if (finalCondp->backp()) finalCondp = finalCondp->cloneTreePure(false);
                finalCondp
                    = new AstLogOr{flp, finalCondp, finalAbortFire(condp, inAbortChain, flp)};
            }
            return {bodyResult.termVertexp, finalCondp, std::move(midSources)};
        }

        // rejectOnFail treats m_condp as the success condition and fires on
        // !condp, so the edge carries !$sampled(abort-fire).
        SvaStateVertex* const rejectSinkp = m_graph.createStateVertex();
        rejectSinkp->m_isRejectSink = true;
        for (SvaStateVertex* const srcp : abortSources)
            if (!chainAccountsSource(srcp, preEdges))
                addAbortRejectEdge(srcp, rejectSinkp, condp, fireVarp, flp);
        AstNodeExpr* finalCondp = bodyResult.finalCondp;
        if (finalCondp) {
            if (finalCondp->backp()) finalCondp = finalCondp->cloneTreePure(false);
            finalCondp = new AstLogAnd{
                flp, finalCondp, new AstLogNot{flp, finalAbortFire(condp, inAbortChain, flp)}};
        }
        return {bodyResult.termVertexp, finalCondp, bodyResult.midSources};
    }

    // The sequence of bounded length nodep, or nullptr. An 'and' or 'intersect' pairs the matches
    // of its operands by attempt, so only one starting on a fixed tick of its attempt is built,
    // as fixedStart says of nodep.
    // `inner within outer` as `(##[0:K] inner ##[0:K] 1) intersect outer`, the placements of
    // inner bounded by the longest match K of outer (IEEE 1800-2023 16.9.10)
    static std::unique_ptr<SvaAttemptSeq> buildAttemptWithin(const AstSWithin* withinp) {
        using Kind = SvaAttemptSeq::Kind;
        std::unique_ptr<SvaAttemptSeq> innerp = buildAttemptSeq(withinp->lhsp(), false);
        std::unique_ptr<SvaAttemptSeq> outerp = buildAttemptSeq(withinp->rhsp(), true);
        if (!innerp || !outerp) return nullptr;
        const int slack = outerp->maxLen;
        const int innerMinLen = innerp->minLen;
        const int innerMaxLen = innerp->maxLen;
        const bool innerPairs = innerp->pairs;
        const bool innerVarLenAnd = innerp->varLenAnd;
        std::unique_ptr<SvaAttemptSeq> endp{new SvaAttemptSeq};
        endp->kind = Kind::CAT;
        endp->maxCount = slack;
        endp->untilEnd = true;
        endp->lhsp = std::move(innerp);
        endp->rhsp.reset(new SvaAttemptSeq);
        endp->minLen = innerMinLen;
        endp->maxLen = innerMaxLen + slack;
        std::unique_ptr<SvaAttemptSeq> placedp{new SvaAttemptSeq};
        placedp->kind = Kind::CAT;
        placedp->maxCount = slack;
        placedp->rhsp = std::move(endp);
        placedp->minLen = innerMinLen;
        placedp->maxLen = innerMaxLen + 2 * slack;
        placedp->pairs = innerPairs;
        std::unique_ptr<SvaAttemptSeq> seqp{new SvaAttemptSeq};
        seqp->kind = Kind::INTERSECT;
        seqp->minLen = std::max(placedp->minLen, outerp->minLen);
        seqp->maxLen = std::min(placedp->maxLen, outerp->maxLen);
        // Without a common length the NFA lowering reports it never matching
        if (seqp->minLen > seqp->maxLen) return nullptr;
        seqp->pairs = true;
        seqp->varLenAnd = slack > 0 || innerVarLenAnd || outerp->varLenAnd;
        seqp->lhsp = std::move(placedp);
        seqp->rhsp = std::move(outerp);
        return seqp;
    }
    static std::unique_ptr<SvaAttemptSeq> buildAttemptSeq(AstNodeExpr* nodep, bool fixedStart) {
        using Kind = SvaAttemptSeq::Kind;
        // A count above the latency limit makes a sequence too long to lower so
        bool tooLong = false;
        const auto countOf = [&](AstNodeExpr* countp) {
            const unsigned count = getConstUInt(countp);
            if (count > SvaAttemptNode::MAX_LATENCY) tooLong = true;
            return static_cast<int>(std::min(count, unsigned{SvaAttemptNode::MAX_LATENCY}));
        };
        std::unique_ptr<SvaAttemptSeq> seqp{new SvaAttemptSeq};
        if (isPlainBoolean(nodep)) {
            seqp->condp = nodep;
            return nodep->isPure() ? std::move(seqp) : nullptr;
        }
        if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            // IEEE 1800-2023 16.9.2
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (!delayp || !delayp->isCycleDelay() || delayp->isUnbounded()) return nullptr;
            seqp->kind = Kind::CAT;
            seqp->minCount = countOf(delayp->lhsp());
            seqp->maxCount = delayp->isRangeDelay() ? countOf(delayp->rhsp()) : seqp->minCount;
            if (AstNodeExpr* const prep = sexprp->preExprp()) {
                seqp->lhsp = buildAttemptSeq(prep, fixedStart);
                if (!seqp->lhsp) return nullptr;
                seqp->minLen = seqp->lhsp->minLen;
                seqp->maxLen = seqp->lhsp->maxLen;
            }
            const bool bodyFixedStart
                = fixedStart && seqp->minLen == seqp->maxLen && seqp->minCount == seqp->maxCount;
            seqp->rhsp = buildAttemptSeq(sexprp->exprp(), bodyFixedStart);
            if (!seqp->rhsp) return nullptr;
            seqp->minLen += seqp->minCount + seqp->rhsp->minLen;
            seqp->maxLen += seqp->maxCount + seqp->rhsp->maxLen;
        } else if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            // IEEE 1800-2023 16.9.2
            if (repp->unbounded()) return nullptr;
            seqp->kind = Kind::REP;
            seqp->minCount = countOf(repp->countp());
            seqp->maxCount = repp->maxCountp() ? countOf(repp->maxCountp()) : seqp->minCount;
            if (!seqp->minCount) return nullptr;
            seqp->lhsp = buildAttemptSeq(repp->exprp(), fixedStart);
            if (!seqp->lhsp) return nullptr;
            // A later iteration of a body of variable length starts on a variable tick
            if (seqp->maxCount > 1 && seqp->lhsp->minLen != seqp->lhsp->maxLen
                && seqp->lhsp->pairs) {
                return nullptr;
            }
            seqp->minLen = seqp->minCount * (seqp->lhsp->minLen + 1) - 1;
            seqp->maxLen = seqp->maxCount * (seqp->lhsp->maxLen + 1) - 1;
        } else if (VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect) || VN_IS(nodep, SOr)) {
            // IEEE 1800-2023 16.9.5-16.9.7
            const AstSAnd* const andp = VN_CAST(nodep, SAnd);
            if (andp && andp->propertyControl()) return nullptr;
            seqp->kind = andp ? Kind::AND : VN_IS(nodep, SIntersect) ? Kind::INTERSECT : Kind::OR;
            if (seqp->kind != Kind::OR && !fixedStart) return nullptr;
            seqp->lhsp = buildAttemptSeq(VN_AS(nodep, NodeBiop)->lhsp(), fixedStart);
            if (!seqp->lhsp) return nullptr;
            seqp->rhsp = buildAttemptSeq(VN_AS(nodep, NodeBiop)->rhsp(), fixedStart);
            if (!seqp->rhsp) return nullptr;
            const SvaAttemptSeq& lhs = *seqp->lhsp;
            const SvaAttemptSeq& rhs = *seqp->rhsp;
            if (seqp->kind == Kind::OR) {
                seqp->minLen = std::min(lhs.minLen, rhs.minLen);
                seqp->maxLen = std::max(lhs.maxLen, rhs.maxLen);
            } else if (seqp->kind == Kind::AND) {
                seqp->minLen = std::max(lhs.minLen, rhs.minLen);
                seqp->maxLen = std::max(lhs.maxLen, rhs.maxLen);
            } else {
                seqp->minLen = std::max(lhs.minLen, rhs.minLen);
                seqp->maxLen = std::min(lhs.maxLen, rhs.maxLen);
                // Without a common length the NFA lowering reports it never matching
                if (seqp->minLen > seqp->maxLen) return nullptr;
            }
            seqp->pairs = seqp->kind != Kind::OR;
            seqp->varLenAnd
                = seqp->pairs && (lhs.minLen != lhs.maxLen || rhs.minLen != rhs.maxLen);
        } else if (const AstSWithin* const withinp = VN_CAST(nodep, SWithin)) {
            if (!fixedStart) return nullptr;
            return buildAttemptWithin(withinp);
        } else {
            return nullptr;
        }
        seqp->minLen = std::min(seqp->minLen, SvaAttemptNode::MAX_LATENCY + 1);
        seqp->maxLen = tooLong ? SvaAttemptNode::MAX_LATENCY + 1
                               : std::min(seqp->maxLen, SvaAttemptNode::MAX_LATENCY + 1);
        if (const SvaAttemptSeq* const lhsp = seqp->lhsp.get()) {
            seqp->pairs |= lhsp->pairs;
            seqp->varLenAnd |= lhsp->varLenAnd;
        }
        if (const SvaAttemptSeq* const rhsp = seqp->rhsp.get()) {
            seqp->pairs |= rhsp->pairs;
            seqp->varLenAnd |= rhsp->varLenAnd;
        }
        return seqp;
    }

public:
    // True if the matches of nodep have one length
    static bool hasOneLength(AstNodeExpr* nodep, LengthCache* cachep) {
        return fixedLength(nodep, cachep) >= 0;
    }
    // True if nodep is a cycle delay without a maximum, whose first match is a goto repetition
    static bool isUnboundedDelay(const AstNodeExpr* nodep) {
        const AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        const AstDelay* const delayp = sexprp ? VN_CAST(sexprp->delayp(), Delay) : nullptr;
        return delayp && delayp->isCycleDelay() && delayp->isUnbounded();
    }
    // True if nodep holds a statement, as a sequence match item
    static bool hasExprStmt(const AstNode* nodep) {
        return nodep->exists([](const AstExprStmt*) { return true; });
    }
    // A boolean without a side effect or a match item, which a lowering may clone
    static bool isPureBoolean(AstNodeExpr* nodep) {
        return isPlainBoolean(nodep) && nodep->isPure() && !hasExprStmt(nodep);
    }
    // True if first_match(exprp) lowers to a sequence of only its first end. A wait of a
    // bounded number of ticks is a range of repetitions, which no later element may follow.
    static bool canFirstMatch(AstNodeExpr* exprp, bool followed, LengthCache* cachep) {
        if (const AstSConsRep* const repp = VN_CAST(exprp, SConsRep)) {
            // x[*m:n] first matches as x[*m]
            return isPureBoolean(repp->exprp()) && getConstUInt(repp->countp());
        }
        // x[->m:n] first matches as x[->m]
        if (const AstSGotoRep* const repp = VN_CAST(exprp, SGotoRep)) {
            return isPureBoolean(repp->exprp());
        }
        // x[=m:n] first matches on the m-th x, as x[->m]
        if (const AstSNonConsRep* const repp = VN_CAST(exprp, SNonConsRep)) {
            return isPureBoolean(repp->exprp()) && getConstUInt(repp->countp());
        }
        // `y ##[m:n] x`, y of one length, first matches on the first x from m ticks after y
        const AstSExpr* const sexprp = VN_CAST(exprp, SExpr);
        if (!sexprp) return false;
        const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        AstNodeExpr* const prep = sexprp->preExprp();
        return delayp && delayp->isCycleDelay() && delayp->isRangeDelay()
               && (delayp->isUnbounded() || !followed) && isPureBoolean(sexprp->exprp())
               && (!prep
                   || (fixedLength(prep, cachep) >= 0 && prep->isPure() && !hasExprStmt(prep)));
    }
    // The sequence of only the first end of exprp, which canFirstMatch accepts, built of the
    // operands of exprp
    static AstNodeExpr* newFirstMatch(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        AstNodeExpr* newp;
        if (AstSConsRep* const repp = VN_CAST(exprp, SConsRep)) {
            newp = new AstSConsRep{flp, repp->exprp()->unlinkFrBack(),
                                   repp->countp()->unlinkFrBack()};
        } else if (AstSGotoRep* const repp = VN_CAST(exprp, SGotoRep)) {
            newp = new AstSGotoRep{flp, repp->exprp()->unlinkFrBack(),
                                   repp->countp()->unlinkFrBack()};
        } else if (AstSNonConsRep* const repp = VN_CAST(exprp, SNonConsRep)) {
            newp = new AstSGotoRep{flp, repp->exprp()->unlinkFrBack(),
                                   repp->countp()->unlinkFrBack()};
        } else {
            // `y ##[m:n] x` as `y ##m ((!x)[*0:n-m] ##1 x)`, or without a maximum `y ##m x[->1]`
            AstSExpr* const sexprp = VN_AS(exprp, SExpr);
            const AstDelay* const delayp = VN_AS(sexprp->delayp(), Delay);
            const unsigned minDelay = getConstUInt(delayp->lhsp());
            AstNodeExpr* const xp = sexprp->exprp()->unlinkFrBack();
            if (delayp->isUnbounded()) {
                newp = new AstSGotoRep{flp, xp, new AstConst{flp, 1U}};
            } else {
                AstLogNot* const notp = new AstLogNot{flp, xp->cloneTreePure(false)};
                notp->dtypeSetBit();
                AstSConsRep* const waitp = new AstSConsRep{
                    flp, notp, new AstConst{flp, 0U},
                    new AstConst{flp, getConstUInt(delayp->rhsp()) - minDelay}, false};
                waitp->dtypeSetBit();
                newp
                    = new AstSExpr{flp, waitp, new AstDelay{flp, new AstConst{flp, 1U}, true}, xp};
            }
            AstNodeExpr* const prep = sexprp->preExprp();
            if (prep || minDelay) {
                newp->dtypeSetBit();
                newp = new AstSExpr{flp, prep ? prep->unlinkFrBack() : nullptr,
                                    new AstDelay{flp, new AstConst{flp, minDelay}, true}, newp};
            }
        }
        newp->dtypeSetBit();
        return newp;
    }

    // The attempt tree of a property, or nullptr if an operand of it does not resolve within a
    // fixed number of ticks
    // The lengths of the matches of a sequence; the bit above the latency limit for longer ones
    using AttemptLengths = std::bitset<SvaAttemptNode::MAX_LATENCY + 2>;
    static AttemptLengths shiftedLengths(const AttemptLengths& lens, int minShift, int maxShift) {
        AttemptLengths outLens;
        for (int shift = minShift; shift <= maxShift; ++shift) {
            const bool over = shift > SvaAttemptNode::MAX_LATENCY
                              || (lens >> (SvaAttemptNode::MAX_LATENCY + 1 - shift)).any();
            outLens |= lens << shift;
            if (over) outLens.set(SvaAttemptNode::MAX_LATENCY + 1);
        }
        return outLens;
    }
    static AttemptLengths attemptLengths(const SvaAttemptSeq& seq) {
        using Kind = SvaAttemptSeq::Kind;
        AttemptLengths lens;
        switch (seq.kind) {
        case Kind::BOOL: lens.set(0); break;
        case Kind::CAT: {
            AttemptLengths prefix;
            prefix.set(0);
            if (seq.lhsp) prefix = attemptLengths(*seq.lhsp);
            const AttemptLengths delayed = shiftedLengths(prefix, seq.minCount, seq.maxCount);
            if (seq.untilEnd) return delayed;
            const AttemptLengths rhs = attemptLengths(*seq.rhsp);
            for (int len = 0; len <= SvaAttemptNode::MAX_LATENCY + 1; ++len) {
                if (rhs.test(len)) lens |= shiftedLengths(delayed, len, len);
            }
            break;
        }
        case Kind::REP: {
            // An iteration starts on the tick after the previous one matched
            const AttemptLengths body = attemptLengths(*seq.lhsp);
            AttemptLengths iter = body;
            for (int i = 1; i <= seq.maxCount; ++i) {
                if (i >= seq.minCount) lens |= iter;
                if (i == seq.maxCount) break;
                AttemptLengths next;
                for (int len = 0; len <= SvaAttemptNode::MAX_LATENCY + 1; ++len) {
                    if (body.test(len)) next |= shiftedLengths(iter, len + 1, len + 1);
                }
                iter = next;
            }
            break;
        }
        case Kind::OR: lens = attemptLengths(*seq.lhsp) | attemptLengths(*seq.rhsp); break;
        case Kind::INTERSECT: lens = attemptLengths(*seq.lhsp) & attemptLengths(*seq.rhsp); break;
        default: {
            // 'and' matches when the later of its operands does
            const AttemptLengths lhs = attemptLengths(*seq.lhsp);
            const AttemptLengths rhs = attemptLengths(*seq.rhsp);
            for (int l = 0; l <= SvaAttemptNode::MAX_LATENCY + 1; ++l) {
                if (!lhs.test(l)) continue;
                for (int r = 0; r <= SvaAttemptNode::MAX_LATENCY + 1; ++r) {
                    if (rhs.test(r)) lens.set(std::max(l, r));
                }
            }
            break;
        }
        }
        return lens;
    }
    // Most lengths of an antecedent of variable length an implication is split by
    static constexpr int MAX_ANTECEDENT_LENGTHS = 16;
    // Most ticks of latency summed over the implications an antecedent is split into, as the
    // lowering of each is about as large as its latency, a tick of its consequent costing
    // about an eighth of one of its antecedent
    static constexpr int MAX_ANTECEDENT_BRANCH_TICKS = 256;
    static constexpr int CONSEQUENT_TICKS_PER_BRANCH_TICK = 8;
    // An implication with an antecedent of variable length as an 'and' of one for each length of
    // a match of it, the antecedent restricted to that length, and a followed-by as an 'or' of
    // them (IEEE 1800-2023 16.12.7, 16.12.9). Each starts its consequent on one tick of the
    // attempt. The antecedent is lowered once for them all.
    // An attempt passing on a tick is nonvacuous if an operand of an 'and' or 'or' decided by
    // then is (16.14.8 e, f, j, k), with an implication decided nonvacuous on the match of its
    // antecedent: as its pass action runs on that tick, an operand deciding later is not waited
    // for. So the 'or' of a followed-by passing on its first branch to pass is nonvacuous if a
    // branch passing or failing by then is.
    static std::unique_ptr<SvaAttemptNode>
    buildAttemptLengthsImplication(const AstImplication* implp) {
        using Kind = SvaAttemptNode::Kind;
        const std::unique_ptr<SvaAttemptSeq> antSeqp = buildAttemptSeq(implp->lhsp(), true);
        if (!antSeqp) return nullptr;
        using OverLimit = SvaAttemptNode::OverLimit;
        std::unique_ptr<SvaAttemptNode> consp = buildAttemptTree(implp->rhsp());
        if (!consp) return nullptr;
        const int delay = implp->isOverlapped() ? 0 : 1;
        const AttemptLengths lens = attemptLengths(*antSeqp);
        int ticks = 0;  // Latency summed over the implications
        bool overLimit = false;
        OverLimit limit = OverLimit::LENGTHS;
        if (antSeqp->maxLen > SvaAttemptNode::MAX_LATENCY) {
            overLimit = true;
            limit = OverLimit::LATENCY;
        } else if (static_cast<int>(lens.count()) > MAX_ANTECEDENT_LENGTHS) {
            overLimit = true;
        } else {
            const int consTicks = (consp->latency + CONSEQUENT_TICKS_PER_BRANCH_TICK - 1)
                                  / CONSEQUENT_TICKS_PER_BRANCH_TICK;
            for (int len = antSeqp->minLen; len <= antSeqp->maxLen; ++len) {
                if (lens.test(len)) ticks += len + delay + consTicks;
            }
            overLimit = ticks > MAX_ANTECEDENT_BRANCH_TICKS;
            limit = OverLimit::TICKS;
        }
        if (overLimit) {
            // Lowered by the NFA, unless in another property operator, see attemptTree
            std::unique_ptr<SvaAttemptNode> treep{new SvaAttemptNode};
            treep->kind = Kind::IMPLICATION;
            treep->overLimitp = implp;
            treep->overLimit = limit;
            treep->lhsp = std::move(consp);
            return treep;
        }
        V3Stats::addStatSum("Assertions, NFA per-attempt antecedent branch ticks", ticks);
        std::unique_ptr<SvaAttemptNode> treep;
        for (int len = antSeqp->minLen; len <= antSeqp->maxLen; ++len) {
            // A length no match has needs no branch
            if (!lens.test(len)) {
                V3Stats::addStatSum("Assertions, NFA per-attempt antecedent lengths folded", 1);
                continue;
            }
            std::unique_ptr<SvaAttemptNode> branchp{new SvaAttemptNode};
            branchp->kind = Kind::IMPLICATION;
            branchp->antLen = len;
            branchp->delay = delay;
            branchp->followedBy = implp->isFollowedBy();
            // The antecedent intersected with a sequence of len ticks
            std::unique_ptr<SvaAttemptSeq> lengthp{new SvaAttemptSeq};
            lengthp->kind = SvaAttemptSeq::Kind::CAT;
            lengthp->minCount = len;
            lengthp->maxCount = len;
            lengthp->rhsp.reset(new SvaAttemptSeq);
            lengthp->minLen = len;
            lengthp->maxLen = len;
            branchp->antSeqp.reset(new SvaAttemptSeq);
            SvaAttemptSeq& intp = *branchp->antSeqp;
            intp.kind = SvaAttemptSeq::Kind::INTERSECT;
            intp.lhsp = buildAttemptSeq(implp->lhsp(), true);
            intp.lhsp->sharedp = implp->lhsp();
            intp.rhsp = std::move(lengthp);
            intp.minLen = len;
            intp.maxLen = len;
            intp.pairs = true;
            intp.varLenAnd = true;
            branchp->lhsp = buildAttemptTree(implp->rhsp());
            if (!branchp->lhsp) return nullptr;
            branchp->latency = len + branchp->delay + branchp->lhsp->latency;
            V3Stats::addStatSum("Assertions, NFA per-attempt antecedent length branches", 1);
            if (!treep) {
                treep = std::move(branchp);
                continue;
            }
            std::unique_ptr<SvaAttemptNode> joinp{new SvaAttemptNode};
            joinp->kind = implp->isFollowedBy() ? Kind::OR : Kind::AND;
            joinp->lengthsJoin = true;
            joinp->latency = std::max(treep->latency, branchp->latency);
            joinp->lhsp = std::move(treep);
            joinp->rhsp = std::move(branchp);
            treep = std::move(joinp);
        }
        return treep;
    }

    void repTailRoot(const AstSExpr* sexprp) { m_repTailRootp = sexprp; }
    void countsPasses(bool flag) { m_countsPasses = flag; }
    void variableAntecedent(bool flag) { m_variableAntecedent = flag; }
    static bool isVariableLength(AstNodeExpr* nodep) { return fixedLength(nodep) < 0; }
    void countsThreads(bool flag) { m_countsThreads = flag; }
    void acceptsByFinal(bool flag) { m_acceptsByFinal = flag; }
    static bool isPlainBooleanExpr(const AstNodeExpr* condp) { return isPlainBoolean(condp); }
    // True if sexprp is `f[*m:$] ##1 g` or `f[*m:$] ##0 g`, f and g booleans, m >= 1
    static bool isUnboundedRepTail(const AstSExpr* sexprp) {
        const AstSConsRep* const repp = VN_CAST(sexprp->preExprp(), SConsRep);
        const AstDelay* const delayp = VN_AS(sexprp->delayp(), Delay);
        return repp && repp->unbounded() && getConstUInt(repp->countp()) >= 1
               && !repp->exprp()->isMultiCycleSva() && !delayp->isRangeDelay()
               && getConstUInt(delayp->lhsp()) <= 1 && !sexprp->exprp()->isMultiCycleSva();
    }

    // True if a property has a ranged delay of a multi-cycle sequence, other than a repetition,
    // outside an antecedent. For one of variable length, the NFA lowering rejects each
    // candidate of the range, a thread of the sequence started on one tick of it, rather than an
    // attempt once no candidate can match. For one of a fixed length, it rejects an attempt on
    // the last tick a candidate could end, after its last candidate failed, so the failure is
    // lost to a disable or the end of the simulation before then.
    static bool rangeOperandNeedsEngine(AstNodeExpr* nodep) {
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return rangeOperandNeedsEngine(implp->rhsp());
        }
        return nodep->exists([](AstSExpr* sexprp) {
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            return delayp && delayp->isRangeDelay() && sexprp->exprp()->isMultiCycleSva()
                   && !VN_IS(sexprp->exprp(), SConsRep);
        });
    }
    // The counts of the cycle delay of sexprp, or false if not a bounded cycle delay
    static bool cycleDelayCounts(const AstSExpr* sexprp, unsigned& minCount, unsigned& maxCount) {
        const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay() || delayp->isUnbounded()) return false;
        minCount = getConstUInt(delayp->lhsp());
        maxCount = delayp->isRangeDelay() ? getConstUInt(delayp->rhsp()) : minCount;
        return true;
    }
    // A bounded consecutive repetition with an empty match
    static AstSConsRep* emptyMatchRep(AstNodeExpr* nodep) {
        AstSConsRep* const repp = VN_CAST(nodep, SConsRep);
        return repp && !repp->unbounded() && getConstUInt(repp->countp()) == 0 ? repp : nullptr;
    }
    // True if sexprp is a bounded cycle delay next to a zero-minimum repetition
    static bool isEmptyMatchNextToDelay(const AstSExpr* sexprp) {
        unsigned minCount = 0;
        unsigned maxCount = 0;
        return cycleDelayCounts(sexprp, minCount, maxCount)
               && ((sexprp->preExprp() && emptyMatchRep(sexprp->preExprp()))
                   || emptyMatchRep(sexprp->exprp()));
    }
    // The cycle delays next to a zero-minimum repetition under nodep, outside an antecedent,
    // whose lowering per attempt is unchanged, innermost first
    static std::vector<AstSExpr*> emptyMatchDelays(AstNodeExpr* nodep) {
        std::unordered_set<const AstSExpr*> antps;
        nodep->foreach([&](const AstImplication* implp) {
            implp->lhsp()->foreach([&](const AstSExpr* sexprp) { antps.insert(sexprp); });
        });
        std::vector<AstSExpr*> sexprps;
        nodep->foreach([&](AstSExpr* sexprp) {
            if (!antps.count(sexprp) && isEmptyMatchNextToDelay(sexprp)) {
                sexprps.push_back(sexprp);
            }
        });
        std::reverse(sexprps.begin(), sexprps.end());
        return sexprps;
    }
    static bool hasFixedLength(AstNodeExpr* nodep) { return fixedLength(nodep) >= 0; }
    // True if a zero-minimum repetition is next to a bounded cycle delay outside an antecedent
    static bool hasEmptyMatchNextToDelay(AstNodeExpr* nodep) {
        return !emptyMatchDelays(nodep).empty();
    }
    // `prep ##[minCount:maxCount] exprp`, `1 ##...` without prep, prep or exprp for `##0`
    static AstNodeExpr* newCycleDelayed(FileLine* flp, AstNodeExpr* prep, unsigned minCount,
                                        unsigned maxCount, AstNodeExpr* exprp) {
        if (!maxCount && prep && VN_IS(exprp, Const)) {
            VL_DO_DANGLING(exprp->deleteTree(), exprp);
            return prep;
        }
        if (!maxCount && !prep) return exprp;
        AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, minCount}, true};
        if (maxCount != minCount) delayp->rhsp(new AstConst{flp, maxCount});
        if (!prep) return new AstSExpr{flp, delayp, exprp};
        return new AstSExpr{flp, prep, delayp, exprp};
    }
    // The repetition without its empty match, or nullptr if it only matches empty
    static AstNodeExpr* newNonEmptyRep(AstSConsRep* repp) {
        const unsigned maxCount = repp->maxCountp() ? getConstUInt(repp->maxCountp()) : 0;
        if (!maxCount) return nullptr;
        FileLine* const flp = repp->fileline();
        AstNodeExpr* const bodyp = repp->exprp()->cloneTreePure(false);
        if (maxCount == 1) { return new AstSConsRep{flp, bodyp, new AstConst{flp, 1U}}; }
        return new AstSConsRep{flp, bodyp, new AstConst{flp, 1U}, new AstConst{flp, maxCount},
                               false};
    }
    // The alternatives of sexprp, a cycle delay next to a zero-minimum repetition, for its
    // empty and its nonempty matches (IEEE 1800-2023 16.9.2.1): `s ##n empty` is `s ##(n-1) 1`
    // and `empty ##n s` is `##(n-1) s` for n >= 1, and neither matches for n == 0
    static AstNodeExpr* newEmptyMatchAlternatives(AstSExpr* sexprp) {
        FileLine* const flp = sexprp->fileline();
        unsigned minCount = 0;
        unsigned maxCount = 0;
        cycleDelayCounts(sexprp, minCount, maxCount);
        AstNodeExpr* const prep = sexprp->preExprp();
        AstNodeExpr* const exprp = sexprp->exprp();
        AstNodeExpr* nonEmptyp = nullptr;
        AstNodeExpr* emptyp = nullptr;
        const unsigned emptyMin = std::max(minCount, 1U) - 1;
        if (AstSConsRep* const repp = prep ? emptyMatchRep(prep) : nullptr) {
            if (AstNodeExpr* const restp = newNonEmptyRep(repp)) {
                nonEmptyp
                    = newCycleDelayed(flp, restp, minCount, maxCount, exprp->cloneTreePure(false));
            }
            if (maxCount) {
                emptyp = newCycleDelayed(flp, nullptr, emptyMin, maxCount - 1,
                                         exprp->cloneTreePure(false));
            }
        } else {
            AstSConsRep* const exprRepp = emptyMatchRep(exprp);
            AstNodeExpr* const leadp = prep ? prep->cloneTreePure(false) : nullptr;
            if (AstNodeExpr* const restp = newNonEmptyRep(exprRepp)) {
                nonEmptyp = newCycleDelayed(flp, prep ? prep->cloneTreePure(false) : nullptr,
                                            minCount, maxCount, restp);
            }
            if (maxCount) {
                emptyp = newCycleDelayed(
                    flp, leadp ? leadp : new AstConst{flp, AstConst::BitTrue{}}, emptyMin,
                    maxCount - 1, new AstConst{flp, AstConst::BitTrue{}});
            } else if (leadp) {
                VL_DO_DANGLING(leadp->deleteTree(), leadp);
            }
        }
        if (!nonEmptyp) return emptyp;
        if (!emptyp) return nonEmptyp;
        return new AstSOr{flp, emptyp, nonEmptyp};
    }
    // The cycle delays on the two sides of the element repp of a sequence, if any
    static void neighborDelays(const AstNode* repp, const AstDelay*& leftp,
                               const AstDelay*& rightp) {
        leftp = nullptr;
        rightp = nullptr;
        const AstNode* childp = repp;
        const AstSExpr* sexprp = VN_CAST(repp->backp(), SExpr);
        if (!sexprp) return;
        if (sexprp->preExprp() == childp) {
            rightp = VN_CAST(sexprp->delayp(), Delay);
            // The element before it ends the operand left of the delay of an enclosing element
            for (; sexprp; childp = sexprp, sexprp = VN_CAST(sexprp->backp(), SExpr)) {
                if (sexprp->exprp() == childp) {
                    leftp = VN_CAST(sexprp->delayp(), Delay);
                    return;
                }
                if (sexprp->preExprp() == childp && childp != repp) return;
            }
            return;
        }
        leftp = VN_CAST(sexprp->delayp(), Delay);
        // The element after it starts the operand right of the delay of an enclosing element
        for (; sexprp; childp = sexprp, sexprp = VN_CAST(sexprp->backp(), SExpr)) {
            if (sexprp->preExprp() == childp) {
                rightp = VN_CAST(sexprp->delayp(), Delay);
                return;
            }
        }
    }
    // True if an empty match of repp is between a `##0` and a cycle delay that may be longer, as
    // `s ##1 x[*0:1] ##0 t`: `(s ##1 empty) ##0 t` is `s ##0 t`, but `s ##1 (empty ##0 t)` never
    // matches, so the grouping decides the matches (IEEE 1800-2023 16.9.2.1)
    static bool emptyMatchGroupingMatters(const AstSConsRep* repp) {
        const AstDelay* leftp = nullptr;
        const AstDelay* rightp = nullptr;
        neighborDelays(repp, leftp, rightp);
        if (!leftp || !rightp) return false;
        const auto isZero = [](const AstDelay* delayp) {
            return getConstUInt(delayp->lhsp()) == 0;  // `##0`, or `##[0:n]` as one of its counts
        };
        const auto mayBeLonger = [](const AstDelay* delayp) {
            return delayp->isUnbounded()
                   || (delayp->isRangeDelay() ? getConstUInt(delayp->rhsp())
                                              : getConstUInt(delayp->lhsp()))
                          > 0;
        };
        return (isZero(leftp) && mayBeLonger(rightp)) || (isZero(rightp) && mayBeLonger(leftp));
    }
    // Most cycle delays of one property whose empty matches are expanded; with more, a property
    // is not lowered per attempt
    static constexpr int MAX_EMPTY_MATCH_PASSES = 8;
    // Expand each zero-minimum repetition next to a bounded cycle delay under nodep into the
    // alternatives of its empty and nonempty matches, for the lowering per attempt; returns the
    // new tree, or nullptr if one only matches empty where the empty match never matches
    static AstNodeExpr* expandEmptyMatches(AstNodeExpr* nodep) {
        if (nodep->exists([](const AstSConsRep* repp) {
                return !repp->unbounded() && getConstUInt(repp->countp()) == 0
                       && emptyMatchGroupingMatters(repp);
            })) {
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return nullptr;
        }
        // Each replacement is of one cycle delay, and may make new ones of its alternatives
        for (int pass = 0; pass < MAX_EMPTY_MATCH_PASSES; ++pass) {
            const std::vector<AstSExpr*> sexprps = emptyMatchDelays(nodep);
            if (sexprps.empty()) break;
            AstSExpr* const sexprp = sexprps.front();
            AstNodeExpr* const newp = newEmptyMatchAlternatives(sexprp);
            if (!newp) {
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                return nullptr;
            }
            if (sexprp == nodep) {
                VL_DO_DANGLING(sexprp->deleteTree(), sexprp);
                nodep = newp;
            } else {
                sexprp->replaceWith(newp);
                VL_DO_DANGLING(sexprp->deleteTree(), sexprp);
            }
        }
        if (hasEmptyMatchNextToDelay(nodep)) {
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return nullptr;
        }
        return nodep;
    }

    static std::unique_ptr<SvaAttemptNode> buildAttemptTree(AstNodeExpr* nodep) {
        using Kind = SvaAttemptNode::Kind;
        std::unique_ptr<SvaAttemptNode> treep{new SvaAttemptNode};
        AstNodeExpr* lhsp = nullptr;
        AstNodeExpr* rhsp = nullptr;
        if (isPlainBoolean(nodep)) {
            treep->checks[0].push_back(nodep);
            return nodep->isPure() ? std::move(treep) : nullptr;
        }
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            AstNodeExpr* const antp = implp->lhsp();
            if (!antp->isPure()) return nullptr;
            treep->kind = Kind::IMPLICATION;
            if (isPlainBoolean(antp)) {
                treep->condp = antp;
            } else if (flattenFixedSeq(antp, 0, treep->antChecks)) {
                // An antecedent of fixed checks matches on one tick of the attempt
                treep->antLen = treep->antChecks.rbegin()->first;
            } else {
                return buildAttemptLengthsImplication(implp);
            }
            treep->delay = implp->isOverlapped() ? 0 : 1;
            treep->followedBy = implp->isFollowedBy();
            lhsp = implp->rhsp();
        } else if (const AstAbortOn* const abortp = VN_CAST(nodep, AbortOn)) {
            if (!isPlainBoolean(abortp->condp()) || !abortp->condp()->isPure()) return nullptr;
            treep->kind = abortp->kind().isAccept() ? Kind::ACCEPT : Kind::REJECT;
            treep->condp = abortp->condp();
            lhsp = abortp->propp();
        } else if (const AstLogNot* const notp = VN_CAST(nodep, LogNot)) {
            treep->kind = Kind::NOT;
            lhsp = notp->lhsp();
        } else if (VN_IS(nodep, SAnd) || VN_IS(nodep, SOr) || VN_IS(nodep, LogOr)) {
            const AstSAnd* const andp = VN_CAST(nodep, SAnd);
            treep->kind = andp ? Kind::AND : Kind::OR;
            lhsp = VN_AS(nodep, NodeBiop)->lhsp();
            rhsp = VN_AS(nodep, NodeBiop)->rhsp();
        } else {
            if (!nodep->isPure()) return nullptr;
            // A sequence of boolean checks on fixed ticks, else of bounded length
            if (flattenFixedSeq(nodep, 0, treep->checks)) {
                treep->latency = treep->checks.rbegin()->first;
                return treep;
            }
            treep->checks.clear();
            treep->seqp = buildAttemptSeq(nodep, true);
            if (!treep->seqp) return nullptr;
            treep->latency = treep->seqp->maxLen;
            return treep;
        }
        treep->lhsp = buildAttemptTree(lhsp);
        if (!treep->lhsp) return nullptr;
        treep->latency = treep->antLen + treep->delay + treep->lhsp->latency;
        if (rhsp) {
            treep->rhsp = buildAttemptTree(rhsp);
            if (!treep->rhsp) return nullptr;
            treep->latency = std::max(treep->latency, treep->rhsp->latency);
        }
        return treep;
    }

    unsigned maxDepth() const { return m_maxDepth; }
    // Fold each sequence under nodep that never matches to a constant false, recorded in neverps:
    // an 'intersect' without a common length of its operands, a 'within' with an inner sequence
    // longer than the outer one (IEEE 1800-2023 16.9.6, 16.9.10), and a sequence operator
    // needing a match of such an operand. An operator over it then sees the non-match.
    static void foldNeverMatch(AstNode* nodep, std::unordered_set<const AstNode*>& neverps) {
        for (AstNode* const opp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* childp = opp; childp;) {
                AstNode* const nextp = childp->nextp();
                foldNeverMatch(childp, neverps);
                childp = nextp;
            }
        }
        const auto never = [&](const AstNode* np) { return np && neverps.count(np); };
        const char* reasonp = nullptr;
        bool fold = false;
        if (const AstSIntersect* const intp = VN_CAST(nodep, SIntersect)) {
            fold = never(intp->lhsp()) || never(intp->rhsp());
            if (!fold && noCommonLength(intp)) {
                reasonp = "intersect operands have no common length";
                fold = true;
            }
        } else if (const AstSWithin* const withinp = VN_CAST(nodep, SWithin)) {
            fold = never(withinp->lhsp()) || never(withinp->rhsp());
            const int innerLen = fixedLength(withinp->lhsp());
            if (!fold && innerLen >= 0 && innerLen > fixedLength(withinp->rhsp())
                && fixedLength(withinp->rhsp()) >= 0) {
                reasonp = "the inner sequence is longer than the outer sequence";
                fold = true;
            }
        } else if (const AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            // A property if/case conjunction holds a branch that need not be taken
            fold = !andp->propertyControl() && (never(andp->lhsp()) || never(andp->rhsp()));
        } else if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            if (never(orp->lhsp()) != never(orp->rhsp())) {
                // The 'or' is the operand that can match
                AstNodeExpr* const keepp
                    = (never(orp->lhsp()) ? orp->rhsp() : orp->lhsp())->unlinkFrBack();
                orp->replaceWith(keepp);
                VL_DO_DANGLING(orp->deleteTree(), orp);
                return;
            }
            fold = never(orp->lhsp());
        } else if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            fold = never(sexprp->preExprp()) || never(sexprp->exprp());
        } else if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            fold = never(repp->exprp()) && VN_IS(repp->countp(), Const)
                   && !VN_AS(repp->countp(), Const)->isZero();
        } else if (const AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            fold = never(throughp->rhsp());
        }
        // A match item or call in it is left to the lowering, which reports it
        if (!fold || nodep->exists([](const AstNode* np) {
                return VN_IS(np, ExprStmt) || VN_IS(np, NodeFTaskRef);
            })) {
            return;
        }
        if (reasonp) {
            nodep->v3warn(NEVERMATCH, "Sequence can never match because " << reasonp << ".");
        }
        AstConst* const falsep = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        nodep->replaceWith(falsep);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        neverps.insert(falsep);
    }
    // Free a dropped sub-result condition that is not linked into the AST
    // (abort folds synthesize unparented finalCondp trees).
    static void freeUnlinkedCondp(AstNodeExpr* condp) {
        if (condp && !condp->backp()) VL_DO_DANGLING(condp->deleteTree(), condp);
    }

    SvaNfaBuilder(SvaGraph& graph, AstNodeModule* modp, V3UniqueNames& propTempNames,
                  bool isCoverSeq = false, bool isSeqEvent = false, bool noEosFailure = false,
                  bool isNegated = false, bool trackVacuous = false, bool isDeclarative = false)
        : m_graph{graph}
        , m_modp{modp}
        , m_propTempNames{propTempNames}
        , m_noEosFailure{noEosFailure}
        , m_isNegated{isNegated}
        , m_isCoverSeq{isCoverSeq}
        , m_isSeqEvent{isSeqEvent}
        , m_isDeclarative{isDeclarative}
        , m_trackVacuous{trackVacuous} {}
    ~SvaNfaBuilder() {
        V3Stats::addStatSum("Assertions, NFA abort condition nodes", m_statAbortCondNodes);
    }

    // Reset scope between antecedent and consequent: liveness must not leak.
    // m_outerAbortStack survives: an abort wrapping the implication covers the
    // consequent too (IEEE 1800-2023 16.12.14).
    void resetScope() {
        m_inUnboundedScope = false;
        m_candidateMissRejects = false;
        m_afterUnboundedDelay = false;
        m_temporalGuardStack.clear();
    }

    BuildResult buildExpr(AstNodeExpr* nodep, SvaStateVertex* entryVtxp,
                          bool isTopLevelStep = false) {
        VL_RESTORER(m_depth);
        m_maxDepth = std::max(m_maxDepth, ++m_depth);
        VL_RESTORER(m_wantBoolLeaf);
        const bool wantBoolLeaf = m_wantBoolLeaf;
        m_wantBoolLeaf = false;
        // Only a sequence concatenation, 'or' or implication keeps the end of a property body
        VL_RESTORER(m_atSeqEnd);
        const bool atSeqEnd = m_atSeqEnd;
        m_atSeqEnd = false;
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            m_atSeqEnd = atSeqEnd;
            if (wantBoolLeaf && !m_noEosFailure && !m_inAntecedent && !m_isNegated && !m_isSeqEvent
                && !hasManyOrOperands(sexprp->exprp())) {
                if (AstNodeExpr* const orp = newDistributedOrp(sexprp)) {
                    // Build `s ##N (s1 or s2)` as `(s ##N s1) or (s ##N s2)` (IEEE 1800-2023
                    // 16.9.7), which buildFixedSeqOrProp can make fail
                    m_wantBoolLeaf = true;
                    const BuildResult result = buildExpr(orp, entryVtxp, isTopLevelStep);
                    VL_DO_DANGLING(orp->deleteTree(), orp);
                    return result;
                }
            }
            return buildSExpr(sexprp, entryVtxp, isTopLevelStep);
        }
        if (AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            return buildConsRep(repp, entryVtxp, isTopLevelStep);
        }
        if (AstPropAlways* const alwaysp = VN_CAST(nodep, PropAlways)) {
            return buildPropAlways(alwaysp, entryVtxp, isTopLevelStep);
        }
        if (AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            return buildGotoRep(repp, entryVtxp);
        }
        if (AstSNonConsRep* const repp = VN_CAST(nodep, SNonConsRep)) {
            return buildNonConsRep(repp, entryVtxp);
        }
        if (AstSThroughout* const throughoutp = VN_CAST(nodep, SThroughout)) {
            return buildThroughout(throughoutp, entryVtxp, isTopLevelStep);
        }
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            m_atSeqEnd = atSeqEnd && !isPropertyOperand(orp);
            VL_RESTORER(m_atRootOr);
            m_atRootOr = orp == m_rootp;
            return buildOrMerge(orp->lhsp(), orp->rhsp(), entryVtxp, orp->fileline(),
                                wantBoolLeaf);
        }
        if (AstLogOr* const orp = VN_CAST(nodep, LogOr)) {
            VL_RESTORER(m_atRootOr);
            m_atRootOr = false;
            return buildOrMerge(orp->lhsp(), orp->rhsp(), entryVtxp, orp->fileline(),
                                wantBoolLeaf);
        }
        if (AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            // Both operands start together (IEEE 1800-2023 16.9.5): with fixed lengths the
            // 'and' holds exactly when every check of both operands holds
            if (!andp->propertyControl()) {
                AstNodeExpr* conjp = m_inAndCombiner ? nullptr : newConjoinedAndp(andp);
                if (!conjp && (m_inAndCombiner || !hasOnlyImplicationOperands(andp))) {
                    conjp = conjoinFixedSeqs(andp->lhsp(), andp->rhsp(), andp->fileline());
                }
                if (conjp) return buildFromLoweringTree(conjp, entryVtxp, isTopLevelStep);
                if (wantBoolLeaf) {
                    if (isPlainBoolean(andp->lhsp())) {
                        return buildBoolAndProp(andp->lhsp(), andp->rhsp(), entryVtxp);
                    }
                    if (isPlainBoolean(andp->rhsp())) {
                        return buildBoolAndProp(andp->rhsp(), andp->lhsp(), entryVtxp);
                    }
                }
            }
            return buildAndCombiner(andp->lhsp(), andp->rhsp(), entryVtxp, andp->fileline());
        }
        if (AstSIntersect* const intp = VN_CAST(nodep, SIntersect)) {
            // IEEE 1800-2023 16.9.6: both operands match over one window with
            // equal start and end (equal length). Lower to a single sequence
            // that conjoins both operands' per-cycle checks -- correct under
            // concurrent attempts, where the done-latch combiner conflates the
            // two operands' start times and over-accepts. The combiner remains
            // only as a fallback for operands that do not flatten.
            const int lhsLen = fixedLength(intp->lhsp());
            const int rhsLen = fixedLength(intp->rhsp());
            if (lhsLen >= 0 && rhsLen >= 0) {
                if (lhsLen != rhsLen) {
                    // Unequal fixed lengths share no common length -> never matches.
                    return buildNeverMatchIntersect(intp, entryVtxp, isTopLevelStep,
                                                    "intersect operands have no common length");
                }
                if (AstNodeExpr* const conjp
                    = conjoinFixedSeqs(intp->lhsp(), intp->rhsp(), intp->fileline())) {
                    return buildFromLoweringTree(conjp, entryVtxp, isTopLevelStep);
                }
                return buildAndCombiner(intp->lhsp(), intp->rhsp(), entryVtxp, intp->fileline());
            }
            return buildVarLenIntersect(intp, entryVtxp, isTopLevelStep);
        }
        if (AstSWithin* const withinp = VN_CAST(nodep, SWithin)) {
            return buildSWithin(withinp, entryVtxp, isTopLevelStep);
        }
        if (AstAbortOn* const ap = VN_CAST(nodep, AbortOn)) {
            return buildAbortOn(ap->condp(), ap->propp(), entryVtxp, ap->kind(), ap->fileline(),
                                isTopLevelStep);
        }
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            m_atSeqEnd = atSeqEnd;
            // A vacuous success is a success of the whole property only when nothing follows
            // the implication
            const bool trackVacuous = m_trackVacuous && !implp->isFollowedBy();
            if (trackVacuous && !wantBoolLeaf) {
                implp->v3warn(E_UNSUPPORTED, "Unsupported: implication inside another property "
                                             "operator in a negated property");
                return BuildResult::failWithError();
            }
            return buildImplicationEdges(implp->lhsp(), implp->rhsp(), entryVtxp,
                                         implp->isOverlapped(), implp->isFollowedBy(),
                                         implp->lhsp(), implp->fileline(), trackVacuous);
        }
        if (AstUntil* const untilp = VN_CAST(nodep, Until)) {
            return buildUntil(untilp, entryVtxp, isTopLevelStep);
        }
        if (AstEventually* const evp = VN_CAST(nodep, Eventually)) {
            return buildSEventually(evp, entryVtxp, isTopLevelStep);
        }
        // A 'not' of a multi-cycle operand is no boolean leaf; at the top it is unwrapped
        if (VN_IS(nodep, LogNot) && hasMultiCycleExpr(nodep)) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'not' of a multi-cycle operand inside "
                                         "another property operator");
            return BuildResult::failWithError();
        }
        // Boolean leaf (including LogAnd): return as finalCond
        return {entryVtxp, nodep, {}};
    }

    // An antecedent that does not match leaves the implication vacuously true
    BuildResult buildAntecedent(AstNodeExpr* antExprp, SvaStateVertex* entryVtxp) {
        VL_RESTORER(m_inAntecedent);
        m_inAntecedent = true;
        return buildExpr(antExprp, entryVtxp);
    }

    // Wire an implication / followed-by from `entryVtxp`: builds the antecedent,
    // emits the match-link (and for followed-by the reject-sink edge), inserts a
    // delay vertex for non-overlapped forms, and builds the body. Used both for
    // nested AstImplication in pexpr position and for the top-level assertion
    // antecedent -- `errorNodep` anchors the "unsupported sequence antecedent"
    // error, which differs between the two call sites.
    BuildResult buildImplicationEdges(AstNodeExpr* antExprp, AstNodeExpr* bodyExprp,
                                      SvaStateVertex* entryVtxp, bool isOverlapped,
                                      bool isFollowedBy, AstNode* errorNodep, FileLine* flp,
                                      bool trackVacuous = false) {
        // Vertices are appended, so those after the current tail belong to the antecedent
        V3GraphVertex::List& vertices = m_graph.m_graph.vertices();
        const V3GraphVertex* const lastPrep = vertices.backp();
        // entryVtxp can be shared with other operands, so is not marked; instead the
        // guards the antecedent adds to it are removed again below
        std::vector<AstNodeExpr*>& entryConds = entryVtxp->m_guardps;
        const size_t entryCondsNum = entryConds.size();
        const BuildResult antResult = buildAntecedent(antExprp, entryVtxp);
        if (!antResult.valid()) return antResult;
        for (auto it = vertices.rbegin(); &*it != lastPrep; ++it)
            static_cast<SvaStateVertex*>(&*it)->m_isAntecedent = true;

        // Followed-by requires pure-boolean antecedent for non-vacuous-fail at
        // the attempt-start cycle. IEEE 1800-2023 16.12.9 permits a multi-cycle
        // sequence LHS, so this is an implementation gap rather than illegal SV.
        if (isFollowedBy && antResult.termVertexp != entryVtxp) {
            errorNodep->v3warn(E_UNSUPPORTED,
                               "Unsupported: sequence expression as antecedent of followed-by"
                               " (#-# / #=#) (IEEE 1800-2023 16.12.9)");
            return BuildResult::failWithError();
        }
        UASSERT_OBJ(!isFollowedBy || antResult.finalCondp, errorNodep,
                    "followed-by antecedent terminal at entry must carry finalCondp");

        // The implication succeeds vacuously when its antecedent has no match
        // (IEEE 1800-2023 16.12.7); this is detected for a boolean antecedent
        if (trackVacuous) {
            if (antExprp->exists([](const AstNodeExpr* np) { return np->isMultiCycleSva(); })) {
                errorNodep->v3warn(E_UNSUPPORTED, "Unsupported: sequence antecedent of an "
                                                  "implication in a negated property");
                freeUnlinkedCondp(antResult.finalCondp);
                return BuildResult::failWithError();
            }
            // Vacuous successes of different implications can belong to different attempts
            SvaStateVertex* const vacuousVtxp = m_graph.createStateVertex();
            m_graph.m_vacuousVertices.push_back(vacuousVtxp);
            m_graph.addLink(entryVtxp, vacuousVtxp,
                            new AstLogNot{flp, sampled(antExprp->cloneTreePure(false))});
        }

        // Use raw createStateVertex() so trigVtxp starts without liveness --
        // reaching the antecedent terminal is a definitive event.
        SvaStateVertex* const trigVtxp = m_graph.createStateVertex();
        AstNodeExpr* antMatchp = sampledClone(antResult.finalCondp);
        // finalCondp is cloned into the Sampled nodes; if the original is
        // not parented anywhere in the AST anymore it must be freed here
        // or ASan flags it as a leak (e.g. t_sequence_bool_ops).
        freeUnlinkedCondp(antResult.finalCondp);
        // The first eligible tick of a range delay is a separate source; as at the
        // terminal, a throughout guard dropped on that tick prevents the match
        if (antMatchp) {
            for (SvaStateVertex* const midp : antResult.midSources) {
                AstNodeExpr* midMatchp = antMatchp->cloneTreePure(false);
                for (AstNodeExpr* const condp : midp->m_guardps) {
                    midMatchp
                        = new AstLogAnd{flp, midMatchp, sampled(condp->cloneTreePure(false))};
                }
                m_graph.addLink(midp, trigVtxp, midMatchp);
            }
        }
        // Antecedent vertices do not reject on a dropped throughout guard, so a guard
        // dropped on the last tick must instead prevent the match
        if (AstNodeExpr* const guardp
            = sampledConjunction(flp, antResult.termVertexp->m_guardps,
                                 antResult.termVertexp == entryVtxp ? entryCondsNum : 0)) {
            antMatchp = antMatchp ? new AstLogAnd{flp, antMatchp, guardp} : guardp;
        }
        entryConds.resize(entryCondsNum);
        // Followed-by non-vacuous fail: rejectOnFail fires when the attempt
        // is live (termVtx reachable) and sampled(antecedent) is false.
        if (isFollowedBy) {
            SvaStateVertex* const sinkVtxp = m_graph.createStateVertex();
            sinkVtxp->m_isRejectSink = true;
            m_graph.addLink(antResult.termVertexp, sinkVtxp, antMatchp->cloneTreePure(false))
                ->m_rejectOnFail
                = true;
        }
        m_graph.addLink(antResult.termVertexp, trigVtxp, antMatchp);
        resetScope();

        SvaStateVertex* bodyEntryp = trigVtxp;
        SvaStateVertex* delayVtxp = nullptr;
        if (!isOverlapped) {
            delayVtxp = m_graph.createStateVertex();
            m_graph.addClockedEdge(trigVtxp, delayVtxp);
            bodyEntryp = delayVtxp;
        }
        // An empty antecedent match must not start the consequent, but a zero-minimum
        // repetition's empty match is not handled here; keep the merge vertex for those
        VL_RESTORER(m_wantBoolLeaf);
        VL_RESTORER(m_inEmptyMatchConsequent);
        VL_RESTORER(m_atSeqEnd);
        m_inEmptyMatchConsequent = hasZeroMinRep(antExprp);
        m_wantBoolLeaf = !isFollowedBy && !m_inEmptyMatchConsequent;
        m_atSeqEnd = m_atSeqEnd && m_wantBoolLeaf;
        VL_RESTORER(m_attemptRootp);
        if (!isFollowedBy && fixedLength(antExprp) >= 0) m_attemptRootp = bodyExprp;
        // The consequent of a followed-by `#=#`, as of s_nexttime, must be evaluated, so one to
        // start on the tick after a match on the last tick is pending at the end of simulation,
        // as that tick does not exist (IEEE 1800-2023 16.12.9, 16.12.10). Not that of `|=>`,
        // whose antecedent `s ##1 1` does not match there (16.12.7).
        if (delayVtxp && isFollowedBy && !m_noEosFailure && !m_isNegated) {
            delayVtxp->m_strongPending = true;
            delayVtxp->m_pendingAttemptThreads = true;
        }
        return buildExpr(bodyExprp, bodyEntryp, /*isTopLevelStep=*/true);
    }

    BuildResult build(AstNodeExpr* exprp) {
        m_graph.m_startVertexp = scopedCreateVertex();
        VL_RESTORER(m_wantBoolLeaf);
        m_wantBoolLeaf = true;
        VL_RESTORER(m_rootp);
        m_rootp = exprp;
        VL_RESTORER(m_attemptRootp);
        m_attemptRootp = exprp;
        // A variable-length 'within' is supported as the whole sequence of a declarative cover
        // property, where each attempt is reported once, see buildVarLenWithin
        AstSWithin* const withinp = VN_CAST(exprp, SWithin);
        if (withinp && m_noEosFailure && m_isDeclarative && !m_isCoverSeq && !m_isSeqEvent
            && !m_isNegated) {
            const BuildResult result = buildVarLenWithin(withinp, m_graph.m_startVertexp);
            if (result.valid() || result.errorEmitted) return result;
        }
        return buildExpr(exprp, m_graph.m_startVertexp, /*isTopLevelStep=*/true);
    }
};

//######################################################################
// Attempt groups (see VlAssertAttempts): the automata of the antecedent and the consequent
// of an implication, whose attempts in one state are counted together.
//
// A thread of an automaton in a state evaluates the guards of the transitions of the state on
// the current tick: a transition whose guard holds moves the thread to its target on the next
// tick, and a final transition whose guard holds ends a match on this tick. Each state stands
// for a boolean evaluated by a thread, so a sequence has a thread while IEEE 1800-2023 16.9
// evaluates one of its booleans. A guard is a conjunction of atoms: booleans, each sampled
// once per tick, or their negations.

class SvaGroupNfa final {
public:
    static constexpr int FINAL = -1;  // Target of a final transition
    // Target of a transition ending an obligation of the consequent as a vacuous success, of an
    // accept_on (IEEE 1800-2023 16.12.14, 16.14.8)
    static constexpr int ACCEPT = -2;
    // Target of a transition of no thread, which, taken, makes the attempt nonvacuous, see
    // SvaGroupProperty::m_marks
    static constexpr int MARK = -3;
    struct Trans final {
        int src;  // Source state
        uint64_t guard;  // Atom bits that must hold
        int dst;  // Target state, or FINAL, ACCEPT or MARK
    };
    int m_states = 0;  // States, numbered from 0
    std::vector<int> m_init;  // States of the threads of a new attempt
    std::vector<Trans> m_trans;  // Transitions
    bool m_nullable = false;  // Has an empty match, which no transition ends
};

class SvaGroupNfaBuilder final {
public:
    // Most states of an automaton, the bits of a word of the threads of VlAssertAttempts
    static constexpr int MAX_STATES = 64;
    // Most atoms, the bits of the atom word of VlAssertAttempts
    static constexpr size_t MAX_ATOMS = 64;

private:
    // Most states of an automaton under construction, before unreachable ones are removed
    static constexpr int MAX_BUILD_STATES = 1024;
    // Largest repetition or delay count
    static constexpr uint32_t MAX_COUNT = 64;
    struct Atom final {
        AstNodeExpr* exprp;  // Boolean, not owned
        bool negated;  // The atom is its negation
    };
    std::vector<Atom> m_atoms;  // Atom of each guard bit
    std::vector<uint64_t> m_negations;  // Guard bits of the negation of the atom of each bit
    bool m_failed = false;  // A construct is not supported, or a limit is exceeded
    bool m_overLimit = false;  // A limit is exceeded
    bool m_marking = false;  // Marking the transitions making an attempt nonvacuous, see MARK
    bool m_implications = false;  // An implication operand was built, see buildNfa
    bool m_orOperand = false;  // Building an operand of a property 'or', see buildImplication

    using Nfa = SvaGroupNfa;
    using Trans = SvaGroupNfa::Trans;

    // The guard bit of a boolean, found among at most MAX_ATOMS
    uint64_t atomBit(AstNodeExpr* exprp, bool negated) {
        for (size_t i = 0; i < m_atoms.size(); ++i) {
            if (m_atoms[i].negated == negated && m_atoms[i].exprp->sameTree(exprp)) {
                return 1ULL << i;
            }
        }
        if (m_atoms.size() == MAX_ATOMS) {
            overLimit();
            return 0;
        }
        const uint64_t bit = 1ULL << m_atoms.size();
        uint64_t negations = 0;
        for (size_t i = 0; i < m_atoms.size(); ++i) {
            if (m_atoms[i].negated != negated && m_atoms[i].exprp->sameTree(exprp)) {
                negations |= 1ULL << i;
                m_negations[i] |= bit;
            }
        }
        m_atoms.push_back({exprp, negated});
        m_negations.push_back(negations);
        return bit;
    }
    // True if a guard has an atom and its negation, so never holds
    bool contradicts(uint64_t guard) const {
        for (size_t i = 0; i < m_atoms.size(); ++i) {
            if ((guard & (1ULL << i)) && (guard & m_negations[i])) return true;
        }
        return false;
    }
    void overLimit() {
        m_failed = true;
        m_overLimit = true;
    }
    void checkSize(const Nfa& nfa) {
        if (nfa.m_states > MAX_BUILD_STATES) overLimit();
    }
    static Nfa shifted(const Nfa& nfa, int offset) {
        Nfa result = nfa;
        for (int& stater : result.m_init) stater += offset;
        for (Trans& transr : result.m_trans) {
            transr.src += offset;
            if (transr.dst >= 0) transr.dst += offset;
        }
        return result;
    }
    // A boolean evaluated on one tick
    Nfa boolean(AstNodeExpr* exprp, bool negated) {
        Nfa result;
        result.m_states = 1;
        result.m_init.push_back(0);
        const AstConst* const constp = VN_CAST(exprp, Const);
        if (!constp) {
            result.m_trans.push_back({0, atomBit(exprp, negated), Nfa::FINAL});
        } else if (constp->isZero() == negated) {
            result.m_trans.push_back({0, 0, Nfa::FINAL});
        }
        return result;
    }
    // The automaton of a boolean evaluated on one tick whose match, where marking, makes the
    // attempt nonvacuous, whatever follows it: a MARK of each of its final transitions
    Nfa markedBoolean(AstNodeExpr* exprp, bool negated) {
        Nfa result = boolean(exprp, negated);
        if (!m_marking) return result;
        const std::vector<Trans> finals = result.m_trans;
        for (const Trans& trans : finals)
            result.m_trans.push_back({trans.src, trans.guard, Nfa::MARK});
        return result;
    }
    Nfa trueNfa() {
        Nfa result;
        result.m_states = 1;
        result.m_init.push_back(0);
        result.m_trans.push_back({0, 0, Nfa::FINAL});
        return result;
    }
    static Nfa emptyNfa() {
        Nfa result;
        result.m_nullable = true;
        return result;
    }
    // lhs ##1 rhs
    Nfa concat(const Nfa& lhs, const Nfa& rhs) {
        const Nfa rhsShifted = shifted(rhs, lhs.m_states);
        Nfa result;
        result.m_states = lhs.m_states + rhs.m_states;
        result.m_init = lhs.m_init;
        if (lhs.m_nullable) {
            result.m_init.insert(result.m_init.end(), rhsShifted.m_init.begin(),
                                 rhsShifted.m_init.end());
        }
        for (const Trans& trans : lhs.m_trans) {
            if (trans.dst != Nfa::FINAL || rhs.m_nullable) result.m_trans.push_back(trans);
            if (trans.dst != Nfa::FINAL) continue;
            for (const int init : rhsShifted.m_init) {
                result.m_trans.push_back({trans.src, trans.guard, init});
            }
        }
        result.m_trans.insert(result.m_trans.end(), rhsShifted.m_trans.begin(),
                              rhsShifted.m_trans.end());
        result.m_nullable = lhs.m_nullable && rhs.m_nullable;
        checkSize(result);
        return result;
    }
    // lhs ##0 rhs: the last boolean of lhs and the first of rhs on one tick. The pairs of
    // transitions are at most the square of MAX_BUILD_STATES-bounded automata.
    Nfa fuse(const Nfa& lhs, const Nfa& rhs) {
        const Nfa rhsShifted = shifted(rhs, lhs.m_states);
        std::vector<bool> rhsInit(lhs.m_states + rhs.m_states, false);
        for (const int init : rhsShifted.m_init) rhsInit[init] = true;
        Nfa result;
        result.m_states = lhs.m_states + rhs.m_states;
        result.m_init = lhs.m_init;
        for (const Trans& trans : lhs.m_trans) {
            if (trans.dst != Nfa::FINAL) {
                result.m_trans.push_back(trans);
                continue;
            }
            for (const Trans& rhsTrans : rhsShifted.m_trans) {
                if (!rhsInit[rhsTrans.src]) continue;
                result.m_trans.push_back({trans.src, trans.guard | rhsTrans.guard, rhsTrans.dst});
            }
        }
        result.m_trans.insert(result.m_trans.end(), rhsShifted.m_trans.begin(),
                              rhsShifted.m_trans.end());
        checkSize(result);
        return result;
    }
    // lhs or rhs
    Nfa alternative(const Nfa& lhs, const Nfa& rhs) {
        const Nfa rhsShifted = shifted(rhs, lhs.m_states);
        Nfa result = lhs;
        result.m_states += rhs.m_states;
        result.m_init.insert(result.m_init.end(), rhsShifted.m_init.begin(),
                             rhsShifted.m_init.end());
        result.m_trans.insert(result.m_trans.end(), rhsShifted.m_trans.begin(),
                              rhsShifted.m_trans.end());
        result.m_nullable = lhs.m_nullable || rhs.m_nullable;
        checkSize(result);
        return result;
    }
    // nfa[*1:$]
    static Nfa loop(const Nfa& nfa) {
        Nfa result = nfa;
        for (const Trans& trans : nfa.m_trans) {
            if (trans.dst != Nfa::FINAL) continue;
            for (const int init : nfa.m_init) {
                result.m_trans.push_back({trans.src, trans.guard, init});
            }
        }
        return result;
    }
    // nfa[*minCount:maxCount], or nfa[*minCount:$] if unbounded
    Nfa repeat(const Nfa& nfa, uint32_t minCount, uint32_t maxCount, bool unbounded) {
        Nfa result = emptyNfa();
        if (unbounded) {
            result = loop(nfa);
            if (!minCount) result.m_nullable = true;
            for (uint32_t i = 1; i < minCount && !m_failed; ++i) result = concat(nfa, result);
            return result;
        }
        for (uint32_t i = minCount; i < maxCount && !m_failed; ++i) {
            result = concat(nfa, result);
            result.m_nullable = true;
        }
        for (uint32_t i = 0; i < minCount && !m_failed; ++i) result = concat(nfa, result);
        return result;
    }
    // lhs intersect rhs, or lhs and rhs if isAnd, over the pairs of their states, at most
    // MAX_BUILD_STATES of them. With 'and', the state of an operand that matched is DONE.
    Nfa product(const Nfa& lhs, const Nfa& rhs, bool isAnd) {
        static constexpr int DONE = -1;
        std::vector<std::vector<Trans>> lhsOut(lhs.m_states);
        std::vector<std::vector<Trans>> rhsOut(rhs.m_states);
        for (const Trans& trans : lhs.m_trans) lhsOut[trans.src].push_back(trans);
        for (const Trans& trans : rhs.m_trans) rhsOut[trans.src].push_back(trans);
        Nfa result;
        // Pair of states -> its state, only looked up; pairs holds their order
        std::unordered_map<uint64_t, int> indexes;
        std::vector<std::pair<int, int>> pairs;
        const auto indexOf = [&](int lhsState, int rhsState) {
            const uint64_t key = (static_cast<uint64_t>(static_cast<uint32_t>(lhsState)) << 32)
                                 | static_cast<uint32_t>(rhsState);
            const auto it = indexes.emplace(key, static_cast<int>(pairs.size()));
            if (it.second) pairs.emplace_back(lhsState, rhsState);
            return it.first->second;
        };
        for (const int lhsInit : lhs.m_init) {
            for (const int rhsInit : rhs.m_init) {
                result.m_init.push_back(indexOf(lhsInit, rhsInit));
            }
        }
        if (isAnd && lhs.m_nullable) {
            for (const int rhsInit : rhs.m_init) result.m_init.push_back(indexOf(DONE, rhsInit));
        }
        if (isAnd && rhs.m_nullable) {
            for (const int lhsInit : lhs.m_init) result.m_init.push_back(indexOf(lhsInit, DONE));
        }
        // An operand that is done follows the other
        const auto addDone = [&](int src, const Trans& trans, bool lhsDone) {
            const int dst = trans.dst < 0 ? trans.dst
                            : lhsDone     ? indexOf(DONE, trans.dst)
                                          : indexOf(trans.dst, DONE);
            result.m_trans.push_back({src, trans.guard, dst});
        };
        for (size_t i = 0; i < pairs.size(); ++i) {
            if (static_cast<int>(pairs.size()) > MAX_BUILD_STATES) {
                overLimit();
                return result;
            }
            const int src = static_cast<int>(i);
            const int lhsState = pairs[i].first;
            const int rhsState = pairs[i].second;
            if (lhsState == DONE) {
                for (const Trans& trans : rhsOut[rhsState]) addDone(src, trans, true);
                continue;
            }
            if (rhsState == DONE) {
                for (const Trans& trans : lhsOut[lhsState]) addDone(src, trans, false);
                continue;
            }
            // A MARK of an operand's state marks of the pair, as of its thread, see MARK
            for (const std::vector<Trans>* const outsp : {&lhsOut[lhsState], &rhsOut[rhsState]}) {
                for (const Trans& trans : *outsp) {
                    if (trans.dst == Nfa::MARK)
                        result.m_trans.push_back({src, trans.guard, Nfa::MARK});
                }
            }
            for (const Trans& lhsTrans : lhsOut[lhsState]) {
                if (lhsTrans.dst == Nfa::MARK) continue;
                for (const Trans& rhsTrans : rhsOut[rhsState]) {
                    if (rhsTrans.dst == Nfa::MARK) continue;
                    const uint64_t guard = lhsTrans.guard | rhsTrans.guard;
                    if (contradicts(guard)) continue;
                    const bool lhsFinal = lhsTrans.dst == Nfa::FINAL;
                    const bool rhsFinal = rhsTrans.dst == Nfa::FINAL;
                    if (lhsFinal && rhsFinal) {
                        result.m_trans.push_back({src, guard, Nfa::FINAL});
                    } else if (!lhsFinal && !rhsFinal) {
                        result.m_trans.push_back(
                            {src, guard, indexOf(lhsTrans.dst, rhsTrans.dst)});
                    } else if (isAnd) {
                        result.m_trans.push_back({src, guard,
                                                  lhsFinal ? indexOf(DONE, rhsTrans.dst)
                                                           : indexOf(lhsTrans.dst, DONE)});
                    }
                }
            }
        }
        result.m_states = static_cast<int>(pairs.size());
        result.m_nullable = lhs.m_nullable && rhs.m_nullable;
        return result;
    }
    // A count, or false if it is not a constant within the limit
    bool count(const AstNodeExpr* exprp, uint32_t& countr) {
        const AstConst* const constp = VN_CAST(exprp, Const);
        if (!constp || constp->num().isFourState()) {
            m_failed = true;
            return false;
        }
        if (constp->toUQuad() > MAX_COUNT) {
            overLimit();
            return false;
        }
        countr = constp->toUInt();
        return true;
    }
    // A boolean sampled once per tick
    static bool isBooleanLeaf(AstNodeExpr* nodep) {
        return nodep->isPure() && !nodep->exists([](const AstNodeExpr* np) {
            return np->isMultiCycleSva() || VN_IS(np, Eventually) || VN_IS(np, ExprStmt)
                   || VN_IS(np, Implication) || VN_IS(np, PExpr) || VN_IS(np, SClocked)
                   || VN_IS(np, SStrength) || isFutureValueFn(np);
        });
    }
    // b[->minCount:maxCount], as (!b[*0:$] ##1 b)[*minCount:maxCount], of one state waiting
    // for each b
    Nfa gotoRep(AstNodeExpr* exprp, uint32_t minCount, uint32_t maxCount) {
        Nfa waitNfa = boolean(exprp, false);
        waitNfa.m_trans.push_back({0, atomBit(exprp, true), 0});
        return repeat(waitNfa, minCount, maxCount, false);
    }
    // Repetition counts, the maximum the minimum if none
    template <typename T_Rep>
    bool repCounts(const T_Rep* repp, uint32_t& minr, uint32_t& maxr) {
        if (!count(repp->countp(), minr)) return false;
        maxr = minr;
        if (repp->maxCountp() && !count(repp->maxCountp(), maxr)) return false;
        if (maxr < minr) m_failed = true;
        return !m_failed;
    }
    Nfa build(AstNodeExpr* nodep) {
        if (m_failed) return {};
        if (isBooleanLeaf(nodep)) return boolean(nodep, false);
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) return buildSExpr(sexprp);
        if (AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            uint32_t minCount = 0;
            uint32_t maxCount = 0;
            if (!repCounts(repp, minCount, maxCount)) return {};
            return repeat(build(repp->exprp()), minCount, maxCount, repp->unbounded());
        }
        if (AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            uint32_t minCount = 0;
            uint32_t maxCount = 0;
            if (!isBooleanLeaf(repp->exprp()) || !repCounts(repp, minCount, maxCount)) {
                m_failed = true;
                return {};
            }
            return gotoRep(repp->exprp(), minCount, maxCount);
        }
        if (AstSNonConsRep* const repp = VN_CAST(nodep, SNonConsRep)) {
            uint32_t minCount = 0;
            uint32_t maxCount = 0;
            if (!isBooleanLeaf(repp->exprp()) || !repCounts(repp, minCount, maxCount)) {
                m_failed = true;
                return {};
            }
            // b[=m:n] is b[->m:n] ##1 !b[*0:$] (IEEE 1800-2023 16.9.2)
            return concat(gotoRep(repp->exprp(), minCount, maxCount),
                          repeat(boolean(repp->exprp(), true), 0, 0, true));
        }
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            VL_RESTORER(m_orOperand);
            m_orOperand = true;
            return alternative(build(orp->lhsp()), build(orp->rhsp()));
        }
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return buildImplication(implp);
        }
        if (AstSThroughout* const throughp = VN_CAST(nodep, SThroughout)) {
            if (!isBooleanLeaf(throughp->lhsp())) {
                m_failed = true;
                return {};
            }
            // b throughout s is b[*0:$] intersect s (IEEE 1800-2023 16.9.9), so also matches
            // where s matches empty
            return product(repeat(boolean(throughp->lhsp(), false), 0, 0, true),
                           build(throughp->rhsp()), false);
        }
        if (const AstSIntersect* const isectp = VN_CAST(nodep, SIntersect)) {
            return product(build(isectp->lhsp()), build(isectp->rhsp()), false);
        }
        AstSAnd* const andp = VN_CAST(nodep, SAnd);
        if (andp && !andp->propertyControl()) {
            // `p and (a |-> q)` of a boolean a is `a ##0 (p and q)` where a holds on the first
            // tick, and p where it does not, which the implication then succeeds vacuously on:
            // neither is vacuous, as p is not (IEEE 1800-2023 16.12.5, 16.12.7, 16.14.8)
            const AstImplication* const lImplp = VN_CAST(andp->lhsp(), Implication);
            const AstImplication* const rImplp = VN_CAST(andp->rhsp(), Implication);
            if (const AstImplication* const implp = lImplp ? lImplp : rImplp) {
                AstNodeExpr* const otherp = lImplp ? andp->rhsp() : andp->lhsp();
                if ((lImplp && rImplp) || implp->isFollowedBy() || !isBooleanLeaf(implp->lhsp())) {
                    m_failed = true;
                    return {};
                }
                Nfa consequent = build(implp->rhsp());
                if (!implp->isOverlapped()) consequent = concat(trueNfa(), consequent);
                return alternative(fuse(boolean(implp->lhsp(), false),
                                        product(buildAndOperand(otherp), consequent, true)),
                                   fuse(boolean(implp->lhsp(), true), buildAndOperand(otherp)));
            }
            return product(build(andp->lhsp()), build(andp->rhsp()), true);
        }

        // An operand of a property operator: an until, which passes as it matches, and a
        // property if/else, of a branch taken as its condition holds on the first tick
        if (VN_IS(nodep, Until)) {
            Nfa untilNfa;
            bool strong = false;
            if (buildLivenessNfa(nodep, untilNfa, strong) && !strong) return untilNfa;
            m_failed = true;
            return {};
        }
        if (AstNodeExpr* const condp = propertyIfCondp(andp)) {
            const AstImplication* const thenp = VN_AS(andp->lhsp(), Implication);
            const AstImplication* const elsep = VN_AS(andp->rhsp(), Implication);
            // A branch always nonvacuous makes the attempt nonvacuous as it is taken (16.14.8 g)
            const auto condNfa = [&](const AstNodeExpr* branchp, bool negated) {
                return vacuity(branchp) == Vacuity::ALWAYS ? markedBoolean(condp, negated)
                                                           : boolean(condp, negated);
            };
            return alternative(fuse(condNfa(thenp->rhsp(), false), build(thenp->rhsp())),
                               fuse(condNfa(elsep->rhsp(), true), build(elsep->rhsp())));
        }
        m_failed = true;
        return {};
    }
    // The automaton of an implication operand of a property 'or', of an antecedent of a
    // boolean b after a delay of m to n ticks, which matches an attempt on each tick of the range
    // b holds: so the implication is the 'and', for each delay k of the range, of an implication
    // of b on the tick k ticks after the start, succeeding vacuously where b does not hold
    // (IEEE 1800-2023 16.12.5, 16.12.7). A pass of the automaton, also vacuous, is a success.
    Nfa buildImplication(AstImplication* implp) {
        AstNodeExpr* antp = implp->lhsp();
        uint32_t minDelay = 0;
        uint32_t maxDelay = 0;
        if (AstSExpr* const sexprp = VN_CAST(antp, SExpr)) {
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            if (sexprp->preExprp() || !delayp || !delayp->isCycleDelay() || delayp->throughoutp()
                || delayp->isUnbounded() || !count(delayp->lhsp(), minDelay)) {
                m_failed = true;
                return {};
            }
            maxDelay = minDelay;
            if (delayp->isRangeDelay() && !count(delayp->rhsp(), maxDelay)) return {};
            antp = sexprp->exprp();
        }
        if (!m_orOperand || implp->isFollowedBy() || !isBooleanLeaf(antp) || maxDelay < minDelay) {
            m_failed = true;
            return {};
        }
        m_implications = true;
        VL_RESTORER(m_orOperand);
        m_orOperand = false;
        Nfa consequent = build(implp->rhsp());
        if (!implp->isOverlapped()) consequent = concat(trueNfa(), consequent);
        // A match of the antecedent makes the attempt nonvacuous, as its consequent is a
        // sequence, also where it fails (16.14.8 a, h)
        const Nfa implBool
            = alternative(fuse(markedBoolean(antp, false), consequent), boolean(antp, true));
        Nfa result;
        for (uint32_t k = minDelay; k <= maxDelay && !m_failed; ++k) {
            Nfa delayed = implBool;
            if (k) delayed = concat(repeat(trueNfa(), k, k, false), delayed);
            // The obligations of the delays, of one consequent, end together, which minimized
            // merges, so the product grows with the range, not with its subsets
            result = k == minDelay ? delayed : minimized(product(result, delayed, true));
        }
        return result;
    }
    // nfa of the states reachable from its initial ones only, those of the same transitions to
    // the same classes of states merged, which match as each of them does, so the outcome of an
    // attempt is the same. Partition refinement, of at most one round per state, each sorting
    // the transitions of each state.
    Nfa minimized(const Nfa& nfa) const {
        std::vector<int> number(nfa.m_states, -1);
        std::vector<std::vector<const Trans*>> outs(nfa.m_states);
        for (const Trans& trans : nfa.m_trans) {
            if (!contradicts(trans.guard)) outs[trans.src].push_back(&trans);
        }
        std::vector<int> order;
        const auto reach = [&](int state) {
            if (number[state] >= 0) return;
            number[state] = static_cast<int>(order.size());
            order.push_back(state);
        };
        for (const int init : nfa.m_init) reach(init);
        for (size_t i = 0; i < order.size(); ++i) {
            for (const Trans* const transp : outs[order[i]]) {
                if (transp->dst >= 0) reach(transp->dst);
            }
        }
        using Sig = std::vector<std::pair<uint64_t, int>>;
        // The transitions of order[i], to classes, as of cls
        const auto signature = [&](size_t i, const std::vector<int>& cls) {
            Sig sig;
            for (const Trans* const transp : outs[order[i]]) {
                sig.emplace_back(transp->guard,
                                 transp->dst >= 0 ? cls[number[transp->dst]] : transp->dst);
            }
            std::sort(sig.begin(), sig.end());
            sig.erase(std::unique(sig.begin(), sig.end()), sig.end());
            return sig;
        };
        std::vector<int> cls(order.size(), 0);
        size_t classes = 1;
        // Each round splits a class or ends, so there are at most as many rounds as states, at
        // most MAX_BUILD_STATES, of the few transitions of each: as the automata of the products
        // of buildImplication are minimized at each step, of no more than a few times
        // MAX_STATES
        while (true) {
            // Classes numbered in the order their first state is found, not by pointer
            std::map<std::pair<int, Sig>, int> classOf;
            std::vector<int> next(order.size());
            for (size_t i = 0; i < order.size(); ++i) {
                const int nextClass = static_cast<int>(classOf.size());
                next[i] = classOf.emplace(std::make_pair(cls[i], signature(i, cls)), nextClass)
                              .first->second;
            }
            cls = std::move(next);
            if (classOf.size() == classes) break;
            classes = classOf.size();
        }
        Nfa result;
        result.m_states = static_cast<int>(classes);
        result.m_nullable = nfa.m_nullable;
        for (const int init : nfa.m_init) {
            const int initClass = cls[number[init]];
            if (std::find(result.m_init.begin(), result.m_init.end(), initClass)
                == result.m_init.end()) {
                result.m_init.push_back(initClass);
            }
        }
        std::vector<bool> done(classes, false);
        for (size_t i = 0; i < order.size(); ++i) {
            if (done[cls[i]]) continue;
            done[cls[i]] = true;
            for (const std::pair<uint64_t, int>& trans : signature(i, cls)) {
                result.m_trans.push_back({cls[i], trans.first, trans.second});
            }
        }
        return result;
    }
    // The automaton of the operand of a property 'and' beside an implication. Under a reject_on
    // of a boolean: on a tick it holds, no thread of the operand goes on, so the 'and' fails
    // (IEEE 1800-2023 16.12.14).
    Nfa buildAndOperand(AstNodeExpr* nodep) {
        AstAbortOn* const abortp = VN_CAST(nodep, AbortOn);
        if (!abortp) return build(nodep);
        Nfa operand = build(abortp->propp());
        if (abortp->kind().isAccept() || m_failed || !rejectOn(abortp->condp(), operand)) {
            m_failed = true;
            return {};
        }
        return operand;
    }
    // The condition of a property if/else, `(b |-> p) and (!b |-> q)` as the parser makes it,
    // whose branches are not themselves implications, so the branch taken decides whether the
    // property is vacuous (IEEE 1800-2023 16.12.8, 16.14.8), or nullptr
    static AstNodeExpr* propertyIfCondp(const AstSAnd* andp) {
        if (!andp || !andp->propertyControl()) return nullptr;
        const AstImplication* const thenp = VN_CAST(andp->lhsp(), Implication);
        const AstImplication* const elsep = VN_CAST(andp->rhsp(), Implication);
        if (!thenp || !elsep || thenp->isFollowedBy() || elsep->isFollowedBy()
            || !thenp->isOverlapped() || !elsep->isOverlapped() || !isBooleanLeaf(thenp->lhsp())) {
            return nullptr;
        }
        const AstLogNot* const notp = VN_CAST(elsep->lhsp(), LogNot);
        if (!notp || !notp->lhsp()->sameTree(thenp->lhsp())) return nullptr;
        const auto branchOk = [](const AstNodeExpr* np) {
            const AstSAnd* const controlp = VN_CAST(np, SAnd);
            return !VN_IS(np, Implication) && !(controlp && controlp->propertyControl());
        };
        if (!branchOk(thenp->rhsp()) || !branchOk(elsep->rhsp())) return nullptr;
        return thenp->lhsp();
    }
    Nfa buildSExpr(AstSExpr* sexprp) {
        const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay() || delayp->throughoutp()) {
            m_failed = true;
            return {};
        }
        uint32_t minDelay = 0;
        uint32_t maxDelay = 0;
        if (!count(delayp->lhsp(), minDelay)) return {};
        const bool unbounded = delayp->isUnbounded();
        maxDelay = minDelay;
        if (delayp->isRangeDelay() && !unbounded && !count(delayp->rhsp(), maxDelay)) return {};
        if (maxDelay < minDelay) {
            m_failed = true;
            return {};
        }
        // A sequence starting with a delay is the same after `1`
        const Nfa lhs = sexprp->preExprp() ? build(sexprp->preExprp()) : trueNfa();
        const Nfa rhs = build(sexprp->exprp());
        // lhs ##k rhs, k > 0, is lhs ##1 1[*k-1] ##1 rhs
        const auto delayed = [&](uint32_t minTicks) {
            const Nfa gapNfa
                = repeat(trueNfa(), minTicks - 1, unbounded ? 0 : maxDelay - 1, unbounded);
            return concat(lhs, concat(gapNfa, rhs));
        };
        if (minDelay) return delayed(minDelay);
        const Nfa fused = fuse(lhs, rhs);
        if (!maxDelay && !unbounded) return fused;
        return alternative(fused, delayed(1));
    }

public:
    // Whether an attempt of a property the automata build is nonvacuous whenever evaluated, or
    // only where a MARK makes it so (IEEE 1800-2023 16.14.8): an implication operand of a property
    // 'or' only where its antecedent matches; an 'or' where an operand is, so always if one
    // always is; an if/else where its branch taken is; any other, a sequence or a property of
    // one they take, always
    enum class Vacuity : uint8_t { ALWAYS, MARKS };
    static Vacuity vacuity(const AstNodeExpr* nodep) {
        if (VN_IS(nodep, Implication)) return Vacuity::MARKS;
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return vacuity(orp->lhsp()) == Vacuity::ALWAYS
                           || vacuity(orp->rhsp()) == Vacuity::ALWAYS
                       ? Vacuity::ALWAYS
                       : Vacuity::MARKS;
        }
        const AstSAnd* const andp = VN_CAST(nodep, SAnd);
        if (propertyIfCondp(andp)) {
            const AstNodeExpr* const thenp = VN_AS(andp->lhsp(), Implication)->rhsp();
            const AstNodeExpr* const elsep = VN_AS(andp->rhsp(), Implication)->rhsp();
            return vacuity(thenp) == Vacuity::ALWAYS && vacuity(elsep) == Vacuity::ALWAYS
                       ? Vacuity::ALWAYS
                       : Vacuity::MARKS;
        }
        return Vacuity::ALWAYS;
    }
    void marking(bool flag) { m_marking = flag; }
    // The automaton of an until or an s_eventually of booleans, or false if nodep is not one.
    // Its state waits for the right operand, staying while the left one holds: `p until q`
    // matches on q, `p until_with q` on p and q, `s_eventually q` on q, staying on any tick
    // (IEEE 1800-2023 16.12.12, 16.12.13). strongr: the attempts it leaves pending at the end
    // of simulation fail.
    bool buildLivenessNfa(AstNodeExpr* nodep, Nfa& nfar, bool& strongr) {
        AstNodeExpr* stayp = nullptr;
        AstNodeExpr* matchp = nullptr;
        bool overlapping = false;
        if (AstUntil* const untilp = VN_CAST(nodep, Until)) {
            stayp = untilp->lhsp();
            matchp = untilp->rhsp();
            overlapping = untilp->isOverlapping();
            strongr = untilp->isStrong();
        } else if (AstEventually* const eventuallyp = VN_CAST(nodep, Eventually)) {
            UASSERT_OBJ(!eventuallyp->loBoundp(), eventuallyp,
                        "Ranged eventually should have been replaced by prepareAssertionProp");
            matchp = eventuallyp->exprp();
            strongr = eventuallyp->isStrong();
        } else {
            return false;
        }
        if (!isBooleanLeaf(matchp) || (stayp && !isBooleanLeaf(stayp))) return false;
        const uint64_t stayGuard = stayp ? atomBit(stayp, false) : 0;
        const uint64_t matchGuard = atomBit(matchp, false) | (overlapping ? stayGuard : 0);
        if (m_failed) return false;  // Over the limit of atoms, as an operand
        nfar = Nfa{};
        nfar.m_states = 1;
        nfar.m_init.push_back(0);
        nfar.m_trans.push_back({0, matchGuard, Nfa::FINAL});
        nfar.m_trans.push_back({0, stayGuard, 0});
        return true;
    }
    // The automaton of an always[m:n] or s_always[m:n] of a boolean b, of bounds m and n, as
    // the sequence ##m b[*n-m+1], or false if nodep is not one. strongr: the attempts it leaves
    // pending at the end of simulation fail, as the ticks of its range must exist (IEEE
    // 1800-2023 16.12.11).
    bool buildBoundedAlwaysNfa(AstNodeExpr* nodep, Nfa& nfar, bool& strongr) {
        AstPropAlways* const alwaysp = VN_CAST(nodep, PropAlways);
        if (!alwaysp || !isBooleanLeaf(alwaysp->propp())) return false;
        uint32_t lo = 0;
        uint32_t hi = 0;
        if (!VN_IS(alwaysp->loBoundp(), Const) || !VN_IS(alwaysp->hiBoundp(), Const)
            || !count(alwaysp->loBoundp(), lo) || !count(alwaysp->hiBoundp(), hi) || hi < lo) {
            return false;
        }
        Nfa nfa = repeat(boolean(alwaysp->propp(), false), hi - lo + 1, hi - lo + 1, false);
        if (lo) nfa = concat(repeat(trueNfa(), lo, lo, false), nfa);
        if (m_failed) return false;
        nfar = nfa;
        strongr = alwaysp->isStrong();
        return true;
    }
    // The automaton of a sequence, or false if it is not supported or too large
    bool buildNfa(AstNodeExpr* nodep, Nfa& nfar) {
        Nfa nfa = build(nodep);
        if (m_failed) return false;
        // Number the states reachable from the initial ones in the order found
        std::vector<int> number(nfa.m_states, -1);
        std::vector<std::vector<const Trans*>> outs(nfa.m_states);
        for (const Trans& trans : nfa.m_trans) {
            if (!contradicts(trans.guard)) outs[trans.src].push_back(&trans);
        }
        std::vector<int> order;
        const auto reach = [&](int state) {
            if (number[state] >= 0) return;
            number[state] = static_cast<int>(order.size());
            order.push_back(state);
        };
        for (const int init : nfa.m_init) reach(init);
        for (size_t i = 0; i < order.size(); ++i) {
            for (const Trans* const transp : outs[order[i]]) {
                if (transp->dst >= 0) reach(transp->dst);
            }
        }
        if (order.size() > MAX_STATES) {
            // As the implication operands of a property operator build, see buildImplication
            if (m_implications) {
                const Nfa small = minimized(nfa);
                if (small.m_states <= MAX_STATES) {
                    nfar = small;
                    return true;
                }
            }
            overLimit();
            return false;
        }
        nfar = Nfa{};
        nfar.m_states = static_cast<int>(order.size());
        nfar.m_nullable = nfa.m_nullable;
        for (const int init : nfa.m_init) nfar.m_init.push_back(number[init]);
        for (const int state : order) {
            for (const Trans* const transp : outs[state]) {
                nfar.m_trans.push_back({number[state], transp->guard,
                                        transp->dst < 0 ? transp->dst : number[transp->dst]});
            }
        }
        return true;
    }
    // True if the last automaton was not built as it exceeds a limit
    bool isOverLimit() const { return m_overLimit; }
    // The automaton nfar under an accept_on of condp, which ends an obligation in flight as a
    // vacuous success on a tick its condition holds, also where it would match or fail (IEEE
    // 1800-2023 16.12.14, 16.14.8): an accepting transition from each state. False if condp is
    // not a boolean.
    bool acceptOn(AstNodeExpr* condp, Nfa& nfar) {
        if (!isBooleanLeaf(condp)) return false;
        const uint64_t cond = atomBit(condp, false);
        if (m_failed) return false;  // Over the limit of atoms
        for (int state = 0; state < nfar.m_states; ++state) {
            nfar.m_trans.push_back({state, cond, Nfa::ACCEPT});
        }
        return true;
    }
    // The automaton nfar under a reject_on of condp, which fails an obligation in flight on a
    // tick its condition holds, also where it would match (IEEE 1800-2023 16.12.14): each
    // transition also needs the condition not to hold. False if condp is not a boolean.
    bool rejectOn(AstNodeExpr* condp, Nfa& nfar) {
        if (!isBooleanLeaf(condp)) return false;
        const uint64_t notCond = atomBit(condp, true);
        if (m_failed) return false;  // Over the limit of atoms
        std::vector<Trans> trans;
        for (Trans t : nfar.m_trans) {
            t.guard |= notCond;
            if (!contradicts(t.guard)) trans.push_back(t);
        }
        nfar.m_trans = std::move(trans);
        return true;
    }
    // The automaton of a boolean true, of one match on its tick
    Nfa newTrueNfa() { return trueNfa(); }
    // The automaton of nfa ##1 1, as an antecedent of |=> is that of |-> (IEEE 1800-2023
    // F.3.4.3.3), where an empty match of the antecedent starts the consequent on the first tick
    // of the attempt, as `empty ##1 1` is `##0 1` (16.9.2.1, 16.12.7)
    Nfa newDelayedNfa(const Nfa& nfa) { return concat(nfa, trueNfa()); }
    // The sampled boolean of each guard bit
    std::vector<AstNodeExpr*> newAtomps() const {
        std::vector<AstNodeExpr*> atomps;
        for (const Atom& atom : m_atoms) {
            AstNodeExpr* exprp = atom.exprp->cloneTreePure(false);
            if (exprp->width() != 1) exprp = new AstRedOr{exprp->fileline(), exprp};
            exprp = sampled(exprp);
            if (atom.negated) {
                exprp = new AstLogNot{exprp->fileline(), exprp};
                exprp->dtypeSetBit();
            }
            atomps.push_back(exprp);
        }
        return atomps;
    }
};

// The automata of a property, which attempt groups run: an implication, or a sequence, an
// implication of a boolean true
struct SvaGroupProperty final {
    SvaGroupNfa m_antecedent;  // Of the antecedent, ending a match on the tick of the consequent
    SvaGroupNfa m_consequent;  // Of the consequent
    std::vector<AstNodeExpr*> m_atomps;  // OWNED until lowered; sampled atom of each guard bit
    bool m_overLimit = false;  // Not built as the automata exceed a limit
    bool m_strong = false;  // The consequent is strong, failing its attempts pending at the end
    // The consequent is negated: an obligation fails on its first match, and succeeds when no
    // thread of it is left (IEEE 1800-2023 16.12.3)
    bool m_negated = false;
    // Of a cover sequence: an obligation passes on each tick it matches, and ends without an
    // outcome, so each match of each attempt counts (IEEE 1800-2023 16.14.3)
    bool m_matches = false;
    // The consequent is under an accept_on: an attempt succeeds nonvacuously only where an
    // obligation of it matches, not where it is accepted (IEEE 1800-2023 16.14.8)
    bool m_accepts = false;
    // An attempt succeeds nonvacuously only where an obligation of it takes a MARK, as of the
    // match of an antecedent of an implication operand of a property 'or', not where its
    // antecedent matches (IEEE 1800-2023 16.14.8), see SvaGroupNfaBuilder::vacuity
    bool m_marks = false;
    SvaGroupProperty() = default;
    ~SvaGroupProperty() {
        for (AstNodeExpr* atomp : m_atomps) {
            if (atomp) VL_DO_DANGLING(atomp->deleteTree(), atomp);
        }
    }
    VL_UNCOPYABLE(SvaGroupProperty);
    // Build the automata of the antecedent, if any, and the consequent, under the aborts of
    // abortsp if not nullptr, outermost first, each its condition and whether an accept_on, else
    // a reject_on, of which the outermost wins on a tick both conditions hold (IEEE 1800-2023
    // 16.12.14). False if one is not supported, too large, or the consequent has an empty match,
    // which no attempt can pass on.
    bool build(AstNodeExpr* antecedentp, bool overlapped, AstNodeExpr* consequentp,
               const std::vector<std::pair<AstNodeExpr*, bool>>* abortsp = nullptr) {
        SvaGroupNfaBuilder builder;
        // A negated property passes only where its operand fails, nonvacuously (16.14.8)
        m_marks
            = !m_negated && !m_matches
              && SvaGroupNfaBuilder::vacuity(consequentp) == SvaGroupNfaBuilder::Vacuity::MARKS;
        builder.marking(m_marks);
        const bool built = builder.buildLivenessNfa(consequentp, m_consequent, m_strong)
                           || builder.buildBoundedAlwaysNfa(consequentp, m_consequent, m_strong)
                           || builder.buildNfa(consequentp, m_consequent);
        m_overLimit = builder.isOverLimit();
        if (!built || m_consequent.m_nullable) return false;
        if (abortsp) {
            // Innermost first, so an outer reject_on also fails the accepts of an inner accept_on,
            // and an outer accept_on accepts whatever an inner reject_on fails
            for (auto it = abortsp->rbegin(); it != abortsp->rend(); ++it) {
                if (!(it->second ? builder.acceptOn(it->first, m_consequent)
                                 : builder.rejectOn(it->first, m_consequent))) {
                    m_overLimit = builder.isOverLimit();
                    return false;
                }
                if (it->second) m_accepts = true;
            }
            // An accept_on decides the vacuity of its accepts, and its matches otherwise
            if (m_accepts && m_marks) return false;
        }
        if (!antecedentp) {
            m_antecedent = builder.newTrueNfa();
        } else if (!builder.buildNfa(antecedentp, m_antecedent)) {
            m_overLimit = builder.isOverLimit();
            return false;
        } else if (!overlapped) {
            m_antecedent = builder.newDelayedNfa(m_antecedent);
            if (m_antecedent.m_states > SvaGroupNfaBuilder::MAX_STATES) {
                m_overLimit = true;
                return false;
            }
        }
        m_atomps = builder.newAtomps();
        return true;
    }
};

// A cover sequence directive counts its matches; a sequence event control does not
static bool countsMatches(const AstNodeCoverOrAssert* assertp) {
    const AstCover* const coverp = VN_CAST(assertp, Cover);
    return coverp && coverp->isCoverSeq() && !coverp->isSeqEvent();
}

//######################################################################
// NFA Lowering (converts NFA graph to synthesizable AstAlways blocks)

class SvaNfaLowering final {
    AstNodeModule* const m_modp;  // Module to add state vars and always blocks to
    AstNodeDType* const m_u32DTypep;  // Shared unsigned counter dtype
    V3UniqueNames m_names{"__Vnfa"};  // Unique names for generated variables
    V3UniqueNames& m_actionNames;  // Automatics of cloned actions
    const bool m_mayKill;  // An $assertkill may end the attempts of the assertions
    bool m_acksKill = false;  // The last assertion lowered ends its attempts on a kill
    // The automata lowered run their match items only, their outputs unused, see
    // lowerMatchItemsOnly
    bool m_itemsOnly = false;
    // The count of the $assertkill calls, if the design has one, see LowerCtx
    AstVar* const m_killEpochp;
    // Of a copy of an assertion for the actions of one action control, the control its attempts
    // start under, see AssertNfaVisitor::processActionCopies; not owned
    AstNodeExpr* m_startGatep = nullptr;
    bool m_startGated = false;  // The copy lowered last starts its attempts under m_startGatep
    bool m_quiet = false;  // The copy lowered has no warning of the simulation, its assertion has
    size_t m_statDelayRingEdgeVisits = 0;  // Delay-ring incoming edges visited
    size_t m_statLinkEdgeVisits = 0;  // Incoming edges visited while resolving Links
    size_t m_statImpliedGuards = 0;  // Guard checks omitted as implied by the vertex state
    size_t m_statVertices = 0;  // NFA state vertices lowered
    size_t m_statLinkCloneNodes = 0;  // Nodes of source signals cloned while resolving Links
    size_t m_statLinkHoists = 0;  // Link state signals computed in temporaries
    V3UniqueNames m_linkStateNames{"__VnfaLinkState"};  // Link state signal temporaries

    // Per-lowering shared context (passed to phase sub-functions)
    // Per-vertex lowering state is stored in SvaVertexData and accessed via
    // V3GraphVertex::userp() (see SvaStateVertex::datap()).
    struct LowerCtx final {
        FileLine* flp;  // Source location for generated AST
        AstSenTree* senTreep;  // Clock sensitivity tree
        AstNodeExpr* disableExprp;  // disable iff expression (may be nullptr)
        AstNodeExpr* matchCondp;  // Final boolean match condition (may be nullptr)
        VAssertType assertType;  // Assertion type for control tasks
        VAssertDirectiveType directiveType;  // Directive type for control tasks
        AstVar* killVarp;  // Last observed kill generation
        AstVar* controlVarp;  // Per-instance assertion control state
        SvaGraph& graph;  // NFA graph
        bool exactCounts;  // Count threads exactly, each being one attempt
        const AstAbortOn* exactAbortp;  // With exactCounts, top-level synchronous abort, if any
        bool trackAntecedentEnd;  // Compute SignalSet::antecedentEndCountp
        bool countAttemptPasses;  // Compute the attempt pass counts of SignalSet, if possible
        AstNodeExpr* vacuousTriggerp;  // With countAttemptPasses, a boolean antecedent, if any
        // With killVarp, the $unit count of the $assertkill calls of the design, see
        // AssertNfaVisitor::visit(AstAssertCtl*)
        AstVar* killEpochp = nullptr;
        AstNodeModule* modp = nullptr;  // Module of the reads of the registers, see regRead
        std::unordered_map<const AstVar*, AstVar*> regReads{};  // Register -> its read
        // The count of the $assertkill calls the reads saw, which the clock event acknowledges
        AstVar* killCountp = nullptr;
        // An $assertkill of another model may end the attempts, which then read its count
        // inline, as its calls do not run the reads again
        bool inlineKill = false;
        AstVar* killedp = nullptr;  // Whether an $assertkill came, computed with the reads
        AstNodeStmt* regReadsp = nullptr;  // Statements computing the reads
        // matchCondp without its match items, which runMatchItemsOnce runs, if any; owned
        AstNodeExpr* ownedMatchCondp = nullptr;
        // The final condition with its match items, which runFinalMatchItems runs, if any
        AstNodeExpr* finalItemsCondp = nullptr;
        // The ends of the operands of an 'and' the walk of runMatchItemsOnce does not reach, with
        // their final conditions with their match items, owned, see runLinkItems
        std::vector<std::pair<const SvaStateVertex*, AstNodeExpr*>> andItems{};
        // The sources of the Links whose match items runLinkItems runs, which read their state
        std::vector<const SvaStateVertex*> linkItemSrcps{};
        bool itemsOnly = false;  // See m_itemsOnly
        // A cover sequence's count of matches runs the match items of its final condition,
        // see hasOperandMatchItems
        bool countRunsItems = false;
    };

    // Build a match-now expression: stateSig[i] && $sampled(condp)
    static AstNodeExpr* buildMatchNow(FileLine* flp, AstNodeExpr* stateExprp, AstNodeExpr* condp) {
        AstNodeExpr* const statep = stateExprp->cloneTreePure(false);
        if (!condp) return statep;
        return new AstLogAnd{flp, statep, sampledClone(condp)};
    }
    static AstNodeExpr* andCond(FileLine* flp, AstNodeExpr* exprp, AstNodeExpr* condp) {
        if (!condp) return exprp;
        return new AstLogAnd{flp, exprp, condp->cloneTreePure(false)};
    }
    // Guard lists are snapshots of the builder's guard scopes, so two lists share guards
    // only as a prefix. Return its length.
    static size_t commonGuardsNum(const std::vector<AstNodeExpr*>& aps,
                                  const std::vector<AstNodeExpr*>& bps) {
        return std::mismatch(aps.begin(), aps.end(), bps.begin(), bps.end()).first - aps.begin();
    }
    // Number of leading guards of guardps that the state of vtxp already implies
    size_t impliedGuardsNum(const SvaStateVertex* const vtxp,
                            const std::vector<AstNodeExpr*>& guardps) {
        const size_t num = commonGuardsNum(guardps, vtxp->datap()->impliedGuardps);
        m_statImpliedGuards += num;
        return num;
    }
    // bp is always non-null; only ap can be null (serving as accumulator).
    static AstNodeExpr* orExprs(FileLine* flp, AstNodeExpr* ap, AstNodeExpr* bp) {
        if (!ap) return bp;
        return new AstLogOr{flp, ap, bp};
    }
    // Balanced OR of the terms in [beginIt, endIt), or nullptr if none.
    static AstNodeExpr* newOrTree(FileLine* flp, std::vector<AstNodeExpr*>::const_iterator beginIt,
                                  std::vector<AstNodeExpr*>::const_iterator endIt) {
        // A term per NFA step: a left-deep chain would make V3Const quadratic
        if (beginIt == endIt) return nullptr;
        if (endIt - beginIt == 1) return *beginIt;
        const auto midIt = beginIt + (endIt - beginIt) / 2;
        return new AstLogOr{flp, newOrTree(flp, beginIt, midIt), newOrTree(flp, midIt, endIt)};
    }
    static AstNodeExpr* addCountp(FileLine* const flp, AstNodeExpr* const totalCountp,
                                  AstNodeExpr* const contributionp, AstNodeExpr* enablep = nullptr,
                                  const bool keepMatchItems = false) {
        // A count runs no sequence match item of its condition, which the match or the
        // rejection it counts runs (IEEE 1800-2023 16.11), see also runCountedMatchItems,
        // unless it is what runs them
        if (enablep && !keepMatchItems && hasMatchItems(enablep)) {
            AstNodeExpr* const withoutp = withoutMatchItemsp(enablep);
            VL_DO_DANGLING(enablep->deleteTree(), enablep);
            enablep = withoutp;
        }
        // contribution = enable ? contribution : 0;
        AstNodeExpr* const enabledContributionp
            = enablep ? new AstCond{flp, enablep, contributionp,
                                    newTypedConstp(flp, contributionp->dtypep(), 0)}
                      : contributionp;
        if (!totalCountp) return enabledContributionp;
        return new AstAdd{flp, totalCountp, enabledContributionp};
    }
    static AstNodeExpr* gateCheckedCountp(FileLine* const flp, AstNodeExpr* const countp,
                                          AstNodeExpr*& overflowp, AstNodeExpr* const enablep,
                                          const bool keepMatchItems = false) {
        // An overflow check runs no sequence match item either
        if (overflowp) {
            AstNodeExpr* const checkp = hasMatchItems(enablep) ? withoutMatchItemsp(enablep)
                                                               : enablep->cloneTreePure(false);
            overflowp = new AstLogAnd{flp, checkp, overflowp};
        }
        return addCountp(flp, nullptr, countp, enablep, keepMatchItems);
    }
    static AstNodeExpr* addCheckedCountp(FileLine* const flp, AstNodeExpr* const totalCountp,
                                         AstNodeExpr* const contributionp, AstNodeExpr*& overflowp,
                                         AstNodeExpr* const contributionOverflowp = nullptr) {
        if (contributionOverflowp) { overflowp = orExprs(flp, overflowp, contributionOverflowp); }
        if (!totalCountp) return contributionp;
        AstNodeExpr* const oldTotalp = totalCountp->cloneTreePure(false);
        AstNodeExpr* const resultp = new AstAdd{flp, totalCountp, contributionp};
        overflowp
            = orExprs(flp, overflowp, new AstLt{flp, resultp->cloneTreePure(false), oldTotalp});
        return resultp;
    }
    AstIf* newCountOverflowWarning(FileLine* const flp, AstNodeExpr* const condp) const {
        return newRuntimeWarning(
            flp, condp,
            "Cover sequence match count overflowed 32-bit storage; results may be incorrect.");
    }
    // A warning of the simulation, when condp holds
    AstIf* newRuntimeWarning(FileLine* const flp, AstNodeExpr* const condp,
                             const std::string& message) const {
        // Of a copy for an action control, its assertion warns; condp may have a side effect
        if (m_quiet) return new AstIf{flp, condp};
        AstDisplay* const dispp
            = new AstDisplay{flp, VDisplayType::DT_WARNING, message, nullptr, nullptr};
        dispp->fmtp()->timeunit(m_modp->timeunit());
        AstIf* const ifp = new AstIf{flp, condp, dispp};
        ifp->branchPred(VBranchPred::BP_UNLIKELY);
        return ifp;
    }
    // The last count of $assertkill calls an assertion saw, if the design has one
    AstVar* newKillVarp(FileLine* flp, const std::string& baseName) {
        if (!m_mayKill) return nullptr;
        AstVar* const varp
            = new AstVar{flp, VVarType::MODULETEMP, baseName + "__kill", m_u32DTypep};
        varp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(varp);
        return varp;
    }
    // The count of the $assertkill calls. Reading their count in the design makes the logic
    // computing it run again on a call.
    static AstNodeExpr* newKillCountp(LowerCtx& c) {
        AstNodeExpr* const getp
            = assertKillGet(c.controlVarp, c.flp, c.assertType, c.directiveType);
        if (!c.killEpochp) return getp;
        AstCExpr* const countp = new AstCExpr{c.flp, AstCExpr::Pure{}, "((void)", 32};
        AstVarRef* const epochRefp = new AstVarRef{c.flp, c.killEpochp, VAccess::READ};
        epochRefp->classOrPackagep(v3Global.rootp()->dollarUnitPkgp());
        countp->add(epochRefp);
        countp->add(", ");
        countp->add(getp);
        countp->add(")");
        return countp;
    }
    // Whether an $assertkill came since the last clock event, of a count the clock event
    // acknowledges
    static AstNodeExpr* newKilledp(LowerCtx& c, AstVar* countp) {
        return new AstNeq{c.flp, new AstVarRef{c.flp, c.killVarp, VAccess::READ},
                          new AstVarRef{c.flp, countp, VAccess::READ}};
    }
    // A register of the attempts in flight, empty on the tick after an $assertkill, which so
    // ends them, but not an attempt starting on that tick (IEEE 1800-2023 20.11)
    static AstNodeExpr* newKilledReadp(LowerCtx& c, AstVar* killedp, AstVar* varp) {
        AstCond* const condp = new AstCond{c.flp, new AstVarRef{c.flp, killedp, VAccess::READ},
                                           newTypedConstp(c.flp, varp->dtypep(), 0),
                                           new AstVarRef{c.flp, varp, VAccess::READ}};
        condp->dtypeFrom(varp);
        return condp;
    }
    // Whether an $assertkill came since the last clock event
    static AstNodeExpr* newKilledNowp(LowerCtx& c) {
        if (c.inlineKill) {
            return new AstNeq{c.flp, new AstVarRef{c.flp, c.killVarp, VAccess::READ},
                              newKillCountp(c)};
        }
        return new AstVarRef{c.flp, killedVarp(c), VAccess::READ};
    }
    // Whether an $assertkill came since the last clock event, computed once per evaluation
    static AstVar* killedVarp(LowerCtx& c) {
        if (c.killedp) return c.killedp;
        c.killCountp = new AstVar{c.flp, VVarType::MODULETEMP, c.killVarp->name() + "count",
                                  c.killVarp->dtypep()};
        c.killCountp->lifetime(VLifetime::STATIC_EXPLICIT);
        c.modp->addStmtsp(c.killCountp);
        c.killedp = new AstVar{c.flp, VVarType::MODULETEMP, c.killVarp->name() + "ed",
                               c.modp->findBitDType()};
        c.killedp->lifetime(VLifetime::STATIC_EXPLICIT);
        c.modp->addStmtsp(c.killedp);
        c.regReadsp = AstNode::addNextNull<AstNodeStmt>(
            c.regReadsp, new AstAssign{c.flp, new AstVarRef{c.flp, c.killCountp, VAccess::WRITE},
                                       newKillCountp(c)});
        c.regReadsp = AstNode::addNextNull<AstNodeStmt>(
            c.regReadsp, new AstAssign{c.flp, new AstVarRef{c.flp, c.killedp, VAccess::WRITE},
                                       newKilledp(c, c.killCountp)});
        return c.killedp;
    }
    // The read of a register, computed once per evaluation when the design may kill
    static AstNodeExpr* regRead(LowerCtx& c, AstVar* varp) {
        if (!c.killVarp) return new AstVarRef{c.flp, varp, VAccess::READ};
        if (c.inlineKill) {
            AstCond* const condp
                = new AstCond{c.flp, newKilledNowp(c), newTypedConstp(c.flp, varp->dtypep(), 0),
                              new AstVarRef{c.flp, varp, VAccess::READ}};
            condp->dtypeFrom(varp);
            return condp;
        }
        killedVarp(c);
        const auto pair = c.regReads.emplace(varp, nullptr);
        if (pair.second) {
            AstVar* const readp = new AstVar{c.flp, VVarType::MODULETEMP, varp->name() + "__Vread",
                                             varp->dtypep()};
            readp->lifetime(VLifetime::STATIC_EXPLICIT);
            c.modp->addStmtsp(readp);
            c.regReadsp = AstNode::addNextNull<AstNodeStmt>(
                c.regReadsp, new AstAssign{c.flp, new AstVarRef{c.flp, readp, VAccess::WRITE},
                                           newKilledReadp(c, c.killedp, varp)});
            pair.first->second = readp;
        }
        return new AstVarRef{c.flp, pair.first->second, VAccess::READ};
    }
    static AstNodeExpr* nextRingIndex(FileLine* flp, AstNodeExpr* idxExprp, uint32_t size) {
        const auto u32Const = [flp](uint32_t value) {
            return new AstConst{flp, AstConst::WidthedValue{}, 32, value};
        };
        UASSERT_OBJ(size > 0, idxExprp, "Ring size must be positive");
        if (size == 1) {
            VL_DO_DANGLING(idxExprp->deleteTree(), idxExprp);
            return u32Const(0);
        }
        // idx == size - 1 ? 0 : idx + 1
        AstAdd* const addp = new AstAdd{flp, idxExprp->cloneTreePure(false), u32Const(1)};
        addp->dtypeFrom(idxExprp);
        AstCond* const condp
            = new AstCond{flp, new AstEq{flp, idxExprp, u32Const(size - 1)}, u32Const(0), addp};
        condp->dtypeFrom(idxExprp);
        return condp;
    }
    static AstNodeExpr* delayRingSlot(FileLine* flp, SvaStateVertex* vtxp, AstNodeExpr* idxExprp,
                                      VAccess access = VAccess::READ) {
        // ring[idx]
        AstVar* const ringp = vtxp->datap()->delayRingVarp;
        AstVarRef* const refp = new AstVarRef{flp, ringp, access};
        if (vtxp->datap()->delayRingCounts) return new AstArraySel{flp, refp, idxExprp};
        return new AstSel{flp, refp, idxExprp, 1};
    }
    static AstNodeExpr* delayRingHeadCount(LowerCtx& c, SvaStateVertex* vtxp) {
        FileLine* const flp = c.flp;
        AstNodeExpr* const headp = regRead(c, vtxp->datap()->delayRingHeadVarp);
        if (vtxp->datap()->delayRingCounts) return headp;
        return new AstExtend{flp, headp, vtxp->datap()->delayRingLiveCountVarp->dtypep()->width()};
    }
    static AstNodeExpr* delayRingAtLastIndex(LowerCtx& c, AstVar* const idxp,
                                             const uint32_t size) {
        FileLine* const flp = c.flp;
        return new AstEq{flp, regRead(c, idxp),
                         new AstConst{flp, AstConst::WidthedValue{}, 32, size - 1}};
    }
    static AstNodeExpr* delayRingOutputCount(LowerCtx& c, SvaStateVertex* const vtxp) {
        FileLine* const flp = c.flp;
        AstVar* const idxp = vtxp->datap()->delayRingIdxVarp;
        const uint32_t size = vtxp->m_delayRingSize;
        AstNodeExpr* outgoingValidp = regRead(c, vtxp->datap()->delayRingWrappedVarp);
        if (!vtxp->m_isFixedDelayRing) {
            outgoingValidp
                = new AstLogOr{flp, outgoingValidp, delayRingAtLastIndex(c, idxp, size)};
        }
        AstVar* const liveCountVarp = vtxp->datap()->delayRingLiveCountVarp;
        return new AstCond{flp, outgoingValidp, delayRingHeadCount(c, vtxp),
                           newTypedConstp(flp, liveCountVarp->dtypep(), 0)};
    }
    static AstNodeExpr* delayRingHasLiveThreadsp(LowerCtx& c, AstVar* const liveCountVarp) {
        // active = live_count != 0;
        return new AstNeq{c.flp, regRead(c, liveCountVarp),
                          newTypedConstp(c.flp, liveCountVarp->dtypep(), 0)};
    }

public:
    // Phase 3 output signals
    struct SignalSet final {
        AstNodeExpr* terminalActivep = nullptr;  // OR of all successful terminal matches
        AstNodeExpr* matchCountp = nullptr;  // NFA paths completing the sequence this tick
        AstNodeExpr* matchCountOverflowp = nullptr;  // Match count overflow this tick
        AstNodeExpr* rejectBasep = nullptr;  // Reject when a terminal match fails
        AstNodeExpr* requiredStepRejectp = nullptr;  // Per-source reject from rejectOnFail Links
        AstNodeExpr* throughoutRejectp = nullptr;  // Reject when a throughout guard drops
        AstNodeExpr* threadFailCountp = nullptr;  // Number of threads rejected on this tick
        AstNodeExpr* vacuousp = nullptr;  // Vacuous success this tick, if tracked
        AstNodeExpr* successCountp = nullptr;  // Matches and vacuous successes on this tick
        // Attempts whose antecedent ends without a match this tick, succeeding vacuously, if
        // tracked
        AstNodeExpr* antecedentEndCountp = nullptr;
        AstNodeExpr* attemptPassCountp = nullptr;  // Attempts succeeding on this tick
        AstNodeExpr* attemptNonvacuousPassCountp = nullptr;  // Of those, the nonvacuous ones
        // The final condition without its match items, which runMatchItemsOnce runs, if any;
        // the result is to test it rather than the final condition
        AstNodeExpr* matchCondNoItemsp = nullptr;
    };

private:
    // Disable condition also aborts attempts between clock events. A constant disable
    // never rises, and $sampled is unsupported in a sensitivity list.
    static bool isAsyncDisable(const AstNodeExpr* const disableExprp) {
        return disableExprp && !VN_IS(disableExprp, Const)
               && !disableExprp->exists([](const AstSampled*) { return true; });
    }

    // Emit the clocked update block of registers that hold pending attempts. The clearp
    // statements reset the same registers: a disable rising between clock events also
    // aborts pending attempts (IEEE 1800-2023 16.12), so clearp runs on that rising edge
    // in a separate block. It must clear unconditionally, as the disable may already be
    // false again when it runs, and the update block must not run on that edge, as it
    // would advance the attempts as if the clock had ticked. Blocks that hold no attempt
    // state, such as the $assertkill acknowledge in emitKillAckNba, do not go through here.
    // Callers pass a null clearp when the disable cannot rise between clock events.
    void addStateAlways(LowerCtx& c, AstNodeStmt* bodyp, AstNodeStmt* clearp) {
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false), bodyp));
        if (!clearp) return;
        m_modp->addStmtsp(newAssertAlways(
            c.flp, VAlwaysKwd::ALWAYS,
            new AstSenTree{c.flp, new AstSenItem{c.flp, VEdgeType::ET_POSEDGE,
                                                 c.disableExprp->cloneTreePure(false)}},
            clearp));
    }

    // A match item runs at each end point of its subsequence (IEEE 1800-2023 16.11), while the
    // Links and edges leaving the vertex of its step each hold their own copy of its condition,
    // e.g. to advance and to reject. A match item does not change the matching, so those copies
    // get the condition without its match items, and a clocked block evaluates the condition with
    // them once a tick of a thread at the vertex, not disabled, for them to run. Those vertices
    // are the start vertex, an attempt starting on each tick of the trigger, and those a thread
    // reaches from it: by Links from vertices it reaches, entering on a tick a thread is at one
    // of them and the Link's condition holds; by a clocked edge, on a tick the vertex's register
    // holds one; and the ring of a ranged delay, see rangeThreadsp. The threads at a vertex on
    // one tick, of one attempt or of several, share that one evaluation, which runs a match item
    // reading no local variable once for them: the merged-attempt model, which the SIDEEFFECT
    // warning of the copies reports. A match item at a vertex no thread is followed to stays in
    // the copies, each of which runs it.
public:
    static bool hasMatchItems(const AstNode* nodep) {
        return nodep->exists([](const AstExprStmt* stmtp) { return stmtp->matchItems(); });
    }
    // True if a match item ends an operand of an 'and', 'intersect' or 'within' of nodep. It
    // runs at the end of the operand, also where the sequence does not match
    // (IEEE 1800-2023 16.11), so a cover sequence's count of matches, of which the test is
    // evaluated each tick, runs it, and not once for each match counted (see
    // runCountedMatchItems)
    static bool hasOperandMatchItems(const AstNode* nodep) {
        return nodep->exists([](const AstNodeBiop* biopp) {
            return (VN_IS(biopp, SAnd) || VN_IS(biopp, SIntersect) || VN_IS(biopp, SWithin))
                   && hasMatchItems(biopp);
        });
    }

private:
    // The match items of condp, each by the one the builder copied it from, see
    // AssertNfaVisitor::tagMatchItems
    static std::vector<const AstNode*> matchItemOrigins(AstNode* condp) {
        std::vector<const AstNode*> originps;
        condp->foreach([&](AstExprStmt* stmtp) {
            if (!stmtp->matchItems()) return;
            originps.push_back(stmtp->user2p() ? stmtp->user2p() : stmtp);
        });
        return originps;
    }
    // A clone of condp without its match items
    static AstNodeExpr* withoutMatchItemsp(AstNodeExpr* condp) {
        AstNodeExpr* const clonep = condp->cloneTree(false);
        std::vector<AstExprStmt*> stmtps;
        clonep->foreach([&](AstExprStmt* stmtp) {
            if (stmtp->matchItems()) stmtps.push_back(stmtp);
        });
        // Inner ones first, as the walk finds an outer one first; one at the root, of no back,
        // is replaced by its value
        AstNodeExpr* resultp = clonep;
        for (auto it = stmtps.rbegin(); it != stmtps.rend(); ++it) {
            AstExprStmt* const stmtp = *it;
            AstNodeExpr* const valuep = stmtp->resultp()->unlinkFrBack();
            if (stmtp == resultp) {
                resultp = valuep;
            } else {
                stmtp->replaceWith(valuep);
            }
            VL_DO_DANGLING(stmtp->deleteTree(), stmtp);
        }
        return resultp;
    }
    // True if vtxp is the ring of a ranged delay of a boolean, of no other condition than the
    // clear on a match, those of a throughout over it and that of an abort over it, whose
    // threads runMatchItemsOnce follows
    static bool isItemRangeRing(const SvaStateVertex* vtxp) {
        return vtxp->m_delayRingSize && !vtxp->m_isFixedDelayRing && !vtxp->m_delayRingAdvanceCondp
               && !vtxp->m_unboundedWaitCondp && !vtxp->m_isAndCombiner;
    }
    // Whether a thread of the ring of a ranged delay vtxp is on a tick of its range, for the
    // entryp of a thread on this tick: one entering now, or on one of the m_delayRingSize - 1
    // ticks before, not disabled since, nor a condition of a throughout over the ring failing,
    // nor an abort over it ending them (IEEE 1800-2023 16.12.14), as a register counts the ticks
    // left
    AstNodeExpr* rangeThreadsp(LowerCtx& c, const SvaStateVertex* vtxp, AstNodeExpr* entryp) {
        AstVar* const leftp
            = new AstVar{c.flp, VVarType::MODULETEMP, m_names.get("ItemRangeLeft"), m_u32DTypep};
        leftp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(leftp);
        AstNodeExpr* nonzerop
            = new AstNeq{c.flp, regRead(c, leftp), newTypedConstp(c.flp, m_u32DTypep, 0)};
        AstNodeExpr* const nextp
            = new AstCond{c.flp, entryp->cloneTreePure(false),
                          newTypedConstp(c.flp, m_u32DTypep, vtxp->m_delayRingSize - 1),
                          new AstCond{c.flp, nonzerop->cloneTreePure(false),
                                      new AstSub{c.flp, regRead(c, leftp),
                                                 newTypedConstp(c.flp, m_u32DTypep, 1)},
                                      newTypedConstp(c.flp, m_u32DTypep, 0)}};
        AstNodeStmt* stmtp
            = new AstAssignDly{c.flp, new AstVarRef{c.flp, leftp, VAccess::WRITE}, nextp};
        // A throughout ends the threads of the ring on a tick one of its conditions fails. Of
        // that of buildConsRepRangeTail, they go on while the repetition's operand holds.
        // On the tick, a copy without match items
        AstNodeExpr* const holdp
            = ::withoutMatchItemsp(sampledConjunction(c.flp, vtxp->m_guardps));
        // Of the threads going on from the tick
        AstNodeExpr* continuep = holdp ? holdp->cloneTreePure(false) : nullptr;
        if (vtxp->m_repGuardp) {
            AstNodeExpr* const sp = sampledClone(vtxp->m_repGuardp);
            continuep = continuep ? new AstLogAnd{c.flp, continuep, sp} : sp;
        }
        if (continuep) {
            stmtp = new AstIf{c.flp, continuep, stmtp,
                              new AstAssignDly{c.flp, new AstVarRef{c.flp, leftp, VAccess::WRITE},
                                               newTypedConstp(c.flp, m_u32DTypep, 0)}};
        }
        if (holdp) {
            entryp = new AstLogAnd{c.flp, entryp, holdp->cloneTreePure(false)};
            nonzerop = new AstLogAnd{c.flp, nonzerop, holdp};
        }
        AstNodeExpr* endp = c.disableExprp ? c.disableExprp->cloneTreePure(false) : nullptr;
        if (vtxp->m_abortClearp) endp = orExprs(c.flp, endp, sampledClone(vtxp->m_abortClearp));
        AstNodeExpr* threadsp = new AstLogOr{c.flp, entryp, nonzerop};
        if (endp) {
            stmtp = new AstIf{c.flp, endp->cloneTreePure(false),
                              new AstAssignDly{c.flp, new AstVarRef{c.flp, leftp, VAccess::WRITE},
                                               newTypedConstp(c.flp, m_u32DTypep, 0)},
                              stmtp};
            // An abort ends the threads also on the tick its condition holds
            if (vtxp->m_abortClearp) {
                threadsp = new AstLogAnd{
                    c.flp, new AstLogNot{c.flp, sampledClone(vtxp->m_abortClearp)}, threadsp};
            }
            VL_DO_DANGLING(endp->deleteTree(), endp);
        }
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false), stmtp));
        return threadsp;
    }
    // The vertex of a step and its match items, see runMatchItemsOnce
    using StepKey = std::pair<const SvaStateVertex*, std::vector<const AstNode*>>;
    struct OriginsHash final {
        size_t operator()(const std::vector<const AstNode*>& originps) const {
            size_t hash = originps.size();
            for (const AstNode* const originp : originps) {
                hash = hash * 31 + std::hash<const AstNode*>{}(originp);
            }
            return hash;
        }
    };
    struct StepKeyHash final {
        size_t operator()(const StepKey& key) const {
            return std::hash<const SvaStateVertex*>{}(key.first) * 31 + OriginsHash{}(key.second);
        }
    };
    // Each vertex reached, with the condition of an attempt reaching it, owned
    using Reaches = std::vector<std::pair<SvaStateVertex*, AstNodeExpr*>>;
    // Of a Link from fromVtxp to toVtxp beside the ring of a ranged delay under an abort, as of
    // its lower bound of 0, the conditions of the abort, which end the thread entering the ring
    // on this tick too (IEEE 1800-2023 16.12.14), see rangeThreadsp; owned, or nullptr
    static AstNodeExpr* bypassAbortp(const SvaStateVertex* fromVtxp,
                                     const SvaStateVertex* toVtxp) {
        AstNodeExpr* resultp = nullptr;
        for (const V3GraphEdge& edger : fromVtxp->outEdges()) {
            const SvaStateVertex* const ringp = static_cast<const SvaTransEdge&>(edger).toVtxp();
            if (ringp == toVtxp || !ringp->m_abortClearp || !isItemRangeRing(ringp)) continue;
            for (const V3GraphEdge& ringEdger : ringp->outEdges()) {
                if (static_cast<const SvaTransEdge&>(ringEdger).toVtxp() != toVtxp) continue;
                AstNodeExpr* const abortp = sampledClone(ringp->m_abortClearp);
                resultp = resultp ? new AstLogOr{abortp->fileline(), resultp, abortp} : abortp;
                break;
            }
        }
        return resultp;
    }
    // The condition of an attempt entering vtxp on this tick, from each of its sources, or
    // nullptr if one is not reached yet, or vtxp is also entered from a register. Asked once
    // for each Link walked to vtxp, so as many times as it has, which are few
    AstNodeExpr* stepEntryp(LowerCtx& c, const SvaStateVertex* vtxp, const Reaches& reachps,
                            const std::unordered_map<const SvaStateVertex*, size_t>& reachIndex) {
        AstNodeExpr* resultp = nullptr;
        for (const V3GraphEdge& edger : vtxp->inEdges()) {
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            const auto it = reachIndex.find(tedger.fromVtxp());
            if (tedger.m_consumesCycle || it == reachIndex.end()) {
                if (resultp) VL_DO_DANGLING(resultp->deleteTree(), resultp);
                return nullptr;
            }
            AstNodeExpr* reachp = reachps[it->second].second->cloneTreePure(false);
            if (tedger.m_condp) {
                // Of a source whose edges are not walked yet, without its match items
                reachp = new AstLogAnd{c.flp, reachp, withoutMatchItemsp(tedger.m_condp)};
            }
            // The edge's guards, as of a throughout, fold into its condition only later
            if (AstNodeExpr* const guardp = sampledConjunction(c.flp, tedger.m_guardps)) {
                reachp = new AstLogAnd{c.flp, reachp, guardp};
            }
            if (AstNodeExpr* const abortp = bypassAbortp(tedger.fromVtxp(), vtxp)) {
                reachp = new AstLogAnd{c.flp, reachp, new AstLogNot{c.flp, abortp}};
            }
            resultp = orExprs(c.flp, resultp, reachp);
        }
        return resultp;
    }
    // countMatches: of a cover sequence, whose final condition runs its match items once for
    // each match it counts, see runCountedMatchItems
    void runMatchItemsOnce(LowerCtx& c, AstNodeExpr* triggerExprp, bool countMatches) {
        const std::vector<const SvaTransEdge*> edgeps = c.graph.allEdges();
        const bool finalItems = !countMatches && c.matchCondp && hasMatchItems(c.matchCondp);
        if (!finalItems
            && std::none_of(edgeps.begin(), edgeps.end(), [](const SvaTransEdge* edgep) {
                   return edgep->m_condp && hasMatchItems(edgep->m_condp);
               })) {
            return;
        }
        struct Step final {
            const SvaStateVertex* vtxp;  // Vertex of the step
            std::vector<const AstNode*> originps;  // Its match items, see matchItemOrigins
            AstSampled* condp;  // Condition; owned
        };
        std::vector<Step> steps;  // One for each match item a vertex leaves by
        // The vertex and match items of each step
        std::unordered_set<StepKey, StepKeyHash> stepKeys;
        // Vertex -> the condition of an attempt reaching it, owned
        Reaches reachps{{c.graph.m_startVertexp, triggerExprp->cloneTreePure(false)}};
        // Vertex -> its index in reachps
        std::unordered_map<const SvaStateVertex*, size_t> reachIndex{{c.graph.m_startVertexp, 0}};
        for (size_t i = 0; i < reachps.size(); ++i) {
            SvaStateVertex* const vtxp = reachps[i].first;
            for (V3GraphEdge& edger : vtxp->outEdges()) {
                SvaTransEdge& tedger = static_cast<SvaTransEdge&>(edger);
                if (tedger.m_condp) {
                    std::vector<AstSampled*> sampledps;
                    tedger.m_condp->foreach([&](AstSampled* sampledp) {
                        if (hasMatchItems(sampledp)) sampledps.push_back(sampledp);
                    });
                    for (AstSampled* const sampledp : sampledps) {
                        std::vector<const AstNode*> originps = matchItemOrigins(sampledp);
                        if (stepKeys.emplace(vtxp, originps).second) {
                            steps.push_back(
                                {vtxp, std::move(originps), sampledp->cloneTree(false)});
                        }
                        AstNodeExpr* const withoutp = withoutMatchItemsp(sampledp);
                        if (sampledp == tedger.m_condp) {
                            tedger.m_condp = withoutp;
                        } else {
                            sampledp->replaceWith(withoutp);
                        }
                        VL_DO_DANGLING(sampledp->deleteTree(), sampledp);
                    }
                }
                SvaStateVertex* const toVtxp = tedger.toVtxp();
                if (reachIndex.count(toVtxp)) continue;
                AstNodeExpr* reachp = nullptr;
                if (!tedger.m_consumesCycle) {
                    // Entered on this tick, once each of its sources is reached, as after the
                    // lengths of a repetition range
                    reachp = stepEntryp(c, toVtxp, reachps, reachIndex);
                    if (!reachp) continue;
                    // The threads of a ranged delay, each for the ticks of its range from the
                    // one it enters on; the ring clears them on a match, while the match items
                    // of a step after it run at each end point, also after a match (16.11)
                    if (isItemRangeRing(toVtxp)) reachp = rangeThreadsp(c, toVtxp, reachp);
                } else if (AstVar* const stateVarp = toVtxp->datap()->stateVarp) {
                    // Of a register, which holds where a thread is
                    reachp = regRead(c, stateVarp);
                    if (toVtxp->datap()->stateCounts) {
                        reachp = new AstNeq{c.flp, reachp,
                                            newTypedConstp(c.flp, stateVarp->dtypep(), 0)};
                    }
                } else {
                    // Of the ring of a fixed delay, the threads leaving it on this tick, as
                    // before a ranged delay of a lower bound of more than one tick: a cycle
                    // consumed enters a register or such a ring
                    UASSERT_OBJ(toVtxp->m_isFixedDelayRing && toVtxp->datap()->delayRingVarp,
                                toVtxp, "Cycle consumed into no register nor delay ring");
                    reachp = new AstNeq{
                        c.flp, delayRingOutputCount(c, toVtxp),
                        newTypedConstp(c.flp, toVtxp->datap()->delayRingLiveCountVarp->dtypep(),
                                       0)};
                }
                reachIndex.emplace(toVtxp, reachps.size());
                reachps.emplace_back(toVtxp, reachp);
            }
        }
        // The final condition, after a ranged delay whose threads end on its ring, runs its match
        // items once a tick of a thread at its end; its copies, e.g. to match and to reject, do
        // not
        if (finalItems) {
            AstNodeExpr* finalReachp = nullptr;
            bool afterRing = false;
            bool reached = true;
            for (const V3GraphEdge& edger : c.graph.m_matchVertexp->inEdges()) {
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                const SvaStateVertex* const fromVtxp = tedger.fromVtxp();
                const auto it = reachIndex.find(fromVtxp);
                if (it == reachIndex.end() || tedger.m_consumesCycle
                    || (tedger.m_condp && hasMatchItems(tedger.m_condp))) {
                    reached = false;
                    break;
                }
                if (isItemRangeRing(fromVtxp)) afterRing = true;
                AstNodeExpr* reachp = reachps[it->second].second->cloneTreePure(false);
                if (tedger.m_condp) reachp = andCond(c.flp, reachp, tedger.m_condp);
                if (AstNodeExpr* const abortp = bypassAbortp(fromVtxp, c.graph.m_matchVertexp)) {
                    reachp = new AstLogAnd{c.flp, reachp, new AstLogNot{c.flp, abortp}};
                }
                finalReachp = orExprs(c.flp, finalReachp, reachp);
            }
            if (reached && afterRing && finalReachp) {
                steps.push_back({c.graph.m_matchVertexp, matchItemOrigins(c.matchCondp),
                                 VN_AS(sampled(c.matchCondp->cloneTreePure(false)), Sampled)});
                reachIndex.emplace(c.graph.m_matchVertexp, reachps.size());
                reachps.emplace_back(c.graph.m_matchVertexp, finalReachp);
                c.ownedMatchCondp = withoutMatchItemsp(c.matchCondp);
                c.matchCondp = c.ownedMatchCondp;
            } else if (finalReachp) {
                VL_DO_DANGLING(finalReachp->deleteTree(), finalReachp);
            }
        }
        // The clear of a ring on a match only follows the threads. That of a ring the walk does
        // not follow, on the final condition, would run its match items on any tick it holds,
        // also without a thread, as after a goto repetition; so the final condition runs them
        // once a tick a thread reaches it, see runFinalMatchItems, and none of its copies does.
        // So does one of an automaton running its match items only, whose copies of the final
        // condition in its outputs are not used.
        bool finalClearItems = finalItems && !c.ownedMatchCondp && c.itemsOnly;
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            AstNodeExpr*& clearCondpr = vtxp->m_delayRingClearCondp;
            if (!clearCondpr || !hasMatchItems(clearCondpr)) continue;
            if (!reachIndex.count(vtxp) || !isItemRangeRing(vtxp)) {
                // Of a ring the walk does not follow, the clear is of the final condition
                UASSERT_OBJ(finalItems && !c.ownedMatchCondp
                                && clearCondpr->sameTree(c.matchCondp),
                            vtxp, "Clear of match items of a ring the walk does not follow");
                finalClearItems = true;
            }
            AstNodeExpr* const withoutp = withoutMatchItemsp(clearCondpr);
            VL_DO_DANGLING(clearCondpr->deleteTree(), clearCondpr);
            clearCondpr = withoutp;
        }
        if (finalClearItems) {
            c.finalItemsCondp = c.matchCondp;
            c.ownedMatchCondp = withoutMatchItemsp(c.matchCondp);
            c.matchCondp = c.ownedMatchCondp;
        }
        // The final condition of an operand of an 'and', which its combiner clones into its
        // signals, and a Link of the operand's end to its rejection, would each run its match
        // items. They run once a tick a thread ends the operand, also where the other operand
        // fails (IEEE 1800-2023 16.11): from a step of the operand's end, or, of an end the walk
        // does not reach, as after a fixed delay, from runLinkItems; and none of the copies
        // does. Not those of an 'and' of operands of fixed lengths, which run only while the
        // attempt is undecided, see AssertNfaVisitor::lowerMatchItemsOnly (a limit).
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            if (!vtxp->m_isAndCombiner) continue;
            for (const bool lhs : {true, false}) {
                AstNodeExpr*& condpr = lhs ? vtxp->m_andLhsCondp : vtxp->m_andRhsCondp;
                if (!condpr || !hasMatchItems(condpr)) continue;
                SvaStateVertex* const termp = lhs ? vtxp->m_andLhsTermp : vtxp->m_andRhsTermp;
                std::vector<const AstNode*> originps = matchItemOrigins(condpr);
                AstNodeExpr* const withoutp = withoutMatchItemsp(condpr);
                if (stepKeys.emplace(termp, originps).second) {
                    for (V3GraphEdge& edger : termp->outEdges()) {
                        SvaTransEdge& tedger = static_cast<SvaTransEdge&>(edger);
                        // Each out-edge of the operand's end, to the combiner and the Link to its
                        // rejection, has its final condition
                        UASSERT_OBJ(tedger.m_condp && hasMatchItems(tedger.m_condp)
                                        && matchItemOrigins(tedger.m_condp) == originps,
                                    termp, "Out-edge of the end of an 'and' operand of no items");
                        AstNodeExpr* const edgeWithoutp = withoutMatchItemsp(tedger.m_condp);
                        VL_DO_DANGLING(tedger.m_condp->deleteTree(), tedger.m_condp);
                        tedger.m_condp = edgeWithoutp;
                    }
                    c.andItems.emplace_back(termp, condpr);
                } else {
                    VL_DO_DANGLING(condpr->deleteTree(), condpr);
                }
                condpr = withoutp;
            }
        }
        // The steps of one match item reading no local variable, at several vertices, as at the
        // ticks of a ranged delay, run it once a tick of a thread at any of them, the threads
        // ending on one tick, of one attempt or of several, sharing one evaluation of it: the
        // merged-attempt model, which the SIDEEFFECT warning of its copies reports
        std::vector<std::pair<Step, AstNodeExpr*>> runs;  // Step and its enable, owned
        // Match items -> their run, of those reading no local variable
        std::unordered_map<std::vector<const AstNode*>, size_t, OriginsHash> runIndex;
        for (const Step& step : steps) {
            AstNodeExpr* const enablep
                = reachps[reachIndex.at(step.vtxp)].second->cloneTreePure(false);
            // Once a step, over its condition only
            const bool readsLocal = step.condp->exists(
                [](const AstNodeVarRef* refp) { return refp->varp()->isAssertLocal(); });
            const auto it = readsLocal ? runIndex.end() : runIndex.find(step.originps);
            if (it == runIndex.end()) {
                if (!readsLocal) runIndex.emplace(step.originps, runs.size());
                runs.emplace_back(step, enablep);
            } else {
                AstNodeExpr*& runEnablepr = runs[it->second].second;
                runEnablepr = new AstLogOr{c.flp, runEnablepr, enablep};
                VL_DO_DANGLING(step.condp->deleteTree(), step.condp);
            }
        }
        AstNodeStmt* stmtsp = nullptr;
        for (auto& run : runs) {
            AstNodeExpr* enablep = run.second;
            if (c.disableExprp) {
                enablep = new AstLogAnd{
                    c.flp, enablep, new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)}};
            }
            stmtsp = AstNode::addNextNull(
                stmtsp, new AstIf{c.flp, enablep, new AstStmtExpr{c.flp, run.first.condp}});
        }
        for (const auto& pair : reachps) VL_DO_DANGLING(pair.second->deleteTree(), pair.second);
        if (!stmtsp) return;
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false), stmtsp));
    }

    // Boolean edge contribution to a state register or packed ring: src && cond && !disable
    static AstNodeExpr* gatedEdgeSigp(LowerCtx& c, const SvaTransEdge& tedger) {
        const SvaStateVertex* const fromVtxp = tedger.fromVtxp();
        UASSERT_OBJ(fromVtxp->datap()->stateSigp, fromVtxp, "Edge source missing stateSig");
        AstNodeExpr* const srcSigp
            = andCond(c.flp, fromVtxp->datap()->stateSigp->cloneTreePure(false), tedger.m_condp);
        if (!c.disableExprp) return srcSigp;
        return new AstLogAnd{c.flp, srcSigp,
                             new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)}};
    }

    // Phase 2/2b/2c: Emit NBA register updates and in-place delay-ring writes.
    // Phase 2: State register NBA always block. Each clocked-edge target
    // latches the OR of its incoming contributions.
    void emitStateRegisterNba(LowerCtx& c) {
        const bool asyncDisable = isAsyncDisable(c.disableExprp);
        AstNodeStmt* bodyp = nullptr;
        AstNodeStmt* clearp = nullptr;
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (!vtxp->datap()->stateVarp) continue;

            const bool counts = vtxp->datap()->stateCounts;
            AstNodeExpr* nextStatep = nullptr;
            for (const V3GraphEdge& edger : vtxp->inEdges()) {
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                if (!tedger.m_consumesCycle) continue;
                if (counts) {
                    // next_count += src_cond && !disable ? source_count : 0;
                    AstNodeExpr* enablep
                        = tedger.m_condp ? tedger.m_condp->cloneTreePure(false) : nullptr;
                    if (c.disableExprp) {
                        AstNodeExpr* const notDisp
                            = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                        enablep = enablep ? new AstLogAnd{c.flp, enablep, notDisp} : notDisp;
                    }
                    nextStatep = addCountp(
                        c.flp, nextStatep,
                        tedger.fromVtxp()->datap()->stateCountSigp->cloneTreePure(false), enablep);
                } else {
                    nextStatep = orExprs(c.flp, nextStatep, gatedEdgeSigp(c, tedger));
                }
            }

            UASSERT_OBJ(nextStatep, vtxp,
                        "Registered vertex has no clocked incoming contribution");

            AstAssignDly* const assignp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, vtxp->datap()->stateVarp, VAccess::WRITE}, nextStatep};
            bodyp = AstNode::addNextNull(bodyp, assignp);
            if (asyncDisable) {
                AstNodeExpr* const zerop = counts ? newTypedConstp(c.flp, m_u32DTypep, 0)
                                                  : new AstConst{c.flp, AstConst::BitFalse{}};
                clearp = AstNode::addNextNull(
                    clearp,
                    new AstAssignDly{
                        c.flp, new AstVarRef{c.flp, vtxp->datap()->stateVarp, VAccess::WRITE},
                        zerop});
            }
        }
        if (bodyp) addStateAlways(c, bodyp, clearp);
    }

    // Phase 2b: In-place ring storage and registered ring metadata.
    // countMatches: of a cover sequence, whose counts overflowing are reported
    void emitDelayRingUpdates(LowerCtx& c, const bool countMatches) {
        const bool asyncDisable = isAsyncDisable(c.disableExprp);
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            if (!vtxp->datap()->delayRingVarp) continue;
            AstVar* const idxp = vtxp->datap()->delayRingIdxVarp;
            AstVar* const liveCountVarp = vtxp->datap()->delayRingLiveCountVarp;
            AstVar* const wrappedp = vtxp->datap()->delayRingWrappedVarp;
            const uint32_t size = static_cast<uint32_t>(vtxp->m_delayRingSize);
            const bool storesCounts = vtxp->datap()->delayRingCounts;

            // Packed rings store whether any thread arrives, count rings store how many.
            AstNodeExpr* incomingp = nullptr;
            AstNodeExpr* incomingOverflowp = nullptr;
            for (const V3GraphEdge& edger : vtxp->inEdges()) {
                ++m_statDelayRingEdgeVisits;
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                UASSERT_OBJ(tedger.m_consumesCycle == vtxp->m_isFixedDelayRing, vtxp,
                            "Delay-ring incoming edge kind mismatch");
                if (!storesCounts) {
                    incomingp = orExprs(c.flp, incomingp, gatedEdgeSigp(c, tedger));
                    continue;
                }
                const SvaStateVertex* const fromVtxp = tedger.fromVtxp();
                UASSERT_OBJ(fromVtxp->datap()->stateCountSigp, fromVtxp,
                            "Delay-ring incoming source missing stateCountSig");
                // IEEE 1800-2023 16.14.1/16.14.3: assertion alternatives belong to one
                // evaluation; only a cover sequence counts each end-of-match, and an
                // assertion with one thread per evaluation counts its threads.
                AstNodeExpr* contribp = fromVtxp->datap()->stateCountSigp->cloneTreePure(false);
                AstNodeExpr* contribOverflowp
                    = fromVtxp->datap()->stateCountOverflowSigp
                          ? fromVtxp->datap()->stateCountOverflowSigp->cloneTreePure(false)
                          : nullptr;
                if (tedger.m_condp) {
                    contribp = gateCheckedCountp(c.flp, contribp, contribOverflowp,
                                                 tedger.m_condp->cloneTreePure(false));
                }
                if (c.disableExprp) {
                    contribp = gateCheckedCountp(
                        c.flp, contribp, contribOverflowp,
                        new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
                }
                incomingp = addCheckedCountp(c.flp, incomingp, contribp, incomingOverflowp,
                                             contribOverflowp);
            }
            UASSERT_OBJ(incomingp, vtxp, "Delay ring has no incoming edge");
            AstNodeExpr* const incomingCountp
                = storesCounts ? incomingp->cloneTreePure(false)
                               : new AstExtend{c.flp, incomingp->cloneTreePure(false),
                                               m_u32DTypep->width()};
            // Only this block accesses the storage. Other processes read the cached head, so
            // the ring can be updated in place without an NBA shadow copy.
            AstAssign* const writeIncomingp = new AstAssign{
                c.flp, delayRingSlot(c.flp, vtxp, regRead(c, idxp), VAccess::WRITE), incomingp};
            AstNodeStmt* updateBodyp = writeIncomingp;
            // live_count <= live_count - outgoing_count + incoming_count;
            AstNodeExpr* const outgoingp = delayRingOutputCount(c, vtxp);
            AstNodeExpr* const afterOutgoingp
                = new AstSub{c.flp, regRead(c, liveCountVarp), outgoingp};
            AstNodeExpr* const oldAfterOutgoingp = afterOutgoingp->cloneTreePure(false);
            AstAdd* const nextLiveCountp = new AstAdd{c.flp, afterOutgoingp, incomingCountp};
            if (storesCounts && countMatches) {
                AstNodeExpr* const liveOverflowp
                    = new AstLt{c.flp, nextLiveCountp->cloneTreePure(false), oldAfterOutgoingp};
                AstNodeExpr* const overflowp = orExprs(c.flp, incomingOverflowp, liveOverflowp);
                updateBodyp = newCountOverflowWarning(c.flp, overflowp);
                updateBodyp->addNext(writeIncomingp);
            } else {
                VL_DO_DANGLING(oldAfterOutgoingp->deleteTree(), oldAfterOutgoingp);
                // Only a cover sequence counting its matches reports an overflow
                if (incomingOverflowp) {
                    VL_DO_DANGLING(incomingOverflowp->deleteTree(), incomingOverflowp);
                }
            }
            // Cache the outgoing slot for the next index after the write. Reading after
            // writing also handles one-slot rings and two-slot range rings without alias cases.
            AstNodeExpr* nextHeadIdxp = nextRingIndex(c.flp, regRead(c, idxp), size);
            if (!vtxp->m_isFixedDelayRing) {
                nextHeadIdxp = nextRingIndex(c.flp, nextHeadIdxp, size);
            }
            updateBodyp->addNext(new AstAssignDly{
                c.flp, new AstVarRef{c.flp, vtxp->datap()->delayRingHeadVarp, VAccess::WRITE},
                delayRingSlot(c.flp, vtxp, nextHeadIdxp)});
            updateBodyp->addNext(new AstAssignDly{
                c.flp, new AstVarRef{c.flp, liveCountVarp, VAccess::WRITE}, nextLiveCountp});
            // wrapped <= wrapped || idx == size - 1;
            updateBodyp->addNext(new AstAssignDly{
                c.flp, new AstVarRef{c.flp, wrappedp, VAccess::WRITE},
                new AstLogOr{c.flp, regRead(c, wrappedp), delayRingAtLastIndex(c, idxp, size)}});
            // idx <= next_idx;
            updateBodyp->addNext(new AstAssignDly{c.flp,
                                                  new AstVarRef{c.flp, idxp, VAccess::WRITE},
                                                  nextRingIndex(c.flp, regRead(c, idxp), size)});
            if (vtxp->m_delayRingAdvanceCondp) {
                updateBodyp
                    = new AstIf{c.flp, sampledClone(vtxp->m_delayRingAdvanceCondp), updateBodyp};
            }

            AstNodeExpr* clearCondp = nullptr;
            if (vtxp->m_delayRingClearCondp) {
                clearCondp = orExprs(c.flp, clearCondp, sampledClone(vtxp->m_delayRingClearCondp));
            }
            if (vtxp->m_abortClearp) {
                clearCondp = orExprs(c.flp, clearCondp, sampledClone(vtxp->m_abortClearp));
            }
            if (c.disableExprp) {
                clearCondp = orExprs(c.flp, clearCondp, c.disableExprp->cloneTreePure(false));
            }
            AstNodeExpr* const guardp = sampledConjunction(c.flp, vtxp->m_guardps);
            if (guardp) clearCondp = orExprs(c.flp, clearCondp, new AstLogNot{c.flp, guardp});
            // Logically clear the ring without touching its wide storage.
            AstAssignDly* const clearCountp
                = new AstAssignDly{c.flp, new AstVarRef{c.flp, liveCountVarp, VAccess::WRITE},
                                   newTypedConstp(c.flp, liveCountVarp->dtypep(), 0)};
            clearCountp->addNext(new AstAssignDly{c.flp,
                                                  new AstVarRef{c.flp, wrappedp, VAccess::WRITE},
                                                  new AstConst{c.flp, AstConst::BitFalse{}}});
            clearCountp->addNext(new AstAssignDly{c.flp,
                                                  new AstVarRef{c.flp, idxp, VAccess::WRITE},
                                                  newTypedConstp(c.flp, idxp->dtypep(), 0)});
            if (size == 1) {
                // The output of a one-slot ring is its slot on any tick, so empty it too
                AstVar* const headp = vtxp->datap()->delayRingHeadVarp;
                clearCountp->addNext(new AstAssignDly{c.flp,
                                                      new AstVarRef{c.flp, headp, VAccess::WRITE},
                                                      newTypedConstp(c.flp, headp->dtypep(), 0)});
            }
            AstNodeStmt* const asyncClearp = asyncDisable ? clearCountp->cloneTree(true) : nullptr;
            if (clearCondp) {
                updateBodyp = new AstIf{c.flp, clearCondp, clearCountp, updateBodyp};
            } else {
                VL_DO_DANGLING(clearCountp->deleteTree(), clearCountp);
            }
            addStateAlways(c, updateBodyp, asyncClearp);
        }
    }

    // Phase 2c: SAnd combiner done-latch always block.
    // NBA semantics ensure doneL/doneR read pre-update values (IEEE 16.9.5).
    void emitAndCombinerDoneLatchNba(LowerCtx& c) {
        const bool asyncDisable = isAsyncDisable(c.disableExprp);
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const avp = static_cast<const SvaStateVertex*>(&vtxr);
            if (!avp->datap()->doneLVarp) continue;
            // doneLVars is non-null only for AndCombiner vertices, which always
            // have both m_andLhsTermp and m_andRhsTermp set at build time.
            UASSERT_OBJ(avp->m_andLhsTermp && avp->m_andRhsTermp, avp,
                        "AndCombiner vertex missing LHS/RHS terminal");
            const SvaStateVertex* const lhsTermp = avp->m_andLhsTermp;
            const SvaStateVertex* const rhsTermp = avp->m_andRhsTermp;
            AstAssignDly* const clearLp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneLVarp, VAccess::WRITE},
                new AstConst{c.flp, AstConst::BitFalse{}}};
            AstAssignDly* const clearRp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneRVarp, VAccess::WRITE},
                new AstConst{c.flp, AstConst::BitFalse{}}};
            clearLp->addNext(clearRp);

            AstNodeExpr* const matchLNowp
                = buildMatchNow(c.flp, lhsTermp->datap()->stateSigp, avp->m_andLhsCondp);
            AstNodeExpr* const matchRNowp
                = buildMatchNow(c.flp, rhsTermp->datap()->stateSigp, avp->m_andRhsCondp);
            AstNodeExpr* gateLp = matchLNowp;
            AstNodeExpr* gateRp = matchRNowp;
            if (c.disableExprp) {
                AstNodeExpr* const notDisLp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                gateLp = new AstLogAnd{c.flp, gateLp, notDisLp};
                AstNodeExpr* const notDisRp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                gateRp = new AstLogAnd{c.flp, gateRp, notDisRp};
            }
            AstAssignDly* const setLp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneLVarp, VAccess::WRITE},
                new AstConst{c.flp, AstConst::BitTrue{}}};
            AstIf* const setLIfp = new AstIf{c.flp, gateLp, setLp, nullptr};
            AstAssignDly* const setRp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneRVarp, VAccess::WRITE},
                new AstConst{c.flp, AstConst::BitTrue{}}};
            AstIf* const setRIfp = new AstIf{c.flp, gateRp, setRp, nullptr};
            setLIfp->addNext(setRIfp);

            AstNodeExpr* clearCondp = avp->datap()->stateSigp->cloneTreePure(false);
            if (c.disableExprp) {
                clearCondp = orExprs(c.flp, clearCondp, c.disableExprp->cloneTreePure(false));
            }
            // After an $assertkill, only the matches of the attempts starting now are kept
            AstNodeStmt* const killLp = new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneLVarp, VAccess::WRITE},
                gateLp->cloneTreePure(false)};
            killLp->addNext(new AstAssignDly{
                c.flp, new AstVarRef{c.flp, avp->datap()->doneRVarp, VAccess::WRITE},
                gateRp->cloneTreePure(false)});
            AstNodeStmt* elsep = setLIfp;
            if (c.killVarp) {
                elsep = new AstIf{c.flp, newKilledNowp(c), killLp, setLIfp};
            } else {
                VL_DO_DANGLING(killLp->deleteTree(), killLp);
            }
            AstIf* const topp = new AstIf{c.flp, clearCondp, clearLp, elsep};
            addStateAlways(c, topp, asyncDisable ? clearLp->cloneTree(true) : nullptr);
        }
    }

    // Acknowledge the count of the $assertkill calls that the logic of this clock event saw. A
    // call after it, as by a procedure on the same event, ends the attempts on the next one.
    void emitKillAckNba(LowerCtx& c) {
        if (!c.killCountp && !(c.inlineKill && c.killVarp)) return;
        m_acksKill = true;
        AstNodeExpr* const countp
            = c.inlineKill ? newKillCountp(c) : new AstVarRef{c.flp, c.killCountp, VAccess::READ};
        AstAssignDly* const ackp
            = new AstAssignDly{c.flp, new AstVarRef{c.flp, c.killVarp, VAccess::WRITE}, countp};
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false), ackp));
    }

    // Per-attempt lowering, see lowerAttempts. Bit k of a vector is the attempt that started k
    // ticks ago; a null vector has no bit set.
    struct AttemptEvents final {
        AstVar* succVacp = nullptr;  // Attempts succeeding vacuously on this tick
        AstVar* succp = nullptr;  // Attempts succeeding nonvacuously on this tick
        AstVar* failVacp = nullptr;  // Attempts failing vacuously on this tick
        AstVar* failp = nullptr;  // Attempts failing nonvacuously on this tick
        AstVar* nonvacp = nullptr;  // Attempts known to be nonvacuous on this tick
    };
    // True if the attempts of a node are nonvacuous (IEEE 1800-2023 16.14.8 a, d-f)
    static bool alwaysNonvacuous(const SvaAttemptNode& node) {
        using Kind = SvaAttemptNode::Kind;
        switch (node.kind) {
        case Kind::SEQUENCE: return true;
        case Kind::NOT: return alwaysNonvacuous(*node.lhsp);
        case Kind::AND:
        case Kind::OR: return alwaysNonvacuous(*node.lhsp) || alwaysNonvacuous(*node.rhsp);
        default: return false;
        }
    }
    // An antecedent split by the lengths of its matches, and the attempts starting it
    struct SharedSeqKey final {
        const AstNodeExpr* exprp;
        const AstVar* startp;
        int age;
        bool operator<(const SharedSeqKey& other) const {
            return std::tie(exprp, startp, age) < std::tie(other.exprp, other.startp, other.age);
        }
    };
    struct AttemptCtx final {
        LowerCtx& c;
        const int width;  // Vector width: one more than the latency of the property
        AstNodeDType* const vecDTypep;  // Vector data type
        const std::string baseName;  // Prefix of the variables
        int vars = 0;  // Variables so far
        AstNodeStmt* combsp = nullptr;  // Statements computing this tick's vectors, in order
        AstNodeStmt* regsp = nullptr;  // Clocked updates of the registers
        AstNodeStmt* clearsp = nullptr;  // Clears of the registers on a rising disable
        size_t regBits = 0;  // Register bits, for statistics
        // Matches and threads left of each antecedent split by length, by it and its start;
        // only looked up, so the order of the pointers does not matter
        std::map<SharedSeqKey, std::pair<AstVar*, AstVar*>> sharedSeqs{};
        // The register of each value read of a register, see newAttemptRegp
        std::unordered_map<const AstVar*, AstVar*> regps{};
        AstVar* killedp = nullptr;  // Whether an $assertkill came, if the design has one
        // The followed-by whose consequent, to start on the next tick, fails the attempt at the
        // end of simulation, and the register of the attempt waiting for it
        const SvaAttemptNode* eosNodep = nullptr;
        AstVar* eosRegp = nullptr;
    };
    AstVar* newAttemptVar(AttemptCtx& a, AstNodeDType* dtypep) {
        AstVar* const varp = new AstVar{a.c.flp, VVarType::MODULETEMP,
                                        a.baseName + std::to_string(a.vars++), dtypep};
        varp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(varp);
        return varp;
    }
    // A constant of dtypep with only bit k set, or none if k is negative
    static AstNodeExpr* newAttemptConstp(FileLine* flp, const AstNodeDType* dtypep, int k) {
        AstConst* const constp = new AstConst{flp, AstConst::DTyped{}, dtypep};
        if (k >= 0) constp->num().setBit(k, 1);
        return constp;
    }
    static AstNodeExpr* newAttemptBitp(const AttemptCtx& a, int k) {
        return newAttemptConstp(a.c.flp, a.vecDTypep, k);
    }
    // A vector of all bits equal to the boolean condp
    static AstNodeExpr* newAttemptAllp(const AttemptCtx& a, AstNodeExpr* condp) {
        if (condp->width() != 1) condp = new AstRedOr{a.c.flp, condp};
        return new AstReplicate{a.c.flp, condp, static_cast<uint32_t>(a.width)};
    }
    static AstNodeExpr* newAttemptRefp(const AttemptCtx& a, AstVar* varp) {
        return varp ? static_cast<AstNodeExpr*>(new AstVarRef{a.c.flp, varp, VAccess::READ})
                    : newAttemptBitp(a, -1);
    }
    // A temporary holding valuep on this tick
    AstVar* newAttemptTempp(AttemptCtx& a, AstNodeExpr* valuep) {
        AstVar* const varp = newAttemptVar(a, valuep->dtypep());
        a.combsp = AstNode::addNextNull<AstNodeStmt>(
            a.combsp,
            new AstAssign{a.c.flp, new AstVarRef{a.c.flp, varp, VAccess::WRITE}, valuep});
        return varp;
    }
    // The vector OR of the vectors, or null if none
    AstVar* newAttemptOrp(AttemptCtx& a, AstVar* lhsp, AstVar* rhsp) {
        if (!lhsp || !rhsp) return lhsp ? lhsp : rhsp;
        return newAttemptTempp(
            a, new AstOr{a.c.flp, newAttemptRefp(a, lhsp), newAttemptRefp(a, rhsp)});
    }
    // Vector of the attempts of an event, masked with maskp, or null if none
    AstVar* newAttemptMaskedp(AttemptCtx& a, AstVar* eventp, AstVar* maskp) {
        if (!eventp) return nullptr;
        return newAttemptTempp(
            a, new AstAnd{a.c.flp, newAttemptRefp(a, eventp), newAttemptRefp(a, maskp)});
    }
    // The attempts in flight on this tick, of a register to be set by setAttemptRegp
    AstVar* newAttemptRegp(AttemptCtx& a, AstNodeDType* dtypep) {
        AstVar* const varp = newAttemptVar(a, dtypep);
        a.regBits += dtypep->width();
        if (isAsyncDisable(a.c.disableExprp)) {
            a.clearsp = AstNode::addNextNull<AstNodeStmt>(
                a.clearsp, new AstAssignDly{a.c.flp, new AstVarRef{a.c.flp, varp, VAccess::WRITE},
                                            newAttemptConstp(a.c.flp, dtypep, -1)});
        }
        if (a.c.killVarp && !a.killedp) {
            a.c.killCountp = newAttemptTempp(a, newKillCountp(a.c));
            a.killedp = newAttemptTempp(a, newKilledp(a.c, a.c.killCountp));
        }
        AstVar* const readp
            = a.c.killVarp ? newAttemptTempp(a, newKilledReadp(a.c, a.killedp, varp)) : varp;
        a.regps.emplace(readp, varp);
        return readp;
    }
    // Set a register to nextp on the next tick, a vector being one tick older then
    void setAttemptRegp(AttemptCtx& a, AstVar* regp, AstNodeExpr* nextp) {
        FileLine* const flp = a.c.flp;
        if (regp->width() == a.width) {
            nextp = new AstShiftL{flp, nextp, new AstConst{flp, 1}, a.width};
        }
        // Disabled attempts are not in flight
        if (a.c.disableExprp) {
            nextp = new AstCond{flp, new AstLogNot{flp, a.c.disableExprp->cloneTreePure(false)},
                                nextp, newAttemptConstp(flp, regp->dtypep(), -1)};
        }
        a.regsp = AstNode::addNextNull<AstNodeStmt>(
            a.regsp,
            new AstAssignDly{flp, new AstVarRef{flp, a.regps.at(regp), VAccess::WRITE}, nextp});
    }
    // The sampled boolean value of the expression condp, which it takes
    static AstNodeExpr* newAttemptCondp(AstNodeExpr* condp) {
        return sampled(condp->width() == 1 ? condp : new AstRedOr{condp->fileline(), condp});
    }
    // condp, which it takes, with its local variables read per attempt replaced by their values
    // for the attempt of the age: $past of the temp computing the value by the cycles since its
    // assignment. Before its assignment, not reached by the attempt, a read is zero.
    static AstNodeExpr* newAttemptLocalsp(AstNodeExpr* condp, int age, AstSenTree* senTreep) {
        if (!readsAttemptLocal(condp)) return condp;
        std::vector<AstVarRef*> refps;
        condp->foreach([&](AstVarRef* refp) {
            if (s_attemptLocalsp->count(refp->varp())) refps.push_back(refp);
        });
        for (AstVarRef* const refp : refps) {
            const SvaAttemptLocal& localr = s_attemptLocalsp->at(refp->varp());
            FileLine* const flp = refp->fileline();
            const int ticks = age - static_cast<int>(localr.cycle);
            AstNodeExpr* newp;
            if (ticks < 0) {
                newp = new AstConst{flp, AstConst::DTyped{}, refp->dtypep()};
            } else {
                newp = new AstVarRef{flp, localr.tempp, VAccess::READ};
                if (ticks) {
                    AstPast* const pastp
                        = new AstPast{flp, newp,
                                      new AstConst{flp, AstConst::WidthedValue{}, 32,
                                                   static_cast<uint32_t>(ticks)},
                                      senTreep->cloneTree(true), /* propertyTiming */ true};
                    pastp->dtypeFrom(newp);
                    newp = pastp;
                }
            }
            if (refp == condp) {
                VL_DO_DANGLING(refp->deleteTree(), refp);
                return newp;
            }
            refp->replaceWith(newp);
            VL_DO_DANGLING(refp->deleteTree(), refp);
        }
        return condp;
    }
    // The sampled boolean value of condp, which it takes, for the attempt of the age
    static AstNodeExpr* newAttemptCondAtp(const AttemptCtx& a, AstNodeExpr* condp, int age) {
        return newAttemptCondp(newAttemptLocalsp(condp, age, a.c.senTreep));
    }
    // A vector of the sampled boolean value of condp, which it takes, for the attempt of each age
    static AstNodeExpr* newAttemptAllCondp(const AttemptCtx& a, AstNodeExpr* condp) {
        if (!readsAttemptLocal(condp)) return newAttemptAllp(a, newAttemptCondp(condp));
        AstNodeExpr* vecp = nullptr;
        for (int age = 0; age < a.width; ++age) {
            AstNodeExpr* const bitp = newAttemptCondAtp(a, condp->cloneTreePure(false), age);
            vecp = vecp ? new AstConcat{a.c.flp, bitp, vecp} : bitp;
        }
        VL_DO_DANGLING(condp->deleteTree(), condp);
        return vecp;
    }

    // The attempt that started startOffset ticks ago, if startVarp holds
    AstNodeExpr* newAttemptStartp(const AttemptCtx& a, int startOffset, AstVar* startVarp) {
        FileLine* const flp = a.c.flp;
        return new AstAnd{flp, newAttemptBitp(a, startOffset),
                          newAttemptAllp(a, new AstVarRef{flp, startVarp, VAccess::READ})};
    }
    // The sampled conjunction of the checks of a tick, for the attempt of the age
    static AstNodeExpr* newAttemptChecksp(const AttemptCtx& a,
                                          const std::vector<AstNodeExpr*>& checks, int age) {
        AstNodeExpr* condp = new AstConst{a.c.flp, AstConst::BitTrue{}};
        for (AstNodeExpr* const checkp : checks) {
            condp = new AstLogAnd{a.c.flp, condp,
                                  newAttemptCondAtp(a, SvaNfaBuilder::newLeafCondp(checkp), age)};
        }
        return condp;
    }
    // failAtp with the attempt of the checks of a tick of a sequence starting startOffset ticks
    // after the attempt start added, if they do not hold
    static AstNodeExpr*
    newAttemptFailAtp(const AttemptCtx& a, AstNodeExpr* failAtp, int startOffset,
                      const std::pair<const int, std::vector<AstNodeExpr*>>& offsetChecks) {
        FileLine* const flp = a.c.flp;
        const int k = startOffset + offsetChecks.first;
        AstNodeExpr* const condp = newAttemptChecksp(a, offsetChecks.second, k);
        return new AstOr{
            flp, failAtp,
            new AstAnd{flp, newAttemptBitp(a, k), newAttemptAllp(a, new AstLogNot{flp, condp})}};
    }
    // Attempts of an event of a sequence on this tick: a vector, or a bit for the attempt of
    // one age, as an event of an operand starting on a fixed tick of its attempt is
    struct AttemptSet final {
        AstVar* varp = nullptr;  // Null if none
        int age = -1;  // The age of the attempt of a bit, or -1 for a vector
    };
    // The vector of the attempts of set, or null if none
    AstVar* newAttemptVecp(AttemptCtx& a, const AttemptSet& set) {
        if (!set.varp || set.age < 0) return set.varp;
        return newAttemptTempp(
            a, new AstAnd{a.c.flp, newAttemptBitp(a, set.age),
                          newAttemptAllp(a, new AstVarRef{a.c.flp, set.varp, VAccess::READ})});
    }
    // The vector of the attempts of ages from minAge to maxAge
    AstNodeExpr* newAttemptRangep(const AttemptCtx& a, int minAge, int maxAge) {
        AstConst* const constp = new AstConst{a.c.flp, AstConst::DTyped{}, a.vecDTypep};
        for (int age = minAge; age <= std::min(maxAge, a.width - 1); ++age) {
            constp->num().setBit(age, 1);
        }
        return constp;
    }
    // The union of two sets of attempts
    AttemptSet newAttemptUnion(AttemptCtx& a, const AttemptSet& lhs, const AttemptSet& rhs) {
        if (!lhs.varp || !rhs.varp) return lhs.varp ? lhs : rhs;
        if (lhs.age >= 0 && lhs.age == rhs.age) {
            return {newAttemptTempp(a, new AstLogOr{a.c.flp, newAttemptRefp(a, lhs.varp),
                                                    newAttemptRefp(a, rhs.varp)}),
                    lhs.age};
        }
        return {newAttemptOrp(a, newAttemptVecp(a, lhs), newAttemptVecp(a, rhs)), -1};
    }
    // A register holding set on the next tick, when its attempts are one tick older
    AttemptSet newAttemptDelayp(AttemptCtx& a, const AttemptSet& set) {
        if (!set.varp) return {};
        AstVar* const regp = newAttemptRegp(a, set.varp->dtypep());
        setAttemptRegp(a, regp, newAttemptRefp(a, set.varp));
        return {regp, set.age < 0 ? -1 : set.age + 1};
    }

    // The vector of the attempts with a match of seq on this tick, as lowerAttemptSeq, lowered
    // once for the implications of the lengths of an antecedent
    AstVar* lowerAttemptSharedSeq(AttemptCtx& a, const SvaAttemptSeq& seq, const AttemptSet& start,
                                  AstVar*& livep) {
        if (!seq.sharedp) return newAttemptVecp(a, lowerAttemptSeq(a, seq, start, livep));
        const SharedSeqKey key{seq.sharedp, start.varp, start.age};
        if (!a.sharedSeqs.count(key)) {
            AstVar* const matchp = newAttemptVecp(a, lowerAttemptSeq(a, seq, start, livep));
            a.sharedSeqs.emplace(key, std::make_pair(matchp, livep));
        }
        const std::pair<AstVar*, AstVar*>& sharedr = a.sharedSeqs.at(key);
        livep = sharedr.second;
        return sharedr.first;
    }
    // The attempts with a match of seq on this tick, of those of start starting it now. Adds to
    // livep the attempts with a thread of it left after this tick.
    AttemptSet lowerAttemptSeq(AttemptCtx& a, const SvaAttemptSeq& seq, const AttemptSet& start,
                               AstVar*& livep) {
        using Kind = SvaAttemptSeq::Kind;
        FileLine* const flp = a.c.flp;
        switch (seq.kind) {
        case Kind::BOOL: {
            if (!seq.condp) return start;
            if (start.age >= 0) {
                AstNodeExpr* const condp
                    = newAttemptCondAtp(a, seq.condp->cloneTreePure(false), start.age);
                return {
                    newAttemptTempp(a, new AstLogAnd{flp, newAttemptRefp(a, start.varp), condp}),
                    start.age};
            }
            return {newAttemptTempp(
                        a, new AstAnd{flp, newAttemptRefp(a, start.varp),
                                      newAttemptAllCondp(a, seq.condp->cloneTreePure(false))}),
                    -1};
        }
        case Kind::CAT: return lowerAttemptCatSeq(a, seq, start, livep);
        case Kind::REP: {
            // An iteration starts on the tick after the previous one matched
            // (IEEE 1800-2023 16.9.2)
            AttemptSet match;
            AttemptSet iterStart = start;
            for (int i = 1; i <= seq.maxCount; ++i) {
                const AttemptSet iter = lowerAttemptSeq(a, *seq.lhsp, iterStart, livep);
                if (i >= seq.minCount) match = newAttemptUnion(a, match, iter);
                if (i == seq.maxCount) break;
                livep = newAttemptOrp(a, livep, newAttemptVecp(a, iter));
                iterStart = newAttemptDelayp(a, iter);
            }
            return match;
        }
        case Kind::OR: {
            const AttemptSet lhs = lowerAttemptSeq(a, *seq.lhsp, start, livep);
            const AttemptSet rhs = lowerAttemptSeq(a, *seq.rhsp, start, livep);
            return newAttemptUnion(a, lhs, rhs);
        }
        default: return {lowerAttemptAndSeq(a, seq, start, livep), -1};
        }
    }
    // The second operand of a concatenation starts on each tick of the delay range after a match
    // of the first one (IEEE 1800-2023 16.9.2)
    AttemptSet lowerAttemptCatSeq(AttemptCtx& a, const SvaAttemptSeq& seq, const AttemptSet& start,
                                  AstVar*& livep) {
        FileLine* const flp = a.c.flp;
        const AttemptSet lhs = seq.lhsp ? lowerAttemptSeq(a, *seq.lhsp, start, livep) : start;
        if (seq.untilEnd) {
            // One register holds the attempts that have matched lhs
            AstVar* const regp = newAttemptRegp(a, a.vecDTypep);
            AstVar* const matchp = newAttemptOrp(a, newAttemptVecp(a, lhs), regp);
            setAttemptRegp(a, regp, newAttemptRefp(a, matchp));
            livep = newAttemptOrp(a, livep, matchp);
            return {matchp, -1};
        }
        AttemptSet rhsStart = seq.minCount ? AttemptSet{} : lhs;
        if (lhs.age >= 0 && seq.minCount != seq.maxCount) {
            // The attempts of the matches of a first operand of fixed length differ by the
            // ticks since, so one vector holds the delay range
            AstVar* const lhsVecp = newAttemptVecp(a, lhs);
            AstVar* const regp = newAttemptRegp(a, a.vecDTypep);
            AstVar* const delayedp = newAttemptTempp(
                a, new AstAnd{flp, newAttemptRefp(a, regp),
                              newAttemptRangep(a, lhs.age + 1, lhs.age + seq.maxCount)});
            AstVar* const pendingp = newAttemptOrp(a, lhsVecp, delayedp);
            setAttemptRegp(a, regp, newAttemptRefp(a, pendingp));
            livep = newAttemptOrp(
                a, livep,
                newAttemptTempp(
                    a, new AstAnd{flp, newAttemptRefp(a, pendingp),
                                  newAttemptRangep(a, lhs.age, lhs.age + seq.maxCount - 1)}));
            rhsStart = newAttemptUnion(
                a, rhsStart,
                {newAttemptTempp(
                     a, new AstAnd{flp, newAttemptRefp(a, delayedp),
                                   newAttemptRangep(a, lhs.age + std::max(seq.minCount, 1),
                                                    lhs.age + seq.maxCount)}),
                 -1});
        } else {
            AttemptSet delayed = lhs;
            for (int k = 1; k <= seq.maxCount; ++k) {
                livep = newAttemptOrp(a, livep, newAttemptVecp(a, delayed));
                delayed = newAttemptDelayp(a, delayed);
                if (k >= seq.minCount) rhsStart = newAttemptUnion(a, rhsStart, delayed);
            }
        }
        if (!rhsStart.varp) return {};
        return lowerAttemptSeq(a, *seq.rhsp, rhsStart, livep);
    }
    // 'and' matches when one operand matches and the other one has matched since the start of
    // the attempt, 'intersect' when both match (IEEE 1800-2023 16.9.5, 16.9.6)
    AstVar* lowerAttemptAndSeq(AttemptCtx& a, const SvaAttemptSeq& seq, const AttemptSet& start,
                               AstVar*& livep) {
        FileLine* const flp = a.c.flp;
        AstVar* lhsLivep = nullptr;
        AstVar* rhsLivep = nullptr;
        AstVar* const lhsp = lowerAttemptSharedSeq(a, *seq.lhsp, start, lhsLivep);
        AstVar* const rhsp = newAttemptVecp(a, lowerAttemptSeq(a, *seq.rhsp, start, rhsLivep));
        const auto newAndp = [&](AstVar* xp, AstVar* yp) {
            return new AstAnd{flp, newAttemptRefp(a, xp), newAttemptRefp(a, yp)};
        };
        if (seq.kind == SvaAttemptSeq::Kind::INTERSECT) {
            livep = newAttemptOrp(a, livep, newAttemptTempp(a, newAndp(lhsLivep, rhsLivep)));
            return newAttemptTempp(a, newAndp(lhsp, rhsp));
        }
        AstVar* const lhsDoneRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const rhsDoneRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const lhsDonep = newAttemptOrp(a, lhsDoneRegp, lhsp);
        AstVar* const rhsDonep = newAttemptOrp(a, rhsDoneRegp, rhsp);
        setAttemptRegp(a, lhsDoneRegp, newAttemptRefp(a, lhsDonep));
        setAttemptRegp(a, rhsDoneRegp, newAttemptRefp(a, rhsDonep));
        // A thread of an operand is live while the other operand can match or has matched
        livep = newAttemptOrp(
            a, livep,
            newAttemptTempp(a, new AstOr{flp, newAndp(lhsLivep, rhsLivep),
                                         new AstOr{flp, newAndp(lhsLivep, rhsDonep),
                                                   newAndp(rhsLivep, lhsDonep)}}));
        return newAttemptTempp(
            a, new AstOr{flp, newAndp(lhsp, rhsDonep), newAndp(rhsp, lhsDoneRegp)});
    }
    // A sequence of variable length succeeds on its first match, and fails on the tick its
    // last thread ends without one (IEEE 1800-2023 16.12.2)
    AttemptEvents lowerAttemptVarSeq(AttemptCtx& a, const SvaAttemptNode& node, int startOffset,
                                     AstVar* startVarp) {
        return lowerAttemptSeqEvents(a, *node.seqp, startOffset, startVarp);
    }
    AttemptEvents lowerAttemptSeqEvents(AttemptCtx& a, const SvaAttemptSeq& seq, int startOffset,
                                        AstVar* startVarp) {
        FileLine* const flp = a.c.flp;
        AttemptEvents events;
        events.nonvacp = newAttemptTempp(a, newAttemptStartp(a, startOffset, startVarp));
        AstVar* livep = nullptr;
        AstVar* const matchp
            = newAttemptVecp(a, lowerAttemptSeq(a, seq, {startVarp, startOffset}, livep));
        // The attempts started and not resolved
        AstVar* pendingp = events.nonvacp;
        AstVar* pendingRegp = nullptr;
        if (livep) {
            pendingRegp = newAttemptRegp(a, a.vecDTypep);
            pendingp = newAttemptOrp(a, pendingp, pendingRegp);
        }
        events.succp = newAttemptTempp(
            a, new AstAnd{flp, newAttemptRefp(a, pendingp), newAttemptRefp(a, matchp)});
        events.failp = newAttemptTempp(
            a, new AstAnd{flp, newAttemptRefp(a, pendingp),
                          new AstNot{flp, new AstOr{flp, newAttemptRefp(a, matchp),
                                                    newAttemptRefp(a, livep)}}});
        if (pendingRegp) {
            setAttemptRegp(a, pendingRegp,
                           new AstAnd{flp,
                                      new AstAnd{flp, newAttemptRefp(a, pendingp),
                                                 new AstNot{flp, newAttemptRefp(a, matchp)}},
                                      newAttemptRefp(a, livep)});
        }
        return events;
    }
    // A sequence fails on its first check that does not hold, else succeeds on its last
    AttemptEvents lowerAttemptSequence(AttemptCtx& a, const SvaAttemptNode& node, int startOffset,
                                       AstVar* startVarp) {
        FileLine* const flp = a.c.flp;
        AttemptEvents events;
        events.nonvacp = newAttemptTempp(a, newAttemptStartp(a, startOffset, startVarp));
        AstNodeExpr* pendingp = newAttemptRefp(a, events.nonvacp);
        AstVar* pendingRegp = nullptr;
        if (node.latency) {
            pendingRegp = newAttemptRegp(a, a.vecDTypep);
            pendingp = new AstOr{flp, pendingp, newAttemptRefp(a, pendingRegp)};
        }
        AstVar* const pendingVarp = newAttemptTempp(a, pendingp);
        AstNodeExpr* failAtp = newAttemptBitp(a, -1);  // Attempt ages whose check does not hold
        for (const auto& checks : node.checks)
            failAtp = newAttemptFailAtp(a, failAtp, startOffset, checks);
        AstNodeExpr* const lastCondp = newAttemptChecksp(
            a, node.checks.rbegin()->second, startOffset + node.checks.rbegin()->first);
        events.failp
            = newAttemptTempp(a, new AstAnd{flp, newAttemptRefp(a, pendingVarp), failAtp});
        events.succp = newAttemptTempp(
            a, new AstAnd{flp,
                          new AstAnd{flp, newAttemptRefp(a, pendingVarp),
                                     newAttemptBitp(a, startOffset + node.latency)},
                          newAttemptAllp(a, lastCondp)});
        if (pendingRegp) {
            AstNodeExpr* const resolvedp
                = new AstOr{flp, newAttemptRefp(a, events.failp), newAttemptRefp(a, events.succp)};
            setAttemptRegp(
                a, pendingRegp,
                new AstAnd{flp, newAttemptRefp(a, pendingVarp), new AstNot{flp, resolvedp}});
        }
        return events;
    }
    // With an antecedent of fixed checks, vacuous on the tick the antecedent fails, else its
    // consequent from the tick the antecedent matches on (IEEE 1800-2023 16.12.7, 16.12.9)
    AttemptEvents lowerAttemptSeqImplication(AttemptCtx& a, const SvaAttemptNode& node,
                                             int startOffset, AstVar* startVarp) {
        FileLine* const flp = a.c.flp;
        SvaAttemptNode antNode;
        antNode.checks = node.antChecks;
        antNode.latency = node.antLen;
        const AttemptEvents ant
            = node.antSeqp ? lowerAttemptSeqEvents(a, *node.antSeqp, startOffset, startVarp)
                           : lowerAttemptSequence(a, antNode, startOffset, startVarp);
        // The match of the antecedent is of the attempt of one age
        AstNodeExpr* consStartp = new AstRedOr{flp, newAttemptRefp(a, ant.succp)};
        if (node.delay) {
            AstVar* const regp = newAttemptRegp(a, m_modp->findBitDType());
            setAttemptRegp(a, regp, consStartp);
            consStartp = new AstVarRef{flp, regp, VAccess::READ};
            if (&node == a.eosNodep) a.eosRegp = a.regps.at(regp);
        }
        AttemptEvents events
            = lowerAttempt(a, *node.lhsp, startOffset + node.antLen + node.delay, consStartp);
        // Nonvacuous with a match of its antecedent if its consequent is (16.14.8 h-k)
        if (alwaysNonvacuous(*node.lhsp)) events.nonvacp = ant.succp;
        // A followed-by fails without a match of its antecedent, vacuously (16.14.8 j, k)
        if (node.followedBy) {
            events.failVacp = newAttemptOrp(a, events.failVacp, ant.failp);
        } else {
            events.succVacp = newAttemptOrp(a, events.succVacp, ant.failp);
        }
        return events;
    }
    // Vacuous without its antecedent, else its consequent (IEEE 1800-2023 16.12.7, 16.12.9)
    AttemptEvents lowerAttemptImplication(AttemptCtx& a, const SvaAttemptNode& node,
                                          int startOffset, AstVar* startVarp) {
        if (!node.antChecks.empty() || node.antSeqp) {
            return lowerAttemptSeqImplication(a, node, startOffset, startVarp);
        }
        FileLine* const flp = a.c.flp;
        const auto startRefp = [&]() { return new AstVarRef{flp, startVarp, VAccess::READ}; };
        AstVar* const antVarp = newAttemptTempp(
            a, newAttemptCondAtp(a, node.condp->cloneTreePure(false), startOffset));
        AstNodeExpr* consStartp
            = new AstLogAnd{flp, startRefp(), new AstVarRef{flp, antVarp, VAccess::READ}};
        if (node.delay) {
            AstVar* const regp = newAttemptRegp(a, m_modp->findBitDType());
            setAttemptRegp(a, regp, consStartp);
            consStartp = new AstVarRef{flp, regp, VAccess::READ};
            if (&node == a.eosNodep) a.eosRegp = a.regps.at(regp);
        }
        AttemptEvents events = lowerAttempt(a, *node.lhsp, startOffset + node.delay, consStartp);
        // Nonvacuous with its antecedent if its consequent is (16.14.8 h-k)
        if (alwaysNonvacuous(*node.lhsp)) {
            events.nonvacp = newAttemptTempp(
                a, new AstAnd{flp, newAttemptBitp(a, startOffset),
                              newAttemptAllp(
                                  a, new AstLogAnd{flp, startRefp(),
                                                   new AstVarRef{flp, antVarp, VAccess::READ}})});
        }
        AstVar* const noAntp = newAttemptTempp(
            a,
            new AstAnd{flp, newAttemptBitp(a, startOffset),
                       newAttemptAllp(
                           a, new AstLogAnd{flp, startRefp(),
                                            new AstLogNot{flp, new AstVarRef{flp, antVarp,
                                                                             VAccess::READ}}})});
        // A followed-by fails without its antecedent, vacuously (16.14.8 j, k)
        if (node.followedBy) {
            events.failVacp = newAttemptOrp(a, events.failVacp, noAntp);
        } else {
            events.succVacp = newAttemptOrp(a, events.succVacp, noAntp);
        }
        return events;
    }
    // 'and' fails on the first failure and succeeds on the second success of its operands, 'or'
    // the other way round (IEEE 1800-2023 16.12.4, 16.12.5). Its attempt is nonvacuous if an
    // operand known so far is (16.14.8 e, f).
    AttemptEvents lowerAttemptAndOr(AttemptCtx& a, const SvaAttemptNode& node, int startOffset,
                                    AstVar* startVarp) {
        using Kind = SvaAttemptNode::Kind;
        FileLine* const flp = a.c.flp;
        const auto startRefp = [&]() { return new AstVarRef{flp, startVarp, VAccess::READ}; };
        AttemptEvents events;
        const bool isAnd = node.kind == Kind::AND;
        const AttemptEvents lhs = lowerAttempt(a, *node.lhsp, startOffset, startRefp());
        const AttemptEvents rhs = lowerAttempt(a, *node.rhsp, startOffset, startRefp());
        // The outcome deciding on the first operand to resolve with it, and the other one
        AstVar* const lhsFirstp = isAnd ? newAttemptOrp(a, lhs.failVacp, lhs.failp)
                                        : newAttemptOrp(a, lhs.succVacp, lhs.succp);
        AstVar* const rhsFirstp = isAnd ? newAttemptOrp(a, rhs.failVacp, rhs.failp)
                                        : newAttemptOrp(a, rhs.succVacp, rhs.succp);
        AstVar* const lhsSecondp = isAnd ? newAttemptOrp(a, lhs.succVacp, lhs.succp)
                                         : newAttemptOrp(a, lhs.failVacp, lhs.failp);
        AstVar* const rhsSecondp = isAnd ? newAttemptOrp(a, rhs.succVacp, rhs.succp)
                                         : newAttemptOrp(a, rhs.failVacp, rhs.failp);
        events.nonvacp = newAttemptOrp(a, lhs.nonvacp, rhs.nonvacp);
        // Registers: resolved attempts, operands resolved with the second outcome, and
        // attempts known to be nonvacuous
        AstVar* const resolvedRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const lhsSecondRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const rhsSecondRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const nonvacRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const lhsSecondSoFarp = newAttemptTempp(
            a, new AstOr{flp, newAttemptRefp(a, lhsSecondRegp), newAttemptRefp(a, lhsSecondp)});
        AstVar* const rhsSecondSoFarp = newAttemptTempp(
            a, new AstOr{flp, newAttemptRefp(a, rhsSecondRegp), newAttemptRefp(a, rhsSecondp)});
        AstVar* const nonvacSoFarp = newAttemptTempp(
            a, new AstOr{flp, newAttemptRefp(a, nonvacRegp), newAttemptRefp(a, events.nonvacp)});
        AstVar* const unresolvedp
            = newAttemptTempp(a, new AstNot{flp, newAttemptRefp(a, resolvedRegp)});
        AstVar* const firstNowp
            = newAttemptTempp(a, new AstAnd{flp, newAttemptRefp(a, unresolvedp),
                                            new AstOr{flp, newAttemptRefp(a, lhsFirstp),
                                                      newAttemptRefp(a, rhsFirstp)}});
        AstNodeExpr* const secondBothp = new AstOr{
            flp,
            new AstAnd{flp, newAttemptRefp(a, lhsSecondp), newAttemptRefp(a, rhsSecondSoFarp)},
            new AstAnd{flp, newAttemptRefp(a, rhsSecondp), newAttemptRefp(a, lhsSecondSoFarp)}};
        AstVar* const secondNowp = newAttemptTempp(
            a, new AstAnd{flp, secondBothp,
                          new AstAnd{flp, newAttemptRefp(a, unresolvedp),
                                     new AstNot{flp, newAttemptRefp(a, firstNowp)}}});
        AstVar* const firstNonvacp = newAttemptMaskedp(a, firstNowp, nonvacSoFarp);
        AstVar* const firstVacp
            = newAttemptTempp(a, new AstAnd{flp, newAttemptRefp(a, firstNowp),
                                            new AstNot{flp, newAttemptRefp(a, nonvacSoFarp)}});
        AstVar* const secondNonvacp = newAttemptMaskedp(a, secondNowp, nonvacSoFarp);
        AstVar* const secondVacp
            = newAttemptTempp(a, new AstAnd{flp, newAttemptRefp(a, secondNowp),
                                            new AstNot{flp, newAttemptRefp(a, nonvacSoFarp)}});
        if (isAnd) {
            events = {secondVacp, secondNonvacp, firstVacp, firstNonvacp, events.nonvacp};
        } else {
            events = {firstVacp, firstNonvacp, secondVacp, secondNonvacp, events.nonvacp};
        }
        setAttemptRegp(a, resolvedRegp,
                       new AstOr{flp, newAttemptRefp(a, resolvedRegp),
                                 new AstOr{flp, newAttemptRefp(a, firstNowp),
                                           newAttemptRefp(a, secondNowp)}});
        setAttemptRegp(a, lhsSecondRegp, newAttemptRefp(a, lhsSecondSoFarp));
        setAttemptRegp(a, rhsSecondRegp, newAttemptRefp(a, rhsSecondSoFarp));
        setAttemptRegp(a, nonvacRegp, newAttemptRefp(a, nonvacSoFarp));
        return events;
    }
    // The condition holding on a tick of an attempt in flight resolves it, vacuously, before
    // its operand (IEEE 1800-2023 16.12.14, 16.14.8 ab-ae)
    AttemptEvents lowerAttemptAbort(AttemptCtx& a, const SvaAttemptNode& node, int startOffset,
                                    AstVar* startVarp) {
        using Kind = SvaAttemptNode::Kind;
        FileLine* const flp = a.c.flp;
        AttemptEvents events;
        const AttemptEvents opEvents = lowerAttempt(a, *node.lhsp, startOffset,
                                                    new AstVarRef{flp, startVarp, VAccess::READ});
        AstVar* const startedRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const resolvedRegp = newAttemptRegp(a, a.vecDTypep);
        AstVar* const startedp
            = newAttemptTempp(a, new AstOr{flp, newAttemptRefp(a, startedRegp),
                                           newAttemptStartp(a, startOffset, startVarp)});
        AstVar* const abortedp = newAttemptTempp(
            a, new AstAnd{flp,
                          new AstAnd{flp, newAttemptRefp(a, startedp),
                                     new AstNot{flp, newAttemptRefp(a, resolvedRegp)}},
                          newAttemptAllCondp(a, node.condp->cloneTreePure(false))});
        AstVar* const livep
            = newAttemptTempp(a, new AstNot{flp, new AstOr{flp, newAttemptRefp(a, resolvedRegp),
                                                           newAttemptRefp(a, abortedp)}});
        events.succVacp = newAttemptMaskedp(a, opEvents.succVacp, livep);
        events.succp = newAttemptMaskedp(a, opEvents.succp, livep);
        events.failVacp = newAttemptMaskedp(a, opEvents.failVacp, livep);
        events.failp = newAttemptMaskedp(a, opEvents.failp, livep);
        AstVar* const resolvedNowp
            = newAttemptOrp(a, newAttemptOrp(a, events.succVacp, events.succp),
                            newAttemptOrp(a, events.failVacp, events.failp));
        // Nonvacuous when its operand resolves so without the condition (16.14.8 ab-ae)
        events.nonvacp = newAttemptOrp(a, events.succp, events.failp);
        if (node.kind == Kind::ACCEPT) {
            events.succVacp = newAttemptOrp(a, events.succVacp, abortedp);
        } else {
            events.failVacp = newAttemptOrp(a, events.failVacp, abortedp);
        }
        setAttemptRegp(a, startedRegp, newAttemptRefp(a, startedp));
        setAttemptRegp(a, resolvedRegp,
                       new AstOr{flp, newAttemptRefp(a, resolvedRegp),
                                 new AstOr{flp, newAttemptRefp(a, abortedp),
                                           newAttemptRefp(a, resolvedNowp)}});
        return events;
    }
    // The outcomes on this tick of the attempts of node, which starts startOffset ticks after
    // the attempt start, of the attempt started startOffset ticks ago if startp holds
    AttemptEvents lowerAttempt(AttemptCtx& a, const SvaAttemptNode& node, int startOffset,
                               AstNodeExpr* startp) {
        using Kind = SvaAttemptNode::Kind;
        AstVar* startVarp;
        if (const AstVarRef* const refp = VN_CAST(startp, VarRef)) {
            startVarp = refp->varp();
            VL_DO_DANGLING(startp->deleteTree(), startp);
        } else {
            startVarp = newAttemptTempp(a, startp);
        }
        switch (node.kind) {
        case Kind::SEQUENCE:
            return node.seqp ? lowerAttemptVarSeq(a, node, startOffset, startVarp)
                             : lowerAttemptSequence(a, node, startOffset, startVarp);
        case Kind::IMPLICATION: return lowerAttemptImplication(a, node, startOffset, startVarp);
        case Kind::NOT: {
            // Swaps success and failure, keeping the vacuity (IEEE 1800-2023 16.12.3, 16.14.8 d)
            AttemptEvents events = lowerAttempt(a, *node.lhsp, startOffset,
                                                new AstVarRef{a.c.flp, startVarp, VAccess::READ});
            std::swap(events.succVacp, events.failVacp);
            std::swap(events.succp, events.failp);
            return events;
        }
        case Kind::AND:
        case Kind::OR: return lowerAttemptAndOr(a, node, startOffset, startVarp);
        default: return lowerAttemptAbort(a, node, startOffset, startVarp);
        }
    }

    // Add the threads of a terminal Link that reach their final check this tick
    static void addTerminalCount(LowerCtx& c, AstNodeExpr*& totalCountp, const SvaTransEdge& tedge,
                                 AstNodeExpr* const countp) {
        // Threads another check of the vertex rejects are counted by that check instead.
        UASSERT_OBJ(!tedge.m_condp, tedge.fromVtxp(),
                    "Conditional terminal Link only comes from a mid-window source");
        AstNodeExpr* enablep = newRequiredStepsHoldp(c, tedge.fromVtxp());
        if (AstNodeExpr* const rejectCondp = newThroughoutRejectCondp(c, tedge.fromVtxp())) {
            AstNodeExpr* const notRejectp = new AstLogNot{c.flp, rejectCondp};
            enablep = enablep ? new AstLogAnd{c.flp, enablep, notRejectp} : notRejectp;
        }
        totalCountp = addCountp(c.flp, totalCountp, countp, enablep);
    }

    // Phase 3/3a/3b: Compute terminal match/reject signals, required-step reject,
    // throughout-drop reject; clean up intermediate state signals.
    // Phase 3: terminalActive and rejectBase from Links to matchVertex.
    // Builder only adds Links (non-clocked) to matchVertex via addLink in
    // wireMatchAndMidSources. For cover sequence, also count each end-of-match
    // so the action can be replayed without unrolling endpoints.
    void computeTerminalMatchAndReject(LowerCtx& c, SignalSet& sigs, const bool needMatchCount,
                                       AstNodeExpr** const terminalCountpp) {
        // If terminalCountpp is set, also count the threads whose final check decides this tick.
        for (const SvaTransEdge* const tedgep : c.graph.allEdges()) {
            if (tedgep->toVtxp() != c.graph.m_matchVertexp) continue;
            SvaStateVertex* const fromVtxp = tedgep->fromVtxp();
            UASSERT_OBJ(fromVtxp->datap()->stateSigp, fromVtxp,
                        "Terminal-link source missing stateSig");

            AstNodeExpr* srcSigp = fromVtxp->datap()->stateSigp->cloneTreePure(false);
            srcSigp = andCond(c.flp, srcSigp, tedgep->m_condp);
            if (needMatchCount) {
                UASSERT_OBJ(fromVtxp->datap()->stateCountSigp, fromVtxp,
                            "Terminal-link source missing stateCountSig");
                AstNodeExpr* contributionp
                    = fromVtxp->datap()->stateCountSigp->cloneTreePure(false);
                AstNodeExpr* contributionOverflowp
                    = fromVtxp->datap()->stateCountOverflowSigp
                          ? fromVtxp->datap()->stateCountOverflowSigp->cloneTreePure(false)
                          : nullptr;
                if (tedgep->m_condp) {
                    contributionp = gateCheckedCountp(c.flp, contributionp, contributionOverflowp,
                                                      tedgep->m_condp->cloneTreePure(false));
                }
                sigs.matchCountp
                    = addCheckedCountp(c.flp, sigs.matchCountp, contributionp,
                                       sigs.matchCountOverflowp, contributionOverflowp);
            }

            if (fromVtxp->m_delayRingSize && !fromVtxp->m_isFixedDelayRing) {
                sigs.terminalActivep
                    = orExprs(c.flp, sigs.terminalActivep, srcSigp->cloneTreePure(false));
                // reject |= (wrapped || idx == size - 1) && head && final_condition;
                // Only a range creates such a ring, and a range has several threads
                UASSERT_OBJ(!c.exactCounts, fromVtxp, "Range ring with exact counts");
                AstNodeExpr* expireContribp = delayRingOutputCount(c, fromVtxp);
                if (terminalCountpp) {
                    addTerminalCount(c, *terminalCountpp, *tedgep,
                                     expireContribp->cloneTreePure(false));
                }
                expireContribp = andCond(c.flp, expireContribp, tedgep->m_condp);
                sigs.rejectBasep = orExprs(c.flp, sigs.rejectBasep, expireContribp);
                VL_DO_DANGLING(srcSigp->deleteTree(), srcSigp);
            } else if (fromVtxp->m_isUnbounded || fromVtxp->m_isAndCombiner) {
                sigs.terminalActivep = orExprs(c.flp, sigs.terminalActivep, srcSigp);
            } else {
                if (terminalCountpp) {
                    // With exact counts, each thread of the source
                    AstNodeExpr* const countp
                        = c.exactCounts ? fromVtxp->datap()->stateCountSigp->cloneTreePure(false)
                                        : new AstExtend{c.flp, srcSigp->cloneTreePure(false),
                                                        m_u32DTypep->width()};
                    addTerminalCount(c, *terminalCountpp, *tedgep, countp);
                }
                sigs.terminalActivep
                    = orExprs(c.flp, sigs.terminalActivep, srcSigp->cloneTreePure(false));
                sigs.rejectBasep = orExprs(c.flp, sigs.rejectBasep, srcSigp);
            }
        }
        // wireMatchAndMidSources always adds a Link from result.termVertexp
        // to m_matchVertexp, so the loop above always sets terminalActivep.
        UASSERT_OBJ(sigs.terminalActivep, c.graph.m_matchVertexp,
                    "No terminal edge to match vertex");
    }

    AstNodeExpr* newThroughoutThreadFailCountp(LowerCtx& c, AstVar* const delayRingLiveCountVarp,
                                               AstNodeExpr* const stateExprp,
                                               AstNodeExpr* const enablep) {
        AstNodeExpr* const activeThreadCountp
            = delayRingLiveCountVarp
                  ? regRead(c, delayRingLiveCountVarp)
                  : new AstExtend{c.flp, stateExprp->cloneTreePure(false), m_u32DTypep->width()};
        return addCountp(c.flp, nullptr, activeThreadCountp, enablep);
    }

    // Condition under which a rejectOnFail Link keeps its source threads
    static AstNodeExpr* newRequiredStepCondp(LowerCtx& c, const SvaTransEdge& tedge) {
        if (!tedge.m_condVtxp) return tedge.m_condp->cloneTreePure(false);
        UASSERT_OBJ(tedge.m_condVtxp->datap()->stateSigp, tedge.m_condVtxp,
                    "rejectOnFail condVtxp missing stateSig");
        AstNodeExpr* const condp = tedge.m_condVtxp->datap()->stateSigp->cloneTreePure(false);
        if (!tedge.m_condp) return condp;
        return new AstLogOr{c.flp, condp, tedge.m_condp->cloneTreePure(false)};
    }
    // Condition under which every rejectOnFail Link leaving a vertex keeps its threads
    static AstNodeExpr* newRequiredStepsHoldp(LowerCtx& c, const SvaStateVertex* const vtxp) {
        // Or nullptr if there is none.
        // A thread such a Link rejects is counted by that Link, so the other checks of the vertex
        // count only the threads kept here.
        AstNodeExpr* holdp = nullptr;
        for (const V3GraphEdge& edger : vtxp->outEdges()) {
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            if (!tedger.m_rejectOnFail) continue;
            AstNodeExpr* const condp = newRequiredStepCondp(c, tedger);
            holdp = holdp ? new AstLogAnd{c.flp, holdp, condp} : condp;
        }
        return holdp;
    }
    // Index of the first guard of vtxp whose drop rejects its threads. An antecedent's throughout
    // guard only ends its match attempt, so does not reject, and an active vertex cannot have
    // dropped a guard its state implies.
    static size_t firstRejectingGuardIdx(const SvaStateVertex* const vtxp) {
        if (vtxp->m_isAntecedent) return vtxp->m_guardps.size();
        return commonGuardsNum(vtxp->m_guardps, vtxp->datap()->impliedGuardps);
    }
    // Condition rejecting a vertex's threads on a throughout drop or abort, or nullptr
    static AstNodeExpr* newThroughoutRejectCondp(LowerCtx& c, const SvaStateVertex* const vtxp) {
        AstNodeExpr* guardp
            = sampledConjunction(c.flp, vtxp->m_guardps, firstRejectingGuardIdx(vtxp));
        if (!guardp && !vtxp->m_abortRejectp) return nullptr;
        if (vtxp->m_abortRejectp) {
            AstNodeExpr* const notAbortp
                = new AstLogNot{c.flp, sampled(vtxp->m_abortRejectp->cloneTreePure(false))};
            guardp = guardp ? static_cast<AstNodeExpr*>(new AstLogAnd{c.flp, guardp, notAbortp})
                            : notAbortp;
        }
        AstNodeExpr* rejectCondp = new AstLogNot{c.flp, guardp};
        if (vtxp->m_abortClearp) {
            // Any abort clears the ring. Accept aborts suppress a simultaneous guard failure;
            // reject aborts are restored below so they still force rejection.
            AstNodeExpr* const notAbortClearp
                = new AstLogNot{c.flp, sampled(vtxp->m_abortClearp->cloneTreePure(false))};
            rejectCondp = new AstLogAnd{c.flp, rejectCondp, notAbortClearp};
            if (vtxp->m_abortRejectp) {
                rejectCondp = new AstLogOr{c.flp, rejectCondp,
                                           sampled(vtxp->m_abortRejectp->cloneTreePure(false))};
            }
        }
        return rejectCondp;
    }

    // Phase 3b: Throughout-drop and ring-wide abort rejection.
    void computeThroughoutReject(LowerCtx& c, SignalSet& sigs, const bool needThreadFailCount,
                                 const std::vector<int>& offsets,
                                 std::map<int, AstNodeExpr*>& failps) {
        std::vector<AstNodeExpr*> rejectps;  // Terms of throughoutRejectp
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (vtxp->m_isAndCombiner) continue;
            const size_t firstGuardIdx = firstRejectingGuardIdx(vtxp);
            if (!vtxp->m_isAntecedent) m_statImpliedGuards += firstGuardIdx;
            if (firstGuardIdx == vtxp->m_guardps.size() && !vtxp->m_abortRejectp) continue;
            AstNodeExpr* stateExprp = nullptr;
            if (vtxp->datap()->stateVarp) {
                stateExprp = regRead(c, vtxp->datap()->stateVarp);
            } else if (vtxp->datap()->delayRingVarp && vtxp->m_isFixedDelayRing) {
                stateExprp = delayRingHasLiveThreadsp(c, vtxp->datap()->delayRingLiveCountVarp);
            } else {
                UASSERT_OBJ(vtxp->datap()->stateSigp, vtxp,
                            "Throughout-conds vertex missing state representation");
                stateExprp = vtxp->datap()->stateSigp->cloneTreePure(false);
            }
            AstNodeExpr* const rejectCondp = newThroughoutRejectCondp(c, vtxp);
            if (needThreadFailCount && !vtxp->datap()->delayRingLiveCountVarp) {
                AstNodeExpr*& keyFailp = failps[failKey(offsets, vtxp)];
                keyFailp = orExprs(c.flp, keyFailp,
                                   new AstLogAnd{c.flp, stateExprp->cloneTreePure(false),
                                                 rejectCondp->cloneTreePure(false)});
            } else if (needThreadFailCount) {
                AstVar* const liveCountVarp = vtxp->datap()->delayRingLiveCountVarp;
                AstNodeExpr* countp = regRead(c, liveCountVarp);
                // A thread a rejectOnFail Link rejects, one leaving the ring at its head, is
                // counted by that Link, so the guard counts the other threads of the ring then
                if (AstNodeExpr* const holdp = newRequiredStepsHoldp(c, vtxp)) {
                    countp = new AstCond{
                        c.flp, holdp, countp,
                        new AstSub{c.flp, regRead(c, liveCountVarp),
                                   vtxp->datap()->stateCountSigp->cloneTreePure(false)}};
                }
                AstNodeExpr* const contributionp
                    = addCountp(c.flp, nullptr, countp, rejectCondp->cloneTreePure(false));
                sigs.threadFailCountp = addCountp(c.flp, sigs.threadFailCountp, contributionp);
                if (vtxp->m_abortRejectp && vtxp->m_delayRingAdvanceCondp) {
                    // An advancing ring thread also occupies its same-tick match vertex in the
                    // unrolled NFA, so abort rejection must replay both fail actions.
                    AstNodeExpr* const abortAndAdvancep
                        = new AstLogAnd{c.flp, sampledClone(vtxp->m_abortRejectp),
                                        sampledClone(vtxp->m_delayRingAdvanceCondp)};
                    AstNodeExpr* const matchContributionp = newThroughoutThreadFailCountp(
                        c, vtxp->datap()->delayRingLiveCountVarp, stateExprp, abortAndAdvancep);
                    sigs.threadFailCountp
                        = addCountp(c.flp, sigs.threadFailCountp, matchContributionp);
                }
            }
            rejectps.push_back(new AstLogAnd{c.flp, stateExprp, rejectCondp});
        }
        sigs.throughoutRejectp = newOrTree(c.flp, rejectps.cbegin(), rejectps.cend());
    }

    // Fail count with a top-level synchronous abort (IEEE 1800-2023 16.12.14). Each thread
    // live at the start of the tick, in a state register, a delay ring, or the attempt
    // starting now, is one evaluation attempt, which the abort fails or passes.
    AstNodeExpr* newExactAbortFailCountp(LowerCtx& c, AstNodeExpr* const otherFailCountp) {
        AstNodeExpr* const firep = sampled(c.exactAbortp->condp()->cloneTreePure(false));
        if (c.exactAbortp->kind().isAccept()) {
            return new AstCond{c.flp, firep, newTypedConstp(c.flp, m_u32DTypep, 0),
                               otherFailCountp};
        }
        // Each thread is counted where it starts the tick: zero-delay links only move it
        AstNodeExpr* liveCountp = nullptr;
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (vtxp == c.graph.m_startVertexp || vtxp->datap()->stateVarp) {
                liveCountp = addCountp(c.flp, liveCountp,
                                       vtxp->datap()->stateCountSigp->cloneTreePure(false));
            } else if (vtxp->datap()->delayRingLiveCountVarp) {
                liveCountp = addCountp(c.flp, liveCountp,
                                       regRead(c, vtxp->datap()->delayRingLiveCountVarp));
            }
        }
        if (c.disableExprp) {
            liveCountp = addCountp(c.flp, nullptr, liveCountp,
                                   new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
        }
        return new AstCond{c.flp, firep, liveCountp, otherFailCountp};
    }

    // Clock ticks from the attempt start to each vertex by color, or negative if not fixed
    static std::vector<int> vertexOffsets(const SvaGraph& graph) {
        // A thread in a vertex of a fixed offset started that many ticks ago, so the threads of
        // all vertices with one offset belong to one attempt.
        constexpr int UNSET = -2;  // Not reached from the start vertex (yet)
        constexpr int VARIABLE = -1;  // Reached at different offsets
        std::vector<int> offsets(graph.m_graph.vertices().size(), UNSET);
        offsets[graph.m_startVertexp->color()] = 0;
        std::vector<const SvaStateVertex*> work{graph.m_startVertexp};
        // An AND combiner has no in-edges, so the walk cannot tell its offset
        for (const V3GraphVertex& vtxr : graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (!vtxp->m_isAndCombiner) continue;
            offsets[vtxp->color()] = VARIABLE;
            work.push_back(vtxp);
        }
        while (!work.empty()) {
            const SvaStateVertex* const fromp = work.back();
            work.pop_back();
            const int fromOffset = offsets[fromp->color()];
            for (const V3GraphEdge& edger : fromp->outEdges()) {
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                const SvaStateVertex* const top = tedger.toVtxp();
                int toOffset = VARIABLE;
                if (fromOffset >= 0 && !top->m_delayRingSize) {
                    toOffset = fromOffset + tedger.m_consumesCycle;
                } else if (fromOffset >= 0 && top->m_isFixedDelayRing
                           && !top->m_delayRingAdvanceCondp) {
                    toOffset = fromOffset + static_cast<int>(top->m_delayRingSize);
                }
                int& offset = offsets[top->color()];
                if (offset == VARIABLE || offset == toOffset) continue;
                offset = offset == UNSET ? toOffset : VARIABLE;
                work.push_back(top);
            }
        }
        return offsets;
    }
    // Whether the antecedent of the implication of the property ends without a match on this
    // tick in an attempt, which then succeeds vacuously (IEEE 1800-2023 16.12.7): a thread of
    // the antecedent, or an attempt starting, that no transition continues, or the threads of
    // a fixed delay ring cleared. Nullptr if the antecedent has a vertex of another kind.
    AstNodeExpr* newAntecedentEndCountp(LowerCtx& c) {
        // The threads of one fixed offset belong to one attempt (see vertexOffsets), which ends
        // when none of them continues
        const std::vector<int> offsets = vertexOffsets(c.graph);
        std::map<int, AstNodeExpr*> endps;  // By offset
        AstNodeExpr* countp = nullptr;
        const auto fail = [&]() {
            for (const auto& it : endps) VL_DO_DANGLING(it.second->deleteTree(), it.second);
            if (countp) VL_DO_DANGLING(countp->deleteTree(), countp);
            return nullptr;
        };
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (!vtxp->m_isAntecedent && vtxp != c.graph.m_startVertexp) continue;
            // A ring not advancing on a tick keeps the thread at its output
            if (vtxp->m_isAndCombiner || !vtxp->m_guardps.empty() || vtxp->m_abortClearp
                || vtxp->m_abortRejectp || (vtxp->m_delayRingSize && !vtxp->m_isFixedDelayRing)
                || vtxp->m_delayRingAdvanceCondp) {
                return fail();
            }
            const int offset = offsets[vtxp->color()];
            if (offset < 0) return fail();
            // The threads of the ring, each of an attempt, end when it clears, the one at its
            // output among them
            AstNodeExpr* clearp = nullptr;
            if (vtxp->m_delayRingSize && vtxp->m_delayRingClearCondp) {
                clearp = sampled(vtxp->m_delayRingClearCondp->cloneTreePure(false));
                countp
                    = addCountp(c.flp, countp, regRead(c, vtxp->datap()->delayRingLiveCountVarp),
                                clearp->cloneTreePure(false));
            }
            AstNodeExpr* continuesp = nullptr;
            bool alwaysContinues = false;
            for (const V3GraphEdge& edger : vtxp->outEdges()) {
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                // Only a required step of the property rejects on another state
                UASSERT_OBJ(!tedger.m_condVtxp, vtxp, "Antecedent state rejecting on a state");
                if (!tedger.m_condp) {
                    alwaysContinues = true;
                    break;
                }
                continuesp = orExprs(c.flp, continuesp, tedger.m_condp->cloneTreePure(false));
            }
            if (clearp) continuesp = orExprs(c.flp, continuesp, clearp);
            if (alwaysContinues) {
                if (continuesp) VL_DO_DANGLING(continuesp->deleteTree(), continuesp);
                continue;
            }
            AstNodeExpr* const statep = vtxp->datap()->stateSigp->cloneTreePure(false);
            AstNodeExpr*& endp = endps[offset];
            endp = orExprs(c.flp, endp,
                           continuesp
                               ? new AstLogAnd{c.flp, statep, new AstLogNot{c.flp, continuesp}}
                               : statep);
        }
        for (const auto& it : endps) {
            countp
                = addCountp(c.flp, countp, new AstExtend{c.flp, it.second, m_u32DTypep->width()});
        }
        if (!countp) return nullptr;
        if (c.disableExprp) {
            countp = addCountp(c.flp, nullptr, countp,
                               new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
        }
        return countp;
    }

    // The passes of the attempts of an assertion on this tick, if its threads tell attempts
    // apart: of those completing, and of those succeeding vacuously
    void setAttemptPassCounts(LowerCtx& c, SignalSet& sigs) {
        AstNodeExpr* vacuousp = nullptr;
        if (c.vacuousTriggerp) {
            // An attempt starting this tick, while the assertion is on
            vacuousp = new AstExtend{
                c.flp,
                new AstLogAnd{
                    c.flp,
                    newStartOnp(c.controlVarp, c.flp, c.assertType, c.directiveType,
                                /*attempts=*/false),
                    new AstLogNot{c.flp, sampled(c.vacuousTriggerp->cloneTreePure(false))}},
                m_u32DTypep->width()};
            if (c.disableExprp) {
                vacuousp = addCountp(c.flp, nullptr, vacuousp,
                                     new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
            }
        } else if (c.trackAntecedentEnd) {
            if (!sigs.antecedentEndCountp) return;
            vacuousp = sigs.antecedentEndCountp->cloneTreePure(false);
        }
        AstNodeExpr* nonvacuousp = newAttemptMatchCountp(c);
        if (!nonvacuousp) {
            if (vacuousp) VL_DO_DANGLING(vacuousp->deleteTree(), vacuousp);
            return;
        }
        if (c.matchCondp) {
            nonvacuousp = addCountp(c.flp, nullptr, nonvacuousp,
                                    sampled(c.matchCondp->cloneTreePure(false)));
        }
        if (c.disableExprp) {
            nonvacuousp = addCountp(c.flp, nullptr, nonvacuousp,
                                    new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
        }
        sigs.attemptNonvacuousPassCountp = nonvacuousp;
        sigs.attemptPassCountp = addCountp(c.flp, vacuousp, nonvacuousp->cloneTreePure(false));
    }

    // Key of the rejections of a vertex's threads, counted once per tick, see computeSignals
    static int failKey(const std::vector<int>& offsets, const SvaStateVertex* vtxp) {
        const int offset = offsets[vtxp->color()];
        return offset >= 0 ? offset : -1 - vtxp->color();
    }

    // Number of attempts completing this tick, or nullptr if threads cannot tell
    // The vertex merging the first tick of `##[M:$] b` with its wait ring, if it is a final
    // step of the property, ending each attempt waiting in the ring on the match of b, the
    // final condition: the ring then holds one thread of each attempt waiting (see
    // countedWaitRingp)
    static const SvaStateVertex* waitMergep(const SvaGraph& graph, const SvaStateVertex* ringp,
                                            const AstNodeExpr* matchCondp) {
        if (!ringp->m_unboundedWaitCondp || !matchCondp
            || !ringp->m_unboundedWaitCondp->sameTree(matchCondp)) {
            return nullptr;
        }
        const SvaStateVertex* mergep = nullptr;
        for (const V3GraphEdge& edger : ringp->outEdges()) {
            const SvaStateVertex* const top = static_cast<const SvaStateVertex*>(edger.top());
            if (top == ringp) continue;
            if (mergep) return nullptr;
            mergep = top;
        }
        if (!mergep || mergep->m_delayRingSize || mergep->datap()->stateVarp) return nullptr;
        for (const V3GraphEdge& edger : mergep->outEdges()) {
            const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
            if (tedger.toVtxp() != graph.m_matchVertexp || tedger.m_condp) return nullptr;
        }
        return mergep;
    }
    // The wait ring a terminal vertex merges, if counted, see waitMergep
    static const SvaStateVertex* countedWaitRingp(const SvaStateVertex* mergep) {
        for (const V3GraphEdge& edger : mergep->inEdges()) {
            const SvaStateVertex* const fromp = static_cast<const SvaStateVertex*>(edger.fromp());
            if (fromp->m_unboundedWaitCondp && fromp->datap()->delayRingCounts) return fromp;
        }
        return nullptr;
    }

    AstNodeExpr* newAttemptMatchCountp(LowerCtx& c) {
        // With exact counts, each thread completing is an attempt
        if (c.exactCounts) {
            AstNodeExpr* countp = nullptr;
            for (const SvaTransEdge* const tedgep : c.graph.allEdges()) {
                if (tedgep->toVtxp() != c.graph.m_matchVertexp) continue;
                // Only a range, which has several threads, links to the match conditionally
                UASSERT_OBJ(!tedgep->m_condp, tedgep->fromVtxp(), "Conditional exact match");
                countp
                    = addCountp(c.flp, countp,
                                tedgep->fromVtxp()->datap()->stateCountSigp->cloneTreePure(false));
            }
            return countp;
        }
        // On a tick, all threads of one offset from the attempt start belong to one attempt.
        // So when all terminal vertices have one fixed offset, their threads are one attempt.
        // A range ring fed from that offset holds attempts at larger offsets, one per slot.
        // The final condition clearing the ring also clears its incoming attempts, so its
        // attempts complete together, and no attempt completes twice.
        const std::vector<int> offsets = vertexOffsets(c.graph);
        std::set<int> attemptOffsets;
        const SvaStateVertex* ringp = nullptr;
        AstNodeExpr* waitCountp = nullptr;
        std::vector<const SvaTransEdge*> fixedEdgeps;
        for (const SvaTransEdge* const tedgep : c.graph.allEdges()) {
            if (tedgep->toVtxp() != c.graph.m_matchVertexp) continue;
            const SvaStateVertex* const fromVtxp = tedgep->fromVtxp();
            // The ring must clear exactly when the final condition holds, which an enclosing
            // operator such as throughout can extend, so compare the two conditions
            if (const SvaStateVertex* const waitp = countedWaitRingp(fromVtxp)) {
                // The attempts reaching the first tick of the wait, and those waiting
                for (const V3GraphEdge& edger : fromVtxp->inEdges()) {
                    if (edger.fromp() != waitp) {
                        attemptOffsets.insert(offsets[edger.fromp()->color()]);
                    }
                }
                waitCountp = addCountp(c.flp, waitCountp,
                                       fromVtxp->datap()->stateCountSigp->cloneTreePure(false));
            } else if (fromVtxp->m_delayRingClearCondp
                       && fromVtxp->m_delayRingClearCondp->sameTree(c.matchCondp)) {
                UASSERT_OBJ(!ringp, fromVtxp, "Second range ring linked to the match");
                UASSERT_OBJ(!tedgep->m_condp, fromVtxp, "Range ring Link has a condition");
                ringp = fromVtxp;
                for (const V3GraphEdge& edger : ringp->inEdges())
                    attemptOffsets.insert(offsets[edger.fromp()->color()]);
            } else {
                attemptOffsets.insert(offsets[fromVtxp->color()]);
                fixedEdgeps.push_back(tedgep);
            }
        }
        if (attemptOffsets.size() != 1 || *attemptOffsets.begin() < 0) {
            if (waitCountp) VL_DO_DANGLING(waitCountp->deleteTree(), waitCountp);
            return nullptr;
        }
        if (waitCountp) {
            UASSERT_OBJ(fixedEdgeps.empty() && !ringp, c.graph.m_matchVertexp,
                        "Wait ring beside another terminal");
            return waitCountp;
        }
        // The first tick of a range is a terminal vertex of its own
        UASSERT_OBJ(!fixedEdgeps.empty(), c.graph.m_matchVertexp,
                    "Range ring without its first tick");
        AstNodeExpr* fixedMatchp = nullptr;
        for (const SvaTransEdge* const tedgep : fixedEdgeps)
            fixedMatchp = orExprs(
                c.flp, fixedMatchp,
                andCond(c.flp, tedgep->fromVtxp()->datap()->stateSigp->cloneTreePure(false),
                        tedgep->m_condp));
        AstNodeExpr* const countp = new AstExtend{c.flp, fixedMatchp, m_u32DTypep->width()};
        if (!ringp) return countp;
        return addCountp(c.flp, countp, ringp->datap()->stateCountSigp->cloneTreePure(false));
    }

    // The attempts of a repetition counter failing on this tick. Its history is a ring of a bit
    // for each tick, set if an attempt started its first candidate then. On a tick x is false,
    // an attempt fails if its last candidate has started, saw x since its start, and no match
    // of the repetition ended since its first candidate could end: of an age from range to
    // range + the run of x before this tick, and below count - 1 + the ticks since a match
    // ended (IEEE 1800-2023 16.7, 16.9.2). Each attempt fails once, as the run of x starts
    // again after its fail. The code is the same for any count; the history has a bit for
    // each age an attempt can have.
    AstNodeExpr* newRepetitionCounterFailsp(LowerCtx& c, SvaGraph::RepCounter& counter) {
        if (counter.queued) return newRepetitionQueueFailsp(c, counter);
        FileLine* const flp = c.flp;
        const uint32_t range = counter.range;
        const uint32_t count = counter.count;
        const uint32_t width = range + count + 1;
        const int iwidth = static_cast<int>(width);
        UASSERT_OBJ(range > 0, counter.startp, "Repetition counter without a ranged delay");
        const auto u32Const = [flp](uint32_t value) {
            return new AstConst{flp, AstConst::WidthedValue{}, 32, value};
        };
        const auto refp
            = [flp](AstVar* varp, VAccess access) { return new AstVarRef{flp, varp, access}; };
        const auto minp = [flp](AstNodeExpr* ap, AstNodeExpr* bp) {
            return new AstCond{flp, new AstLt{flp, ap, bp}, ap->cloneTreePure(false),
                               bp->cloneTreePure(false)};
        };
        const bool asyncDisable = isAsyncDisable(c.disableExprp);
        FileLine* const histFlp = asyncDisable ? new FileLine{flp} : flp;
        if (asyncDisable) histFlp->warnOff(V3ErrorCode::MULTIDRIVEN, true);
        const std::string base = m_names.get("rep");
        AstNodeDType* const histDTypep = m_modp->findBitDType(width, width, VSigning::UNSIGNED);
        AstVar* const histp
            = new AstVar{histFlp, VVarType::MODULETEMP, base + "_hist", histDTypep};
        // The bit of this tick, the ticks x held before it, the ticks since a match ended + 1, 0
        // if none did, and the fails of this tick
        AstVar* const idxp = new AstVar{flp, VVarType::MODULETEMP, base + "_idx", m_u32DTypep};
        AstVar* const runp = new AstVar{flp, VVarType::MODULETEMP, base + "_run", m_u32DTypep};
        AstVar* const matchAgep
            = new AstVar{flp, VVarType::MODULETEMP, base + "_matchAge", m_u32DTypep};
        AstVar* const failsVarp
            = new AstVar{flp, VVarType::MODULETEMP, base + "_fails", m_u32DTypep};
        for (AstVar* const varp : {histp, idxp, runp, matchAgep, failsVarp}) {
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
        }
        AstNodeExpr* const xp = counter.exprp;
        counter.exprp = nullptr;
        AstNodeExpr* const startp = counter.startp->datap()->stateSigp;

        // The oldest failing age
        AstNodeExpr* hip = minp(new AstAdd{flp, u32Const(range), refp(runp, VAccess::READ)},
                                u32Const(range + count - 1));
        hip = new AstCond{
            flp, new AstEq{flp, refp(matchAgep, VAccess::READ), u32Const(0)}, hip,
            minp(hip->cloneTreePure(false),
                 new AstAdd{flp, refp(matchAgep, VAccess::READ), u32Const(count - 2)})};
        // Ages from range to the oldest failing one are the bits of the ring from the oldest's
        // on, len of them, wrapping at width. The ring has no bit of this tick yet, as an
        // attempt starting now has its last candidate range ticks later, at least 1.
        AstVar* const hiVarp = new AstVar{flp, VVarType::MODULETEMP, base + "_hi", m_u32DTypep};
        AstVar* const lsbVarp = new AstVar{flp, VVarType::MODULETEMP, base + "_lsb", m_u32DTypep};
        AstVar* const lenVarp = new AstVar{flp, VVarType::MODULETEMP, base + "_len", m_u32DTypep};
        AstVar* const lowLenVarp
            = new AstVar{flp, VVarType::MODULETEMP, base + "_lowLen", m_u32DTypep};
        for (AstVar* const varp : {hiVarp, lsbVarp, lenVarp, lowLenVarp}) {
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
        }
        AstNodeStmt* const countsp = new AstAssign{flp, refp(hiVarp, VAccess::WRITE), hip};
        // lsb = (idx - hi) mod width
        countsp->addNext(new AstAssign{
            flp, refp(lsbVarp, VAccess::WRITE),
            new AstCond{
                flp, new AstGte{flp, refp(idxp, VAccess::READ), refp(hiVarp, VAccess::READ)},
                new AstSub{flp, refp(idxp, VAccess::READ), refp(hiVarp, VAccess::READ)},
                new AstSub{flp, new AstAdd{flp, refp(idxp, VAccess::READ), u32Const(width)},
                           refp(hiVarp, VAccess::READ)}}});
        countsp->addNext(new AstAssign{
            flp, refp(lenVarp, VAccess::WRITE),
            new AstCond{flp, new AstLt{flp, refp(hiVarp, VAccess::READ), u32Const(range)},
                        u32Const(0),
                        new AstSub{flp, new AstAdd{flp, refp(hiVarp, VAccess::READ), u32Const(1)},
                                   u32Const(range)}}});
        // The bits from lsb up to the end of the ring, and the others from bit 0
        countsp->addNext(
            new AstAssign{flp, refp(lowLenVarp, VAccess::WRITE),
                          minp(refp(lenVarp, VAccess::READ),
                               new AstSub{flp, u32Const(width), refp(lsbVarp, VAccess::READ)})});
        AstNodeExpr* const upperp = new AstCountOnes{
            flp,
            new AstShiftL{
                flp, new AstShiftR{flp, regRead(c, histp), refp(lsbVarp, VAccess::READ), iwidth},
                new AstSub{flp, u32Const(width), refp(lowLenVarp, VAccess::READ)}, iwidth}};
        AstNodeExpr* const wrappedp = new AstCountOnes{
            flp, new AstShiftL{flp, regRead(c, histp),
                               new AstSub{flp, u32Const(width),
                                          new AstSub{flp, refp(lenVarp, VAccess::READ),
                                                     refp(lowLenVarp, VAccess::READ)}},
                               iwidth}};
        countsp->addNext(new AstAssign{flp, refp(failsVarp, VAccess::WRITE),
                                       new AstAdd{flp, upperp, wrappedp}});
        AstNodeStmt* const combp
            = new AstAssign{flp, refp(failsVarp, VAccess::WRITE), u32Const(0)};
        combp->addNext(new AstIf{flp, new AstLogNot{flp, xp->cloneTreePure(false)}, countsp});
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, combp));

        // Registers: the ring, cleared by a disable, and of a kill the attempts before it, and
        // the run of x and the ticks since a match ended, which are of the inputs only
        const auto clearHistp = [&]() {
            return new AstAssignDly{flp, refp(histp, VAccess::WRITE),
                                    newTypedConstp(flp, histDTypep, 0)};
        };
        AstNodeStmt* bodyp = new AstAssignDly{
            flp, new AstSel{flp, refp(histp, VAccess::WRITE), refp(idxp, VAccess::READ), 1},
            startp->cloneTreePure(false)};
        if (c.killVarp) {
            AstNodeStmt* const killp = new AstIf{flp, newKilledNowp(c), clearHistp()};
            killp->addNext(bodyp);
            bodyp = killp;
        }
        if (c.disableExprp) {
            bodyp = new AstIf{flp, c.disableExprp->cloneTreePure(false), clearHistp(), bodyp};
        }
        bodyp->addNext(new AstAssignDly{
            flp, refp(idxp, VAccess::WRITE),
            new AstCond{flp, new AstEq{flp, refp(idxp, VAccess::READ), u32Const(width - 1)},
                        u32Const(0), new AstAdd{flp, refp(idxp, VAccess::READ), u32Const(1)}}});
        AstNodeExpr* const runNextp = new AstCond{
            flp, xp->cloneTreePure(false),
            minp(new AstAdd{flp, refp(runp, VAccess::READ), u32Const(1)}, u32Const(width)),
            u32Const(0)};
        bodyp->addNext(
            new AstAssignDly{flp, refp(runp, VAccess::WRITE), runNextp->cloneTreePure(false)});
        bodyp->addNext(new AstAssignDly{
            flp, refp(matchAgep, VAccess::WRITE),
            new AstCond{
                flp, new AstGte{flp, runNextp, u32Const(count)}, u32Const(1),
                new AstCond{flp, new AstEq{flp, refp(matchAgep, VAccess::READ), u32Const(0)},
                            u32Const(0),
                            minp(new AstAdd{flp, refp(matchAgep, VAccess::READ), u32Const(1)},
                                 u32Const(width + 1))}}});
        VL_DO_DANGLING(xp->deleteTree(), xp);
        AstNodeStmt* const clearp = asyncDisable
                                        ? new AstAssignDly{flp, refp(histp, VAccess::WRITE),
                                                           newTypedConstp(flp, histDTypep, 0)}
                                        : nullptr;
        addStateAlways(c, bodyp, clearp);
        return refp(failsVarp, VAccess::READ);
    }

    // The attempts of a repetition counter failing on this tick, as newRepetitionCounterFailsp,
    // of a range and a count too long for a ring of a bit for each age. A queue holds, in order,
    // the tick each attempt pending starts its last candidate, and a register how many of them
    // have started by this tick. On a tick x is false, those fail; on a tick a match of the
    // repetition ends, the attempts it is a match of, with a candidate starting where it does,
    // are matched (IEEE 1800-2023 16.7, 16.9.2). As each attempt is pushed and popped once, this
    // costs a constant time a tick on average, and memory for the attempts pending.
    AstNodeExpr* newRepetitionQueueFailsp(LowerCtx& c, SvaGraph::RepCounter& counter) {
        FileLine* const flp = c.flp;
        const uint64_t range = counter.range;
        const uint64_t count = counter.count;
        UASSERT_OBJ(range > 0, counter.startp, "Repetition counter without a ranged delay");
        AstNodeDType* const u64p = m_modp->findUInt64DType();
        const auto u32Const = [flp](uint32_t value) {
            return new AstConst{flp, AstConst::WidthedValue{}, 32, value};
        };
        const auto u64Const = [flp](uint64_t value) {
            AstConst* const constp = new AstConst{flp, AstConst::Unsized64{}, value};
            constp->dtypeSetUInt64();
            return constp;
        };
        const auto refp
            = [flp](AstVar* varp, VAccess access) { return new AstVarRef{flp, varp, access}; };
        const bool asyncDisable = isAsyncDisable(c.disableExprp);
        FileLine* const queueFlp = asyncDisable ? new FileLine{flp} : flp;
        if (asyncDisable) queueFlp->warnOff(V3ErrorCode::MULTIDRIVEN, true);
        const std::string base = m_names.get("repq");
        AstQueueDType* const queueDTypep = new AstQueueDType{flp, u64p, nullptr};
        v3Global.rootp()->typeTablep()->addTypesp(queueDTypep);
        AstVar* const queuep
            = new AstVar{queueFlp, VVarType::MODULETEMP, base + "_queue", queueDTypep};
        // This tick, the ticks x held before it, up to count, how many attempts of the queue
        // have started their last candidate by this tick, and the fails of this tick
        AstVar* const tickp = new AstVar{flp, VVarType::MODULETEMP, base + "_tick", u64p};
        AstVar* const runp = new AstVar{flp, VVarType::MODULETEMP, base + "_run", m_u32DTypep};
        AstVar* const startedp
            = new AstVar{queueFlp, VVarType::MODULETEMP, base + "_started", m_u32DTypep};
        AstVar* const failsVarp
            = new AstVar{flp, VVarType::MODULETEMP, base + "_fails", m_u32DTypep};
        // The attempts started by this tick while the queue is updated
        AstVar* const leftp = new AstVar{flp, VVarType::MODULETEMP, base + "_left", m_u32DTypep};
        for (AstVar* const varp : {queuep, tickp, runp, startedp, failsVarp, leftp}) {
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
        }
        AstNodeExpr* const xp = counter.exprp;
        counter.exprp = nullptr;
        AstNodeExpr* const startp = counter.startp->datap()->stateSigp;
        const auto sizep = [&]() {
            AstCMethodHard* const callp
                = new AstCMethodHard{flp, refp(queuep, VAccess::READ), VCMethod::DYN_SIZE};
            callp->dtypeSetUInt32();
            return callp;
        };
        const auto elemp = [&](AstNodeExpr* indexp) {
            return new AstQueueSel{flp, refp(queuep, VAccess::READ), indexp};
        };
        const auto queueStmtp = [&](VCMethod method, AstNodeExpr* argp) {
            AstCMethodHard* const callp
                = new AstCMethodHard{flp, refp(queuep, VAccess::READWRITE), method, argp};
            callp->dtypeSetVoid();
            return callp->makeStmt();
        };
        const auto popLoopp = [&](AstNodeExpr* condp, AstNodeStmt* stmtsp) {
            UASSERT_OBJ(stmtsp, condp, "Queue pop loop without its statements");
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(new AstLoopTest{flp, loopp, condp});
            loopp->addStmtsp(queueStmtp(VCMethod::DYN_POP_FRONT, nullptr));
            loopp->addStmtsp(stmtsp);
            return loopp;
        };
        const auto decLeftp = [&]() {
            return new AstAssign{flp, refp(leftp, VAccess::WRITE),
                                 new AstSub{flp, refp(leftp, VAccess::READ), u32Const(1)}};
        };

        // The attempts whose last candidate has started fail on a tick x is false
        AstNodeStmt* const combp
            = new AstAssign{flp, refp(failsVarp, VAccess::WRITE), u32Const(0)};
        combp->addNext(
            new AstIf{flp, new AstLogNot{flp, xp->cloneTreePure(false)},
                      new AstAssign{flp, refp(failsVarp, VAccess::WRITE), regRead(c, startedp)}});
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, combp));

        // Registers: the queue, cleared by a disable, and of a kill the attempts before it, the
        // run of x and the tick, which are of the inputs only
        const auto clearsp = [&]() {
            AstNodeStmt* const stmtp = queueStmtp(VCMethod::DYN_CLEAR, nullptr);
            stmtp->addNext(new AstAssign{flp, refp(leftp, VAccess::WRITE), u32Const(0)});
            return stmtp;
        };
        AstNodeStmt* updatep = nullptr;
        if (c.killVarp) updatep = new AstIf{flp, newKilledNowp(c), clearsp()};
        // The attempts started fail, or those whose first candidate starts by the start of a
        // match ending now, count - 1 ticks before, are matched; those started are at the front
        AstNodeExpr* const leftNonzerop = new AstNeq{flp, refp(leftp, VAccess::READ), u32Const(0)};
        AstNodeStmt* const failPopp = popLoopp(leftNonzerop, decLeftp());
        AstNodeExpr* const matchNowp = new AstGte{flp, refp(runp, VAccess::READ),
                                                  u32Const(static_cast<uint32_t>(count - 1))};
        AstNodeExpr* const matchedp = new AstLogAnd{
            flp, new AstNeq{flp, sizep(), u32Const(0)},
            new AstLte{flp, new AstAdd{flp, elemp(u32Const(0)), u64Const(count)},
                       new AstAdd{flp, refp(tickp, VAccess::READ), u64Const(range + 1)}}};
        AstNodeStmt* const matchPopp
            = popLoopp(matchedp, new AstIf{flp, leftNonzerop->cloneTreePure(false), decLeftp()});
        updatep = AstNode::addNextNull<AstNodeStmt>(
            updatep, new AstIf{flp, new AstLogNot{flp, xp->cloneTreePure(false)}, failPopp,
                               new AstIf{flp, matchNowp, matchPopp}});
        updatep->addNext(
            new AstIf{flp, startp->cloneTreePure(false),
                      queueStmtp(VCMethod::ARRAY_PUSH_BACK,
                                 new AstAdd{flp, refp(tickp, VAccess::READ), u64Const(range)})});
        AstNodeStmt* bodyp
            = new AstAssign{flp, refp(leftp, VAccess::WRITE), refp(startedp, VAccess::READ)};
        if (c.disableExprp) {
            bodyp->addNext(
                new AstIf{flp, c.disableExprp->cloneTreePure(false), clearsp(), updatep});
        } else {
            bodyp->addNext(updatep);
        }
        // Of the next tick, also the attempt next in the queue if it starts its last candidate
        bodyp->addNext(new AstAssignDly{
            flp, refp(startedp, VAccess::WRITE),
            new AstAdd{flp, refp(leftp, VAccess::READ),
                       new AstExtend{
                           flp,
                           new AstLogAnd{flp, new AstGt{flp, sizep(), refp(leftp, VAccess::READ)},
                                         new AstEq{flp, elemp(refp(leftp, VAccess::READ)),
                                                   new AstAdd{flp, refp(tickp, VAccess::READ),
                                                              u64Const(1)}}},
                           32}}});
        AstNodeExpr* const runNextp
            = new AstCond{flp, xp->cloneTreePure(false),
                          new AstCond{flp,
                                      new AstGte{flp, refp(runp, VAccess::READ),
                                                 u32Const(static_cast<uint32_t>(count))},
                                      refp(runp, VAccess::READ),
                                      new AstAdd{flp, refp(runp, VAccess::READ), u32Const(1)}},
                          u32Const(0)};
        bodyp->addNext(new AstAssignDly{flp, refp(runp, VAccess::WRITE), runNextp});
        bodyp->addNext(new AstAssignDly{flp, refp(tickp, VAccess::WRITE),
                                        new AstAdd{flp, refp(tickp, VAccess::READ), u64Const(1)}});
        VL_DO_DANGLING(xp->deleteTree(), xp);
        AstNodeStmt* clearp = nullptr;
        if (asyncDisable) {
            clearp = queueStmtp(VCMethod::DYN_CLEAR, nullptr);
            clearp->addNext(new AstAssignDly{flp, refp(startedp, VAccess::WRITE), u32Const(0)});
        }
        addStateAlways(c, bodyp, clearp);
        return refp(failsVarp, VAccess::READ);
    }

    void addRepetitionCounterRejects(LowerCtx& c, SignalSet& sigs, bool needThreadFailCount) {
        for (SvaGraph::RepCounter& counter : c.graph.m_repCounters) {
            AstNodeExpr* const failsp = newRepetitionCounterFailsp(c, counter);
            if (c.exactCounts || needThreadFailCount) {
                sigs.threadFailCountp
                    = addCountp(c.flp, sigs.threadFailCountp, failsp->cloneTreePure(false));
            }
            sigs.requiredStepRejectp
                = orExprs(c.flp, sigs.requiredStepRejectp,
                          new AstNeq{c.flp, failsp, newTypedConstp(c.flp, m_u32DTypep, 0)});
        }
    }

    SignalSet computeSignals(LowerCtx& c, const bool needThreadFailCount,
                             const bool needRejectCount, const bool needSuccessCount,
                             const bool needMatchCount, const bool countAttempts) {
        SignalSet sigs;

        // Exact counts always count failures, from zero
        if (c.exactCounts) sigs.threadFailCountp = newTypedConstp(c.flp, m_u32DTypep, 0);
        // Each terminal thread fails when the final condition is false. A final condition with
        // a future value function is only known one global clock tick later (see
        // unloweredFuturep), so its failures are not counted: several on one tick run the fail
        // action once.
        AstNodeExpr* terminalCountp = nullptr;
        const bool needTerminalCount
            = needRejectCount && c.matchCondp
              && !c.matchCondp->exists([](const AstNode* np) { return isFutureValueFn(np); });
        computeTerminalMatchAndReject(c, sigs, needMatchCount,
                                      needTerminalCount ? &terminalCountp : nullptr);
        if (terminalCountp) {
            // thread_fail_count += final_condition ? 0 : terminal_count;
            sigs.threadFailCountp
                = addCountp(c.flp, sigs.threadFailCountp, terminalCountp,
                            new AstLogNot{c.flp, sampled(c.matchCondp->cloneTreePure(false))});
        }
        // A cover property replays its pass action for each attempt completing
        if (countAttempts) sigs.matchCountp = newAttemptMatchCountp(c);

        // Phase 3a: required-step rejection.
        // Builder only sets m_rejectOnFail on non-clocked Links with m_condp
        // or m_condVtxp, and the source always has a resolved stateSig.
        // A thread or an attempt failing several checks on one tick, such as its next step and
        // a throughout guard, or both operands of an 'and', fails once. So count the rejections
        // of sources with one fixed offset once, and of other sources once per vertex.
        const std::vector<int> offsets
            = needThreadFailCount || needRejectCount ? vertexOffsets(c.graph) : std::vector<int>{};
        std::map<int, AstNodeExpr*> failps;  // By failKey
        std::vector<AstNodeExpr*> rejectps;  // Terms of requiredStepRejectp
        for (const SvaTransEdge* const tedgep : c.graph.allEdges()) {
            if (!tedgep->m_rejectOnFail) continue;
            const SvaStateVertex* const fromVtxp = tedgep->fromVtxp();
            UASSERT_OBJ(fromVtxp->datap()->stateSigp && (tedgep->m_condp || tedgep->m_condVtxp),
                        fromVtxp,
                        "rejectOnFail Link must have condp/condVtxp and source stateSig");
            AstNodeExpr* const srcSigp = fromVtxp->datap()->stateSigp->cloneTreePure(false);
            AstNodeExpr* const notCondp = new AstLogNot{c.flp, newRequiredStepCondp(c, *tedgep)};
            AstNodeExpr* const rawFailp = new AstLogAnd{c.flp, srcSigp, notCondp};
            if (c.exactCounts) {
                // thread_fail_count += fail ? source_count : 0;
                // An abort's rejections are counted by newExactAbortFailCountp only for a
                // top-level one
                if (!tedgep->m_abortReject || !c.exactAbortp) {
                    sigs.threadFailCountp
                        = addCountp(c.flp, sigs.threadFailCountp,
                                    fromVtxp->datap()->stateCountSigp->cloneTreePure(false),
                                    notCondp->cloneTreePure(false));
                }
            } else if (needThreadFailCount) {
                AstNodeExpr*& keyFailp = failps[failKey(offsets, fromVtxp)];
                keyFailp = orExprs(c.flp, keyFailp, rawFailp->cloneTreePure(false));
            }
            rejectps.push_back(rawFailp);
        }
        sigs.requiredStepRejectp = newOrTree(c.flp, rejectps.cbegin(), rejectps.cend());
        addRepetitionCounterRejects(c, sigs, needThreadFailCount);

        computeThroughoutReject(c, sigs, needRejectCount, offsets, failps);
        for (const auto& it : failps) {
            sigs.threadFailCountp
                = addCountp(c.flp, sigs.threadFailCountp,
                            new AstExtend{c.flp, it.second, m_u32DTypep->width()});
        }
        if (c.exactAbortp)
            sigs.threadFailCountp = newExactAbortFailCountp(c, sigs.threadFailCountp);
        if (sigs.matchCountp) {
            if (c.matchCondp) {
                sigs.matchCountp
                    = gateCheckedCountp(c.flp, sigs.matchCountp, sigs.matchCountOverflowp,
                                        sampledClone(c.matchCondp), c.countRunsItems);
            }
        }
        AstNodeExpr* vacuousCountp = nullptr;  // Vacuous successes this tick, before gating
        for (const SvaStateVertex* const vtxp : c.graph.m_vacuousVertices) {
            AstNodeExpr* const sigp = vtxp->datap()->stateSigp;
            sigs.vacuousp = orExprs(c.flp, sigs.vacuousp, sigp->cloneTreePure(false));
            if (needSuccessCount) {
                vacuousCountp = addCountp(
                    c.flp, vacuousCountp,
                    new AstExtend{c.flp, sigp->cloneTreePure(false), m_u32DTypep->width()});
            }
        }

        if (c.trackAntecedentEnd) sigs.antecedentEndCountp = newAntecedentEndCountp(c);
        if (c.countAttemptPasses) setAttemptPassCounts(c, sigs);

        // Clean up intermediate state signals. These are orphan subtrees
        // (never linked into the enclosing AST); deleteTree() is immediate
        // which is what we want since stateSigp lifetime ends with this scope.
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            AstNodeExpr*& sigp = vtxp->datap()->stateSigp;
            if (sigp) VL_DO_DANGLING(sigp->deleteTree(), sigp);
            AstNodeExpr*& countp = vtxp->datap()->stateCountSigp;
            if (countp) VL_DO_DANGLING(countp->deleteTree(), countp);
            AstNodeExpr*& overflowp = vtxp->datap()->stateCountOverflowSigp;
            if (overflowp) VL_DO_DANGLING(overflowp->deleteTree(), overflowp);
        }
        // Disable iff gating (IEEE 1800-2023 16.12) on the current level value.
        if (c.disableExprp) {
            // terminalActivep is always set, so gate it unconditionally.
            AstNodeExpr* const notTermp
                = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
            sigs.terminalActivep = new AstLogAnd{c.flp, sigs.terminalActivep, notTermp};
            if (sigs.vacuousp) {
                AstNodeExpr* const notDisp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                sigs.vacuousp = new AstLogAnd{c.flp, sigs.vacuousp, notDisp};
            }
            if (sigs.rejectBasep) {
                AstNodeExpr* const notDisp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                sigs.rejectBasep = new AstLogAnd{c.flp, sigs.rejectBasep, notDisp};
            }
            if (sigs.throughoutRejectp) {
                AstNodeExpr* const notDisp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                sigs.throughoutRejectp = new AstLogAnd{c.flp, sigs.throughoutRejectp, notDisp};
            }
            if (sigs.requiredStepRejectp) {
                AstNodeExpr* const notDisp
                    = new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)};
                sigs.requiredStepRejectp = new AstLogAnd{c.flp, sigs.requiredStepRejectp, notDisp};
            }
            if (sigs.matchCountp) {
                sigs.matchCountp = gateCheckedCountp(
                    c.flp, sigs.matchCountp, sigs.matchCountOverflowp,
                    new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
            }
            if (sigs.threadFailCountp) {
                sigs.threadFailCountp
                    = addCountp(c.flp, nullptr, sigs.threadFailCountp,
                                new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)});
            }
        }
        if (c.finalItemsCondp) runFinalMatchItems(c, sigs.terminalActivep);

        // A match and vacuous successes of different attempts can coincide; the NFA state
        // aggregates attempts, so the match and each implication count at most once per tick
        if (vacuousCountp) {
            AstNodeExpr* matchp = sigs.terminalActivep->cloneTreePure(false);
            if (c.matchCondp) {
                matchp = new AstLogAnd{c.flp, matchp, sampled(c.matchCondp->cloneTreePure(false))};
            }
            sigs.successCountp
                = addCountp(c.flp, new AstExtend{c.flp, matchp, m_u32DTypep->width()},
                            vacuousCountp, sigs.vacuousp->cloneTreePure(false));
        }

        if (sigs.matchCountOverflowp) {
            m_modp->addStmtsp(
                newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false),
                                newCountOverflowWarning(c.flp, sigs.matchCountOverflowp)));
            sigs.matchCountOverflowp = nullptr;
        }
        if (needMatchCount && sigs.matchCountp && c.matchCondp && !c.countRunsItems
            && hasMatchItems(c.matchCondp)) {
            runCountedMatchItems(c, sigs.matchCountp);
        }

        return sigs;
    }
    // The match items of the conditions of Links, of an automaton running its match items only,
    // as of the ends of the operands of an 'or', each once a tick a thread takes its Link, as
    // the merged automaton runs them (see lowerMatchItemsOnly); each condition owned
    void runLinkItems(LowerCtx& c,
                      std::vector<std::pair<const SvaStateVertex*, AstNodeExpr*>>& linkItems) {
        for (const std::pair<const SvaStateVertex*, AstNodeExpr*>& item : linkItems) {
            AstNodeExpr* activep = item.first->datap()->stateSigp->cloneTreePure(false);
            if (c.disableExprp) {
                activep = new AstLogAnd{
                    c.flp, activep, new AstLogNot{c.flp, c.disableExprp->cloneTreePure(false)}};
            }
            m_modp->addStmtsp(newAssertAlways(
                c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false),
                new AstIf{c.flp, activep, new AstStmtExpr{c.flp, sampled(item.second)}}));
        }
        linkItems.clear();
    }
    // The match items of the final condition, see finalItemsCondp, run once a tick a thread
    // reaches it, its threads ending on one tick, of one attempt or of several, sharing one
    // evaluation of them: the merged-attempt model, which the SIDEEFFECT warning reports
    void runFinalMatchItems(LowerCtx& c, AstNodeExpr* const activep) {
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false),
                            new AstIf{c.flp, activep->cloneTreePure(false),
                                      new AstStmtExpr{c.flp, sampledClone(c.finalItemsCondp)}}));
    }
    // The sequence match items of the final condition of a cover sequence run once for each match
    // it counts (IEEE 1800-2023 16.11, 16.14.3), as its count of matches, which runs none, see
    // addCountp: a clocked block evaluates the condition with them that many times a tick
    void runCountedMatchItems(LowerCtx& c, AstNodeExpr* const countp) {
        AstVar* const leftp
            = new AstVar{c.flp, VVarType::MODULETEMP, m_names.get("MatchItemRuns"), m_u32DTypep};
        leftp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(leftp);
        AstNodeStmt* const stmtsp = new AstAssign{
            c.flp, new AstVarRef{c.flp, leftp, VAccess::WRITE}, countp->cloneTreePure(false)};
        AstLoop* const loopp = new AstLoop{c.flp};
        loopp->addStmtsp(
            new AstLoopTest{c.flp, loopp,
                            new AstNeq{c.flp, new AstVarRef{c.flp, leftp, VAccess::READ},
                                       newTypedConstp(c.flp, m_u32DTypep, 0)}});
        loopp->addStmtsp(new AstStmtExpr{c.flp, sampledClone(c.matchCondp)});
        loopp->addStmtsp(
            new AstAssign{c.flp, new AstVarRef{c.flp, leftp, VAccess::WRITE},
                          new AstSub{c.flp, new AstVarRef{c.flp, leftp, VAccess::READ},
                                     newTypedConstp(c.flp, m_u32DTypep, 1)}});
        stmtsp->addNext(loopp);
        m_modp->addStmtsp(
            newAssertAlways(c.flp, VAlwaysKwd::ALWAYS, c.senTreep->cloneTree(false), stmtsp));
    }

    // Progress of resolveLinkState on one vertex
    enum class LinkVisit : uint8_t { UNVISITED, IN_PROGRESS, RESOLVED };

    // Whether the state signal of a vertex other than an SAnd combiner is built from its
    // incoming Links by resolveLinkState
    static bool isLinkOnly(const LowerCtx& c, const SvaStateVertex* const vtxp) {
        return vtxp != c.graph.m_startVertexp && !vtxp->datap()->stateVarp
               && !vtxp->datap()->delayRingVarp && !vtxp->m_isMatch && !vtxp->m_isRejectSink
               && !vtxp->m_isAndCombiner;
    }
    // Whether the reader of the state signals of vtxp moves them, see resolveLinkState
    static bool isMovedByReader(const LowerCtx& c, const SvaStateVertex* const vtxp,
                                const std::vector<bool>& pinned) {
        if (!vtxp->outSize1() || pinned[vtxp->color()] || !isLinkOnly(c, vtxp)) return false;
        return !static_cast<const SvaTransEdge*>(vtxp->outEdges().frontp())->m_rejectOnFail;
    }
    // Whether nodep reads only $sampled values and variables of the lowering
    static bool readsOnlySampledOrTemps(const AstNode* const nodep) {
        if (VN_IS(nodep, Sampled)) return true;
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            return refp->varp()->varType() == VVarType::MODULETEMP;
        }
        for (const AstNode* const opp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* itemp = opp; itemp; itemp = itemp->nextp()) {
                if (!readsOnlySampledOrTemps(itemp)) return false;
            }
        }
        return true;
    }
    // A large state signal read more than once goes in a temporary, so that its readers do
    // not clone it, which along a chain of such vertices would grow quadratically. An
    // always_comb computes the temporary from the registers and $sampled values it reads, as
    // tryHoistSampled does.
    void hoistLinkSig(LowerCtx& c, AstNodeExpr*& sigp) {
        constexpr int HOIST_MIN_NODES = 64;
        if (!sigp || sigp->nodeCount() < HOIST_MIN_NODES) return;
        if (!sigp->isPure() || !readsOnlySampledOrTemps(sigp)) return;
        AstVar* const varp
            = new AstVar{c.flp, VVarType::MODULETEMP, m_linkStateNames.get(sigp), sigp->dtypep()};
        m_modp->addStmtsp(varp);
        AstAssign* const assignp
            = new AstAssign{c.flp, new AstVarRef{c.flp, varp, VAccess::WRITE}, sigp};
        m_modp->addStmtsp(newAssertAlways(c.flp, VAlwaysKwd::ALWAYS_COMB, nullptr, assignp));
        sigp = new AstVarRef{c.flp, varp, VAccess::READ};
        ++m_statLinkHoists;
    }
    // Move sigp out of its owner if move, else clone it
    AstNodeExpr* takeSig(AstNodeExpr*& sigp, const bool move) {
        if (!move) {
            m_statLinkCloneNodes += sigp->nodeCount();
            return sigp->cloneTreePure(false);
        }
        AstNodeExpr* const resultp = sigp;
        sigp = nullptr;
        return resultp;
    }

    // Build the state signal of a link-only or SAnd combiner vertex once, after every
    // vertex it reads. Start, register and delay-ring vertices are seeded beforehand, and
    // match and reject sinks get no state signal here, so the recursion stops at them.
    // pinned holds the vertices whose state signal is also read other than through their
    // out-edges, see resolveLinks.
    void resolveLinkState(LowerCtx& c, SvaStateVertex* const vtxp, std::vector<LinkVisit>& visits,
                          const std::vector<bool>& pinned, const bool countMatches) {
        LinkVisit& visit = visits[vtxp->color()];
        if (visit == LinkVisit::RESOLVED) return;
        UASSERT_OBJ(visit == LinkVisit::UNVISITED, vtxp,
                    "NFA loop through Links without a register or delay ring");
        visit = LinkVisit::IN_PROGRESS;
        if (vtxp->m_isAndCombiner) {
            SvaStateVertex* const lhsTermp = vtxp->m_andLhsTermp;
            SvaStateVertex* const rhsTermp = vtxp->m_andRhsTermp;
            // AndCombiner vertices always have both terminal pointers set.
            UASSERT_OBJ(lhsTermp && rhsTermp, vtxp, "AndCombiner vertex missing LHS/RHS terminal");
            resolveLinkState(c, lhsTermp, visits, pinned, countMatches);
            resolveLinkState(c, rhsTermp, visits, pinned, countMatches);
            UASSERT_OBJ(lhsTermp->datap()->stateSigp && rhsTermp->datap()->stateSigp, vtxp,
                        "AndCombiner operand terminal has no state signal");
            AstNodeExpr* matchLp
                = buildMatchNow(c.flp, lhsTermp->datap()->stateSigp, vtxp->m_andLhsCondp);
            AstNodeExpr* matchRp
                = buildMatchNow(c.flp, rhsTermp->datap()->stateSigp, vtxp->m_andRhsCondp);
            if (!vtxp->m_andAligned) {
                // Both operands matched since the attempt started. The done latches are
                // cleared once this holds, so they are never both set and one operand
                // matches now.
                matchLp = new AstLogOr{c.flp, regRead(c, vtxp->datap()->doneLVarp), matchLp};
                matchRp = new AstLogOr{c.flp, regRead(c, vtxp->datap()->doneRVarp), matchRp};
            }
            vtxp->datap()->stateSigp = new AstLogAnd{c.flp, matchLp, matchRp};
            vtxp->datap()->stateCountSigp = new AstExtend{
                c.flp, vtxp->datap()->stateSigp->cloneTreePure(false), m_u32DTypep->width()};
        } else if (isLinkOnly(c, vtxp)) {
            // OR of the active sources of the incoming Links, each gated by its Link
            // condition, together with the summed thread count
            AstNodeExpr* nextStatep = nullptr;
            AstNodeExpr* nextStateCountp = nullptr;
            AstNodeExpr* nextStateCountOverflowp = nullptr;
            for (const V3GraphEdge& er : vtxp->inEdges()) {
                ++m_statLinkEdgeVisits;
                const SvaTransEdge& te = static_cast<const SvaTransEdge&>(er);
                SvaStateVertex* const fromVtxp = te.fromVtxp();
                resolveLinkState(c, fromVtxp, visits, pinned, countMatches);
                SvaVertexData* const fromDatap = fromVtxp->datap();
                UASSERT_OBJ(fromDatap->stateSigp && fromDatap->stateCountSigp, fromVtxp,
                            "Link source missing state signal");
                // The signals of a Link-only source read only by this Link move here, as
                // cloning them along a chain of such vertices grows quadratically
                // The vertex is active only in a tick where one of these Links fires, so the
                // guards scoping all of them hold
                std::vector<AstNodeExpr*>& impliedps = vtxp->datap()->impliedGuardps;
                if (!nextStatep) {
                    impliedps = te.m_guardps;
                } else {
                    impliedps.resize(commonGuardsNum(impliedps, te.m_guardps));
                }
                const bool move = isMovedByReader(c, fromVtxp, pinned);
                AstNodeExpr* const contributionp
                    = andCond(c.flp, takeSig(fromDatap->stateSigp, move), te.m_condp);
                nextStatep = orExprs(c.flp, nextStatep, contributionp);
                AstNodeExpr* countContributionp = takeSig(fromDatap->stateCountSigp, move);
                // The acceptance of an accept_on accepts every thread of a delay ring, not only
                // that at its output
                if (c.exactCounts && vtxp->m_isAcceptSink && fromDatap->delayRingLiveCountVarp) {
                    AstNodeExpr* const outputCountp = countContributionp;
                    countContributionp = regRead(c, fromDatap->delayRingLiveCountVarp);
                    if (te.m_acceptsRingInner) {
                        countContributionp = new AstSub{c.flp, countContributionp, outputCountp};
                    } else {
                        VL_DO_DANGLING(outputCountp->deleteTree(), outputCountp);
                    }
                }
                AstNodeExpr* countContributionOverflowp
                    = countMatches && fromDatap->stateCountOverflowSigp
                          ? takeSig(fromDatap->stateCountOverflowSigp, move)
                          : nullptr;
                if (te.m_condp) {
                    AstNodeExpr* const enablep = te.m_condp->cloneTreePure(false);
                    countContributionp = gateCheckedCountp(c.flp, countContributionp,
                                                           countContributionOverflowp, enablep);
                }
                nextStateCountp
                    = countMatches
                          ? addCheckedCountp(c.flp, nextStateCountp, countContributionp,
                                             nextStateCountOverflowp, countContributionOverflowp)
                          : addCountp(c.flp, nextStateCountp, countContributionp);
            }
            vtxp->datap()->stateSigp = nextStatep;
            vtxp->datap()->stateCountSigp = nextStateCountp;
            vtxp->datap()->stateCountOverflowSigp = nextStateCountOverflowp;
        }
        if ((vtxp->m_isAndCombiner || isLinkOnly(c, vtxp)) && !isMovedByReader(c, vtxp, pinned)) {
            hoistLinkSig(c, vtxp->datap()->stateSigp);
            hoistLinkSig(c, vtxp->datap()->stateCountSigp);
            hoistLinkSig(c, vtxp->datap()->stateCountOverflowSigp);
        }
        // Complete the outgoing edge conditions before any target reads them
        for (V3GraphEdge& edger : vtxp->outEdges()) {
            SvaTransEdge& te = static_cast<SvaTransEdge&>(edger);
            const size_t firstGuardIdx = impliedGuardsNum(vtxp, te.m_guardps);
            te.andCond(c.flp, sampledConjunction(c.flp, te.m_guardps, firstGuardIdx));
        }
        visit = LinkVisit::RESOLVED;
    }

    // Phase 1: Resolve combinational Links in dependency order.
    void resolveLinks(LowerCtx& c, AstNodeExpr* triggerExprp, const bool countMatches) {
        // datap() was freshly allocated in lower() -- all state signals start null.
        c.graph.m_startVertexp->datap()->stateSigp = triggerExprp->cloneTreePure(false);
        c.graph.m_startVertexp->datap()->stateCountSigp
            = new AstExtend{c.flp, triggerExprp->cloneTreePure(false), m_u32DTypep->width()};
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            SvaStateVertex* const vtxp = static_cast<SvaStateVertex*>(&vtxr);
            if (vtxp->datap()->stateVarp && vtxp->datap()->stateCounts) {
                vtxp->datap()->stateCountSigp = regRead(c, vtxp->datap()->stateVarp);
                vtxp->datap()->stateSigp
                    = new AstNeq{c.flp, vtxp->datap()->stateCountSigp->cloneTreePure(false),
                                 newTypedConstp(c.flp, m_u32DTypep, 0)};
            } else if (vtxp->datap()->stateVarp) {
                vtxp->datap()->stateSigp = regRead(c, vtxp->datap()->stateVarp);
                vtxp->datap()->stateCountSigp = new AstExtend{
                    c.flp, regRead(c, vtxp->datap()->stateVarp), m_u32DTypep->width()};
            } else if (vtxp->datap()->delayRingVarp) {
                if (vtxp->m_isFixedDelayRing) {
                    // state_count = wrapped ? head : 0; state = state_count != 0;
                    AstNodeExpr* const countp = delayRingOutputCount(c, vtxp);
                    vtxp->datap()->stateSigp = new AstNeq{c.flp, countp->cloneTreePure(false),
                                                          newTypedConstp(c.flp, m_u32DTypep, 0)};
                    vtxp->datap()->stateCountSigp = countp;
                } else {
                    vtxp->datap()->stateSigp
                        = delayRingHasLiveThreadsp(c, vtxp->datap()->delayRingLiveCountVarp);
                    vtxp->datap()->stateCountSigp
                        = regRead(c, vtxp->datap()->delayRingLiveCountVarp);
                }
            }
        }
        // Indexed by the vertex colors numbered in lower()
        std::vector<LinkVisit> visits(c.graph.m_graph.vertices().size(), LinkVisit::UNVISITED);
        // SAnd combiners read the state of their operand terminals, Links with a condition
        // vertex its state, throughout and abort rejects the state of their vertex, vacuous
        // successes the state of their terminals, and the end of an antecedent without a match
        // the state of its vertices (see newAntecedentEndCountp)
        std::vector<bool> pinned(c.graph.m_graph.vertices().size(), false);
        for (const SvaStateVertex* const vtxp : c.graph.m_vacuousVertices) {
            pinned[vtxp->color()] = true;
        }
        // Of a vertex after an unbounded delay too, which its Links would otherwise fold
        for (const SvaStateVertex* const vtxp : c.linkItemSrcps) pinned[vtxp->color()] = true;
        for (const V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            const SvaStateVertex* const vtxp = static_cast<const SvaStateVertex*>(&vtxr);
            if (c.trackAntecedentEnd && vtxp->m_isAntecedent) pinned[vtxp->color()] = true;
            if (vtxp->m_isAndCombiner) {
                pinned[vtxp->m_andLhsTermp->color()] = true;
                pinned[vtxp->m_andRhsTermp->color()] = true;
            }
            if ((!vtxp->m_guardps.empty() && !vtxp->m_isAntecedent) || vtxp->m_abortRejectp) {
                pinned[vtxp->color()] = true;
            }
            for (const V3GraphEdge& er : vtxp->outEdges()) {
                const SvaTransEdge& te = static_cast<const SvaTransEdge&>(er);
                if (te.m_condVtxp) pinned[te.m_condVtxp->color()] = true;
            }
        }
        for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
            resolveLinkState(c, static_cast<SvaStateVertex*>(&vtxr), visits, pinned, countMatches);
        }
    }

public:
    // Lower a property per attempt: each operand of it resolves within a fixed number of ticks
    // of the attempt start, so its attempts in flight are kept as vectors by start tick.
    SignalSet lowerAttempts(AstNodeCoverOrAssert* const assertp, const SvaAttemptNode& tree,
                            AstSenTree* const senTreep, AstNodeExpr* const disableExprp) {
        FileLine* const flp = assertp->fileline();
        const std::string baseName = m_names.get("");
        AstVar* const killVarp = newKillVarp(flp, baseName);
        SvaGraph graph;  // None
        LowerCtx c{flp,
                   senTreep,
                   disableExprp,
                   nullptr,
                   assertp->userType(),
                   assertp->directive(),
                   killVarp,
                   assertp->controlVarp(),
                   graph,
                   false,
                   nullptr,
                   false,
                   false,
                   nullptr};
        c.killEpochp = m_killEpochp;
        c.modp = m_modp;
        // One bit more than the latency, and two at least, as a register of a bit is not a vector
        const int width = std::max(tree.latency + 1, 2);
        AttemptCtx a{c, width, m_modp->findBitDType(width, width, VSigning::UNSIGNED),
                     baseName + "__t"};
        // An assertion's attempt waiting for the consequent of a followed-by, as s_nexttime, to
        // start on the next tick decides as that consequent does, where only implications
        // enclose it, and fails at the end of simulation, as that tick does not exist (IEEE
        // 1800-2023 16.12.9, 16.12.10); a consequent deciding on its first tick has no other
        // obligation pending there
        const SvaAttemptNode* eosNodep = &tree;
        while (eosNodep->kind == SvaAttemptNode::Kind::IMPLICATION && !eosNodep->followedBy
               && eosNodep->lhsp) {
            eosNodep = eosNodep->lhsp.get();
        }
        if (VN_IS(assertp, Assert) && eosNodep->kind == SvaAttemptNode::Kind::IMPLICATION
            && eosNodep->followedBy && eosNodep->delay && eosNodep->lhsp
            && !eosNodep->lhsp->latency) {
            a.eosNodep = eosNodep;
        }
        // Attempts start while the assertion is on, and not disabled
        AstVar* const okVarp
            = newAttemptTempp(a, disableExprp ? static_cast<AstNodeExpr*>(new AstLogNot{
                                                    flp, disableExprp->cloneTreePure(false)})
                                              : new AstConst{flp, AstConst::BitTrue{}});
        const AttemptEvents events = lowerAttempt(
            a, tree, 0,
            new AstLogAnd{flp,
                          newStartOnp(c.controlVarp, flp, c.assertType, c.directiveType,
                                      /*attempts=*/true),
                          new AstVarRef{flp, okVarp, VAccess::READ}});
        const auto newOutcomep = [&](AstVar* vacp, AstVar* nonvacp) {
            AstVar* const allp = newAttemptOrp(a, vacp, nonvacp);
            return newAttemptTempp(
                a, new AstAnd{flp, newAttemptRefp(a, allp),
                              newAttemptAllp(a, new AstVarRef{flp, okVarp, VAccess::READ})});
        };
        AstVar* const failsp = newOutcomep(events.failVacp, events.failp);
        AstVar* const passesp = newOutcomep(events.succVacp, events.succp);
        AstVar* const nonvacPassesp = newOutcomep(nullptr, events.succp);
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, a.combsp));
        if (a.regsp) addStateAlways(c, a.regsp, a.clearsp);
        emitKillAckNba(c);
        if (a.eosRegp) {
            AstCExpr* const assertOnp
                = new AstCExpr{flp, AstCExpr::Pure{}, "vlSymsp->_vm_contextp__->assertOn()", 1};
            assertOnp->assertCtl(true);
            m_modp->addStmtsp(new AstFinal{
                flp, new AstIf{flp,
                               new AstLogAnd{flp, assertOnp,
                                             new AstVarRef{flp, a.eosRegp, VAccess::READ}},
                               newFinalFailp(assertp)}});
        }
        // A copy for an action control is of a property its assertion counts
        if (!m_quiet) V3Stats::addStatSum("Assertions, NFA per-attempt properties", 1);
        V3Stats::addStatSum("Assertions, NFA per-attempt register bits", a.regBits);

        SignalSet sigs;
        sigs.requiredStepRejectp
            = new AstNeq{flp, newAttemptRefp(a, failsp), newAttemptBitp(a, -1)};
        sigs.threadFailCountp = new AstCountOnes{flp, newAttemptRefp(a, failsp)};
        sigs.attemptPassCountp = new AstCountOnes{flp, newAttemptRefp(a, passesp)};
        sigs.attemptNonvacuousPassCountp = new AstCountOnes{flp, newAttemptRefp(a, nonvacPassesp)};
        return sigs;
    }

private:
    // A constant table of the automata of prop, see VlAssertAttempts::step
    static AstVarRef* newGroupTablep(FileLine* flp, const SvaGroupProperty& prop) {
        // Transitions of one source and guard, in a fixed order
        // Consequent, source, guard, kind: 0 to targets, 1 final, 2 accepting (see ACCEPT), 3
        // marking (see MARK)
        using Key = std::tuple<bool, int, uint64_t, int>;
        std::map<Key, uint64_t> targets;
        const auto addTrans = [&](const SvaGroupNfa& nfa, bool consequent) {
            for (const SvaGroupNfa::Trans& trans : nfa.m_trans) {
                const int kind = trans.dst == SvaGroupNfa::FINAL    ? 1
                                 : trans.dst == SvaGroupNfa::ACCEPT ? 2
                                 : trans.dst == SvaGroupNfa::MARK   ? 3
                                                                    : 0;
                const Key key{consequent, trans.src, trans.guard, kind};
                if (kind) {
                    targets.emplace(key, 0);
                } else {
                    targets[key] |= 1ULL << trans.dst;
                }
            }
        };
        addTrans(prop.m_antecedent, false);
        addTrans(prop.m_consequent, true);
        const auto initMask = [](const SvaGroupNfa& nfa) {
            uint64_t mask = 0;
            for (const int init : nfa.m_init) mask |= 1ULL << init;
            return mask;
        };
        // Flags of the first header word, as VL_ATTEMPTS_NEGATED, VL_ATTEMPTS_MATCHES,
        // VL_ATTEMPTS_ACCEPTS and VL_ATTEMPTS_MARKS of VlAssertAttempts
        constexpr uint64_t negatedFlag = 1ULL << 63;
        constexpr uint64_t matchesFlag = 1ULL << 62;
        constexpr uint64_t acceptsFlag = 1ULL << 61;
        constexpr uint64_t marksFlag = 1ULL << 60;
        std::vector<uint64_t> words;
        words.push_back(prop.m_antecedent.m_states | (prop.m_consequent.m_states << 8)
                        | (static_cast<uint64_t>(targets.size()) << 16)
                        | (prop.m_negated ? negatedFlag : 0) | (prop.m_matches ? matchesFlag : 0)
                        | (prop.m_accepts ? acceptsFlag : 0) | (prop.m_marks ? marksFlag : 0));
        words.push_back(initMask(prop.m_antecedent));
        words.push_back(initMask(prop.m_consequent));
        for (const auto& it : targets) {
            // As VL_ATTEMPTS_CONSEQUENT, VL_ATTEMPTS_FINAL, VL_ATTEMPTS_ACCEPT and
            // VL_ATTEMPTS_MARK
            words.push_back(std::get<1>(it.first) | (std::get<0>(it.first) ? 1ULL << 8 : 0)
                            | (std::get<3>(it.first) == 1 ? 1ULL << 9 : 0)
                            | (std::get<3>(it.first) == 2 ? 1ULL << 10 : 0)
                            | (std::get<3>(it.first) == 3 ? 1ULL << 11 : 0));
            words.push_back(std::get<2>(it.first));
            words.push_back(it.second);
        }
        AstNetlist* const netlistp = v3Global.rootp();
        AstUnpackArrayDType* const dtypep
            = new AstUnpackArrayDType{flp, netlistp->findBitDType(64, 64, VSigning::UNSIGNED),
                                      new AstRange{flp, static_cast<int>(words.size()) - 1, 0}};
        netlistp->typeTablep()->addTypesp(dtypep);
        AstConsArray* const consp
            = new AstConsArray{flp, dtypep, new AstConst{flp, AstConst::Unsized64{}, 0}};
        for (size_t i = 0; i < words.size(); ++i) {
            if (words[i]) {
                consp->valuep(static_cast<uint32_t>(i),
                              new AstConst{flp, AstConst::Unsized64{}, words[i]});
            }
        }
        AstVarRef* const refp = V3ConstPool::find(consp);
        VL_DO_DANGLING(consp->deleteTree(), consp);
        return refp;
    }
    AstCMethodHard* newGroupMethodp(FileLine* flp, AstVar* varp, VAccess access, VCMethod method,
                                    AstNodeExpr* argsp = nullptr) {
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, varp, access}, method, argsp};
        callp->dtypep(m_u32DTypep);
        return callp;
    }

    // When one of abortp and the aborts it nests holds, or if accept, when the outermost of those
    // holding is an accept_on, which decides (IEEE 1800-2023 16.12.14)
    static AstNodeExpr* newAbortsFirep(FileLine* const flp, const AstAbortOn* const abortp,
                                       const bool accept) {
        const bool decides = !accept || abortp->kind().isAccept();
        const AstAbortOn* const innerp = VN_CAST(abortp->propp(), AbortOn);
        if (!innerp) {
            return decides ? sampledClone(abortp->condp())
                           : new AstConst{flp, AstConst::BitFalse{}};
        }
        AstNodeExpr* const condp = sampledClone(abortp->condp());
        AstNodeExpr* const innerFirep = newAbortsFirep(flp, innerp, accept);
        if (decides) return new AstLogOr{flp, condp, innerFirep};
        return new AstLogAnd{flp, new AstLogNot{flp, condp}, innerFirep};
    }

public:
    // Lower an assertion to attempt groups of the automata of prop (see VlAssertAttempts):
    // each tick a combinational step from the groups of the last tick, which a clocked block
    // then takes. The step reads only the sampled atoms and the groups, written only by the
    // clocked block, and the assertion reads the outcome counts of the step.
    // abortp: the aborts over the property, which end every attempt in flight, if any
    SignalSet lowerGroups(AstNodeCoverOrAssert* const assertp, SvaGroupProperty& prop,
                          AstSenTree* const senTreep, AstNodeExpr* const disableExprp,
                          const AstAbortOn* const abortp = nullptr) {
        FileLine* const flp = assertp->fileline();
        const std::string baseName = m_names.get("");
        AstVar* const killVarp = newKillVarp(flp, baseName);
        SvaGraph graph;  // None
        LowerCtx c{flp,
                   senTreep,
                   disableExprp,
                   nullptr,
                   assertp->userType(),
                   assertp->directive(),
                   killVarp,
                   assertp->controlVarp(),
                   graph,
                   false,
                   nullptr,
                   false,
                   false,
                   nullptr};
        c.killEpochp = m_killEpochp;
        c.modp = m_modp;
        AstNodeDType* const groupsDTypep = m_modp->findBasicDType(VBasicDTypeKwd::ASSERT_ATTEMPTS);
        const auto newVarp = [&](const std::string& name, AstNodeDType* dtypep) {
            AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, baseName + name, dtypep};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
            return varp;
        };
        AstVar* const groupsp = newVarp("__groups", groupsDTypep);
        AstVar* const nextp = newVarp("__groupsNext", groupsDTypep);
        AstNodeStmt* combsp = nullptr;
        // Attempts in flight continue while not disabled, killed or aborted
        AstNodeExpr* keepp = disableExprp ? static_cast<AstNodeExpr*>(new AstLogNot{
                                                flp, disableExprp->cloneTreePure(false)})
                                          : new AstConst{flp, AstConst::BitTrue{}};
        // Attempts start while the assertion is on, and not disabled
        AstNodeExpr* const startp
            = new AstLogAnd{flp,
                            newStartOnp(c.controlVarp, flp, c.assertType, c.directiveType,
                                        /*attempts=*/true),
                            keepp->cloneTreePure(false)};
        if (killVarp) {
            c.killCountp = newVarp("__killcount", killVarp->dtypep());
            combsp = AstNode::addNextNull<AstNodeStmt>(
                combsp, new AstAssign{flp, new AstVarRef{flp, c.killCountp, VAccess::WRITE},
                                      newKillCountp(c)});
            keepp = new AstLogAnd{flp, keepp, new AstLogNot{flp, newKilledp(c, c.killCountp)}};
        }
        // A disable rising between clock events aborts the attempts in flight
        AstVar* const abortedp = isAsyncDisable(disableExprp)
                                     ? newVarp("__aborted", m_modp->findBitDType())
                                     : nullptr;
        if (abortedp) {
            keepp = new AstLogAnd{flp, keepp,
                                  new AstLogNot{flp, new AstVarRef{flp, abortedp, VAccess::READ}}};
        }
        // The atom bits, the last the most significant
        AstNodeExpr* atomsp = nullptr;
        for (AstNodeExpr*& atompr : prop.m_atomps) {
            atomsp = atomsp ? new AstConcat{flp, atompr, atomsp} : atompr;
            atompr = nullptr;
        }
        if (!atomsp) atomsp = new AstConst{flp, AstConst::Unsized64{}, 0};
        // An abort accepts or rejects every attempt it does not find disabled or killed, also
        // the one starting (IEEE 1800-2023 16.12.14)
        AstNodeStmt* abortStepp = nullptr;
        AstNodeExpr* abortFirep = nullptr;
        if (abortp) {
            abortFirep = new AstLogAnd{flp, newAbortsFirep(flp, abortp, false),
                                       keepp->cloneTreePure(false)};
            AstNodeExpr* const abortArgsp = new AstVarRef{flp, groupsp, VAccess::READ};
            abortArgsp->addNext(newAbortsFirep(flp, abortp, true));
            abortArgsp->addNext(startp->cloneTreePure(false));
            AstCMethodHard* const callp = newGroupMethodp(
                flp, nextp, VAccess::WRITE, VCMethod::ASSERT_ATTEMPTS_STEP_ABORT, abortArgsp);
            callp->dtypeSetVoid();
            abortStepp = new AstStmtExpr{flp, callp};
        }
        AstNodeExpr* const argsp = new AstVarRef{flp, groupsp, VAccess::READ};
        argsp->addNext(newGroupTablep(flp, prop));
        argsp->addNext(atomsp);
        argsp->addNext(startp);
        argsp->addNext(keepp);
        // Whether a new attempt starts with the fail action on, which an action control applies
        // to from the start of an attempt (IEEE 1800-2023 20.11); of a copy for one action
        // control, as its attempts start under it
        argsp->addNext(m_startGatep
                           ? static_cast<AstNodeExpr*>(new AstConst{flp, AstConst::BitTrue{}})
                           : assertFailOnCond(c.controlVarp, flp, c.assertType, c.directiveType));
        AstCMethodHard* const stepp
            = newGroupMethodp(flp, nextp, VAccess::WRITE, VCMethod::ASSERT_ATTEMPTS_STEP, argsp);
        stepp->dtypeSetVoid();
        AstNodeStmt* stepStmtp = new AstStmtExpr{flp, stepp};
        if (abortFirep) stepStmtp = new AstIf{flp, abortFirep, abortStepp, stepStmtp};
        combsp = AstNode::addNextNull<AstNodeStmt>(combsp, stepStmtp);
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, combsp));
        // Attempts over the limit of the groups are merged, which is reported once
        AstCMethodHard* const commitp
            = newGroupMethodp(flp, groupsp, VAccess::READWRITE, VCMethod::ASSERT_ATTEMPTS_COMMIT,
                              new AstVarRef{flp, nextp, VAccess::READ});
        commitp->dtypeSetBit();
        AstNodeStmt* regsp = newRuntimeWarning(
            flp, commitp,
            "Assertion attempts in flight have too many states to tell apart; merging them,"
            " so results may be incorrect from here on.");
        AstNodeStmt* clearsp = nullptr;
        if (abortedp) {
            regsp->addNext(new AstAssignDly{flp, new AstVarRef{flp, abortedp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitFalse{}}});
            clearsp = new AstAssignDly{flp, new AstVarRef{flp, abortedp, VAccess::WRITE},
                                       new AstConst{flp, AstConst::BitTrue{}}};
        }
        addStateAlways(c, regsp, clearsp);
        emitKillAckNba(c);
        // An attempt whose strong consequent is pending at the end of simulation fails (IEEE
        // 1800-2023 16.12.12, 16.12.13), as many times as the last committed groups hold; so
        // does one of a negated weak consequent, whose operand holds there (F.5.3), but not of a
        // negated strong one, whose operand fails there
        if (prop.m_strong != prop.m_negated && VN_IS(assertp, Assert)) {
            AstVar* const pendingp = newVarp("__pending", m_u32DTypep);
            AstNodeStmt* const stmtsp = new AstAssign{
                flp, new AstVarRef{flp, pendingp, VAccess::WRITE},
                newGroupMethodp(flp, groupsp, VAccess::READ, VCMethod::ASSERT_ATTEMPTS_PENDING)};
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(
                new AstLoopTest{flp, loopp,
                                new AstNeq{flp, new AstVarRef{flp, pendingp, VAccess::READ},
                                           newTypedConstp(flp, m_u32DTypep, 0)}});
            // The attempts counted started with the fail action on, so it is not checked again
            loopp->addStmtsp(newFinalFailp(assertp, /*failOnNow=*/false));
            loopp->addStmtsp(
                new AstAssign{flp, new AstVarRef{flp, pendingp, VAccess::WRITE},
                              new AstSub{flp, new AstVarRef{flp, pendingp, VAccess::READ},
                                         newTypedConstp(flp, m_u32DTypep, 1)}});
            stmtsp->addNext(loopp);
            // Not the attempts a disable or an $assertkill since the last clock event ends; an
            // $assertoff leaves the attempts in flight (IEEE 1800-2023 20.11)
            AstNodeExpr* keepEndp = disableExprp ? static_cast<AstNodeExpr*>(new AstLogNot{
                                                       flp, disableExprp->cloneTreePure(false)})
                                                 : new AstConst{flp, AstConst::BitTrue{}};
            if (killVarp) {
                keepEndp = new AstLogAnd{
                    flp, keepEndp,
                    new AstEq{flp, new AstVarRef{flp, killVarp, VAccess::READ}, newKillCountp(c)}};
            }
            if (abortedp) {
                keepEndp = new AstLogAnd{
                    flp, keepEndp,
                    new AstLogNot{flp, new AstVarRef{flp, abortedp, VAccess::READ}}};
            }
            m_modp->addStmtsp(new AstFinal{flp, new AstIf{flp, keepEndp, stmtsp}});
        }
        if (!m_quiet) V3Stats::addStatSum("Assertions, NFA attempt group properties", 1);
        V3Stats::addStatSum("Assertions, NFA attempt group states",
                            prop.m_antecedent.m_states + prop.m_consequent.m_states);

        SignalSet sigs;
        const auto newCountp
            = [&](VCMethod method) { return newGroupMethodp(flp, nextp, VAccess::READ, method); };
        sigs.threadFailCountp = newCountp(VCMethod::ASSERT_ATTEMPTS_FAILS);
        sigs.requiredStepRejectp = new AstNeq{flp, newCountp(VCMethod::ASSERT_ATTEMPTS_FAILS),
                                              newTypedConstp(flp, m_u32DTypep, 0)};
        sigs.attemptPassCountp = newCountp(VCMethod::ASSERT_ATTEMPTS_PASSES);
        sigs.attemptNonvacuousPassCountp = newCountp(VCMethod::ASSERT_ATTEMPTS_NONVACUOUS_PASSES);
        return sigs;
    }

    // Combine terminal/reject signals into final output expression.
    static AstNodeExpr* assembleResult(AstNodeCoverOrAssert* const assertp, const bool negated,
                                       AstNodeExpr* const matchCondp, const SignalSet& sigs,
                                       AstNodeExpr** const outMatchpp) {
        FileLine* const flp = assertp->fileline();
        const bool isCover = VN_IS(assertp, Cover);
        AstNodeExpr* const terminalActivep = sigs.terminalActivep;
        AstNodeExpr* const rejectBasep = sigs.rejectBasep;
        AstNodeExpr* const throughoutRejectp = sigs.throughoutRejectp;
        AstNodeExpr* const requiredStepRejectp = sigs.requiredStepRejectp;
        // Property negation (IEEE 1800-2023 16.12.1 `not`): invert match/reject.
        if (negated) {
            if (isCover) {
                if (terminalActivep)
                    VL_DO_DANGLING(terminalActivep->deleteTree(), terminalActivep);
                AstNodeExpr* negRejectp = nullptr;
                if (matchCondp && rejectBasep) {
                    negRejectp = new AstLogAnd{flp, rejectBasep,
                                               new AstLogNot{flp, sampledClone(matchCondp)}};
                } else if (rejectBasep) {
                    VL_DO_DANGLING(rejectBasep->deleteTree(), rejectBasep);
                }
                if (throughoutRejectp) negRejectp = orExprs(flp, negRejectp, throughoutRejectp);
                if (requiredStepRejectp)
                    negRejectp = orExprs(flp, negRejectp, requiredStepRejectp);
                return negRejectp ? negRejectp : new AstConst{flp, AstConst::BitFalse{}};
            }
            // Negated assert/assume: output = !match, where a vacuous success is a match.
            AstNodeExpr* matchp = terminalActivep;
            if (matchCondp) matchp = new AstLogAnd{flp, matchp, sampledClone(matchCondp)};
            if (sigs.vacuousp) matchp = new AstLogOr{flp, matchp, sigs.vacuousp};
            if (outMatchpp) {
                // Without a final condition, reaching a terminal is a match, not a rejection
                AstNodeExpr* notPMatchp = nullptr;
                if (matchCondp && rejectBasep) {
                    notPMatchp = new AstLogAnd{flp, rejectBasep->cloneTreePure(false),
                                               new AstLogNot{flp, sampledClone(matchCondp)}};
                }
                if (throughoutRejectp)
                    notPMatchp = orExprs(flp, notPMatchp, throughoutRejectp->cloneTreePure(false));
                if (requiredStepRejectp)
                    notPMatchp
                        = orExprs(flp, notPMatchp, requiredStepRejectp->cloneTreePure(false));
                *outMatchpp = notPMatchp;
            }
            if (throughoutRejectp)
                VL_DO_DANGLING(throughoutRejectp->deleteTree(), throughoutRejectp);
            if (rejectBasep) VL_DO_DANGLING(rejectBasep->deleteTree(), rejectBasep);
            if (requiredStepRejectp)
                VL_DO_DANGLING(requiredStepRejectp->deleteTree(), requiredStepRejectp);
            AstNodeExpr* const resultExprp = new AstLogNot{flp, matchp};
            return resultExprp;
        }
        if (isCover) {
            if (throughoutRejectp)
                VL_DO_DANGLING(throughoutRejectp->deleteTree(), throughoutRejectp);
            if (rejectBasep) VL_DO_DANGLING(rejectBasep->deleteTree(), rejectBasep);
            if (requiredStepRejectp)
                VL_DO_DANGLING(requiredStepRejectp->deleteTree(), requiredStepRejectp);
            if (matchCondp) return new AstLogAnd{flp, terminalActivep, sampledClone(matchCondp)};
            return terminalActivep;
        }
        // Assert/assume: output = !reject
        AstNodeExpr* rejectp = nullptr;
        if (matchCondp && rejectBasep) {
            rejectp
                = new AstLogAnd{flp, rejectBasep, new AstLogNot{flp, sampledClone(matchCondp)}};
        } else if (rejectBasep) {
            VL_DO_DANGLING(rejectBasep->deleteTree(), rejectBasep);
        }
        if (outMatchpp) {
            AstNodeExpr* matchExprp = terminalActivep->cloneTreePure(false);
            if (matchCondp) matchExprp = new AstLogAnd{flp, matchExprp, sampledClone(matchCondp)};
            *outMatchpp = matchExprp;
        }
        if (terminalActivep) VL_DO_DANGLING(terminalActivep->deleteTree(), terminalActivep);
        if (throughoutRejectp) rejectp = orExprs(flp, rejectp, throughoutRejectp);
        if (requiredStepRejectp) rejectp = orExprs(flp, rejectp, requiredStepRejectp);
        if (!rejectp) return new AstConst{flp, AstConst::BitTrue{}};
        AstNodeExpr* const resultExprp = new AstLogNot{flp, rejectp};
        return resultExprp;
    }

    // Lower the copies of an assertion for the actions of one action control, their attempts
    // starting while gatep, not owned, holds, or without a copy if nullptr
    void startGate(AstNodeExpr* gatep, bool quiet) {
        m_startGatep = gatep;
        m_startGated = false;
        m_quiet = quiet;
    }
    // Whether the copy lowered since startGate starts its attempts under its gate
    bool startGated() const { return m_startGated; }
    // The condition an attempt of an assertion starts under: the assertion is on, and of a copy
    // for one action control, that control enables its actions (IEEE 1800-2023 20.11). Of the
    // attempts of the lowering if attempts, else of a condition it also counts them under.
    AstNodeExpr* newStartOnp(AstVar* statep, FileLine* flp, VAssertType type,
                             VAssertDirectiveType directiveType, bool attempts) {
        AstNodeExpr* const onp = assertOnCond(statep, flp, type, directiveType);
        if (!m_startGatep) return onp;
        if (attempts) m_startGated = true;
        return new AstLogAnd{flp, onp, m_startGatep->cloneTreePure(false)};
    }
    // Whether the assertion lowered since the last resetAcksKill ends its attempts on a kill
    bool acksKill() const { return m_acksKill; }
    void itemsOnly(bool flag) { m_itemsOnly = flag; }
    void resetAcksKill() { m_acksKill = false; }
    // The last assertion lowered ends its attempts on a kill itself, see emitKillAckNba
    void setAcksKill() { m_acksKill = true; }
    SvaNfaLowering(AstNodeModule* modp, V3UniqueNames& actionNames, bool mayKill,
                   AstVar* killEpochp)
        : m_modp{modp}
        , m_u32DTypep{modp->findBasicDType(VBasicDTypeKwd::UINT32)}
        , m_actionNames{actionNames}
        , m_mayKill{mayKill}
        , m_killEpochp{killEpochp} {}
    ~SvaNfaLowering() {
        V3Stats::addStatSum("Assertions, NFA delay ring edge visits", m_statDelayRingEdgeVisits);
        V3Stats::addStatSum("Assertions, NFA link edge visits", m_statLinkEdgeVisits);
        V3Stats::addStatSum("Assertions, NFA implied guards omitted", m_statImpliedGuards);
        V3Stats::addStatSum("Assertions, NFA state vertices", m_statVertices);
        V3Stats::addStatSum("Assertions, NFA link signal nodes cloned", m_statLinkCloneNodes);
        V3Stats::addStatSum("Assertions, NFA link signals in temporaries", m_statLinkHoists);
    }

    // Return the statements run by an assertion failing at end of simulation
    // The fail action at the end of simulation, subject to the fail action control there if
    // failOnNow, as of attempts whose start the merged automaton does not tell apart
    AstNodeStmt* newFinalFailp(AstNodeCoverOrAssert* assertp, bool failOnNow = true) {
        FileLine* const flp = assertp->fileline();
        // The fail action replaces the default error (IEEE 1800-2023 16.14.1), unless it has a
        // timing control, which could not resume in a final block (IEEE 1800-2023 9.2.3). A task
        // it calls runs up to its own timing control, which is not checked for, and stops the
        // remaining attempts there.
        AstNodeStmt* const failsp = VN_AS(assertp, Assert)->failsp();
        const bool hasTimingControl = failsp && failsp->existsAndNext([](const AstNode* np) {
            return np->isTimingControl();
        });
        AstNodeStmt* stmtsp;
        if (failsp && !hasTimingControl) {
            stmtsp = V3AssertCommon::cloneAction(failsp, m_actionNames);
            // An NBA, legal in an action block, executes as a blocking assignment in a final
            // block, so FINALDLY does not apply
            stmtsp->foreachAndNext([](AstAssignDly* const dlyp) {
                FileLine* const newfl = new FileLine{dlyp->fileline()};
                newfl->warnOff(V3ErrorCode::FINALDLY, true);
                dlyp->fileline(newfl);
            });
        } else {
            // V3Assert turns the DT_ERROR display into the standard "Assertion failed in %m"
            AstDisplay* const dispp
                = new AstDisplay{flp, VDisplayType::DT_ERROR, "", nullptr, nullptr};
            dispp->fmtp()->timeunit(m_modp->timeunit());
            stmtsp = dispp;
            if (v3Global.opt.stopFail()) stmtsp->addNext(new AstStop{flp, false});
        }
        // Not of attempts started with the fail action on, as of a copy for the fail control
        if (!failOnNow || m_startGated) return stmtsp;
        // Like a failure during simulation, subject to $assertcontrol FailOff
        return newIfAssertFailOn(assertp->controlVarp(), stmtsp, assertp->directive(),
                                 assertp->userType());
    }

    // Return failp run once for each thread pending in the strong vertices at end of
    // simulation, where each thread is one attempt (LowerCtx::exactCounts) and the states count
    // them, or nullptr if a delay ring holds some, as their slots cannot tell attempts apart
    AstNodeStmt* newPendingThreadsFailp(LowerCtx& c, const std::vector<SvaStateVertex*>& vtxps,
                                        AstNodeStmt* failp) {
        FileLine* const flp = c.flp;
        for (size_t i = 0; i < vtxps.size(); ++i) {
            if (!vtxps[i]->datap()->stateVarp || !vtxps[i]->datap()->stateCounts) return nullptr;
        }
        AstNodeExpr* countp = nullptr;
        for (size_t i = 0; i < vtxps.size(); ++i) {
            countp = addCountp(flp, countp, regRead(c, vtxps[i]->datap()->stateVarp));
        }
        // for (remaining = count; remaining != 0; --remaining) failp;
        AstVar* const remainingp
            = new AstVar{flp, VVarType::MODULETEMP, m_names.get("eos"), m_u32DTypep};
        remainingp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(remainingp);
        AstNodeStmt* const stmtsp
            = new AstAssign{flp, new AstVarRef{flp, remainingp, VAccess::WRITE}, countp};
        AstLoop* const loopp = new AstLoop{flp};
        loopp->addStmtsp(
            new AstLoopTest{flp, loopp,
                            new AstNeq{flp, new AstVarRef{flp, remainingp, VAccess::READ},
                                       new AstConst{flp, AstConst::WidthedValue{}, 32, 0}}});
        loopp->addStmtsp(failp);
        loopp->addStmtsp(
            new AstAssign{flp, new AstVarRef{flp, remainingp, VAccess::WRITE},
                          new AstSub{flp, new AstVarRef{flp, remainingp, VAccess::READ},
                                     new AstConst{flp, AstConst::WidthedValue{}, 32, 1}}});
        stmtsp->addNext(loopp);
        return stmtsp;
    }

    // Return failp run once for each attempt pending in the strong vertices at end of
    // simulation, or nullptr if their threads cannot tell the attempts apart. A thread at a
    // fixed offset from the attempt start belongs to the attempt that started that many ticks
    // ago, so the attempts pending are the ages of the threads, each counted once however
    // many vertices hold it. Threads of a vertex without a fixed offset may merge attempts.
    AstNodeStmt* newPendingAttemptsFailp(LowerCtx& c, const std::vector<SvaStateVertex*>& vtxps,
                                         AstNodeStmt* failp) {
        const std::vector<int> offsets = vertexOffsets(c.graph);
        int maxAge = 0;
        // The attempts pending in vertices counting them, without a fixed offset
        AstNodeExpr* countedp = nullptr;
        std::vector<SvaStateVertex*> agedps;
        for (SvaStateVertex* const vtxp : vtxps) {
            const int offset = offsets[vtxp->color()];
            if (offset < 0 && vtxp->m_pendingAttemptThreads && vtxp->datap()->stateCounts) {
                countedp = addCountp(c.flp, countedp, regRead(c, vtxp->datap()->stateVarp));
                continue;
            }
            if (offset < 0) {
                if (countedp) VL_DO_DANGLING(countedp->deleteTree(), countedp);
                return c.exactCounts ? newPendingThreadsFailp(c, vtxps, failp) : nullptr;
            }
            maxAge = std::max(maxAge, offset);
            agedps.push_back(vtxp);
        }
        FileLine* const flp = c.flp;
        AstNodeDType* const u32p = m_u32DTypep;
        const auto newTempp = [&](AstNodeDType* dtypep) {
            AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, m_names.get("eos"), dtypep};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
            return varp;
        };
        const auto u32Const = [&](uint32_t value) {
            return new AstConst{flp, AstConst::WidthedValue{}, 32, value};
        };
        // ages = 0; then for each thread, ages[its age at the next tick] = 1
        AstVar* const agesp
            = newTempp(m_modp->findBitDType(maxAge + 1, maxAge + 1, VSigning::UNSIGNED));
        AstNodeStmt* const stmtsp
            = new AstAssign{flp, new AstVarRef{flp, agesp, VAccess::WRITE},
                            new AstConst{flp, AstConst::WidthedValue{}, maxAge + 1, 0}};
        const auto setAgep = [&](AstNodeExpr* agep) {
            return new AstAssign{
                flp, new AstSel{flp, new AstVarRef{flp, agesp, VAccess::WRITE}, agep, 1},
                new AstConst{flp, AstConst::BitTrue{}}};
        };
        for (SvaStateVertex* const vtxp : agedps) {
            const int offset = offsets[vtxp->color()];
            // A state or slot holds a thread bit or a thread count
            if (AstVar* const statep = vtxp->datap()->stateVarp) {
                AstNodeExpr* const condp
                    = new AstRedOr{flp, new AstVarRef{flp, statep, VAccess::READ}};
                stmtsp->addNext(new AstIf{flp, condp, setAgep(u32Const(offset))});
                continue;
            }
            // The slot written k ticks ago, k = 1..size, at (idx + size - k) % size, holds the
            // attempt of age offset - size + k. A clear leaves the slots, but restarts idx and
            // wrapped, so only the slots written since are held.
            const uint32_t size = vtxp->m_delayRingSize;
            AstVar* const kp = newTempp(u32p);
            stmtsp->addNext(
                new AstAssign{flp, new AstVarRef{flp, kp, VAccess::WRITE}, u32Const(1)});
            AstLoop* const loopp = new AstLoop{flp};
            loopp->addStmtsp(new AstLoopTest{
                flp, loopp,
                new AstLte{flp, new AstVarRef{flp, kp, VAccess::READ}, u32Const(size)}});
            AstNodeExpr* const idxp = new AstModDiv{
                flp,
                new AstSub{
                    flp,
                    new AstAdd{flp, regRead(c, vtxp->datap()->delayRingIdxVarp), u32Const(size)},
                    new AstVarRef{flp, kp, VAccess::READ}},
                u32Const(size)};
            AstNodeExpr* const heldp
                = new AstLogOr{flp, regRead(c, vtxp->datap()->delayRingWrappedVarp),
                               new AstLte{flp, new AstVarRef{flp, kp, VAccess::READ},
                                          regRead(c, vtxp->datap()->delayRingIdxVarp)}};
            AstNodeExpr* const slotp
                = new AstLogAnd{flp, heldp, new AstRedOr{flp, delayRingSlot(flp, vtxp, idxp)}};
            AstNodeExpr* const agep = new AstAdd{flp, new AstVarRef{flp, kp, VAccess::READ},
                                                 u32Const(static_cast<uint32_t>(offset) - size)};
            loopp->addStmtsp(new AstIf{flp, slotp, setAgep(agep)});
            loopp->addStmtsp(new AstAssign{
                flp, new AstVarRef{flp, kp, VAccess::WRITE},
                new AstAdd{flp, new AstVarRef{flp, kp, VAccess::READ}, u32Const(1)}});
            stmtsp->addNext(loopp);
        }
        // for (remaining = $countones(ages) + counted; remaining != 0; --remaining) failp;
        AstVar* const remainingp = newTempp(u32p);
        stmtsp->addNext(new AstAssign{
            flp, new AstVarRef{flp, remainingp, VAccess::WRITE},
            countedp
                ? addCountp(flp, new AstCountOnes{flp, new AstVarRef{flp, agesp, VAccess::READ}},
                            countedp)
                : new AstCountOnes{flp, new AstVarRef{flp, agesp, VAccess::READ}}});
        AstLoop* const loopp = new AstLoop{flp};
        loopp->addStmtsp(new AstLoopTest{
            flp, loopp,
            new AstNeq{flp, new AstVarRef{flp, remainingp, VAccess::READ}, u32Const(0)}});
        loopp->addStmtsp(failp);
        loopp->addStmtsp(new AstAssign{
            flp, new AstVarRef{flp, remainingp, VAccess::WRITE},
            new AstSub{flp, new AstVarRef{flp, remainingp, VAccess::READ}, u32Const(1)}});
        stmtsp->addNext(loopp);
        return stmtsp;
    }

    // Lower NFA graph to synthesizable AstAlways blocks and raw result signals.
    // Links are combinational; Edges are registered (NBA).
    SignalSet lower(AstNodeCoverOrAssert* const assertp, SvaGraph& graph,
                    AstSenTree* const senTreep, AstNodeExpr* const matchCondp,
                    AstNodeExpr* const disableExprp, const bool needThreadFailCount,
                    const bool needRejectCount, const bool needSuccessCount,
                    const bool exactCounts, const AstAbortOn* const exactAbortp,
                    const bool countAttempts, const bool trackAntecedentEnd,
                    const bool countAttemptPasses, AstNodeExpr* const vacuousTriggerp) {
        FileLine* const flp = assertp->fileline();
        UASSERT_OBJ(!graph.m_lowered, assertp, "NFA graph lowered more than once");
        graph.m_lowered = true;
        AstCover* const coverp = VN_CAST(assertp, Cover);
        const bool isSeqEvent = coverp && coverp->isSeqEvent();
        const VAssertType assertType
            = isSeqEvent ? VAssertType{VAssertType::INTERNAL} : assertp->userType();
        const VAssertDirectiveType directiveType
            = isSeqEvent ? VAssertDirectiveType{VAssertDirectiveType::INTERNAL}
                         : assertp->directive();
        const std::string baseName = m_names.get("");

        // Number vertices with sequential colors for array indexing.
        int N = 0;
        for (V3GraphVertex& vtxr : graph.m_graph.vertices()) { vtxr.color(N++); }
        std::vector<SvaStateVertex*> vtx(N, nullptr);
        for (V3GraphVertex& vtxr : graph.m_graph.vertices()) {
            vtx[vtxr.color()] = static_cast<SvaStateVertex*>(&vtxr);
        }

        // Allocate per-vertex lowering data (stored via V3GraphVertex::userp()).
        std::vector<SvaVertexData> vertexData(N);
        for (int i = 0; i < N; ++i) vtx[i]->userp(&vertexData[i]);

        // A wait ring of `##[M:$] b` counts its attempts to run the pass action of each, or to
        // count each covered, and then ends them on the match of b, as each succeeds
        std::vector<bool> countedWaits(N);
        if (countAttemptPasses || countAttempts) {
            for (int i = 0; i < N; ++i) {
                if (vtx[i]->m_delayRingClearCondp || !waitMergep(graph, vtx[i], matchCondp)) {
                    continue;
                }
                countedWaits[i] = true;
                vtx[i]->m_delayRingClearCondp = matchCondp->cloneTreePure(false);
            }
        }

        // Identify registered vertices (targets of clocked edges).
        for (int i = 0; i < N; ++i) {
            for (const V3GraphEdge& edger : vtx[i]->outEdges()) {
                const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                const int toIdx = tedger.toVtxp()->color();
                if (tedger.m_consumesCycle && tedger.toVtxp() != graph.m_matchVertexp
                    && !tedger.toVtxp()->m_isRejectSink) {
                    vtx[toIdx]->datap()->needsReg = true;
                }
            }
        }

        // A packed range ring can emit several live endpoints without needing per-slot counts.
        // Widen only a ring whose input can already carry multiplicity.
        std::vector<bool> ringNeedsMultiplicity(N);
        const bool countMatches = countsMatches(assertp);
        if (countMatches) {
            std::vector<bool> stateMayHaveMultiplicity(N);
            std::vector<int> multiplicityWork;
            for (int i = 0; i < N; ++i) {
                const bool multipleInputs = vtx[i]->inEdges().size() > 1;
                const bool isRing = vtx[i]->m_delayRingSize;
                ringNeedsMultiplicity[i] = isRing && multipleInputs;
                const bool startsMultiplicity = isRing
                                                    ? !vtx[i]->m_isFixedDelayRing
                                                    : multipleInputs && !vtx[i]->datap()->needsReg;
                if (startsMultiplicity) {
                    stateMayHaveMultiplicity[i] = true;
                    multiplicityWork.push_back(i);
                }
            }
            for (size_t wi = 0; wi < multiplicityWork.size(); ++wi) {
                for (const V3GraphEdge& edger : vtx[multiplicityWork[wi]]->outEdges()) {
                    const SvaTransEdge& tedger = static_cast<const SvaTransEdge&>(edger);
                    const int ti = tedger.toVtxp()->color();
                    const bool isRing = vtx[ti]->m_delayRingSize;
                    if (isRing) ringNeedsMultiplicity[ti] = true;
                    // Match and reject sinks have no outgoing edges, so they stop naturally.
                    const bool stopsMultiplicity = !isRing && vtx[ti]->datap()->needsReg;
                    if (stateMayHaveMultiplicity[ti] || stopsMultiplicity) { continue; }
                    stateMayHaveMultiplicity[ti] = true;
                    multiplicityWork.push_back(ti);
                }
            }
        }

        const bool asyncDisable = isAsyncDisable(disableExprp);
        // Registers cleared on a rising disable are also written by their clocked block.
        FileLine* const regFlp = asyncDisable ? new FileLine{flp} : flp;
        if (asyncDisable) regFlp->warnOff(V3ErrorCode::MULTIDRIVEN, true);

        AstVar* const killVarp = newKillVarp(flp, baseName);
        for (int i = 0; i < N; ++i) {
            if (vtx[i]->m_isAndCombiner) {
                if (vtx[i]->m_andAligned) continue;
                const std::string base = baseName + "__a" + std::to_string(i);
                AstVar* const lp = new AstVar{regFlp, VVarType::MODULETEMP, base + "_doneL",
                                              m_modp->findBitDType()};
                lp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(lp);
                vtx[i]->datap()->doneLVarp = lp;
                AstVar* const rp = new AstVar{regFlp, VVarType::MODULETEMP, base + "_doneR",
                                              m_modp->findBitDType()};
                rp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(rp);
                vtx[i]->datap()->doneRVarp = rp;
                continue;
            }
            if (vtx[i]->m_delayRingSize) {
                const std::string base = baseName + "__d" + std::to_string(i);
                const bool storesCounts
                    = (countMatches && ringNeedsMultiplicity[i]) || exactCounts || countedWaits[i];
                AstNodeDType* ringDTypep = nullptr;
                if (storesCounts) {
                    // int unsigned ring [size];
                    ringDTypep = new AstUnpackArrayDType{
                        flp, m_u32DTypep,
                        new AstRange{flp, static_cast<int>(vtx[i]->m_delayRingSize - 1), 0}};
                    v3Global.rootp()->typeTablep()->addTypesp(ringDTypep);
                } else {
                    // bit [size-1:0] ring;
                    ringDTypep = m_modp->findBitDType(vtx[i]->m_delayRingSize,
                                                      vtx[i]->m_delayRingSize, VSigning::UNSIGNED);
                }
                AstVar* const ringp
                    = new AstVar{flp, VVarType::MODULETEMP, base + "_ring", ringDTypep};
                ringp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(ringp);
                vtx[i]->datap()->delayRingVarp = ringp;
                vtx[i]->datap()->delayRingCounts = storesCounts;
                AstVar* const headp
                    = new AstVar{flp, VVarType::MODULETEMP, base + "_head",
                                 storesCounts ? m_u32DTypep : m_modp->findBitDType()};
                headp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(headp);
                vtx[i]->datap()->delayRingHeadVarp = headp;
                // int unsigned idx;
                AstVar* const idxp
                    = new AstVar{regFlp, VVarType::MODULETEMP, base + "_idx", m_u32DTypep};
                idxp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(idxp);
                vtx[i]->datap()->delayRingIdxVarp = idxp;
                // int unsigned live_count;
                AstVar* const liveCountVarp
                    = new AstVar{regFlp, VVarType::MODULETEMP, base + "_liveCount", m_u32DTypep};
                liveCountVarp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(liveCountVarp);
                vtx[i]->datap()->delayRingLiveCountVarp = liveCountVarp;
                AstVar* const wrappedp = new AstVar{regFlp, VVarType::MODULETEMP,
                                                    base + "_wrapped", m_modp->findBitDType()};
                wrappedp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(wrappedp);
                vtx[i]->datap()->delayRingWrappedVarp = wrappedp;
                continue;
            }
            if (!vtx[i]->datap()->needsReg) continue;
            if (vtx[i] == graph.m_startVertexp || vtx[i]->m_isMatch) continue;
            const std::string varName = baseName + "__s" + std::to_string(i);
            // A wait of attempts pending at the end of simulation counts them, to fail each
            const bool counts
                = exactCounts || (vtx[i]->m_strongPending && vtx[i]->m_pendingAttemptThreads);
            AstVar* const varp = new AstVar{regFlp, VVarType::MODULETEMP, varName,
                                            counts ? m_u32DTypep : m_modp->findBitDType()};
            vtx[i]->datap()->stateCounts = counts;
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
            vtx[i]->datap()->stateVarp = varp;
        }

        m_statVertices += vtx.size();

        // Build lowering context for phase sub-functions.
        LowerCtx c{
            flp,           senTreep,           disableExprp,           matchCondp,     assertType,
            directiveType, killVarp,           assertp->controlVarp(), graph,          exactCounts,
            exactAbortp,   trackAntecedentEnd, countAttemptPasses,     vacuousTriggerp};
        c.killEpochp = m_killEpochp;
        c.modp = m_modp;
        c.inlineKill = killVarp && (v3Global.opt.hierChild() || !v3Global.opt.libCreate().empty());
        c.countRunsItems = countMatches && hasOperandMatchItems(assertp->propp());
        c.itemsOnly = m_itemsOnly;

        // Phase 1: Resolve combinational Links.
        AstNodeExpr* const triggerExprp
            = isSeqEvent ? new AstConst{flp, AstConst::BitTrue{}}
                         : newStartOnp(assertp->controlVarp(), flp, assertp->userType(),
                                       assertp->directive(), /*attempts=*/true);
        runMatchItemsOnce(c, triggerExprp, countMatches);
        // The match items of the Links left with them, of an automaton running its match items
        // only, whose copies would be in its outputs only, see runLinkItems; owned
        std::vector<std::pair<const SvaStateVertex*, AstNodeExpr*>> linkItems;
        if (c.itemsOnly) {
            for (V3GraphVertex& vtxr : c.graph.m_graph.vertices()) {
                for (V3GraphEdge& edger : vtxr.outEdges()) {
                    SvaTransEdge& tedger = static_cast<SvaTransEdge&>(edger);
                    if (tedger.m_consumesCycle || !tedger.m_condp
                        || !hasMatchItems(tedger.m_condp)) {
                        continue;
                    }
                    linkItems.emplace_back(tedger.fromVtxp(), tedger.m_condp);
                    c.linkItemSrcps.push_back(tedger.fromVtxp());
                    tedger.m_condp = withoutMatchItemsp(tedger.m_condp);
                }
            }
        }
        resolveLinks(c, triggerExprp, countMatches);
        runLinkItems(c, linkItems);
        runLinkItems(c, c.andItems);
        VL_DO_DANGLING(triggerExprp->deleteTree(), triggerExprp);

        // Phase 2/2b/2c: Emit NBA register updates and in-place delay-ring writes.
        emitStateRegisterNba(c);
        emitDelayRingUpdates(c, countMatches);
        emitAndCombinerDoneLatchNba(c);

        // Phase 3/3a/3b: Compute terminal match/reject signals (cleans up stateSig).
        SignalSet sigs = computeSignals(c, needThreadFailCount, needRejectCount, needSuccessCount,
                                        countMatches, countAttempts);
        sigs.matchCondNoItemsp = c.ownedMatchCondp;

        // Strong s_always[m:n] end-of-simulation liveness: if any state of an attempt
        // is still set at $finish, the universal-quantifier window never completed
        // (IEEE 1800-2023 16.12.11 strong semantics). Fire the assertion failure
        // from a final block, once for each attempt pending.
        // pending = |{strong state registers, strong delay live counts != 0};
        AstNodeExpr* pendingp = nullptr;
        std::vector<SvaStateVertex*> strongVtxps;
        for (int i = 0; i < N; ++i) {
            if (!vtx[i]->m_strongPending) continue;
            AstNodeExpr* pendingExprp = nullptr;
            if (vtx[i]->datap()->stateVarp) {
                pendingExprp = regRead(c, vtx[i]->datap()->stateVarp);
            } else if (vtx[i]->m_delayRingSize) {
                pendingExprp
                    = delayRingHasLiveThreadsp(c, vtx[i]->datap()->delayRingLiveCountVarp);
            } else {
                continue;
            }
            strongVtxps.push_back(vtx[i]);
            if (!pendingp) {
                pendingp = pendingExprp;
            } else {
                pendingp = new AstLogOr{flp, pendingp, pendingExprp};
            }
        }
        if (pendingp) {
            AstCExpr* const assertOnp
                = new AstCExpr{flp, AstCExpr::Pure{}, "vlSymsp->_vm_contextp__->assertOn()", 1};
            assertOnp->assertCtl(true);
            AstNodeExpr* const condp = new AstLogAnd{flp, assertOnp, pendingp};
            AstNodeStmt* const failp = newFinalFailp(assertp);
            AstNodeStmt* stmtsp = newPendingAttemptsFailp(c, strongVtxps, failp);
            if (!stmtsp) stmtsp = failp;
            m_modp->addStmtsp(new AstFinal{flp, new AstIf{flp, condp, stmtsp}});
        }

        if (c.regReadsp) {
            m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, c.regReadsp));
        }
        emitKillAckNba(c);

        // Clear userp on every vertex before vertexData is destroyed.
        for (int i = 0; i < N; ++i) vtx[i]->userp(nullptr);
        return sigs;
    }
};

//######################################################################
// Subtree sizes

// Number the nodes of a property in walk order, the operands of each parallel operator in order,
// and count the nodes of each subtree, so the smaller operand of a parallel operator can be walked
// first
class AssertNfaSizeVisitor final : public VNVisitorConst {
public:
    struct Size final {
        size_t ordinal;  // Number of the node in walk order
        size_t count;  // Nodes in its subtree
    };

private:
    std::unordered_map<const AstNode*, Size>& m_sizes;  // Of each node
    size_t& m_countr;  // Nodes numbered so far
    void setSize(const AstNode* const nodep, const size_t ordinal) {
        const bool inserted = m_sizes.emplace(nodep, Size{ordinal, m_countr - ordinal}).second;
        UASSERT_OBJ(inserted, nodep, "Node numbered twice");
    }
    // A match item is walked with its subsequence before its statements, the order in which an
    // unassigned read in an assigned value is reported
    void visit(AstExprStmt* nodep) override {
        const size_t ordinal = m_countr++;
        iterateAndNextConstNull(nodep->resultp());
        iterateAndNextConstNull(nodep->stmtsp());
        setSize(nodep, ordinal);
    }
    void visit(AstNode* nodep) override {
        const size_t ordinal = m_countr++;
        iterateChildrenConst(nodep);
        setSize(nodep, ordinal);
    }

public:
    AssertNfaSizeVisitor(AstNode* const nodep, std::unordered_map<const AstNode*, Size>& sizes,
                         size_t& countr)
        : m_sizes{sizes}
        , m_countr{countr} {
        iterateConst(nodep);
    }
};

//######################################################################
// Match item lowering

// What functions and tasks do, for the whole pass, which makes and deletes no function or task
struct AssertNfaFTaskInfo final {
    // What each does, also through those it calls, as AssertNfaMatchItemVisitor::FTASK_* bits
    std::unordered_map<const AstNodeFTask*, uint8_t> uses;
    // What the body of each does itself, not through those it calls, found once
    struct Access final {
        uint8_t uses = 0;  // FTASK_* bits of the body alone
        std::vector<const AstNodeFTask*> calleeps;  // Called other than dynamically dispatched
        std::vector<const AstNodeFTaskRef*> dispatchps;  // Dynamically dispatched calls
        std::vector<const AstVar*> writtenps;  // Variables keeping their value written
        std::vector<const AstVar*> readps;  // Variables keeping their value read
    };
    std::unordered_map<const AstNodeFTask*, Access> access;
    // The variables keeping their value each writes and reads, also through those it calls
    // other than dynamically dispatched, unknown if more than MAX_STATE_VARS of either, or if a
    // dynamically dispatched call it makes may write one
    struct StateVars final {
        std::vector<const AstVar*> writtenps;
        std::vector<const AstVar*> readps;
        bool unknown = false;
    };
    std::unordered_map<const AstNodeFTask*, StateVars> stateVars;
    size_t statStateVarsUnknown = 0;  // Summaries over the limit, for V3Stats
    // Class methods by name with their classes, and the class of each, made on first use
    std::unordered_map<std::string, std::vector<std::pair<AstNodeFTask*, const AstClass*>>>
        methods;
    std::unordered_map<const AstNodeFTask*, const AstClass*> methodClasses;
    // The classes directly extending or implementing each class, made on first use
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> subclasses;
    size_t dispatchDepth = 0;  // Dynamically dispatched calls whose uses are being found
    // What the methods of a name in each class and in those deriving from it do, as uses, for the
    // classes with such a method in or below them
    struct NameUses final {
        std::unordered_map<const AstClass*, uint8_t> classBits;
        size_t done = 0;  // Methods of the name taken, in classBits unless pending
        bool taking = false;  // Methods of the name being taken
        // Methods taken whose uses are being found, of a recursion
        std::unordered_set<const AstNodeFTask*> pending;
        // Uses of the methods of the name in a class and in those deriving from it, found while
        // methods of the name were being taken or pending
        std::unordered_map<const AstClass*, uint8_t> subtreeBits;
    };
    std::unordered_map<std::string, NameUses> classUses;
    // Methods taken while their uses were being found, added to their name on being found
    struct Deferred final {
        NameUses* nameUsesp;  // Stable, as rehashing classUses does not move its elements
        AstNodeFTask* ftaskp;
        const AstClass* classp;
    };
    std::unordered_map<const AstNodeFTask*, Deferred> deferred;
    std::unordered_set<const AstNodeFTask*> inProgress;  // Uses being found, of a recursion
    bool classesMade = false;
    // Variables of functions and tasks accessed outside them, made on first use
    std::unordered_set<const AstVar*> externalLocals;
    bool externalLocalsMade = false;
};

// Lower the local variable assignments of match items (IEEE 1800-2023 16.10) before NFA
// construction, as the NFA keeps no per-attempt storage. The property is walked forward in
// time, keeping the latest value assigned to each local variable and the cycle it was assigned
// in. Assignments of one match item take effect in list order at the end of its subsequence, so
// a reassignment applies from there on. Each value read is computed every cycle into a module
// temp, its own reads lowered the same way, and a read becomes $past of the temp delayed to the
// cycle of the read; the assignment is removed. The block of a value reading the time, also
// through a function it calls, is marked to follow the time (see V3Sampled). As a value is so
// computed every evaluation, an impure value, also one calling a function drawing a random
// value, is instead evaluated at its read, which must be its only one, made unconditionally in
// the cycle of its assignment, of which it must be the only match item assignment or
// subroutine call to keep their order, after no condition that may be false, as the read may be
// evaluated by an attempt not reaching it, and is otherwise reported as unsupported. The read
// evaluates it once on a clock tick, also where the outcomes are counted again (see
// evaluateImpureOnce). As for an impure boolean of a consequent, the read may still be evaluated
// at a clock tick no attempt reaches it in, as the SIDEEFFECT warning reports. A random
// function call in a value is drawn by $past of its own call, with a history of its own, so the
// temp has an input changing every cycle, and each assignment draws its own value.
// A value is only tracked along a single thread of fixed cycle delays, so its read is a
// constant number of cycles after its assignment. Each operand of a composite sequence
// operator is walked as a thread of its own, in an operand walk of its own: an operand of 'and',
// 'intersect' or 'or' starts with the variables assigned before the operator, and the
// variables flowing out of the operator follow IEEE 1800-2023 16.10. A thread is summarized by
// its effect on each variable it assigns: the variable's state at its end, met with the state
// at its entry for a variable flowing out of only one operand of 'or'. The summary of an
// operand of a sequential operator is concatenated to the summary of its thread before it; the
// smaller operand of a parallel operator is walked first, its changes undone after it, and its
// summary merged into the other's, a variable only the other assigns being met with its
// incoming state after 'or' by a single epoch. A concatenation iterates the summary with fewer
// effects, and a parallel merge the summary of the operand with fewer nodes. Either way a
// summary receiving an effect holds all effects of the one it came from, and covers at least
// twice the nodes or holds at least twice the effects, so an effect moves a logarithmic number
// of times. A read of a value live at a range delay or at a composite operator, and a read of a
// variable an operand of a composite operator assigned, are reported as unsupported; a read with
// no assignment before it on its thread is an error. Only the instance copies of declared local
// variables are tracked, so an assignment to any other variable, e.g. a temporary made by
// V3Width, stays in place.
class AssertNfaMatchItemVisitor final : public VNVisitor {
    // What a function or task does, also through those it calls
    static constexpr uint8_t FTASK_READS_TIME = 1;  // Reads the time
    static constexpr uint8_t FTASK_DRAWS_RANDOM = 2;  // Draws a random value
    // Has side effects through an override a dynamically dispatched call may call, which the
    // purity of the call does not show
    static constexpr uint8_t FTASK_IMPURE = 4;
    using VarSet = std::unordered_set<const AstVar*>;
    static constexpr uint8_t FTASK_WRITES_STATE = 8;  // Writes a variable kept between calls
    static constexpr uint8_t FTASK_ALL
        = FTASK_READS_TIME | FTASK_DRAWS_RANDOM | FTASK_IMPURE | FTASK_WRITES_STATE;
    // Most dynamically dispatched calls nested in finding what they do, bounding the recursion
    static constexpr size_t MAX_DISPATCH_DEPTH = 64;
    // Most variables keeping their value written, or read, by one function or task and those it
    // calls whose writes and reads are told apart, far above any written by hand
    static constexpr size_t MAX_STATE_VARS = 1024;

    // TYPES
    struct Value final {
        AstNodeExpr* exprp;  // Assigned value, its reads already lowered
        AstVar* tempp;  // Temp computing the value every cycle, made at the first read
        uint32_t cycle;  // Cycle of the walk it was assigned in
        bool inAntecedent;  // Assigned in the antecedent of an implication
        size_t ordinal;  // Number of its assignment in walk order
        bool timed;  // Reads the time, also through a function it calls
        bool impure;  // Has side effects, so is evaluated at its only read, not by a temp
        const char* kindp;  // What makes it impure, for messages
    };
    struct Untimed final {
        AstNode* nodep;  // Range delay or composite operator the value was live at
        const char* whatp;  // What nodep is
        bool fromAntecedent;  // A value assigned in the antecedent was live at nodep
    };
    // The state of a variable at a point of a thread whose value is not tracked
    struct State final {
        enum Kind : uint8_t {
            UNASSIGNED,  // Not assigned, or blocked
            UNTIMED,  // Its value was live at an untimed node in operand walk 'operand'
            UNTRACKED  // Assigned in an operand of a composite operator
        };
        Kind kind;
        uint32_t operand;  // If UNTIMED, the operand walk its value became untimed in
        Untimed untimed;  // If UNTIMED, the untimed node
    };
    // The effect of a subtree on a variable: its state at the end of the subtree is 'value', met
    // with its state at the entry of the subtree if 'meetIn' (IEEE 1800-2023 16.10 'or')
    struct Effect final {
        bool meetIn;  // 'value' is met with the incoming state
        State value;  // State at the end, or met with the incoming state
        State in;  // State at the entry of the subtree
        uint64_t epoch;  // When set; it is 'meetIn' if before its summary's 'meetInEpoch'
    };
    // The effects of a subtree on the variables it assigns
    struct Summary final {
        std::unordered_map<const AstVar*, Effect> effects;  // Of each variable it assigns
        uint64_t meetInEpoch = 0;  // Effects set before are met with the incoming state
    };
    // The summary holding a variable's effect, before a change undone after its operand
    struct Change final {
        const AstVar* varp;  // Variable changed
        Summary* summaryp;  // Summary holding its effect before, nullptr if none
    };
    // Reads of an impure value
    struct ImpureReads final {
        uint32_t count;  // Number of reads
        const AstExprStmt* itemp;  // Match item assigning the value
        const char* kindp;  // What makes it impure, for messages
    };
    // Match items in a cycle
    struct CycleItems final {
        uint32_t count = 0;  // Number of assignments and subroutine calls
        const char* impureKindp = nullptr;  // Kind of an impure value among them, if any
    };
    // A temp computing a value every cycle
    struct Temp final {
        AstVar* varp;  // The temp, named after the walk
        AstNodeExpr* exprp;  // Value it computes
        AstAlways* alwaysp;  // Block computing it
    };

    // STATE
    AstNodeModule* const m_modp;  // Module to receive the value temps
    std::vector<AstNodeExpr*> m_impureReadps;  // Reads of impure values, see evaluateImpureOnce
    AstVar* m_epochp = nullptr;  // Count of the clock events, see evaluateImpureOnce
    V3UniqueNames& m_tempNames;  // Value temp names
    std::unordered_map<const AstVar*, Value> m_values;  // Live value of each assigned variable
    // Summary holding each variable's effect at this point, if any: its state not in m_values.
    // An effect is looked up by its variable in the summary, which is never deleted during the
    // walk, so neither this nor a saved change ever refers to a deleted summary.
    std::unordered_map<const AstVar*, Summary*> m_summaryps;
    std::vector<Change> m_changes;  // Changes of m_summaryps to undo after their operands
    std::unique_ptr<Summary> m_summaryp{new Summary};  // Summary of the thread walked
    std::vector<std::unique_ptr<Summary>> m_mergedSummaryps;  // Merged into another, now empty
    uint64_t m_epoch = 0;  // Last effect epoch
    std::vector<bool> m_operandWalking{true};  // Whether each operand walk is still walking
    std::unordered_map<const AstNode*, AssertNfaSizeVisitor::Size> m_sizes;  // Of each node
    // Value temps, by the walk order of their assignments, added to the module after the walk,
    // as the operands of a parallel operator may be walked out of order
    std::map<size_t, Temp> m_temps;
    std::map<size_t, AstNodeExpr*> m_valueps;  // Removed values, by walk order
    // Reads of each impure value, by walk order
    std::map<size_t, ImpureReads> m_impureReads;
    // Match items by cycle, as an impure value evaluated at its read may not keep their order
    // (IEEE 1800-2023 16.10). By the cycle of the walk, that of an attempt as an impure value is
    // only in a property of a single thread of fixed cycle delays.
    std::unordered_map<uint32_t, CycleItems> m_cycleItems;
    AssertNfaFTaskInfo& m_ftaskInfo;  // What functions and tasks do, for the whole pass
    std::vector<AstAlways*> m_alwaysps;  // Blocks computing the value temps
    // Match items left without statements, replaced by their subsequence after the walk, as
    // a replacement during the walk would be iterated again
    std::vector<AstExprStmt*> m_emptyItemps;
    std::vector<AstRand*>* m_randpsp = nullptr;  // Random function calls of the value walked
    bool m_conditional = false;  // In an operand that may not be evaluated
    bool m_readsImpure = false;  // The value walked reads an impure value
    bool m_inItems = false;  // Lowering the statements of a match item
    // The property has an operator walked other than as a single thread of fixed cycle delays,
    // so the cycle of the walk is not that of an attempt
    bool m_parallel = false;
    // A condition walked before may be false, so a match item from here may not be reached by
    // every attempt
    bool m_guarded = false;
    uint32_t m_cycle = 0;  // Current cycle of the walk, only ever increasing
    // The walk is still on the single thread of fixed cycle delays from the attempt start, so
    // m_cycle is the cycle of the attempt
    bool m_attemptTimed = true;
    // Values assigned on that thread, untimed since, by variable: read per attempt
    // (SvaAttemptLocal) by the lowering per attempt
    std::unordered_map<const AstVar*, Value> m_attemptValues;
    uint32_t m_operand = 0;  // Operand walk walking: an operand of a composite operator
    uint32_t m_undoDepth = 0;  // Number of operands walked whose changes are undone
    bool m_operandStart = false;  // Next node visited is an operand of a composite operator
    bool m_inConsequent = false;  // In the consequent of an implication
    bool m_inOperand = false;  // In an operand of a non-sequential operator
    bool m_failed = false;  // An error was found
    const bool m_probe = false;  // Only finding whether the lowering is unsupported
    const AstNode* m_unsupportedp = nullptr;  // First unsupported construct found, reported after
    std::string m_unsupportedMsg;  // Its message
    size_t m_statValues = 0;  // Values lowered
    size_t m_statReads = 0;  // Reads of values lowered
    size_t m_statTemps = 0;  // Value temps made
    size_t m_statImpureTemps = 0;  // Impure value reads evaluated once on a tick
    size_t m_statTimedTemps = 0;  // Value temps following the time
    size_t m_statWork = 0;  // Nodes visited and references inspected
    size_t m_statFlow = 0;  // Nodes numbered, and effects looked up, set, merged and undone

    // METHODS
    // The live values reach a node from which their cycle is unknown; a later read is reported
    void untimeValues(AstNode* const nodep, const char* const whatp) {
        bool fromAntecedent = false;
        for (const auto& itr : m_values) fromAntecedent |= itr.second.inAntecedent;
        for (const auto& itr : m_values) {
            setState(itr.first,
                     State{State::UNTIMED, m_operand, Untimed{nodep, whatp, fromAntecedent}});
            if (m_attemptTimed && !itr.second.impure) {
                m_attemptValues[itr.first] = itr.second;
            } else {
                m_attemptValues.erase(itr.first);
            }
        }
        m_values.clear();
        m_attemptTimed = false;
    }
    // Read nodep, of an untimed value, per attempt if it was assigned on the single thread of
    // fixed cycle delays from the attempt start and is not reassigned since (see
    // SvaAttemptLocal); false if it is not
    bool readPerAttempt(AstVarRef* const nodep, const Untimed& untimedr) {
        // A value is computed every cycle, not for an attempt
        if (m_inItems) return false;
        const auto it = m_attemptValues.find(nodep->varp());
        if (it == m_attemptValues.end() || !s_attemptLocalsp) return false;
        if (m_probe) return true;
        // A variable reassigned since has its new value or state instead
        Value& valuer = it->second;
        AstVar* const tempp = valueTempp(valuer);
        FileLine* const flp = nodep->fileline();
        AstVar* const markerp
            = new AstVar{flp, VVarType::MODULETEMP, m_tempNames.get(nodep), nodep->dtypep()};
        m_modp->addStmtsp(markerp);
        s_attemptLocalsp->emplace(markerp, SvaAttemptLocal{tempp, valuer.cycle, untimedr.nodep,
                                                           untimedMessage(untimedr)});
        ++m_statReads;
        nodep->replaceWith(new AstVarRef{flp, markerp, VAccess::READ});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // The state of a variable, with an untimed value of an operand walk ended untracked
    State normalized(const State& stater) const {
        if (stater.kind != State::UNTIMED || m_operandWalking[stater.operand]) return stater;
        return State{State::UNTRACKED, 0, Untimed{}};
    }
    // The state of a variable assigned on either of two threads (IEEE 1800-2023 16.10 'or')
    static State meet(const State& ar, const State& br) {
        if (ar.kind == State::UNASSIGNED) return ar;
        if (br.kind == State::UNASSIGNED) return br;
        return State{State::UNTRACKED, 0, Untimed{}};
    }
    // An effect as set, or met with the incoming state if set before its summary's meetInEpoch
    static Effect effectOf(const Summary& summaryr, const Effect& effectr) {
        Effect effect = effectr;
        effect.meetIn |= effect.epoch < summaryr.meetInEpoch;
        if (effect.value.kind == State::UNASSIGNED) effect.meetIn = false;
        return effect;
    }
    // The state of a variable at this point, its value not in m_values
    State stateOf(const AstVar* const varp) {
        ++m_statFlow;
        const auto it = m_summaryps.find(varp);
        if (it == m_summaryps.end()) return State{State::UNASSIGNED, 0, Untimed{}};
        const Summary& summaryr = *it->second;
        const auto effectIt = summaryr.effects.find(varp);
        UASSERT_OBJ(effectIt != summaryr.effects.end(), varp,
                    "Summary not holding the variable's effect");
        const Effect effect = effectOf(summaryr, effectIt->second);
        return effect.meetIn ? meet(effect.value, effect.in) : effect.value;
    }
    // Hold a variable's effect in a summary, saving the change to undo if needed
    void setSummary(const AstVar* const varp, Summary* const summaryp) {
        ++m_statFlow;
        Summary*& summarypr = m_summaryps[varp];
        if (summarypr == summaryp) return;
        if (m_undoDepth) m_changes.push_back(Change{varp, summarypr});
        summarypr = summaryp;
    }
    // Undo the changes saved since the mark
    void undoChanges(const size_t mark) {
        for (size_t i = m_changes.size(); i > mark; --i) {
            ++m_statFlow;
            const Change& changer = m_changes[i - 1];
            if (changer.summaryp) {
                m_summaryps[changer.varp] = changer.summaryp;
            } else {
                m_summaryps.erase(changer.varp);
            }
        }
        // The first change of each variable restored a summary from before the mark, still
        // holding its effect
        for (size_t i = mark; i < m_changes.size(); ++i) {
            const Change& changer = m_changes[i];
            const auto it = m_summaryps.find(changer.varp);
            UASSERT_OBJ(it == m_summaryps.end() || it->second->effects.count(changer.varp),
                        changer.varp, "Restored summary not holding the variable's effect");
        }
        m_changes.resize(mark);
    }
    // Keep a summary merged into another, its effects freed, so it is not deleted while a change
    // may refer to it
    void retire(std::unique_ptr<Summary>& summaryp) {
        std::unordered_map<const AstVar*, Effect>{}.swap(summaryp->effects);
        m_mergedSummaryps.push_back(std::move(summaryp));
    }
    // Set the state of a variable at this point of the thread walked
    void setState(const AstVar* const varp, const State& stater) {
        ++m_statFlow;
        const auto pair = m_summaryp->effects.emplace(varp, Effect{false, stater, {}, ++m_epoch});
        if (!pair.second) {
            pair.first->second = Effect{false, stater, pair.first->second.in, m_epoch};
            return;
        }
        // Inserted, so the current summary did not hold varp, and stateOf reads its prior owner
        pair.first->second.in = stateOf(varp);
        setSummary(varp, m_summaryp.get());
    }
    // Make an effect held by a summary a new one
    void renewEffect(Summary& summaryr, const AstVar* const varp, Effect& effectr) {
        ++m_statFlow;
        effectr.epoch = ++m_epoch;
        if (effectr.value.kind == State::UNASSIGNED) effectr.meetIn = false;
        setSummary(varp, &summaryr);
    }
    // The effect of 'first' then 'then'
    Effect compose(const Effect& first, const Effect& then) const {
        if (!then.meetIn) return Effect{false, then.value, first.in, 0};
        return Effect{first.meetIn, meet(then.value, first.value), first.in, 0};
    }
    // Concatenate the summary of a subtree to the summary 'firstr' of the subtree before it,
    // iterating the smaller one. Keys in both are composed, the others are relative to the
    // entry of the concatenation already.
    void concatenate(std::unique_ptr<Summary>& firstr, std::unique_ptr<Summary>& thenr) {
        if (firstr->effects.size() >= thenr->effects.size()) {
            for (const auto& itr : thenr->effects) {
                ++m_statFlow;
                const Effect then = effectOf(*thenr, itr.second);
                const auto pair = firstr->effects.emplace(itr.first, then);
                if (!pair.second) {
                    pair.first->second = compose(effectOf(*firstr, pair.first->second), then);
                }
                renewEffect(*firstr, itr.first, pair.first->second);
            }
        } else {
            for (const auto& itr : firstr->effects) {
                ++m_statFlow;
                const Effect first = effectOf(*firstr, itr.second);
                const auto pair = thenr->effects.emplace(itr.first, first);
                if (!pair.second) {
                    pair.first->second = compose(first, effectOf(*thenr, pair.first->second));
                }
                renewEffect(*thenr, itr.first, pair.first->second);
            }
            firstr.swap(thenr);
        }
        retire(thenr);
    }
    const AssertNfaSizeVisitor::Size& sizeOf(const AstNode* const nodep) const {
        const auto it = m_sizes.find(nodep);
        UASSERT_OBJ(it != m_sizes.end(), nodep, "Node not numbered before the walk");
        return it->second;
    }
    // Note an unsupported construct, stopping the walk. Only the first in walk order is
    // reported, after the walk, as the operands of a parallel operator may be walked out of order.
    void unsupported(const AstNode* const nodep, const std::string& msg) {
        UASSERT_OBJ(!m_unsupportedp, nodep, "Unsupported construct after the walk stopped");
        m_failed = true;
        m_unsupportedp = nodep;
        m_unsupportedMsg = msg;
    }
    void unsupportedUntimed(const Untimed& untimedr) {
        unsupported(untimedr.nodep, untimedMessage(untimedr));
    }
    std::string untimedMessage(const Untimed& untimedr) const {
        if (m_inConsequent && untimedr.fromAntecedent) {
            return "Unsupported: property local variable used across "s + untimedr.whatp
                   + " in consequent (IEEE 1800-2023 16.10)";
        }
        return "Unsupported: local variable used across "s + untimedr.whatp
               + " in sequence (IEEE 1800-2023 16.10)";
    }
    // A read of a variable assigned in an operand of a composite sequence operator
    void unsupportedUntrackedRead(AstNode* const nodep) {
        unsupported(nodep, "Unsupported: local variable referenced after an operand"
                           " of a composite sequence operator assigned it"
                           " (IEEE 1800-2023 16.10).");
    }
    // The local variable assigned by a match item statement, if any
    static const AstVarRef* assignedLocalp(const AstNode* const itemp) {
        const AstAssign* const assignp = VN_CAST(itemp, Assign);
        const AstVarRef* const lhsp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
        return lhsp && lhsp->varp()->isAssertLocal() ? lhsp : nullptr;
    }
    // Walk an operand of a composite operator as a thread of its own, from the state before it,
    // returning its summary. If 'undo', the variables' states are as before it after it.
    std::unique_ptr<Summary> iterateOperand(AstNode* const nodep, const bool undo) {
        UASSERT_OBJ(!nodep->nextp(), nodep, "Operand of a composite operator is not a list");
        UASSERT_OBJ(m_values.empty(), nodep, "Values not untimed before a composite operator");
        VL_RESTORER(m_inOperand);
        VL_RESTORER(m_operandStart);
        VL_RESTORER(m_operand);
        VL_RESTORER(m_undoDepth);
        std::unique_ptr<Summary> summaryp{new Summary};
        m_summaryp.swap(summaryp);  // Now the outer thread's summary
        m_inOperand = false;
        m_operandStart = false;
        m_operand = m_operandWalking.size();
        m_operandWalking.push_back(true);
        const size_t mark = m_changes.size();
        if (undo) ++m_undoDepth;
        iterateAndNextNull(nodep);
        // A value assigned in the operand is not tracked after it
        if (!m_failed) {
            for (const auto& itr : m_values) {
                setState(itr.first, State{State::UNTRACKED, 0, Untimed{}});
            }
        }
        m_values.clear();
        if (undo) undoChanges(mark);
        // A value untimed in the operand is no longer untimed after it, as the operand assigned it
        m_operandWalking[m_operand] = false;
        m_summaryp.swap(summaryp);
        return summaryp;
    }
    // Walk an operand starting from the state before it
    void iterateSequentialOperand(AstNode* const nodep) {
        std::unique_ptr<Summary> summaryp = iterateOperand(nodep, false);
        concatenate(m_summaryp, summaryp);
    }
    // A sequence that is not a single thread of fixed cycle delays: a composite operator, or a
    // sequence in an operand of a non-sequential operator, walked as a single operand
    void visitComposite(AstNodeExpr* const nodep,
                        const char* const whatp = "composite sequence operator") {
        if (m_failed) return;
        untimeValues(nodep, whatp);
        if (m_inOperand) {
            iterateSequentialOperand(nodep);
            return;
        }
        const bool isOr = VN_IS(nodep, SOr);
        if (!isOr && !VN_IS(nodep, SAnd) && !VN_IS(nodep, SIntersect)) {
            // Sequential operands: each starts from the previous
            VL_RESTORER(m_operandStart);
            m_operandStart = true;
            iterateChildren(nodep);
            return;
        }
        const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
        AstNode* firstp = biopp->lhsp();
        AstNode* lastp = biopp->rhsp();
        // The smaller operand is walked first, its changes undone, its summary merged into the
        // other
        const bool swapped = sizeOf(firstp).count > sizeOf(lastp).count;
        if (swapped) std::swap(firstp, lastp);
        // Both operands start from before the operator
        std::unique_ptr<Summary> firstSummaryp = iterateOperand(firstp, true);
        if (m_failed && swapped) {
            // Report the left operand's unsupported construct, if any, as if walked first
            const AstNode* const rightp = m_unsupportedp;
            const std::string rightMsg = m_unsupportedMsg;
            m_failed = false;
            m_unsupportedp = nullptr;
            std::unique_ptr<Summary> summaryp = iterateOperand(lastp, true);
            retire(summaryp);
            if (!m_unsupportedp) {
                m_unsupportedp = rightp;
                m_unsupportedMsg = rightMsg;
            }
            m_failed = true;
        }
        if (m_failed) {
            retire(firstSummaryp);
            return;
        }
        std::unique_ptr<Summary> lastSummaryp = iterateOperand(lastp, false);
        if (m_failed) {
            retire(firstSummaryp);
            retire(lastSummaryp);
            return;
        }
        // A variable flows out of 'or' as met from both operands. It is blocked by 'and' or
        // 'intersect' if both assign it, else flows out of the operand assigning it.
        std::vector<std::pair<const AstVar*, Effect>> effects;
        effects.reserve(firstSummaryp->effects.size());
        for (const auto& itr : firstSummaryp->effects) {
            ++m_statFlow;
            const Effect first = effectOf(*firstSummaryp, itr.second);
            const auto lastIt = lastSummaryp->effects.find(itr.first);
            if (!isOr) {
                effects.emplace_back(
                    itr.first,
                    lastIt == lastSummaryp->effects.end()
                        ? first
                        : Effect{false, State{State::UNASSIGNED, 0, Untimed{}}, first.in, 0});
            } else if (lastIt == lastSummaryp->effects.end()) {
                // An operand not assigning a variable leaves its incoming state
                effects.emplace_back(itr.first, Effect{true, first.value, first.in, 0});
            } else {
                const Effect last = effectOf(*lastSummaryp, lastIt->second);
                effects.emplace_back(itr.first,
                                     Effect{first.meetIn || last.meetIn,
                                            meet(first.value, last.value), first.in, 0});
            }
        }
        // A variable only the other operand assigns is met with its incoming state
        if (isOr) lastSummaryp->meetInEpoch = ++m_epoch;
        for (const auto& itr : effects) {
            Effect& effectr = lastSummaryp->effects[itr.first];
            effectr = itr.second;
            renewEffect(*lastSummaryp, itr.first, effectr);
        }
        retire(firstSummaryp);
        concatenate(m_summaryp, lastSummaryp);
    }
    // Remove the local variable assignments of a match item, after its subsequence
    void lowerItems(AstExprStmt* const nodep) {
        VL_RESTORER(m_inItems);
        m_inItems = true;
        AstNode* nextp;
        for (AstNode* itemp = nodep->stmtsp(); itemp; itemp = nextp) {
            nextp = itemp->nextp();
            const AstVarRef* const lhsp = assignedLocalp(itemp);
            if (!lhsp) {
                const AstNodeVarRef* writep = nullptr;
                itemp->exists([&](const AstNodeVarRef* refp) {
                    ++m_statWork;
                    if (refp->access().isWriteOrRW() && refp->varp()->isAssertLocal()) {
                        writep = refp;
                    }
                    return writep != nullptr;
                });
                if (writep) {
                    unsupported(writep, "Unsupported: match item assigning part of a"
                                        " local variable (IEEE 1800-2023 16.10).");
                    return;
                }
                // E.g. a subroutine call (IEEE 1800-2023 16.11) stays, reading values in order
                if (!addItem(itemp, nullptr)) return;
                iterateChildren(itemp);
                if (m_failed) return;
                continue;
            }
            AstAssign* const assignp = VN_AS(itemp, Assign);
            std::vector<AstRand*> randps;
            VL_RESTORER(m_readsImpure);
            m_readsImpure = false;
            // Its own side effects and uses, before its reads of impure values are lowered to
            // them, as the walk lowering them also walks the impure values they evaluate
            VIsCached::clearCacheTree();
            const uint8_t uses = valueUses(assignp->rhsp());
            const bool ownImpure = !assignp->rhsp()->isPure() || (uses & FTASK_IMPURE);
            {
                VL_RESTORER(m_randpsp);
                m_randpsp = &randps;
                iterateAndNextNull(assignp->rhsp());
            }
            if (m_failed) return;
            AstNodeExpr* const valuep = assignp->rhsp();
            VIsCached::clearCacheTree();  // Reads lowered above change its purity
            // A random value drawn in a called function is drawn wherever the value is
            // computed, so only where the value is evaluated, at its read, as is an impure
            // value it reads
            const char* const kindp = ownImpure || m_readsImpure ? "an impure value"
                                      : (uses & FTASK_DRAWS_RANDOM)
                                          ? "a value calling a function drawing a random value"
                                          : nullptr;
            const bool impure = kindp != nullptr;
            const bool timed = !impure && (uses & FTASK_READS_TIME);
            const size_t ordinal = sizeOf(assignp).ordinal;
            if (impure) {
                // Evaluated at its read, which an operand of a composite operator may skip, and
                // ordered by the cycle of the walk, which a composite operator does not keep
                if (m_operand) {
                    unsupported(valuep, "Unsupported: match item assigning "s + kindp
                                            + " to a local variable in an operand of a composite"
                                              " sequence operator.");
                    return;
                }
                if (m_parallel) {
                    unsupported(valuep, "Unsupported: match item assigning "s + kindp
                                            + " to a local variable in a property with a composite"
                                              " sequence operator, a range delay or a"
                                              " repetition.");
                    return;
                }
                // Evaluated at its read, which an attempt not reaching the match item may also
                // evaluate (IEEE 1800-2023 16.10)
                if (m_guarded) {
                    unsupported(valuep, "Unsupported: match item assigning "s + kindp
                                            + " to a local variable, after a condition that may"
                                              " be false.");
                    return;
                }
                m_impureReads.emplace(ordinal, ImpureReads{0, nodep, kindp});
            } else {
                drawRandoms(randps);
            }
            if (!addItem(valuep, kindp)) return;
            m_values[lhsp->varp()] = Value{assignp->rhsp(), nullptr, m_cycle, !m_inConsequent,
                                           ordinal,         timed,   impure,  kindp};
            m_attemptValues.erase(lhsp->varp());
            const bool inserted = m_valueps.emplace(ordinal, assignp->rhsp()).second;
            UASSERT_OBJ(inserted, assignp, "Assignment lowered twice");
            ++m_statValues;
            assignp->unlinkFrBack();
            pushDeletep(assignp);
        }
    }
    // Whether a call may call an override of the function or task referenced: a call of a virtual
    // method, also one overriding a virtual method (see V3WidthCommit), other than through
    // 'super' or a class scope, which bind statically (IEEE 1800-2023 8.15, 8.20)
    static bool dynamicCall(const AstNodeFTaskRef* const refp) {
        const AstNodeFTask* const ftaskp = refp->taskp();
        return (ftaskp->isVirtual() || ftaskp->pureVirtual()) && !refp->superReference();
    }
    // What a dynamically dispatched call made in a function or task does: the method called, and
    // the methods of its name in the static class of the object it is called on and in those
    // deriving from it
    uint8_t dispatchUses(const AstNodeFTaskRef* const refp, const AstNodeFTask* const callerp) {
        if (!m_ftaskInfo.classesMade) {
            m_ftaskInfo.classesMade = true;
            v3Global.rootp()->foreach([this](const AstClass* classp) {
                for (const AstClassExtends* const cextp : classp->extendspList()) {
                    m_ftaskInfo.subclasses[cextp->classp()].push_back(classp);
                }
                for (AstNode* const memberp : VNList<AstNode>{classp->membersp()}) {
                    AstNodeFTask* const ftaskp = VN_CAST(memberp, NodeFTask);
                    if (!ftaskp) continue;
                    m_ftaskInfo.methods[ftaskp->name()].emplace_back(ftaskp, classp);
                    m_ftaskInfo.methodClasses.emplace(ftaskp, classp);
                }
            });
        }
        // Taken as doing everything when nested too deeply, bounding the recursion
        if (m_ftaskInfo.dispatchDepth >= MAX_DISPATCH_DEPTH) return FTASK_ALL;
        // The class of an object called on, else of the caller, a method calling one of its own
        const AstClass* classp = nullptr;
        if (const AstMethodCall* const callp = VN_CAST(refp, MethodCall)) {
            const AstClassRefDType* const dtypep
                = VN_CAST(callp->fromp()->dtypep()->skipRefp(), ClassRefDType);
            if (dtypep) classp = dtypep->classp();
        } else {
            const auto callerIt = m_ftaskInfo.methodClasses.find(callerp);
            if (callerIt != m_ftaskInfo.methodClasses.end()) classp = callerIt->second;
        }
        UASSERT_OBJ(classp, refp, "Virtual method call not on an object of a class");
        ++m_ftaskInfo.dispatchDepth;
        const uint8_t uses = methodUses(refp->taskp()) | classUses(classp, refp->taskp()->name());
        --m_ftaskInfo.dispatchDepth;
        return uses;
    }
    // What the methods of a name in a class and in those deriving from it do. The uses of each
    // method of the name are found once, and propagated up to the classes it derives from,
    // stopping at a class already showing them, so each class changes once per use bit.
    uint8_t classUses(const AstClass* const classp, const std::string& name) {
        AssertNfaFTaskInfo::NameUses& nameUsesr = m_ftaskInfo.classUses[name];
        const auto methodsIt = m_ftaskInfo.methods.find(name);
        UASSERT_OBJ(methodsIt != m_ftaskInfo.methods.end(), classp,
                    "Virtual method not in a class");
        const std::vector<std::pair<AstNodeFTask*, const AstClass*>>& methods = methodsIt->second;
        if (!nameUsesr.taking) {
            nameUsesr.taking = true;
            while (nameUsesr.done < methods.size()) {
                addMethodUses(nameUsesr, methods[nameUsesr.done++]);
            }
            nameUsesr.taking = false;
            if (nameUsesr.pending.empty()) {
                const auto bitsIt = nameUsesr.classBits.find(classp);
                return bitsIt == nameUsesr.classBits.end() ? 0 : bitsIt->second;
            }
        }
        return subtreeUses(nameUsesr, classp, name);
    }
    // What the methods of a name in a class and in those deriving from it do, found from the
    // methods directly while methods of the name are being taken or pending, each class once
    uint8_t subtreeUses(AssertNfaFTaskInfo::NameUses& nameUsesr, const AstClass* const classp,
                        const std::string& name) {
        const auto bitsIt = nameUsesr.subtreeBits.find(classp);
        if (bitsIt != nameUsesr.subtreeBits.end()) return bitsIt->second;
        uint8_t uses = 0;
        std::unordered_set<const AstClass*> visited{classp};
        std::vector<const AstClass*> pending{classp};
        while (!pending.empty()) {
            const AstClass* const subclassp = pending.back();
            pending.pop_back();
            for (AstNode* const memberp : VNList<AstNode>{subclassp->membersp()}) {
                ++m_statWork;
                AstNodeFTask* const ftaskp = VN_CAST(memberp, NodeFTask);
                if (!ftaskp || ftaskp->name() != name) continue;
                // Taken as doing everything within a recursion through it
                if (m_ftaskInfo.inProgress.count(ftaskp)) return FTASK_ALL;
                uses |= methodUses(ftaskp);
            }
            const auto subIt = m_ftaskInfo.subclasses.find(subclassp);
            if (subIt == m_ftaskInfo.subclasses.end()) continue;
            for (const AstClass* const derivedp : subIt->second) {
                if (visited.emplace(derivedp).second) pending.push_back(derivedp);
            }
        }
        nameUsesr.subtreeBits.emplace(classp, uses);
        return uses;
    }
    // Add what a method does to the classes it derives from, unless its uses are being found
    void addMethodUses(AssertNfaFTaskInfo::NameUses& nameUsesr,
                       const std::pair<AstNodeFTask*, const AstClass*>& method) {
        nameUsesr.pending.emplace(method.first);
        if (m_ftaskInfo.inProgress.count(method.first)) {
            m_ftaskInfo.deferred.emplace(
                method.first,
                AssertNfaFTaskInfo::Deferred{&nameUsesr, method.first, method.second});
            return;
        }
        const uint8_t uses = methodUses(method.first);
        nameUsesr.pending.erase(method.first);
        propagateUses(nameUsesr, method.second, uses);
    }
    // Add uses of a method of a name to its class and those it derives from, stopping at a class
    // already showing them
    void propagateUses(AssertNfaFTaskInfo::NameUses& nameUsesr, const AstClass* const classp,
                       const uint8_t uses) {
        std::vector<const AstClass*> pending{classp};
        while (!pending.empty()) {
            const AstClass* const upp = pending.back();
            pending.pop_back();
            ++m_statWork;
            uint8_t& bitsr = nameUsesr.classBits[upp];
            if ((bitsr | uses) == bitsr) continue;
            bitsr |= uses;
            for (const AstClassExtends* const cextp : upp->extendspList()) {
                pending.push_back(cextp->classp());
            }
        }
    }
    // What a method a dynamically dispatched call may call does, including its side effects,
    // which the purity of the call does not show
    uint8_t methodUses(AstNodeFTask* const ftaskp) {
        return ftaskUses(ftaskp) | (ftaskp->isPure() ? 0 : FTASK_IMPURE);
    }
    // Variables of a function or task whose first access in statements in sequence is an
    // unconditional assignment of a value not reading them, and that no other function or task
    // accesses, so no call reads a value kept. atEnd: no statement follows them in the function
    // or task, so a jump out of a block of them skips no access.
    void addCallTemps(const AstNode* const stmtsp, const bool atEnd, VarSet& tempps,
                      VarSet& seenps) {
        for (const AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
            const bool stmtAtEnd = atEnd && !stmtp->nextp();
            // A static initialization is made once, not at each call
            if (VN_IS(stmtp, InitialStaticStmt)) continue;
            if (const AstJumpBlock* const blockp = VN_CAST(stmtp, JumpBlock)) {
                if (stmtAtEnd) {
                    addCallTemps(blockp->stmtsp(), true, tempps, seenps);
                    continue;
                }
            } else if (const AstBegin* const beginp = VN_CAST(stmtp, Begin)) {
                addCallTemps(beginp->stmtsp(), stmtAtEnd, tempps, seenps);
                continue;
            }
            const AstAssign* const assignp = VN_CAST(stmtp, Assign);
            const AstVarRef* const lhsp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
            if (lhsp && lhsp->varp()->isFuncLocal() && !seenps.count(lhsp->varp())
                && !externalLocals().count(lhsp->varp())
                && !assignp->rhsp()->exists(
                    [&](const AstVarRef* refp) { return refp->varp() == lhsp->varp(); })) {
                tempps.emplace(lhsp->varp());
            }
            stmtp->foreach([&](const AstVarRef* refp) { seenps.emplace(refp->varp()); });
        }
    }
    VarSet callTemps(const AstNodeFTask* const ftaskp) {
        VarSet tempps;
        VarSet seenps;
        addCallTemps(ftaskp->stmtsp(), true, tempps, seenps);
        return tempps;
    }
    // The variables of functions and tasks accessed outside them, by a hierarchical reference
    const std::unordered_set<const AstVar*>& externalLocals() {
        if (!m_ftaskInfo.externalLocalsMade) {
            m_ftaskInfo.externalLocalsMade = true;
            std::unordered_map<const AstVar*, const AstNodeFTask*> ownerps;
            v3Global.rootp()->foreach([&](const AstNodeFTask* ftaskp) {
                ftaskp->foreach([&](const AstVar* varp) {
                    ++m_statWork;
                    ownerps.emplace(varp, ftaskp);
                });
            });
            v3Global.rootp()->foreach([&](const AstNodeFTask* ftaskp) {
                ftaskp->foreach([&](const AstNodeVarRef* refp) {
                    ++m_statWork;
                    const auto it = ownerps.find(refp->varp());
                    if (it != ownerps.end() && it->second != ftaskp) {
                        m_ftaskInfo.externalLocals.emplace(refp->varp());
                    }
                });
            });
        }
        return m_ftaskInfo.externalLocals;
    }
    // The memoized summary of the variables of a function or task found by ftaskUses
    const AssertNfaFTaskInfo::StateVars& stateVarsOf(const AstNodeFTask* const ftaskp) const {
        const auto it = m_ftaskInfo.stateVars.find(ftaskp);
        UASSERT_OBJ(it != m_ftaskInfo.stateVars.end(), ftaskp, "Uses not found");
        return it->second;
    }
    // True if a variable keeps its value from one call to a read in the next, i.e. is not an
    // automatic variable of a function or task, or one of its call temps
    static bool isState(const AstVar* const varp, const VarSet& tempps) {
        return (!varp->isFuncLocal() || !varp->lifetime().isAutomatic()) && !tempps.count(varp);
    }
    // FTASK_WRITES_STATE if a node writes a variable keeping its value
    static uint8_t writesState(const AstNode* const np, const VarSet& tempps) {
        const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef);
        return refp && refp->access().isWriteOrRW() && isState(refp->varp(), tempps)
                   ? FTASK_WRITES_STATE
                   : 0;
    }
    // What a value does, also through the functions it calls
    uint8_t valueUses(const AstNodeExpr* const valuep) {
        uint8_t uses = 0;
        valuep->foreach([&](const AstNode* np) {
            if (VN_IS(np, Time) || VN_IS(np, TimeD)) uses |= FTASK_READS_TIME;
            uses |= writesState(np, VarSet{});
            const AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef);
            // Not dynamically dispatched, as a concurrent assertion calls no non-static method
            // (IEEE 1800-2023 16.6)
            if (refp && refp->taskp()) uses |= ftaskUses(refp->taskp());
        });
        return uses;
    }
    // What the body of a function or task does itself, found once
    const AssertNfaFTaskInfo::Access& ownAccess(const AstNodeFTask* const ftaskp) {
        const auto pair = m_ftaskInfo.access.emplace(ftaskp, AssertNfaFTaskInfo::Access{});
        AssertNfaFTaskInfo::Access& accessr = pair.first->second;
        if (!pair.second) return accessr;
        const VarSet tempps = callTemps(ftaskp);
        VarSet writtenps;
        VarSet readps;
        std::unordered_set<const AstNodeFTask*> calleeps;
        // An imported function has no body to scan, and is impure unless declared pure
        ftaskp->foreach([&](const AstNode* np) {
            ++m_statWork;
            if (VN_IS(np, Time) || VN_IS(np, TimeD)) accessr.uses |= FTASK_READS_TIME;
            if (VN_IS(np, Rand) || VN_IS(np, URandomRange)) accessr.uses |= FTASK_DRAWS_RANDOM;
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                if (!isState(refp->varp(), tempps)) return;
                if (refp->access().isWriteOrRW()) {
                    accessr.uses |= FTASK_WRITES_STATE;
                    if (writtenps.emplace(refp->varp()).second) {
                        accessr.writtenps.push_back(refp->varp());
                    }
                }
                if (refp->access().isReadOrRW() && readps.emplace(refp->varp()).second) {
                    accessr.readps.push_back(refp->varp());
                }
                return;
            }
            const AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef);
            if (!refp || !refp->taskp()) return;
            if (dynamicCall(refp)) {
                accessr.dispatchps.push_back(refp);
            } else if (calleeps.emplace(refp->taskp()).second) {
                accessr.calleeps.push_back(refp->taskp());
            }
        });
        return accessr;
    }
    // Add the variables of one summary to another, up to MAX_STATE_VARS of each
    void mergeStateVars(AssertNfaFTaskInfo::StateVars& tor,
                        const AssertNfaFTaskInfo::StateVars& fromr) {
        if (tor.unknown) return;
        if (fromr.unknown) {
            tor = AssertNfaFTaskInfo::StateVars{};
            tor.unknown = true;
            return;
        }
        const auto addAll
            = [&](std::vector<const AstVar*>& top, const std::vector<const AstVar*>& fromp) {
                  if (fromp.empty()) return;
                  m_statWork += top.size() + fromp.size();
                  std::unordered_set<const AstVar*> seenps{top.begin(), top.end()};
                  for (const AstVar* const varp : fromp) {
                      if (seenps.emplace(varp).second) top.push_back(varp);
                  }
              };
        addAll(tor.writtenps, fromr.writtenps);
        addAll(tor.readps, fromr.readps);
        if (tor.writtenps.size() > MAX_STATE_VARS || tor.readps.size() > MAX_STATE_VARS) {
            tor = AssertNfaFTaskInfo::StateVars{};
            tor.unknown = true;
        }
    }
    // What a function or task does, also through those it calls. Each strongly connected
    // component of the calls other than dynamically dispatched is found once (Tarjan), so the
    // work is linear in the functions and calls.
    uint8_t ftaskUses(const AstNodeFTask* const rootp) {
        const auto it = m_ftaskInfo.uses.find(rootp);
        if (it != m_ftaskInfo.uses.end()) return it->second;
        // Taken as doing everything within a recursion through a dynamically dispatched call
        if (!m_ftaskInfo.inProgress.emplace(rootp).second) return FTASK_ALL;
        struct Node final {
            size_t index;  // Order found
            size_t low;  // Lowest index of the component reached
            uint8_t uses;  // What it does, and those it calls found so far
            AssertNfaFTaskInfo::StateVars vars;  // Of it and those it calls found so far
            size_t next = 0;  // Calls taken
        };
        std::unordered_map<const AstNodeFTask*, Node> nodes;
        std::vector<const AstNodeFTask*> componentps;  // Found, component not complete
        std::vector<const AstNodeFTask*> callps;  // Being searched, outermost first
        const auto open = [&](const AstNodeFTask* const ftaskp) {
            const AssertNfaFTaskInfo::Access& accessr = ownAccess(ftaskp);
            uint8_t uses = accessr.uses;
            AssertNfaFTaskInfo::StateVars vars;
            for (const AstNodeFTaskRef* const refp : accessr.dispatchps) {
                const uint8_t dispatchUses_ = dispatchUses(refp, ftaskp);
                uses |= dispatchUses_;
                if (dispatchUses_ & FTASK_WRITES_STATE) vars.unknown = true;
            }
            if (!vars.unknown) {
                vars.writtenps = accessr.writtenps;
                vars.readps = accessr.readps;
            }
            nodes.emplace(ftaskp, Node{nodes.size(), nodes.size(), uses, std::move(vars)});
            componentps.push_back(ftaskp);
            callps.push_back(ftaskp);
        };
        open(rootp);
        while (!callps.empty()) {
            const AstNodeFTask* const ftaskp = callps.back();
            Node& noder = nodes.at(ftaskp);  // Stable, as rehashing does not move elements
            const std::vector<const AstNodeFTask*>& calleeps = ownAccess(ftaskp).calleeps;
            if (noder.next < calleeps.size()) {
                const AstNodeFTask* const calleep = calleeps[noder.next++];
                ++m_statWork;
                const auto memoIt = m_ftaskInfo.uses.find(calleep);
                if (memoIt != m_ftaskInfo.uses.end()) {
                    noder.uses |= memoIt->second;
                    mergeStateVars(noder.vars, stateVarsOf(calleep));
                    continue;
                }
                // One found is in an incomplete component, as a complete one is remembered
                const auto nodeIt = nodes.find(calleep);
                if (nodeIt == nodes.end()) {
                    open(calleep);
                } else {
                    noder.low = std::min(noder.low, nodeIt->second.index);
                }
                continue;
            }
            callps.pop_back();
            if (noder.low == noder.index) {
                // Each in a complete component does what any in it does
                size_t first = componentps.size();
                uint8_t uses = 0;
                AssertNfaFTaskInfo::StateVars vars;
                do {
                    --first;
                    uses |= nodes.at(componentps[first]).uses;
                    mergeStateVars(vars, nodes.at(componentps[first]).vars);
                } while (componentps[first] != ftaskp);
                if (vars.unknown) ++m_ftaskInfo.statStateVarsUnknown;
                for (size_t i = first; i < componentps.size(); ++i) {
                    Node& memberr = nodes.at(componentps[i]);
                    memberr.uses = uses;
                    memberr.vars = vars;
                    if (m_ftaskInfo.uses.emplace(componentps[i], uses).second) {
                        m_ftaskInfo.stateVars.emplace(componentps[i], vars);
                    }
                }
                componentps.resize(first);
            }
            if (!callps.empty()) {
                Node& callerr = nodes.at(callps.back());
                callerr.low = std::min(callerr.low, noder.low);
                callerr.uses |= noder.uses;
                mergeStateVars(callerr.vars, noder.vars);
            }
        }
        const uint8_t uses = nodes.at(rootp).uses;
        m_ftaskInfo.inProgress.erase(rootp);
        const auto deferredIt = m_ftaskInfo.deferred.find(rootp);
        if (deferredIt != m_ftaskInfo.deferred.end()) {
            const AssertNfaFTaskInfo::Deferred deferred = deferredIt->second;
            m_ftaskInfo.deferred.erase(deferredIt);
            deferred.nameUsesp->pending.erase(rootp);
            propagateUses(*deferred.nameUsesp, deferred.classp, methodUses(deferred.ftaskp));
        }
        return uses;
    }
    // Count a match item assignment or subroutine call in the current cycle, false if
    // unsupported as an impure value evaluated at its read may not keep their order
    bool addItem(const AstNode* nodep, const char* impureKindp) {
        CycleItems& itemsr = m_cycleItems[m_cycle];
        if (itemsr.count && impureKindp) {
            unsupported(nodep, "Unsupported: match item assigning "s + impureKindp
                                   + " to a local variable in a cycle with another match item"
                                     " assignment or subroutine call (IEEE 1800-2023 16.10).");
            return false;
        }
        if (itemsr.impureKindp) {
            unsupported(nodep, "Unsupported: match item assignment or subroutine call in a cycle"
                               " with a match item assigning "s
                                   + itemsr.impureKindp
                                   + " to a local variable (IEEE 1800-2023 16.10).");
            return false;
        }
        ++itemsr.count;
        if (impureKindp) itemsr.impureKindp = impureKindp;
        return true;
    }
    // Replace each random function call in the value walked with $past of the call, drawn
    // every cycle into a history of its own
    static void drawRandoms(const std::vector<AstRand*>& randps) {
        for (AstRand* const randp : randps) {
            FileLine* const flp = randp->fileline();
            VNRelinker relinkHandle;
            randp->unlinkFrBack(&relinkHandle);
            // Not property timing, so the history starts with a draw of its own
            AstPast* const pastp = new AstPast{
                flp, randp, new AstConst{flp, AstConst::WidthedValue{}, 32, 1}, nullptr, false};
            pastp->ownHistory(true);
            pastp->dtypeFrom(randp);
            relinkHandle.relink(pastp);
        }
    }
    // A read of an impure value, readp, made a read of a temp evaluating it once on a clock
    // event of the property, so a copy of the conditions made to count the outcomes of the
    // property reads that one evaluation instead of evaluating it again. The read is the only
    // one, unconditional in the cycle of the assignment, so one attempt reads it on a clock
    // event (see the class comment). The clock event counts itself into m_epochp, before the
    // logic reading it (see processAssertion), and the temp is valid for one count.
    void evaluateImpureOnce(AstNodeExpr* readp) {
        FileLine* const flp = readp->fileline();
        const auto newVarp = [&](AstNodeDType* dtypep) {
            const std::string name = m_tempNames.get("impure");
            AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, name, dtypep};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
            return varp;
        };
        if (!m_epochp) m_epochp = newVarp(m_modp->findUInt32DType());
        AstVar* const tempp = newVarp(readp->dtypep());
        AstVar* const epochp = newVarp(m_modp->findUInt32DType());
        AstVar* const validp = newVarp(m_modp->findBitDType());
        AstNodeExpr* const freshp
            = new AstLogOr{flp, new AstLogNot{flp, new AstVarRef{flp, validp, VAccess::READ}},
                           new AstNeq{flp, new AstVarRef{flp, epochp, VAccess::READ},
                                      new AstVarRef{flp, m_epochp, VAccess::READ}}};
        freshp->dtypeSetBit();
        AstExprStmt* const newp
            = new AstExprStmt{flp, nullptr, new AstVarRef{flp, tempp, VAccess::READ}};
        newp->evaluatesOnce(true);
        readp->replaceWith(newp);
        AstNodeStmt* const evalsp
            = new AstAssign{flp, new AstVarRef{flp, tempp, VAccess::WRITE}, readp};
        evalsp->addNext(new AstAssign{flp, new AstVarRef{flp, epochp, VAccess::WRITE},
                                      new AstVarRef{flp, m_epochp, VAccess::READ}});
        evalsp->addNext(new AstAssign{flp, new AstVarRef{flp, validp, VAccess::WRITE},
                                      new AstConst{flp, AstConst::BitTrue{}}});
        newp->addStmtsp(new AstIf{flp, freshp, evalsp});
        ++m_statImpureTemps;
    }
    // The temp computing a value every cycle
    AstVar* valueTempp(Value& valuer) {
        if (valuer.tempp) return valuer.tempp;
        AstNodeExpr* const exprp = valuer.exprp;
        FileLine* const flp = exprp->fileline();
        // Named after the walk
        valuer.tempp = new AstVar{flp, VVarType::MODULETEMP, "", exprp->dtypep()};
        AstSampled* const sampledp = VN_AS(sampled(exprp->unlinkFrBack()), Sampled);
        sampledp->timed(valuer.timed);
        if (valuer.timed) ++m_statTimedTemps;
        AstAssign* const assignp
            = new AstAssign{flp, new AstVarRef{flp, valuer.tempp, VAccess::WRITE}, sampledp};
        const bool inserted
            = m_temps
                  .emplace(valuer.ordinal,
                           Temp{valuer.tempp, exprp,
                                newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, assignp)})
                  .second;
        UASSERT_OBJ(inserted, exprp, "Value temp made twice");
        ++m_statTemps;
        return valuer.tempp;
    }

    // VISITORS
    void visit(AstSExpr* nodep) override {
        ++m_statWork;
        if (m_operandStart) {
            iterateSequentialOperand(nodep);
            return;
        }
        if (m_inOperand) {
            visitComposite(nodep);
            return;
        }
        iterateAndNextNull(nodep->preExprp());
        if (m_failed) return;
        // IEEE 1800-2023 16.9.2: the cycle delay of a sequence is folded to a constant before
        // this pass, a range delay `##[m:n]` aside
        const AstDelay* const delayp = VN_AS(nodep->delayp(), Delay);
        const AstConst* const cyclesp = VN_CAST(delayp->lhsp(), Const);
        UASSERT_OBJ(delayp->isCycleDelay() && cyclesp, nodep,
                    "SVA cycle delay must have a constant lhsp");
        if (delayp->isRangeDelay()) {
            untimeValues(nodep, "non-constant cycle delay");
        } else {
            m_cycle += cyclesp->toUInt();
        }
        iterateAndNextNull(nodep->exprp());
    }
    void visit(AstExprStmt* nodep) override {
        ++m_statWork;
        if (!isMatchItem(nodep)) {
            iterateChildren(nodep);
            return;
        }
        if (m_operandStart) {
            iterateSequentialOperand(nodep);
            return;
        }
        if (m_inOperand) {
            visitComposite(nodep);
            return;
        }
        iterateAndNextNull(nodep->resultp());
        if (m_failed) return;
        lowerItems(nodep);
        if (!nodep->stmtsp()) m_emptyItemps.push_back(nodep);
    }
    void visit(AstVarRef* nodep) override {
        ++m_statWork;
        if (m_operandStart) {
            iterateSequentialOperand(nodep);
            return;
        }
        if (m_failed || !nodep->access().isReadOnly()) return;
        markCondition(nodep);
        const auto it = m_values.find(nodep->varp());
        if (it == m_values.end()) {
            const State state = normalized(stateOf(nodep->varp()));
            if (state.kind == State::UNTIMED) {
                if (!readPerAttempt(nodep, state.untimed)) unsupportedUntimed(state.untimed);
            } else if (state.kind == State::UNTRACKED) {
                unsupportedUntrackedRead(nodep);
            }  // Else reported after the walk
            return;
        }
        Value& valuer = it->second;
        FileLine* const flp = nodep->fileline();
        const uint32_t ticks = m_cycle - valuer.cycle;
        AstNodeExpr* newp = nullptr;
        if (valuer.impure) {
            // Evaluated at its only read, unconditionally in the cycle of its assignment
            uint32_t& readsr = m_impureReads.at(valuer.ordinal).count;
            const char* const whyp
                = ticks           ? "in a later cycle than its assignment"
                  : m_conditional ? "conditionally, e.g. by '?:', '&&', '||', '->' or 'inside'"
                  : readsr        ? "more than once"
                                  : nullptr;
            ++readsr;
            if (whyp) {
                unsupported(nodep, "Unsupported: match item assigning "s + valuer.kindp
                                       + " to a local variable read " + whyp + ".");
                return;
            }
            newp = sampled(valuer.exprp->cloneTree(false));
            m_impureReadps.push_back(newp);
            m_readsImpure = true;
        } else {
            newp = new AstVarRef{flp, valueTempp(valuer), VAccess::READ};
        }
        if (ticks) {
            AstPast* const pastp
                = new AstPast{flp, newp, new AstConst{flp, AstConst::WidthedValue{}, 32, ticks},
                              nullptr, /* propertyTiming */ true};
            pastp->dtypeFrom(newp);
            newp = pastp;
        }
        ++m_statReads;
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // A boolean of the sequence, not of a match item value, that may be false guards what follows
    void markCondition(const AstNodeExpr* nodep) {
        if (m_inOperand || m_inItems) return;
        const AstConst* const constp = VN_CAST(nodep, Const);
        if (!constp || !constp->num().isNeqZero() || constp->num().isAnyXZ()) m_guarded = true;
    }
    // An implication nested on the walked thread is sequential: its antecedent's values flow
    // into its consequent, starting on the tick of the antecedent's match, or the next one
    // (IEEE 1800-2023 16.10, 16.12.7)
    void visit(AstImplication* nodep) override {
        ++m_statWork;
        if (m_operandStart || m_inOperand || nodep->sentreep()) {
            visit(static_cast<AstNodeExpr*>(nodep));
            return;
        }
        markCondition(nodep);
        iterateAndNextNull(nodep->lhsp());
        if (m_failed) return;
        if (!nodep->isOverlapped()) ++m_cycle;
        VL_RESTORER(m_inConsequent);
        m_inConsequent = true;
        iterateAndNextNull(nodep->rhsp());
    }
    void visit(AstRand* nodep) override {
        if (m_randpsp) m_randpsp->push_back(nodep);
        visit(static_cast<AstNodeExpr*>(nodep));
    }
    void visit(AstNodeExpr* nodep) override {
        ++m_statWork;
        if (m_operandStart) {
            iterateSequentialOperand(nodep);
            return;
        }
        if (nodep->isMultiCycleSva()) {
            visitComposite(nodep);
            return;
        }
        // Its operand holds on some tick from its start on, an unknown number of cycles after it
        // (IEEE 1800-2023 16.12.13)
        if (VN_IS(nodep, Eventually)) {
            visitComposite(nodep, "s_eventually");
            return;
        }
        markCondition(nodep);
        // The operands of a non-sequential operator, e.g. a nested overlapped implication, are
        // walked in order, each sequence in them a thread of its own
        VL_RESTORER(m_inOperand);
        m_inOperand = true;
        // The operands after the first of a short-circuiting operator may not be evaluated
        if (AstCond* const condp = VN_CAST(nodep, Cond)) {
            iterateAndNextNull(condp->condp());
            VL_RESTORER(m_conditional);
            m_conditional = true;
            iterateAndNextNull(condp->thenp());
            iterateAndNextNull(condp->elsep());
            return;
        }
        AstNodeBiop* const biopp = VN_CAST(nodep, NodeBiop);
        if (biopp && (VN_IS(biopp, LogAnd) || VN_IS(biopp, LogOr) || VN_IS(biopp, LogIf))) {
            iterateAndNextNull(biopp->lhsp());
            VL_RESTORER(m_conditional);
            m_conditional = true;
            iterateAndNextNull(biopp->rhsp());
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override {
        ++m_statWork;
        iterateChildren(nodep);
    }

    // A read left in the property or in a removed value, with no assignment before it
    bool unassignedRead(const AstVarRef* const refp) {
        ++m_statWork;
        if (!refp->access().isReadOnly() || !refp->varp()->isAssertLocal()) return false;
        refp->v3error("Local variable " << AstNode::prettyNameQ(refp->varp()->origName())
                                        << " referenced before it is assigned"
                                           " (IEEE 1800-2023 16.10).");
        m_failed = true;
        return true;
    }

    // CONSTRUCTORS
    // For valueNeedsLowering only
    AssertNfaMatchItemVisitor(AstNodeModule* const modp, V3UniqueNames& tempNames,
                              AssertNfaFTaskInfo& ftaskInfo)
        : m_modp{modp}
        , m_tempNames{tempNames}
        , m_ftaskInfo{ftaskInfo} {}
    AssertNfaMatchItemVisitor(AstNodeModule* const modp, V3UniqueNames& tempNames,
                              AssertNfaFTaskInfo& ftaskInfo, AstNodeExpr* const antecedentp,
                              const bool isOverlapped, AstNodeExpr* const bodyp,
                              AstNode* const propp, const bool probe = false)
        : m_modp{modp}
        , m_tempNames{tempNames}
        , m_ftaskInfo{ftaskInfo}
        , m_probe{probe} {
        const auto parallelFunc = [](const AstNodeExpr* exprp) {
            if (const AstSExpr* const sexprp = VN_CAST(exprp, SExpr)) {
                return VN_AS(sexprp->delayp(), Delay)->isRangeDelay();
            }
            return exprp->isMultiCycleSva() || VN_IS(exprp, Implication) || VN_IS(exprp, SConsRep)
                   || VN_IS(exprp, Eventually) || VN_IS(exprp, SClocked);
        };
        m_parallel
            = (antecedentp && antecedentp->exists(parallelFunc)) || bodyp->exists(parallelFunc);
        size_t ordinal = 0;
        if (antecedentp) { AssertNfaSizeVisitor{antecedentp, m_sizes, ordinal}; }
        { AssertNfaSizeVisitor{bodyp, m_sizes, ordinal}; }
        m_statFlow += m_sizes.size();
        if (antecedentp) {
            iterateAndNextNull(antecedentp);
            if (!isOverlapped) ++m_cycle;
            m_inConsequent = true;
        }
        if (!m_failed) iterateAndNextNull(bodyp);
        // An impure value not read would never be evaluated
        for (const auto& itr : m_impureReads) {
            if (m_failed) break;
            if (!itr.second.count) {
                unsupported(itr.second.itemp, "Unsupported: match item assigning "s
                                                  + itr.second.kindp
                                                  + " to a local variable not read.");
            }
        }
        if (m_unsupportedp && !m_probe) m_unsupportedp->v3warn(E_UNSUPPORTED, m_unsupportedMsg);
        if (!m_failed && !m_probe) {
            for (AstNodeExpr* const readp : m_impureReadps) evaluateImpureOnce(readp);
        }
        m_impureReadps.clear();
        for (const auto& itr : m_temps) {
            const Temp& tempr = itr.second;
            if (m_probe) {
                VL_DO_DANGLING(tempr.varp->deleteTree(), tempr.varp);
                VL_DO_DANGLING(tempr.alwaysp->deleteTree(), tempr.alwaysp);
                continue;
            }
            const std::string name = m_tempNames.get(tempr.exprp);
            tempr.varp->name(name);
            tempr.varp->origName(name);
            m_modp->addStmtsp(tempr.varp);
            m_alwaysps.push_back(tempr.alwaysp);
            m_modp->addStmtsp(tempr.alwaysp);
        }
        const auto unassignedReadFunc
            = [this](const AstVarRef* refp) { return unassignedRead(refp); };
        if (!m_failed && !m_probe) propp->exists(unassignedReadFunc);
        for (const auto& itr : m_valueps) {
            const AstNodeExpr* const valuep = itr.second;
            if (m_failed || m_probe) break;
            valuep->exists(unassignedReadFunc);
        }
        for (AstExprStmt* const stmtp : m_emptyItemps) {
            stmtp->replaceWith(stmtp->resultp()->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(stmtp), stmtp);
        }
        // Lowering changes the purity of ancestors
        VIsCached::clearCacheTree();
    }

public:
    // True if a match item assigns a local variable a value reading the time, impure or drawing
    // a random value, also through the functions it calls, which V3AssertPre would compute
    // continuously rather than at its match item
    static bool valueNeedsLowering(AstNodeModule* const modp, V3UniqueNames& tempNames,
                                   AssertNfaFTaskInfo& ftaskInfo, const AstNode* const nodep) {
        return matchItemUses(modp, tempNames, ftaskInfo, nodep);
    }
    // True if a match item assigns a local variable a value reading the time, also through the
    // functions it calls
    static bool valueReadsTime(AstNodeModule* const modp, V3UniqueNames& tempNames,
                               AssertNfaFTaskInfo& ftaskInfo, const AstNode* const nodep) {
        return matchItemUses(modp, tempNames, ftaskInfo, nodep) & FTASK_READS_TIME;
    }
    // True if the values match items assign local variables, also through the functions they
    // call, feed back: one writes a variable keeping its value that one reads, the same or
    // another writing in turn, so computations not at their match items, re-run on the
    // changes, may not settle. A dynamically dispatched call writing such a variable, or a
    // value with more such variables than are told apart, is taken as feeding back.
    static bool valueFeedsBack(AstNodeModule* const modp, V3UniqueNames& tempNames,
                               AssertNfaFTaskInfo& ftaskInfo, const AstNode* const nodep) {
        AssertNfaMatchItemVisitor visitor{modp, tempNames, ftaskInfo};
        std::vector<const AstNodeExpr*> valueps;
        nodep->foreach([&](const AstExprStmt* exprStmtp) {
            if (!isMatchItem(exprStmtp)) return;
            for (const AstNode* stmtp = exprStmtp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                if (const AstAssign* const assignp = VN_CAST(stmtp, Assign)) {
                    valueps.push_back(assignp->rhsp());
                }
            }
        });
        const bool feedback = visitor.valuesFeedBack(valueps);
        V3Stats::addStatSum("Assertions, local variable lowering work", visitor.m_statWork);
        return feedback;
    }
    bool valuesFeedBack(const std::vector<const AstNodeExpr*>& valueps) {
        // Only a value writing such a variable can be in a cycle, so only these are summarized
        std::vector<AssertNfaFTaskInfo::StateVars> writerps;
        for (const AstNodeExpr* const valuep : valueps) {
            if (!(valueUses(valuep) & FTASK_WRITES_STATE)) continue;
            AssertNfaFTaskInfo::StateVars vars;
            valuep->foreach([&](const AstNode* np) {
                ++m_statWork;
                if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                    if (!isState(refp->varp(), VarSet{})) return;
                    AssertNfaFTaskInfo::StateVars ownVars;
                    if (refp->access().isWriteOrRW()) ownVars.writtenps.push_back(refp->varp());
                    if (refp->access().isReadOrRW()) ownVars.readps.push_back(refp->varp());
                    mergeStateVars(vars, ownVars);
                } else if (const AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef)) {
                    // Found by valueUses, as not dynamically dispatched (IEEE 1800-2023 16.6)
                    if (refp->taskp()) { mergeStateVars(vars, stateVarsOf(refp->taskp())); }
                }
            });
            if (vars.unknown) return true;
            writerps.push_back(std::move(vars));
        }
        // A writer reaches those reading what it writes; feedback is a cycle of them
        const size_t count = writerps.size();
        std::vector<std::vector<size_t>> readersps(count);
        for (size_t i = 0; i < count; ++i) {
            const std::unordered_set<const AstVar*> writtenps{writerps[i].writtenps.begin(),
                                                              writerps[i].writtenps.end()};
            for (size_t j = 0; j < count; ++j) {
                for (const AstVar* const varp : writerps[j].readps) {
                    ++m_statWork;
                    if (writtenps.count(varp)) {
                        readersps[i].push_back(j);
                        break;
                    }
                }
            }
        }
        // 0: not visited, 1: on the search path, 2: done
        std::vector<uint8_t> states(count, 0);
        const std::function<bool(size_t)> cycleFrom = [&](size_t i) {
            states[i] = 1;
            for (const size_t j : readersps[i]) {
                if (states[j] == 1 || (states[j] == 0 && cycleFrom(j))) return true;
            }
            states[i] = 2;
            return false;
        };
        for (size_t i = 0; i < count; ++i) {
            if (states[i] == 0 && cycleFrom(i)) return true;
        }
        return false;
    }
    // What the values of the match items do, FTASK_IMPURE also if impure
    static uint8_t matchItemUses(AstNodeModule* const modp, V3UniqueNames& tempNames,
                                 AssertNfaFTaskInfo& ftaskInfo, const AstNode* const nodep) {
        AssertNfaMatchItemVisitor visitor{modp, tempNames, ftaskInfo};
        uint8_t uses = 0;
        nodep->foreach([&](const AstExprStmt* exprStmtp) {
            if (!isMatchItem(exprStmtp)) return;
            for (const AstNode* stmtp = exprStmtp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstAssign* const assignp = VN_CAST(stmtp, Assign);
                if (!assignp) continue;
                uses |= visitor.valueUses(assignp->rhsp());
                if (!assignp->rhsp()->isPure()) uses |= FTASK_IMPURE;
            }
        });
        V3Stats::addStatSum("Assertions, local variable lowering work", visitor.m_statWork);
        return uses;
    }
    // True if exprStmtp is a match item, not an ExprStmt that V3Width made assigning a
    // temporary, e.g. for 'inside' with an impure left-hand side
    static bool isMatchItem(const AstExprStmt* exprStmtp) {
        const AstAssign* const assignp = VN_CAST(exprStmtp->stmtsp(), Assign);
        const AstVarRef* const lhsRefp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
        return !lhsRefp || lhsRefp->varp()->varType() != VVarType::XTEMP;
    }
    // Lower the match items of an implication, or of a property without one if antecedentp is
    // nullptr. Append the blocks computing value temps to alwaysps, unless an error was
    // reported, then return true.
    // Whether lowering would report the match items of a property unsupported, lowering a copy
    static bool loweringUnsupported(AstNodeModule* const modp, V3UniqueNames& tempNames,
                                    AssertNfaFTaskInfo& ftaskInfo, AstNodeExpr* const antecedentp,
                                    const bool isOverlapped, AstNodeExpr* const bodyp,
                                    AstNode* const propp) {
        const AssertNfaMatchItemVisitor visitor{modp,         tempNames, ftaskInfo, antecedentp,
                                                isOverlapped, bodyp,     propp,     true};
        V3Stats::addStatSum("Assertions, local variable lowering work", visitor.m_statWork);
        return visitor.m_failed;
    }
    static bool lowerFailed(AstNodeModule* const modp, V3UniqueNames& tempNames,
                            AssertNfaFTaskInfo& ftaskInfo, AstNodeExpr* const antecedentp,
                            const bool isOverlapped, AstNodeExpr* const bodyp,
                            AstNode* const propp, std::vector<AstAlways*>& alwaysps,
                            AstVar*& epochpr) {
        AssertNfaMatchItemVisitor visitor{modp,         tempNames, ftaskInfo, antecedentp,
                                          isOverlapped, bodyp,     propp};
        if (visitor.m_failed) {
            for (AstAlways* const alwaysp : visitor.m_alwaysps) {
                visitor.pushDeletep(alwaysp->unlinkFrBack());
            }
            return true;
        }
        V3Stats::addStatSum("Assertions, local variable values", visitor.m_statValues);
        V3Stats::addStatSum("Assertions, local variable reads", visitor.m_statReads);
        V3Stats::addStatSum("Assertions, local variable value temps", visitor.m_statTemps);
        V3Stats::addStatSum("Assertions, local variable impure value reads",
                            visitor.m_statImpureTemps);
        V3Stats::addStatSum("Assertions, local variable value temps following the time",
                            visitor.m_statTimedTemps);
        V3Stats::addStatSum("Assertions, local variable lowering work", visitor.m_statWork);
        V3Stats::addStatSum("Assertions, local variable flow entries", visitor.m_statFlow);
        alwaysps = visitor.m_alwaysps;
        epochpr = visitor.m_epochp;
        return false;
    }
};

//######################################################################
// Lower first_match where it changes the matches of a property

class AssertNfaFirstMatchVisitor final : public VNVisitor {
    // first_match(seq) matches on the first tick a match of seq from its start ends (IEEE
    // 1800-2023 16.9.8). It is replaced with seq where seq has one length, or ends a sequence
    // that is a property or an operand of a property operator, as such a property is decided
    // by its first match; elsewhere with a sequence of only that end, or reported unsupported.
    // A cycle delay range of one count is first made that delay, which the lowering takes as
    // of one length.

    // NODE STATE
    //  AstNode::user1()  -> bool.  Visited; an operand put in place of a first_match is not
    //                       visited again
    const VNUser1InUse m_inuser1;

    // STATE
    bool m_inAssertion = false;  // Under an assertion; a declaration is lowered where used
    bool m_coverSeq = false;  // Under a cover sequence, which counts each match
    bool m_coverProp = false;  // Under a cover property, which counts each attempt once
    bool m_propSpec = false;  // Visiting the children of an assertion, so its property spec
    bool m_endsProperty = false;  // The node visited ends a property
    bool m_followed = false;  // A later element of a sequence follows the node visited
    // Lengths of the operands asked for; nodes are deleted with the visitor, so a key stays one
    // node
    std::unordered_map<const AstNode*, int> m_lengths;
    size_t m_statLowered = 0;  // first_match replaced with a sequence of only its first end
    size_t m_statRemoved = 0;  // first_match replaced with its operand, deciding the same
    size_t m_statVisits = 0;  // Nodes visited, again or not, bounding the work of the pass
    size_t m_statCoverTails = 0;  // Sequences ending a cover property replaced by first_match
    size_t m_statDelayRanges = 0;  // Cycle delay ranges of one count made that delay

    // METHODS
    // True if nodep is a property operator, whose operands are properties
    static bool isPropertyOperator(const AstNode* nodep) {
        return VN_IS(nodep, LogNot) || VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr)
               || VN_IS(nodep, Until) || VN_IS(nodep, Eventually) || VN_IS(nodep, PropAlways)
               || VN_IS(nodep, AbortOn) || VN_IS(nodep, SStrength);
    }
    // Iterate nodep and its next siblings, with the given context
    void iterateWith(AstNode* nodep, bool endsProperty, bool followed) {
        VL_RESTORER(m_propSpec);
        VL_RESTORER(m_endsProperty);
        VL_RESTORER(m_followed);
        m_propSpec = false;
        m_endsProperty = endsProperty;
        m_followed = followed;
        iterateAndNextNull(nodep);
    }
    // The lowering of nodep, or nullptr to replace it with its operand
    AstNodeExpr* lowerFirstMatch(AstSFirstMatch* nodep, bool endsProperty, bool followed) {
        AstNodeExpr* const exprp = nodep->exprp();
        if (!m_inAssertion || endsProperty || SvaNfaBuilder::hasOneLength(exprp, &m_lengths)) {
            return nullptr;
        }
        // A cover sequence ignores a goto repetition, as of a delay without a maximum, so
        // there all the matches of that, or of an operand that is not lowered, are counted, as
        // before, rather than not build (known limit)
        if (m_coverSeq && SvaNfaBuilder::isUnboundedDelay(exprp)) return nullptr;
        if (SvaNfaBuilder::canFirstMatch(exprp, followed, &m_lengths)) {
            ++m_statLowered;
            return SvaNfaBuilder::newFirstMatch(exprp);
        }
        if (m_coverSeq) return nullptr;
        const AstSConsRep* const repp = VN_CAST(exprp, SConsRep);
        if (repp && VN_AS(repp->countp(), Const)->isZero()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: first_match of a repetition with an empty"
                                         " match (IEEE 1800-2023 16.9.8).");
        } else if (SvaNfaBuilder::canFirstMatch(exprp, false, &m_lengths)) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: first_match of a bounded ranged cycle"
                                         " delay followed by another sequence element"
                                         " (IEEE 1800-2023 16.9.8).");
        } else {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: first_match before the end of a property, other than"
                          " of a repetition or a ranged cycle delay of a boolean without side"
                          " effects (IEEE 1800-2023 16.9.8).");
        }
        // The match items of the operand are checked on; else nothing more is reported of it
        if (!exprp->isPure() || SvaNfaBuilder::hasExprStmt(exprp)) return nullptr;
        AstNodeExpr* const errp = new AstConst{nodep->fileline(), AstConst::BitFalseErroring{}};
        errp->dtypeSetBit();
        return errp;
    }

    // A cover property counts an attempt once, when it succeeds (IEEE 1800-2023 16.14.3), and
    // a sequence ending the property succeeds on its first match: so a repetition range ending
    // it is lowered as its first_match; other sequences of several matches have each match
    // counted, as before (known limit)
    void lowerCoverTail(AstNodeExpr* nodep) {
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            lowerCoverTail(implp->rhsp());
            return;
        }
        if (AstSClocked* const clockedp = VN_CAST(nodep, SClocked)) {
            lowerCoverTail(clockedp->exprp());
            return;
        }
        if (isPropertyOperator(nodep) || SvaNfaBuilder::hasOneLength(nodep, &m_lengths)) return;
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            // `y ##m s`, y of one length, first matches where s does
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            AstNodeExpr* const prep = sexprp->preExprp();
            if (delayp && delayp->isCycleDelay() && !delayp->isRangeDelay()
                && (!prep || SvaNfaBuilder::hasOneLength(prep, &m_lengths))) {
                lowerCoverTail(sexprp->exprp());
                return;
            }
        }
        // Only `x[*m:n]`, whose first match `x[*m]` has one length: a first match of several
        // lengths would join attempts ending together, which are now each counted
        if (!VN_IS(nodep, SConsRep) || !SvaNfaBuilder::canFirstMatch(nodep, false, &m_lengths)) {
            return;
        }
        ++m_statCoverTails;
        AstNodeExpr* const newp = SvaNfaBuilder::newFirstMatch(nodep);
        newp->user1(true);
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // VISITORS
    void visit(AstNodeCoverOrAssert* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_inAssertion);
        VL_RESTORER(m_coverSeq);
        VL_RESTORER(m_coverProp);
        VL_RESTORER(m_propSpec);
        m_inAssertion = true;
        const AstCover* const coverp = VN_CAST(nodep, Cover);
        m_coverSeq = coverp && coverp->isCoverSeq();
        m_coverProp = coverp && !coverp->isCoverSeq();
        m_propSpec = true;
        iterateChildren(nodep);
    }
    void visit(AstPropSpec* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        // A sequence that is the property of an assertion is decided by its first match, unlike
        // that of a cover sequence
        const bool endsProperty = m_propSpec && !m_coverSeq;
        iterateWith(nodep->sensesp(), false, false);
        iterateWith(nodep->disablep(), false, false);
        iterateWith(nodep->propp(), endsProperty, false);
        iterateWith(nodep->matchCountp(), false, false);
        if (m_propSpec && m_coverProp) lowerCoverTail(nodep->propp());
    }
    void visit(AstSExpr* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        // A sequence ends where its last element does
        iterateWith(nodep->preExprp(), false, true);
        iterateWith(nodep->delayp(), false, false);
        iterateWith(nodep->exprp(), m_endsProperty, m_followed);
    }
    void visit(AstImplication* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        iterateWith(nodep->lhsp(), false, false);
        iterateWith(nodep->rhsp(), true, false);
        iterateWith(nodep->sentreep(), false, false);
    }
    void visit(AstDelay* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        // ##[m:m] is ##m (IEEE 1800-2023 16.9.2), whatever the widths and signs of the bounds
        const AstConst* const minp = VN_CAST(nodep->lhsp(), Const);
        const AstConst* const maxp
            = nodep->isRangeDelay() ? VN_CAST(nodep->rhsp(), Const) : nullptr;
        if (minp && maxp && minp->toUInt() == maxp->toUInt()) {
            ++m_statDelayRanges;
            VL_DO_DANGLING(pushDeletep(nodep->rhsp()->unlinkFrBack()), maxp);
        }
        VL_RESTORER(m_propSpec);
        VL_RESTORER(m_endsProperty);
        VL_RESTORER(m_followed);
        m_propSpec = false;
        m_endsProperty = false;
        m_followed = false;
        iterateChildren(nodep);
    }
    void visit(AstSFirstMatch* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        // first_match(first_match(s)) is first_match(s) (IEEE 1800-2023 16.9.8)
        while (AstSFirstMatch* const innerp = VN_CAST(nodep->exprp(), SFirstMatch)) {
            innerp->replaceWith(innerp->exprp()->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(innerp), innerp);
        }
        // Inner ones first, where the operand is: its end is that of nodep
        const bool endsProperty = m_endsProperty;
        const bool followed = m_followed;
        iterateWith(nodep->exprp(), endsProperty, followed);
        AstNodeExpr* newp = lowerFirstMatch(nodep, endsProperty, followed);
        if (!newp) {
            ++m_statRemoved;
            newp = nodep->exprp()->unlinkFrBack();
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstNode* nodep) override {
        ++m_statVisits;
        if (nodep->user1SetOnce()) return;
        // An 'or' of sequences, or a clocked sequence, ends where its operands end
        const bool endsProperty
            = isPropertyOperator(nodep)
              || (m_endsProperty && (VN_IS(nodep, SOr) || VN_IS(nodep, SClocked)));
        VL_RESTORER(m_propSpec);
        VL_RESTORER(m_endsProperty);
        VL_RESTORER(m_followed);
        m_propSpec = false;
        m_endsProperty = endsProperty;
        m_followed = false;
        iterateChildren(nodep);
    }

public:
    // CONSTRUCTORS
    explicit AssertNfaFirstMatchVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~AssertNfaFirstMatchVisitor() override {
        V3Stats::addStatSum("Assertions, NFA first_match lowered", m_statLowered);
        V3Stats::addStatSum("Assertions, NFA first_match removed", m_statRemoved);
        V3Stats::addStatSum("Assertions, NFA first_match visits", m_statVisits);
        V3Stats::addStatSum("Assertions, NFA cover property tails lowered", m_statCoverTails);
        V3Stats::addStatSum("Assertions, NFA cycle delay ranges of one count", m_statDelayRanges);
        V3Stats::addStatSum("Assertions, NFA first_match lengths found", m_lengths.size());
    }
};

}  // namespace

//######################################################################
// Top-level visitor

// The actions of an assertion its copy is lowered for, see AssertNfaVisitor::processActionCopies
enum class ActionCopy : uint8_t {
    ALL,  // Not a copy
    FAILS,  // The assertion itself: of an assertion its fail action, of a cover its coverage
    PASSES,  // The pass action of the nonvacuous successes, or of all where their controls agree
    VACUOUS_PASSES  // The pass action of the vacuous successes
};

class AssertNfaVisitor final : public VNVisitor {
    // NODE STATE
    //  AstExprStmt::user2p() -> AstExprStmt*. The match item a copy is of, see tagMatchItems
    const VNUser2InUse m_inuser2;
    // Attempt groups refused the property last offered to them, not for a limit
    bool m_groupsRefused = false;
    // The lowering per attempt, over its limits, left a pass action to the merged automaton
    bool m_passOverLimit = false;
    // STATE
    AstNodeModule* m_modp = nullptr;  // Current module being processed
    AstClocking* m_defaultClockingp = nullptr;  // Default clocking
    AstDefaultDisable* m_defaultDisablep = nullptr;  // Default disable iff
    SvaNfaLowering* m_loweringp = nullptr;  // NFA-to-hardware lowering engine
    AstSenTree* m_sampledValueClockp = nullptr;  // Inherited clock during scoped attachment
    AstAlways* m_alwaysp = nullptr;  // Enclosing always, for a procedural assertion
    AstSenItem* m_alwaysClockp = nullptr;  // Clock inferred from m_alwaysp
    bool m_alwaysBlocks = false;  // m_alwaysp prevents inferring a clock, if known
    bool m_alwaysBlocksKnown = false;  // m_alwaysBlocks is known
    std::unordered_map<const AstNodeFTask*, bool> m_taskBlocks;  // Whether calling each blocks
    V3UniqueNames m_propTempNames{"__VnfaSampled"};  // Hoisted $sampled(propp) temps
    V3UniqueNames m_localValueNames{"__VnfaLocalValue"};  // Local variable value temps
    SvaAttemptLocals m_attemptLocals;  // Local variables read per attempt, see SvaAttemptLocal
    AssertNfaFTaskInfo m_ftaskInfo;  // What functions and tasks do
    V3UniqueNames m_failCountNames{"__VnfaRemainingFailCount"};  // Fail replay counter names
    V3UniqueNames m_alwaysNames{"__VnfaAlways"};  // Whole property always attempt state names
    V3UniqueNames m_actionNames{"__VnfaAction"};  // Automatics of cloned actions
    std::vector<const AstBegin*> m_namedBeginps;  // Named blocks around the current assertion
    AstNode* m_containerp = nullptr;  // Current module or generate block
    bool m_procSuspends = false;  // Current procedure may suspend
    size_t m_statShortenedReps = 0;  // Repetitions of 'and' operands shortened
    // The count of the calls that may kill assertions, in $unit, if the design has one: the
    // logic of the assertions reads it, so it runs again on a call
    AstVar* m_killEpochp = nullptr;
    // An $assertkill may end the attempts of the assertions. One of another model may end
    // those of a hierarchical block or library, but they then read its count only as their
    // inputs or state change, as on their clock.
    bool m_mayKill = v3Global.opt.hierChild() || !v3Global.opt.libCreate().empty();
    // A task may change the pass, fail or vacuous action control while attempts are in flight,
    // see actionControlsMayChange
    bool m_actionCtlMayChange = false;
    // A task may change the pass control of vacuous successes apart from that of nonvacuous ones
    bool m_vacuousCtlMayChange = false;
    // The copy of an assertion lowered for the actions of one action control, see
    // processActionCopies, or ActionCopy::ALL
    ActionCopy m_actionCopy = ActionCopy::ALL;
    // Copies processActionCopies lowered already
    std::unordered_set<const AstNodeCoverOrAssert*> m_actionCopies;
    V3AssertReactive m_reactive;  // Makes the actions run in the Reactive region

    template <typename T_Node>
    void visitSampledValue(T_Node* const nodep) {
        if (m_sampledValueClockp && !nodep->sentreep()) {
            nodep->sentreep(m_sampledValueClockp->cloneTree(true));
        }
        iterateChildren(nodep);
    }

    // Wire match vertex and mid-window sources for a successful NFA build.
    static void wireMatchAndMidSources(SvaGraph& graph, const BuildResult& result, FileLine* flp) {
        graph.createMatchVertex();
        // Skip the main term Link when midSources already cover every
        // end-of-match (cover_sequence path); otherwise the per-mid extraction
        // double-counts via the merge vertex.
        if (!result.termIsMidMerge) {
            graph.addLink(result.termVertexp, graph.m_matchVertexp,
                          result.termVertexp->m_neverMatches
                              ? new AstConst{flp, AstConst::BitFalse{}}
                              : nullptr);
        }
        for (SvaStateVertex* srcVtxp : result.midSources) {
            AstNodeExpr* condp = nullptr;
            for (AstNodeExpr* const tcp : srcVtxp->m_guardps) {
                AstNodeExpr* const tcClonep = tcp->cloneTreePure(false);
                condp = condp ? new AstLogAnd{flp, condp, tcClonep} : tcClonep;
            }
            graph.addLink(srcVtxp, graph.m_matchVertexp, condp);
            srcVtxp->m_isUnbounded = true;
        }
    }

    // First subroutine call match item of a multi-cycle sequence in a property, or nullptr
    // Whether the match items of a single-cycle property would be reported unsupported here, so
    // are left to V3AssertPre
    bool singleCycleUnsupported(AstPropSpec* const propp) {
        AstPropSpec* const clonep = propp->cloneTree(false);
        const PropertyParts parts = decomposeProperty(clonep);
        AstNodeExpr* bodyp = parts.seqExprp;
        while (AstLogNot* const notp = VN_CAST(bodyp, LogNot)) bodyp = notp->lhsp();
        const bool unsupported = AssertNfaMatchItemVisitor::loweringUnsupported(
            m_modp, m_localValueNames, m_ftaskInfo,
            parts.hasImplication ? parts.triggerExprp : nullptr, parts.isOverlapped, bodyp,
            clonep->propp());
        VL_DO_DANGLING(clonep->deleteTree(), clonep);
        return unsupported;
    }
    static const AstNode* matchItemCall(const AstNode* nodep) {
        // Calls are not executed at the end points of such a sequence (IEEE 1800-2023 16.11);
        // V3AssertNfa lowers those of a boolean. Any other match item is an assignment by
        // here, as V3LinkInc lowers increments.
        const AstNode* callp = nullptr;
        nodep->exists([&callp](const AstExprStmt* exprStmtp) {
            if (!hasMultiCycleExpr(exprStmtp->resultp())) return false;
            for (const AstNode* stmtp = exprStmtp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                if (!VN_IS(stmtp, Assign)) {
                    callp = stmtp;
                    return true;
                }
            }
            return false;
        });
        return callp;
    }

    // Report a goto or nonconsecutive repetition in nodep with a sequence operand, true if any
    static bool reportSequenceRepOperand(const AstNode* nodep) {
        // Their operand is an expression (IEEE 1800-2023 16.9.2). Checked after sequence instances
        // are inlined, as an instance or an untyped formal argument may hide a sequence.
        return nodep->exists([](const AstNodeExpr* repp) {
            const AstNodeExpr* operandp = nullptr;
            const char* kindp = nullptr;
            if (const AstSGotoRep* const gotop = VN_CAST(repp, SGotoRep)) {
                operandp = gotop->exprp();
                kindp = "Goto";
            } else if (const AstSNonConsRep* const nonConsp = VN_CAST(repp, SNonConsRep)) {
                operandp = nonConsp->exprp();
                kindp = "Nonconsecutive";
            }
            if (!operandp || !hasMultiCycleExpr(operandp)) return false;
            repp->v3error(kindp << " repetition operand must be a boolean expression,"
                                   " but is a sequence (IEEE 1800-2023 16.9.2)");
            return true;
        });
    }

    static VPropStrength effectiveAssertPropStrength(const AstPropSpec* const propSpecp) {
        if (propSpecp->propStrength() != VPropStrength::DEFAULT) return propSpecp->propStrength();
        return propSpecp->fileline()->language() <= V3LangCode::L1800_2005 ? VPropStrength::STRONG
                                                                           : VPropStrength::WEAK;
    }

    // Bare `assert property (p until q)` with boolean operands stays on
    // V3AssertPre's AstLoop lowering, which preserves per-attempt action-block
    // firings that this NFA's single-bit aggregated state cannot. Strong bare
    // forms are also lowered there. NFA still owns sequence operands and any
    // embedding inside a multi-cycle context (implication consequent, or/and
    // operands, etc.).
    static bool isBareTopLevelUntil(AstNode* propp) {
        AstNode* p = propp;
        if (AstPropSpec* const specp = VN_CAST(p, PropSpec)) p = specp->propp();
        while (AstLogNot* const notp = VN_CAST(p, LogNot)) p = notp->lhsp();
        AstUntil* const untilp = VN_CAST(p, Until);
        if (!untilp) return false;
        const auto hasSeq = [](const AstNodeExpr* ep) {
            return ep->exists([](const AstNodeExpr* np) { return np->isMultiCycleSva(); });
        };
        if (hasSeq(untilp->lhsp()) || hasSeq(untilp->rhsp())) return false;
        // Nor of a sampled value function, whose attempts on one tick the lowering of
        // V3AssertPre merges, while the NFA lowering tells them apart
        const auto hasSampled = [](const AstNodeExpr* ep) {
            return ep->exists([](const AstNodeExpr* np) {
                return VN_IS(np, Past) || VN_IS(np, Rose) || VN_IS(np, Fell) || VN_IS(np, Stable);
            });
        };
        return !hasSampled(untilp->lhsp()) && !hasSampled(untilp->rhsp());
    }

    struct PropertyParts final {
        AstNodeExpr* triggerExprp = nullptr;
        AstNodeExpr* seqExprp = nullptr;
        bool isOverlapped = true;
        bool hasImplication = false;
        bool isFollowedBy = false;  // True for #-# / #=# (non-vacuous-fail on antecedent miss)
    };

    // An 'and' of fixed-length operands in an antecedent is their conjunction, so that the ends
    // of the antecedent are those of one sequence, as the NFA builds it
    static void conjoinAntecedentAnds(AstNode* propp) {
        // The roots of the 'and' trees: 'and's that are not an operand of another one
        std::vector<AstSAnd*> rootps;
        propp->foreach([&rootps](AstImplication* implp) {
            implp->lhsp()->foreach([&rootps](AstSAnd* andp) {
                if (andp->propertyControl()) return;
                const AstSAnd* const parentp = VN_CAST(andp->backp(), SAnd);
                if (!parentp || parentp->propertyControl()) rootps.push_back(andp);
            });
        });
        // Innermost first: conjoining an 'and' replaces the 'and's under its operands, also roots
        // under an operand of another operator, which the walk found after it
        for (auto it = rootps.rbegin(); it != rootps.rend(); ++it) {
            SvaNfaBuilder::conjoinFixedAndTree(*it);
        }
    }
    static PropertyParts decomposeProperty(AstNode* propp) {
        PropertyParts parts;
        if (AstPropSpec* const specp = VN_CAST(propp, PropSpec)) { propp = specp->propp(); }
        if (AstImplication* const implp = VN_CAST(propp, Implication)) {
            parts.hasImplication = true;
            parts.isOverlapped = implp->isOverlapped();
            parts.isFollowedBy = implp->isFollowedBy();
            conjoinAntecedentAnds(implp);
            parts.triggerExprp = implp->lhsp();
            parts.seqExprp = implp->rhsp();
        } else if (AstNodeExpr* const exprp = VN_CAST(propp, NodeExpr)) {
            parts.triggerExprp = nullptr;
            parts.seqExprp = exprp;
        }
        return parts;
    }

    // Whether an implication of antecedent trigp, evaluated from its start tick, succeeds
    // vacuously on that tick: trigp does not hold, or an implication of a Boolean antecedent
    // in the consequent that starts on the tick does (IEEE 1800-2023 16.14.8 h)
    static AstNodeExpr* newStartVacuousp(FileLine* flp, AstNodeExpr* trigp, bool overlapped,
                                         AstNodeExpr* consp) {
        AstNodeExpr* const vacuousp = new AstLogNot{flp, sampled(trigp->cloneTreePure(false))};
        AstImplication* const implp = overlapped ? VN_CAST(consp, Implication) : nullptr;
        if (!implp || implp->isFollowedBy() || hasMultiCycleExpr(implp->lhsp())) return vacuousp;
        return new AstLogOr{
            flp, vacuousp,
            newStartVacuousp(flp, implp->lhsp(), implp->isOverlapped(), implp->rhsp())};
    }
    static bool canSplitImplicationPassActions(const PropertyParts& parts) {
        UASSERT(parts.hasImplication,
                "Implication pass action split requested without implication");
        UASSERT(parts.triggerExprp, "Implication pass action split requested without trigger");
        // Direct vacuous/nonvacuous classification uses the antecedent value in the current
        // assertion attempt. Leave delayed antecedents on the existing NFA pass path.
        return !hasMultiCycleExpr(parts.triggerExprp);
    }

    // The pass action of assertp, taken from it, run on a vacuous success if vacuousp (when
    // non-null) holds, and on a nonvacuous success if nonvacuousp holds
    AstNodeStmt* newSplitPassActions(AstAssert* assertp, AstNodeExpr* vacuousp,
                                     AstNodeExpr* nonvacuousp) {
        AstNodeStmt* const passsp = assertp->passsp()->unlinkFrBackWithNext();
        AstNodeStmt* splitsp = nullptr;
        if (vacuousp) {
            AstNodeStmt* const vacuousBodyp = V3AssertCommon::cloneAction(passsp, m_actionNames);
            splitsp = newPassIf(assertp, vacuousp, vacuousBodyp, /*vacuous=*/true);
        }
        AstIf* const nonvacuousIfp = newPassIf(assertp, nonvacuousp, passsp, /*vacuous=*/false);
        return AstNode::addNextNull<AstNodeStmt>(splitsp, nonvacuousIfp);
    }

    // The pass action of assertp, taken from it, enabled by the pass control of a nonvacuous
    // success if nonvacuousp holds, else of a vacuous success. One action and a single test, so
    // a pass action that suspends does not see nonvacuousp change.
    AstIf* newExclusiveSplitPassActions(AstNodeCoverOrAssert* assertp, AstNodeExpr* nonvacuousp) {
        FileLine* const flp = assertp->fileline();
        AstNodeStmt* const passsp = assertp->passsp()->unlinkFrBackWithNext();
        AstNodeExpr* const passOnp
            = new AstCond{flp, nonvacuousp, newPassOnp(assertp, /*vacuous=*/false),
                          newPassOnp(assertp, /*vacuous=*/true)};
        AstIf* const ifp = new AstIf{flp, passOnp, passsp};
        ifp->isBoundsCheck(true);
        ifp->isAssertPassGate(true);
        ifp->user1(true);
        return ifp;
    }

    // vacuousp: when the antecedent ends without a match, by default when the attempt starting
    // on this tick has it false
    void splitImplicationPassActions(AstAssert* assertp, const PropertyParts& parts,
                                     AstNodeExpr* nonvacuousMatchp,
                                     AstNodeExpr* vacuousp = nullptr) {
        FileLine* const flp = assertp->fileline();
        if (!vacuousp && !parts.isFollowedBy) {
            vacuousp = new AstLogAnd{
                flp,
                m_loweringp->newStartOnp(assertp->controlVarp(), flp, assertp->userType(),
                                         assertp->directive(), /*attempts=*/false),
                new AstLogNot{flp, sampled(parts.triggerExprp->cloneTreePure(false))}};
        }
        AstNodeStmt* const splitsp = newSplitPassActions(assertp, vacuousp, nonvacuousMatchp);
        // Another attempt failing on the same tick runs the fail action instead
        prependPassActions(assertp, V3AssertCommon::cloneAction(splitsp, m_actionNames));
        assertp->addPasssp(splitsp);
    }

    // On a PropSpec-wrapped assertion whose NFA build failed with a semantic
    // error (errorEmitted), replace the body with a BitFalse const so later
    // passes see a well-formed AST. Returns true if replaced.
    // Report the first local variable read per attempt in nodep as unsupported, if any
    bool reportAttemptLocals(const AstNode* nodep) {
        const AstVarRef* firstp = nullptr;
        nodep->exists([&](const AstVarRef* refp) {
            if (m_attemptLocals.count(refp->varp())) firstp = refp;
            return firstp != nullptr;
        });
        if (!firstp) return false;
        const SvaAttemptLocal& localr = m_attemptLocals.at(firstp->varp());
        localr.nodep->v3warn(E_UNSUPPORTED, localr.msg);
        return true;
    }
    void replaceBodyOnBuildError(FileLine* flp, AstPropSpec* propSpecp, bool errorEmitted) {
        if (!errorEmitted) return;
        AstNode* const innerPropp = propSpecp->propp();
        innerPropp->replaceWith(new AstConst{flp, AstConst::BitFalse{}});
        VL_DO_DANGLING(pushDeletep(innerPropp), innerPropp);
    }

    // True if two clocking events have the same event expressions
    static bool sameClock(const AstSenItem* ap, const AstSenItem* bp) {
        for (; ap && bp; ap = VN_CAST(ap->nextp(), SenItem), bp = VN_CAST(bp->nextp(), SenItem)) {
            if (!ap->sameTree(bp)) return false;
        }
        return !ap && !bp;
    }
    // Replace a clocked sequence with its sequence
    void unwrapClockedSeq(AstSClocked* clockedp) {
        clockedp->replaceWith(clockedp->exprp()->unlinkFrBack());
        VL_DO_DANGLING(pushDeletep(clockedp), clockedp);
    }
    // Hoist a leading clocking event (IEEE 1800-2023 16.7):
    bool hoistClockedSeq(AstPropSpec* specp) {
        while (AstSClocked* const clockedp = VN_CAST(specp->propp(), SClocked)) {
            if (specp->sensesp()) {
                // The same clock as the property's does not make it multiclocked
                // (IEEE 1800-2023 16.13.2)
                if (sameClock(specp->sensesp(), clockedp->sensesp())) {
                    unwrapClockedSeq(clockedp);
                    continue;
                }
                clockedp->v3warn(E_UNSUPPORTED, "Unsupported: multiclocked sequence or property");
                replaceBodyOnBuildError(specp->fileline(), specp, true);
                return true;
            }
            specp->addSensesp(clockedp->sensesp()->unlinkFrBackWithNext());
            unwrapClockedSeq(clockedp);
        }
        // A clocking event elsewhere in the sequence is supported if it is the property's clock,
        // or else the default clocking's (IEEE 1800-2023 16.13.2)
        const AstSenItem* const clockp = specp->sensesp() ? specp->sensesp()
                                         : m_defaultClockingp
                                             ? m_defaultClockingp->sentreep()->sensesp()
                                             : nullptr;
        std::vector<AstSClocked*> nestedps;
        specp->propp()->foreach([&](AstSClocked* p) { nestedps.push_back(p); });
        for (AstSClocked* const nestedp : nestedps) {
            if (!sameClock(clockp, nestedp->sensesp())) {
                nestedp->v3warn(E_UNSUPPORTED,
                                "Unsupported: clocking event inside sequence expression");
                replaceBodyOnBuildError(specp->fileline(), specp, true);
                return true;
            }
        }
        for (AstSClocked* const nestedp : nestedps) unwrapClockedSeq(nestedp);
        return false;
    }

    // Build the NFA graph for a property body, handling both the antecedent
    // |-> consequent and simple sequence cases. Returns the consequent/body
    // BuildResult (invalid on parse/build failure).
    BuildResult buildAssertionGraph(SvaNfaBuilder& builder, SvaGraph& graph, AstNodeExpr* seqBodyp,
                                    const PropertyParts& parts, FileLine* flp) {
        if (!parts.hasImplication) return builder.build(seqBodyp);

        graph.m_startVertexp = graph.createStateVertex();
        return builder.buildImplicationEdges(parts.triggerExprp, seqBodyp, graph.m_startVertexp,
                                             parts.isOverlapped, parts.isFollowedBy,
                                             parts.triggerExprp, flp);
    }

    // The sum of the terms from lo to hi, a balanced tree of additions
    static AstNodeExpr* newSump(FileLine* flp, const std::vector<AstNodeExpr*>& termps, size_t lo,
                                size_t hi) {
        if (hi - lo == 1) return termps[lo];
        const size_t mid = lo + (hi - lo) / 2;
        return new AstAdd{flp, newSump(flp, termps, lo, mid), newSump(flp, termps, mid, hi)};
    }
    // Most terms of a count summed in one statement
    static constexpr size_t MAX_SUM_TERMS = 32;
    // Run stmtp once per count above one on each tick; the assertion runs it the first time
    void addActionReplay(AstSenTree* const senTreep, AstNodeExpr* countp, AstNodeStmt* stmtp) {
        FileLine* const flp = stmtp->fileline();
        // Each run is of another attempt, so one that suspends does not hold back the others
        stmtp = V3AssertCommon::newSpawnedAction(stmtp);
        AstVar* const remainingCountVarp
            = new AstVar{flp, VVarType::MODULETEMP, m_failCountNames.get(""),
                         m_modp->findBasicDType(VBasicDTypeKwd::UINT32)};
        remainingCountVarp->lifetime(VLifetime::STATIC_EXPLICIT);
        m_modp->addStmtsp(remainingCountVarp);
        // A count summing the threads of many states is added a term at a time, as one deep
        // sum is costly to compile
        AstNodeExpr* gatep = nullptr;  // The sum is the count if this holds, as kill ? sum : 0
        AstNodeExpr* ungatedp = nullptr;  // Count otherwise
        AstCond* const gatedp = VN_CAST(countp, Cond);
        if (gatedp && VN_IS(gatedp->thenp(), Add)) {
            gatep = gatedp->condp()->unlinkFrBack();
            ungatedp = gatedp->elsep()->unlinkFrBack();
            countp = gatedp->thenp()->unlinkFrBack();
            VL_DO_DANGLING(gatedp->deleteTree(), gatedp);
        }
        std::vector<AstNodeExpr*> termps;
        while (AstAdd* const addp = VN_CAST(countp, Add)) {
            termps.push_back(addp->rhsp()->unlinkFrBack());
            countp = addp->lhsp()->unlinkFrBack();
            VL_DO_DANGLING(addp->deleteTree(), addp);
        }
        termps.push_back(countp);
        std::reverse(termps.begin(), termps.end());
        // Each statement adds a chunk of the terms to the sum so far, held by a variable of its
        // own, so that a chunk of no threads does not assign a variable to itself
        AstNodeStmt* replayStmtsp = nullptr;
        AstVar* sumVarp = nullptr;
        for (size_t lo = 0; lo < termps.size(); lo += MAX_SUM_TERMS) {
            const size_t hi = std::min(lo + MAX_SUM_TERMS, termps.size());
            AstNodeExpr* sump = newSump(flp, termps, lo, hi);
            if (sumVarp) sump = new AstAdd{flp, new AstVarRef{flp, sumVarp, VAccess::READ}, sump};
            if (hi < termps.size()) {
                sumVarp = new AstVar{flp, VVarType::MODULETEMP, m_failCountNames.get(""),
                                     remainingCountVarp->dtypep()};
                sumVarp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_modp->addStmtsp(sumVarp);
            } else {
                sumVarp = remainingCountVarp;
            }
            replayStmtsp = AstNode::addNextNull<AstNodeStmt>(
                replayStmtsp,
                new AstAssign{flp, new AstVarRef{flp, sumVarp, VAccess::WRITE}, sump});
        }
        if (gatep) {
            replayStmtsp = new AstIf{
                flp, gatep, replayStmtsp,
                new AstAssign{flp, new AstVarRef{flp, remainingCountVarp, VAccess::WRITE},
                              ungatedp}};
        }
        AstLoop* const replayLoopp = new AstLoop{flp};
        replayLoopp->addStmtsp(
            new AstLoopTest{flp, replayLoopp,
                            new AstGt{flp, new AstVarRef{flp, remainingCountVarp, VAccess::READ},
                                      newTypedConstp(flp, remainingCountVarp->dtypep(), 1)}});
        replayLoopp->addStmtsp(stmtp);
        AstSub* const decrementedCountp
            = new AstSub{flp, new AstVarRef{flp, remainingCountVarp, VAccess::READ},
                         newTypedConstp(flp, remainingCountVarp->dtypep(), 1)};
        replayLoopp->addStmtsp(new AstAssign{
            flp, new AstVarRef{flp, remainingCountVarp, VAccess::WRITE}, decrementedCountp});
        replayStmtsp->addNext(replayLoopp);
        m_modp->addStmtsp(
            newAssertAlways(flp, VAlwaysKwd::ALWAYS, senTreep->cloneTree(false), replayStmtsp));
    }

    // Install pass-action gating and replay simultaneous failures and passes.
    void attachActionHandlers(AstAssert* const assertp, AstNodeExpr* matchExprp,
                              AstSenTree* const senTreep, AstNodeExpr* const failCountp,
                              AstNodeExpr* const passCountp) {
        // IEEE 1800-2023 16.14.1 requires one action-block evaluation per failed or passed
        // thread. AstAssert handles the first, so replay the rest, before the fail action
        // below gets the pass action prefix.
        if (failCountp) {
            addActionReplay(senTreep, failCountp,
                            newFailOnIf(assertp, V3AssertCommon::cloneAction(assertp->failsp(),
                                                                             m_actionNames)));
        }
        if (passCountp) {
            FileLine* const flp = assertp->fileline();
            addActionReplay(
                senTreep, passCountp,
                newPassIf(assertp, new AstConst{flp, AstConst::BitTrue{}},
                          V3AssertCommon::cloneAction(assertp->passsp(), m_actionNames),
                          /*vacuous=*/false));
        }
        // Gate pass handler on match to prevent vacuous-pass firings.
        if (matchExprp) {
            // needMatch implies passsp() was non-null when evaluated above;
            // lowering does not mutate the assert's pass-action between the
            // two reads, so passsp() is still non-null here.
            AstNodeStmt* passsp = assertp->passsp();
            UASSERT_OBJ(passsp, assertp, "needMatch set but passsp is null");
            passsp->unlinkFrBackWithNext();
            // Gated by the pass control here, as V3Assert leaves an if it takes as gated
            AstIf* const ifp = newPassIf(assertp, matchExprp, passsp, /*vacuous=*/false);
            assertp->addPasssp(ifp);
            // Fail-handler prefix for overlapping instances (IEEE 16.12):
            // fires when reject=1 && match=1 in the same cycle.
            prependPassActions(assertp, V3AssertCommon::cloneAction(ifp, m_actionNames));
        }
    }

    // Run the pass action once per attempt succeeding on a tick, of the counts it takes, under
    // the pass control of its vacuity
    void attachAttemptPassActions(AstAssert* const assertp, AstSenTree* const senTreep,
                                  AstNodeExpr* attemptPassCountp,
                                  AstNodeExpr* attemptNonvacuousPassCountp) {
        // Copies of conditions of the property, see withoutMatchItemsp
        attemptPassCountp = withoutMatchItemsp(attemptPassCountp);
        attemptNonvacuousPassCountp = withoutMatchItemsp(attemptNonvacuousPassCountp);
        if (!assertp->passsp()) {
            VL_DO_DANGLING(attemptPassCountp->deleteTree(), attemptPassCountp);
            VL_DO_DANGLING(attemptNonvacuousPassCountp->deleteTree(), attemptNonvacuousPassCountp);
            return;
        }
        FileLine* const flp = assertp->fileline();
        AstNodeStmt* const passsp = assertp->passsp()->unlinkFrBackWithNext();
        const auto newReplayp = [&](bool vacuous) {
            return newPassIf(assertp, new AstConst{flp, AstConst::BitTrue{}},
                             V3AssertCommon::cloneAction(passsp, m_actionNames), vacuous);
        };
        const AstNodeDType* const countDTypep = attemptPassCountp->dtypep();
        const auto newZerop = [&]() { return newTypedConstp(flp, countDTypep, 0); };
        AstNodeExpr* const vacuousCountp = new AstSub{
            flp, attemptPassCountp, attemptNonvacuousPassCountp->cloneTreePure(false)};
        AstNodeExpr* const nonvacuousp
            = new AstNeq{flp, attemptNonvacuousPassCountp->cloneTreePure(false), newZerop()};
        // The assertion runs the pass action once, under the pass control of a nonvacuous
        // success if any, tested once. The replays run the other passes, a replay running once
        // per count above one. The fail action prefix is the same pass.
        AstIf* const firstp = new AstIf{
            flp,
            new AstCond{flp, nonvacuousp, newPassOnp(assertp, /*vacuous=*/false),
                        new AstLogAnd{
                            flp, new AstNeq{flp, vacuousCountp->cloneTreePure(false), newZerop()},
                            newPassOnp(assertp, /*vacuous=*/true)}},
            passsp};
        firstp->isBoundsCheck(true);
        firstp->isAssertPassGate(true);
        firstp->user1(true);
        addActionReplay(senTreep, attemptNonvacuousPassCountp, newReplayp(false));
        // The vacuous count, one more when the assertion ran a nonvacuous pass
        addActionReplay(senTreep,
                        new AstAdd{flp, vacuousCountp,
                                   new AstCond{flp, nonvacuousp->cloneTreePure(false),
                                               newTypedConstp(flp, countDTypep, 1), newZerop()}},
                        newReplayp(true));
        assertp->addPasssp(firstp);
        prependPassActions(assertp, V3AssertCommon::cloneAction(firstp, m_actionNames));
    }

    void makeActionsReactive(AstNodeCoverOrAssert* assertp, AstSenTree* senTreep) {
        // A sequence event control resumes its waiters from the cover action
        const AstCover* const coverp = VN_CAST(assertp, Cover);
        if (coverp && coverp->isSeqEvent()) return;
        // A procedure that may suspend may evaluate it in a later time step
        if (m_procSuspends) return;
        std::string scope;
        for (const AstBegin* const beginp : m_namedBeginps) scope += "__DOT__" + beginp->name();
        // An assertion ending its attempts on a kill, on the clock event after it, runs the
        // actions of those ended before, as a kill on the event comes after its evaluation
        const V3AssertReactive::Site site{assertp,  m_modp, m_containerp,
                                          senTreep, scope,  m_loweringp->acksKill()};
        if (AstNodeStmt* const passsp = assertp->passsp()) {
            passsp->unlinkFrBackWithNext();
            assertp->addPasssp(m_reactive.newPending(site, passsp, m_actionNames));
        }
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        if (AstNodeStmt* const failsp = assertAssertp ? assertAssertp->failsp() : nullptr) {
            failsp->unlinkFrBackWithNext();
            assertAssertp->addFailsp(m_reactive.newPending(site, failsp, m_actionNames));
        }
    }

    static bool splitsImplicationPasssp(const AstNodeCoverOrAssert* assertp,
                                        const PropertyParts& parts) {
        const AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        return assertAssertp && assertAssertp->passsp() && parts.hasImplication
               && canSplitImplicationPassActions(parts);
    }

    // Takes ownership of outputp, and of matchp, matchCountp, failCountp and passCountp if
    // non-null. failCountp and passCountp count the failures and passes on a tick, to replay
    // their action blocks.
    void finishDirective(AstNodeCoverOrAssert* assertp, const PropertyParts& parts,
                         AstSenTree* senTreep, AstNodeExpr* outputp, AstNodeExpr* matchp,
                         AstNodeExpr* matchCountp, AstNodeExpr* failCountp,
                         AstNodeExpr* passCountp, AstNodeExpr* antecedentEndp,
                         AstNodeExpr* coverVacuousCountp = nullptr) {
        matchp = withoutMatchItemsp(matchp);
        failCountp = withoutMatchItemsp(failCountp);
        coverVacuousCountp = withoutMatchItemsp(coverVacuousCountp);
        AstNodeExpr* outputExprp = outputp;
        FileLine* const flp = assertp->fileline();
        AstPropSpec* const propp = VN_AS(assertp->propp(), PropSpec);
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        // Without 'else', a failure calls $error (IEEE 1800-2023 16.14.1). V3Assert adds it only
        // to an assertion with no fail action, once per tick, so it is added here first, to be
        // replayed for each attempt failing, and to take the pass actions put in the fail action.
        if (assertAssertp && !assertAssertp->failsp()) {
            assertAssertp->addFailsp(newDefaultFailp(flp, m_modp, "'assert' failed."));
        }
        if (countsMatches(assertp)) {
            UASSERT_OBJ(matchCountp, assertp, "Cover sequence missing match count");
            VL_DO_DANGLING(outputExprp->deleteTree(), outputExprp);
            // The test of the count runs the match items ending an operand of an 'and',
            // 'intersect' or 'within', and the count that its pass statement and coverage replay
            // on a match does not
            const bool operandItems = SvaNfaLowering::hasOperandMatchItems(propp->propp());
            AstNodeExpr* const testp = matchCountp->cloneTreePure(false);
            if (operandItems) {
                propp->matchCountp(withoutMatchItemsp(matchCountp));
                outputExprp = new AstNeq{flp, testp, newTypedConstp(flp, testp->dtypep(), 0)};
            } else {
                propp->matchCountp(matchCountp);
                outputExprp = new AstNeq{flp, withoutMatchItemsp(testp),
                                         newTypedConstp(flp, matchCountp->dtypep(), 0)};
            }
        } else if (matchCountp) {
            // That of a cover property, whose test runs the match items
            propp->matchCountp(withoutMatchItemsp(matchCountp));
        }

        // Its actions run in the Reactive region, from the decisions at the evaluation, which
        // the gating and replays below make
        makeActionsReactive(assertp, senTreep);
        // The pass statement of a cover runs on each vacuous success, of a count of them, with
        // no coverage credit, under the pass control of a vacuous success
        // A cover counts its vacuous successes only with a pass statement, which it keeps
        UASSERT_OBJ(!coverVacuousCountp || assertp->passsp(), assertp,
                    "Vacuous successes counted of a cover of no pass statement");
        if (coverVacuousCountp) {
            // A replay runs once per count above one
            AstNodeExpr* const countp = new AstAdd{
                flp, coverVacuousCountp, newTypedConstp(flp, coverVacuousCountp->dtypep(), 1)};
            addActionReplay(
                senTreep, countp,
                newPassIf(assertp, new AstConst{flp, AstConst::BitTrue{}},
                          V3AssertCommon::cloneAction(assertp->passsp(), m_actionNames),
                          /*vacuous=*/true));
        }

        const bool splitImplicationPasssp
            = splitsImplicationPasssp(assertp, parts) || antecedentEndp;
        if (assertAssertp) {
            attachActionHandlers(assertAssertp, parts.hasImplication ? nullptr : matchp, senTreep,
                                 failCountp, passCountp);
        }
        // After the replays, which clone the fail action without the pass action prefix
        if (splitImplicationPasssp) {
            splitImplicationPassActions(assertAssertp, parts, matchp, antecedentEndp);
        } else if (matchp && parts.hasImplication) {
            // Without a match per attempt, the pass of a delayed antecedent follows from no
            // rejection. After Off, only the attempts already executing still pass.
            AstNodeStmt* const passsp = assertAssertp->passsp()->unlinkFrBackWithNext();
            AstNodeExpr* const onp
                = m_loweringp->newStartOnp(assertp->controlVarp(), flp, assertp->userType(),
                                           assertp->directive(), /*attempts=*/false);
            assertAssertp->addPasssp(
                newPassIf(assertp, new AstLogOr{flp, onp, matchp}, passsp, /*vacuous=*/false));
        }

        AstNode* const innerPropp = propp->propp();
        innerPropp->replaceWith(outputExprp);
        VL_DO_DANGLING(pushDeletep(innerPropp), innerPropp);
        // V3Assert keeps the evaluation of such a procedural assertion at its statement
        assertp->nfaLowered(true);
    }

    // Outcome counts for a property if/case are wrong in an outcome-multiplying
    // context. Returns that context, or nullptr when the shape is supported.
    static const char* unsupportedPropertyControl(const AstNodeCoverOrAssert* assertp,
                                                  const AstNodeExpr* seqBodyp, bool negated) {
        if (!hasPropertyControlConjunction(seqBodyp)) return nullptr;
        if (negated) return "negation";
        if (VN_IS(assertp, Cover)) return "cover";
        if (VN_AS(assertp, Assert)->passsp()) return "a pass action";
        return nullptr;
    }

    // True if V3AssertPre lowers a chain of property instances with one fail per attempt: one
    // with a goto or nonconsecutive repetition, and without a cycle delay or an assertion local
    // variable, which V3AssertPre does not lower in a clocked property
    static bool isPreChain(const AstPropSpec* specp) {
        bool repetition = false;
        const bool unsupported = specp->exists([&](const AstNode* np) {
            if (VN_IS(np, SGotoRep) || VN_IS(np, SNonConsRep)) repetition = true;
            const AstVarRef* const refp = VN_CAST(np, VarRef);
            return (refp && refp->varp()->isAssertLocal()) || VN_IS(np, SExpr);
        });
        return repetition && !unsupported;
    }

    // Reject unsupported shapes.
    // Returns the PropSpec to lower, or nullptr when fully handled here.
    // True if the assertion is in a procedure whose clock the lowering cannot take (see
    // processAssertion)
    bool proceduralUnsupported(const AstNodeCoverOrAssert* const assertp,
                               const AstPropSpec* const propp) const {
        const AstCover* const coverp = VN_CAST(assertp, Cover);
        if (propp->sensesp() || !m_alwaysp || (coverp && coverp->isSeqEvent())
            || (m_defaultClockingp && !m_alwaysClockp)) {
            return false;
        }
        return isUnderProceduralCondition(assertp)
               || (m_alwaysp->sentreep() && m_alwaysp->sentreep()->sensesp()->nextp());
    }
    // Success and nonvacuity of a property evaluated on its start tick
    struct SingleTickProp final {
        AstNodeExpr* successp = nullptr;  // Holds when the property holds
        AstNodeExpr* nonvacuousp = nullptr;  // Holds when nonvacuous; nullptr if always
    };
    static AstNodeExpr* newOrNonvacuous(FileLine* flp, AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        if (!lhsp || !rhsp) {
            if (lhsp) VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
            if (rhsp) VL_DO_DANGLING(rhsp->deleteTree(), rhsp);
            return nullptr;
        }
        return new AstLogOr{flp, lhsp, rhsp};
    }
    static AstNodeExpr* newAndNonvacuous(FileLine* flp, AstNodeExpr* condp, AstNodeExpr* nonvacp) {
        return nonvacp ? new AstLogAnd{flp, condp, nonvacp} : condp;
    }
    static void deleteSingleTickProp(SingleTickProp& prop) {
        if (prop.successp) VL_DO_DANGLING(prop.successp->deleteTree(), prop.successp);
        if (prop.nonvacuousp) VL_DO_DANGLING(prop.nonvacuousp->deleteTree(), prop.nonvacuousp);
    }
    // Build the success and nonvacuity of nodep (IEEE 1800-2023 16.14.8), or return false
    // if nodep is not evaluated on its start tick
    static bool buildSingleTickProp(AstNodeExpr* nodep, SingleTickProp& prop) {
        FileLine* const flp = nodep->fileline();
        SingleTickProp lhs;
        SingleTickProp rhs;
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            if (!implp->isOverlapped() || implp->isFollowedBy()) return false;
            // Match item assignments belong to the antecedent, not to its checks
            AstNodeExpr* antp = implp->lhsp();
            if (const AstExprStmt* const exprStmtp = VN_CAST(antp, ExprStmt)) {
                antp = exprStmtp->resultp();
            }
            if (!buildSingleTickProp(antp, lhs) || lhs.nonvacuousp
                || !buildSingleTickProp(implp->rhsp(), rhs)) {
                deleteSingleTickProp(lhs);
                deleteSingleTickProp(rhs);
                return false;
            }
            // 16.12.7, 16.14.8 h
            prop.successp = new AstLogOr{
                flp, new AstLogNot{flp, lhs.successp->cloneTreePure(false)}, rhs.successp};
            prop.nonvacuousp = newAndNonvacuous(flp, lhs.successp, rhs.nonvacuousp);
            return true;
        }
        if (const AstAbortOn* const abortp = VN_CAST(nodep, AbortOn)) {
            // On a single tick the abort condition holds during the evaluation if it holds
            // on the tick (16.12.14, 16.14.8 ab-ae)
            if (!buildSingleTickProp(abortp->propp(), rhs)) return false;
            AstNodeExpr* const condp = abortp->condp()->cloneTreePure(false);
            prop.successp = abortp->kind().isAccept()
                                ? static_cast<AstNodeExpr*>(new AstLogOr{flp, condp, rhs.successp})
                                : new AstLogAnd{flp, new AstLogNot{flp, condp}, rhs.successp};
            prop.nonvacuousp = newAndNonvacuous(
                flp, new AstLogNot{flp, abortp->condp()->cloneTreePure(false)}, rhs.nonvacuousp);
            return true;
        }
        if (const AstLogNot* const notp = VN_CAST(nodep, LogNot)) {
            // 16.12.3, 16.14.8 d
            if (!buildSingleTickProp(notp->lhsp(), lhs)) return false;
            prop.successp = new AstLogNot{flp, lhs.successp};
            prop.nonvacuousp = lhs.nonvacuousp;
            return true;
        }
        const AstNodeBiop* const biopp = VN_CAST(nodep, NodeBiop);
        const AstSAnd* const andp = VN_CAST(nodep, SAnd);
        const bool iff = VN_IS(nodep, LogEq);
        if ((andp && !andp->propertyControl()) || VN_IS(nodep, SOr) || VN_IS(nodep, LogOr)
            || iff) {
            if (!buildSingleTickProp(biopp->lhsp(), lhs)
                || !buildSingleTickProp(biopp->rhsp(), rhs)) {
                deleteSingleTickProp(lhs);
                deleteSingleTickProp(rhs);
                return false;
            }
            // 16.12.4, 16.12.5, 16.12.8, 16.14.8 e, f and aa
            if (andp) {
                prop.successp = new AstLogAnd{flp, lhs.successp, rhs.successp};
            } else if (iff) {
                prop.successp = new AstLogEq{flp, lhs.successp, rhs.successp};
            } else {
                prop.successp = new AstLogOr{flp, lhs.successp, rhs.successp};
            }
            prop.nonvacuousp = newOrNonvacuous(flp, lhs.nonvacuousp, rhs.nonvacuousp);
            return true;
        }
        // A side effect is left where V3AssertPre evaluates it once. An s_eventually waits for
        // its operand.
        if (!nodep->isPure() || hasMultiCycleExpr(nodep) || nodep->exists([](const AstNode* np) {
                return VN_IS(np, Implication) || VN_IS(np, Eventually);
            })) {
            return false;
        }
        prop.successp = nodep->cloneTreePure(false);  // A boolean, so nonvacuous (16.14.8 a)
        return true;
    }

    // V3AssertPre lowers a property evaluated on its start tick to a boolean, so when an
    // assertion of it can succeed vacuously, lower its operators here and split its pass
    // action on its nonvacuity (IEEE 1800-2023 16.14.8)
    void lowerSingleTickProp(AstNodeCoverOrAssert* assertp) {
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        // A cover property runs its pass statement on a vacuous success too, but counts
        // only its nonvacuous successes (IEEE 1800-2023 16.14.3, 20.11)
        AstCover* const coverp = VN_CAST(assertp, Cover);
        const bool cover = coverp && !coverp->isCoverSeq() && !coverp->isSeqEvent()
                           && (coverp->passsp() || coverp->coverincsp());
        if (!assertAssertp && !cover) return;
        AstNodeExpr* const bodyp = VN_AS(assertp->propp(), PropSpec)->propp();
        if (!bodyp->exists(
                [](const AstNode* np) { return VN_IS(np, Implication) || VN_IS(np, AbortOn); })) {
            return;
        }
        // A future value function delays the evaluation of the property
        // (IEEE 1800-2023 16.9.4), but not of a condition in its pass action
        if (bodyp->exists([](const AstNode* np) { return isFutureValueFn(np); })) return;
        // A boolean body is left in place, with its match item assignments, but that of a
        // cover, as V3AssertPre counts only the nonvacuous successes of its implications
        const bool lowerBody = hasMultiCycleExpr(bodyp) || cover;
        if (lowerBody && bodyp->exists([](const AstExprStmt*) { return true; })) return;
        SingleTickProp prop;
        if (!buildSingleTickProp(bodyp, prop)) return;
        // One never vacuous is left as it is, but a cover, whose coverage counts its successes
        if (!prop.nonvacuousp && !cover) {
            deleteSingleTickProp(prop);
            return;
        }
        if (lowerBody) {
            bodyp->replaceWith(prop.successp);
            VL_DO_DANGLING(pushDeletep(bodyp), bodyp);
        } else {
            VL_DO_DANGLING(prop.successp->deleteTree(), prop.successp);
        }
        if (!prop.nonvacuousp) return;
        if (cover && coverp->coverincsp()) {
            // The coverage counts the nonvacuous successes
            FileLine* const flp = assertp->fileline();
            AstNodeStmt* const incsp = coverp->coverincsp()->unlinkFrBackWithNext();
            coverp->addCoverincsp(
                new AstIf{flp, sampled(prop.nonvacuousp->cloneTreePure(false)), incsp});
        }
        if (assertp->passsp()) {
            // The pass action runs only when the property holds. A single-tick property has
            // one attempt per tick, so no fail action prefix.
            assertp->addPasssp(newExclusiveSplitPassActions(assertp, sampled(prop.nonvacuousp)));
        } else {
            VL_DO_DANGLING(prop.nonvacuousp->deleteTree(), prop.nonvacuousp);
        }
    }
    AstPropSpec* prepareAssertionProp(AstNodeCoverOrAssert* assertp) {
        if (reportSequenceRepOperand(assertp->propp())) {
            VL_DO_DANGLING(pushDeletep(assertp->unlinkFrBack()), assertp);
            return nullptr;
        }
        if (AstPropSpec* const specp = VN_CAST(assertp->propp(), PropSpec)) {
            // Blackbox only the ranged eventually, leaving surrounding sequences to the NFA.
            specp->propp()->foreach([this](AstEventually* ep) {
                if (!ep->loBoundp()) return;
                ep->v3warn(E_UNSUPPORTED,
                           "Unsupported: " << ep->verilogKwd() << "[] (in property expression)");
                ep->replaceWith(new AstConst{ep->fileline(), AstConst::BitTrue{}});
                VL_DO_DANGLING(pushDeletep(ep), ep);
            });
            // Leave a chain of property instances with a goto or nonconsecutive repetition to
            // V3AssertPre: the NFA lowering reports one fail for attempts failing in the same
            // cycle, but each attempt fails (IEEE 1800-2023 16.14.1). V3AssertPre keeps no
            // per-attempt storage for a local variable, and does not lower a range delay.
            if (specp->fromInstanceChain() && isPreChain(specp)) return nullptr;
            if (hoistClockedSeq(specp)) return nullptr;
        }

        AstPropSpec* const propp = VN_AS(assertp->propp(), PropSpec);
        // A strong sequence inside the property is the sequence if it matches on its first tick,
        // or in a cover, where strength makes no difference; else unsupported as for a strong
        // property below
        std::vector<AstSStrength*> strongps;
        propp->foreach([&](AstSStrength* strongp) { strongps.push_back(strongp); });
        for (AstSStrength* const strongp : strongps) {
            if (!VN_IS(assertp, Cover) && hasMultiCycleExpr(strongp->exprp())) {
                strongp->v3warn(E_UNSUPPORTED,
                                "Unsupported: strong sequence in " + assertp->verilogKwd() + ".");
                replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
                return nullptr;
            }
            strongp->replaceWith(strongp->exprp()->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(strongp), strongp);
        }
        if (!VN_IS(assertp, Cover)
            && effectiveAssertPropStrength(propp) == VPropStrength::STRONG) {
            propp->v3warn(E_UNSUPPORTED,
                          "Unsupported: strong property in " + assertp->verilogKwd() + ".");
            replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
            return nullptr;
        }

        // Sequences that never match are constant false, so the operators over them see it
        std::unordered_set<const AstNode*> neverps;
        SvaNfaBuilder::foldNeverMatch(propp, neverps);
        // An operator over properties evaluated on their start tick makes a single-cycle one
        if (hasMultiCycleExpr(propp)) lowerSingleTickProp(assertp);
        // A single-cycle property stays with V3AssertPre, which computes the values continuously,
        // unless its values feed back on themselves, or read the time where they are lowered
        // here, so as they are sampled; one feeding back is lowered or reported unsupported here.
        // A local variable read in an s_eventually needs the value of its attempt, kept until the
        // operand holds, so is not computed continuously (IEEE 1800-2023 16.10, 16.12.13).
        if (!hasMultiCycleExpr(propp) && !readsLocalInEventually(propp)
            && (!AssertNfaMatchItemVisitor::valueNeedsLowering(m_modp, m_localValueNames,
                                                               m_ftaskInfo, propp)
                || (!AssertNfaMatchItemVisitor::valueFeedsBack(m_modp, m_localValueNames,
                                                               m_ftaskInfo, propp)
                    && (!AssertNfaMatchItemVisitor::valueReadsTime(m_modp, m_localValueNames,
                                                                   m_ftaskInfo, propp)
                        || proceduralUnsupported(assertp, propp)
                        || singleCycleUnsupported(propp))))) {
            lowerSingleTickProp(assertp);
            return nullptr;
        }
        if (const AstNode* const callp = matchItemCall(propp)) {
            callp->v3warn(E_UNSUPPORTED, "Unsupported: subroutine call match item in a multi-cycle"
                                         " property (IEEE 1800-2023 16.11)");
            VL_DO_DANGLING(pushDeletep(assertp->unlinkFrBack()), assertp);
            return nullptr;
        }
        if (isBareTopLevelUntil(propp)) return nullptr;
        // An 'iff' is a Boolean equivalence (AstLogEq), which cannot hold a multi-cycle operand.
        // A followed-by operand is reported more specifically by V3AssertPre.
        const AstLogEq* iffp = nullptr;
        propp->foreach([&](const AstLogEq* eqp) {
            const bool multiCycle = eqp->exists([eqp](const AstNodeExpr* np) {
                if (!np->isMultiCycleSva()) return false;
                for (const AstNode* abovep = np; abovep != eqp; abovep = abovep->aboveLoopp()) {
                    const AstImplication* const implp = VN_CAST(abovep, Implication);
                    if (implp && implp->isFollowedBy()) return false;
                }
                return true;
            });
            if (multiCycle) iffp = eqp;
        });
        if (iffp) {
            iffp->v3warn(E_UNSUPPORTED, "Unsupported: property 'iff' with a multi-cycle operand"
                                        " (IEEE 1800-2023 16.12.8)");
            replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
            return nullptr;
        }
        return propp;
    }

    // True if a statement in an always procedure is under a condition or loop
    static bool isUnderProceduralCondition(const AstNode* nodep) {
        for (const AstNode* abovep = nodep->aboveLoopp(); !VN_IS(abovep, Always);
             abovep = abovep->aboveLoopp()) {
            if (!VN_IS(abovep, Begin)) return true;
        }
        return false;
    }
    // A future value function of a multi-cycle property that V3Assert cannot lower, or nullptr
    static const AstNode* unloweredFuturep(const AstPropSpec* propp, const PropertyParts& parts) {
        // V3Assert evaluates the property one global clock tick late, delaying the other values
        // of its final condition (IEEE 1800-2023 16.9.4), so future values are supported only in
        // a boolean consequent, which stays in the final condition. One in the disable
        // condition is illegal, which V3Assert reports.
        const AstNode* futurep = nullptr;
        const AstNode* const searchp = !parts.hasImplication || hasMultiCycleExpr(parts.seqExprp)
                                           ? propp->propp()
                                           : parts.triggerExprp;
        searchp->exists([&futurep](const AstNode* np) {
            if (!isFutureValueFn(np)) return false;
            futurep = np;
            return true;
        });
        return futurep;
    }

    // A memo of oneThreadPerAttempt, of a walk that changes no node
    struct OneThreadMemo final {
        std::unordered_map<const AstSExpr*, bool> ones;
        uint64_t walked = 0;  // Elements walked, see "NFA prefix repetition nodes walked"
    };
    // True if an evaluation attempt of a property has at most one thread at a time. With memop,
    // memoized for each element of a sequence, as asked of each element of nested ones.
    static bool oneThreadPerAttempt(const AstNodeExpr* nodep, bool top,
                                    OneThreadMemo* memop = nullptr) {
        // `b or p` evaluates p only when b is false, see buildBoolOrProp, where its abort, of
        // any kind, accepts or rejects through the automaton, see buildAbortOn
        if (top) {
            if (const AstNodeExpr* const propp = boolOrAbortOperand(nodep)) {
                return oneThreadPerAttempt(VN_AS(propp, AbortOn)->propp(), false);
            }
        }
        // Only a top-level synchronous abort keeps each live thread one whole attempt
        if (const AstAbortOn* const abortp = VN_CAST(nodep, AbortOn)) {
            const VAbortKind kind = abortp->kind();
            return top
                   && (kind.m_e == VAbortKind::SYNC_ACCEPT_ON
                       || kind.m_e == VAbortKind::SYNC_REJECT_ON)
                   && oneThreadPerAttempt(abortp->propp(), false);
        }
        if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            if (memop) {
                const auto it = memop->ones.find(sexprp);
                if (it != memop->ones.end()) return it->second;
                ++memop->walked;
            }
            const bool one
                = !VN_AS(sexprp->delayp(), Delay)->isRangeDelay()
                  && (!sexprp->preExprp() || oneThreadPerAttempt(sexprp->preExprp(), false, memop))
                  && oneThreadPerAttempt(sexprp->exprp(), false, memop);
            if (memop) memop->ones.emplace(sexprp, one);
            return one;
        }
        // A goto repetition repeats a boolean (IEEE 1800-2023 16.9.2), so one of one count keeps
        // one thread; a consecutive repetition of a multi-cycle sequence is reported as
        // unsupported
        if (const AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            const AstConst* const maxp = VN_CAST(repp->maxCountp(), Const);
            return !repp->maxCountp()
                   || (maxp && maxp->toUInt() == VN_AS(repp->countp(), Const)->toUInt());
        }
        if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            return !repp->maxCountp() && !repp->unbounded();
        }
        // An until of booleans keeps one thread of the attempt waiting (IEEE 1800-2023 16.12.12)
        if (const AstUntil* const untilp = VN_CAST(nodep, Until)) {
            return isBoolean(untilp->lhsp()) && isBoolean(untilp->rhsp());
        }
        // A boolean antecedent starts at most one thread of the attempt
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return !implp->isFollowedBy() && isBoolean(implp->lhsp())
                   && oneThreadPerAttempt(implp->rhsp(), false);
        }
        return isBoolean(nodep);
    }
    // The abort p of `b or p` with b boolean, which buildBoolOrProp builds, else nullptr
    static const AstNodeExpr* boolOrAbortOperand(const AstNodeExpr* nodep) {
        const AstSOr* const orp = VN_CAST(nodep, SOr);
        if (!orp) return nullptr;
        if (SvaNfaBuilder::isPlainBooleanExpr(orp->lhsp()) && VN_IS(orp->rhsp(), AbortOn)) {
            return orp->rhsp();
        }
        if (SvaNfaBuilder::isPlainBooleanExpr(orp->rhsp()) && VN_IS(orp->lhsp(), AbortOn)) {
            return orp->lhsp();
        }
        return nullptr;
    }
    // Whether nodep is a strong until or s_eventually of booleans, which attempt groups take as
    // one-state automata, see SvaGroupNfaBuilder::buildLivenessNfa
    static bool isStrongBooleanLiveness(const AstNodeExpr* nodep) {
        if (const AstUntil* const untilp = VN_CAST(nodep, Until)) {
            return untilp->isStrong() && isBoolean(untilp->lhsp()) && isBoolean(untilp->rhsp());
        }
        const AstEventually* const eventuallyp = VN_CAST(nodep, Eventually);
        return eventuallyp && eventuallyp->isStrong() && isBoolean(eventuallyp->exprp());
    }
    // An until, after any implications
    static bool isUntilConsequent(const AstNodeExpr* nodep) {
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return isUntilConsequent(implp->rhsp());
        }
        return VN_IS(nodep, Until);
    }
    // The sequence of an assertion's attempts, the consequent of any implications other than
    // followed-by, if SvaNfaBuilder::buildUnboundedRepTail lowers it, or nullptr
    static const AstSExpr* repTailRoot(const AstNodeExpr* nodep) {
        while (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            if (implp->isFollowedBy()) return nullptr;
            nodep = implp->rhsp();
        }
        const AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        return sexprp && SvaNfaBuilder::isUnboundedRepTail(sexprp) ? sexprp : nullptr;
    }
    // True if each implication of nodep starts at most one thread of the attempt
    static bool oneThreadPerImplication(const AstNodeExpr* nodep) {
        while (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            if (!oneThreadPerAttempt(implp->lhsp(), false)) return false;
            nodep = implp->rhsp();
        }
        return true;
    }
    static bool isBoolean(const AstNodeExpr* nodep) {
        return !nodep->exists([](const AstNodeExpr* exprp) { return exprp->isMultiCycleSva(); });
    }
    // True if implp and those nested in its consequent are implications, not followed-by, and
    // the innermost consequent is a goto repetition of a boolean
    static bool gotoConsequent(const AstImplication* implp) {
        const AstNodeExpr* consequentp = implp;
        while (true) {
            if (const AstSClocked* const clockedp = VN_CAST(consequentp, SClocked)) {
                consequentp = clockedp->exprp();
            } else if (const AstImplication* const innerp = VN_CAST(consequentp, Implication)) {
                if (innerp->isFollowedBy()) return false;
                consequentp = innerp->rhsp();
            } else {
                break;
            }
        }
        const AstSGotoRep* const repp = VN_CAST(consequentp, SGotoRep);
        return repp && isBoolean(repp->exprp());
    }

    // True if each attempt of a consequent has at most one thread at a time, as of a sequence
    // with one (see oneThreadPerAttempt), or an until or s_eventually of booleans, waiting in
    // one state until it resolves
    static bool oneThreadPerConsequent(const AstNodeExpr* nodep) {
        while (const AstEventually* const evp = VN_CAST(nodep, Eventually)) nodep = evp->exprp();
        if (const AstUntil* const untilp = VN_CAST(nodep, Until)) {
            return oneThreadPerAttempt(untilp->lhsp(), false)
                   && oneThreadPerAttempt(untilp->rhsp(), false);
        }
        return oneThreadPerAttempt(nodep, false);
    }

    // Whether the merged automaton may miscount the attempts of a cover, counting two
    // succeeding on one tick once, or an accepted one as covered: of an 'or', of a repetition of
    // a range of counts, of an antecedent of several lengths, of a property operator over an
    // implication, of an acceptance, of a reject of a sequence of several lengths, of a negation
    // of a multi-cycle operand, whose attempts may succeed together as it can no longer match,
    // or of a property if/case, which it does not support
    static bool coverMiscounted(const SvaAttemptNode& tree, const AstNodeExpr* bodyp,
                                int implications, bool other, bool lengthsSplit) {
        return lengthsSplit || (other && implications)
               || hasAttemptKind(tree, SvaAttemptNode::Kind::ACCEPT)
               || (hasAttemptKind(tree, SvaAttemptNode::Kind::REJECT) && isVarLenSequence(tree))
               || (hasAttemptKind(tree, SvaAttemptNode::Kind::NOT) && hasMultiCycleExpr(bodyp))
               || bodyp->exists([](const AstNode* np) {
                      const AstSConsRep* const repp = VN_CAST(np, SConsRep);
                      const AstSAnd* const andp = VN_CAST(np, SAnd);
                      return VN_IS(np, SOr) || (repp && (repp->maxCountp() || repp->unbounded()))
                             || (andp && andp->propertyControl());
                  });
    }
    // Count the implications of the tree, and find whether it has another property operator
    static void findAttemptKinds(const SvaAttemptNode& node, int& implications, bool& other) {
        using Kind = SvaAttemptNode::Kind;
        if (node.lengthsJoin) {
            // One implication, of the consequent of each branch
            const SvaAttemptNode* branchp = &node;
            while (branchp->lengthsJoin) branchp = branchp->lhsp.get();
            findAttemptKinds(*branchp, implications, other);
            return;
        }
        if (node.kind == Kind::IMPLICATION) {
            ++implications;
        } else if (node.kind != Kind::SEQUENCE) {
            other = true;
        }
        if (node.lhsp) findAttemptKinds(*node.lhsp, implications, other);
        if (node.rhsp) findAttemptKinds(*node.rhsp, implications, other);
    }
    // True if the tree has a node of the kind
    static bool hasAttemptKind(const SvaAttemptNode& node, SvaAttemptNode::Kind kind) {
        return node.kind == kind || (node.lhsp && hasAttemptKind(*node.lhsp, kind))
               || (node.rhsp && hasAttemptKind(*node.rhsp, kind));
    }
    // True if the tree has an 'and' or 'intersect' with an operand of variable length, whose
    // matches the NFA lowering pairs across attempts
    static bool hasVarLenAnd(const SvaAttemptNode& node) {
        if (node.seqp) return node.seqp->varLenAnd;
        // Also of an 'or' of sequences of different lengths, as the alternatives of an empty
        // match next to a cycle delay are (IEEE 1800-2023 16.9.2.1)
        const auto varLen = [](const SvaAttemptNode& opNode) {
            return opNode.seqp ? opNode.seqp->minLen != opNode.seqp->maxLen
                               : isVarLenSequence(opNode);
        };
        if (node.kind == SvaAttemptNode::Kind::AND && (varLen(*node.lhsp) || varLen(*node.rhsp))) {
            return true;
        }
        return (node.lhsp && hasVarLenAnd(*node.lhsp)) || (node.rhsp && hasVarLenAnd(*node.rhsp));
    }
    // Collect the lengths of the sequences of an 'or' of sequences; false if not one
    static bool sequenceOrLengths(const SvaAttemptNode& node, std::set<int>& lengths) {
        using Kind = SvaAttemptNode::Kind;
        if (node.kind == Kind::OR) {
            return sequenceOrLengths(*node.lhsp, lengths)
                   && sequenceOrLengths(*node.rhsp, lengths);
        }
        if (node.kind != Kind::SEQUENCE) return false;
        // A sequence of variable length counts as two lengths
        if (node.seqp) {
            lengths.insert(node.seqp->minLen);
            lengths.insert(node.seqp->maxLen);
        } else {
            lengths.insert(node.latency);
        }
        return true;
    }
    // True if the tree is a sequence of variable length or a sequence 'or' of operands not all
    // of one length, or a negation of one, whose matches the NFA lowering counts by tick or by
    // match end rather than by attempt
    static bool isVarLenSequence(const SvaAttemptNode& node, bool underAborts = true) {
        using Kind = SvaAttemptNode::Kind;
        const SvaAttemptNode* nodep = &node;
        // Also under aborts, which end the attempts in flight but do not tell them apart
        while (nodep->kind == Kind::NOT
               || (underAborts && (nodep->kind == Kind::ACCEPT || nodep->kind == Kind::REJECT))) {
            nodep = nodep->lhsp.get();
        }
        std::set<int> lengths;
        return (nodep->kind == Kind::OR || nodep->kind == Kind::SEQUENCE)
               && sequenceOrLengths(*nodep, lengths) && lengths.size() > 1;
    }
    // The tree to lower per attempt of an asserted property with an implication and another
    // property operator, which may be another implication, or of a property with an 'and' of an
    // operand of variable length, if each operand of it resolves within a fixed number of ticks
    // The implication of the tree not split by the lengths of its antecedent, or nullptr
    static const SvaAttemptNode* findOverLimit(const SvaAttemptNode& node) {
        if (node.overLimitp) return &node;
        if (node.lhsp) {
            if (const SvaAttemptNode* const foundp = findOverLimit(*node.lhsp)) return foundp;
        }
        return node.rhsp ? findOverLimit(*node.rhsp) : nullptr;
    }
    // Whether a property reads a sequence's triggered state, which the merged automaton reads on
    // the tick of an attempt as set there (IEEE 1800-2023 16.13.6); the lowering per attempt and
    // attempt groups keep the values sampled before it is set
    static bool readsTriggered(const AstNode* nodep) {
        return nodep->exists([](const AstCMethodHard* methodp) {
            return methodp->method() == VCMethod::EVENT_IS_TRIGGERED;
        });
    }
    // Sets errored if reporting an error
    // passOverLimitr: set if over its limits it leaves a pass action to the merged automaton
    static std::unique_ptr<SvaAttemptNode> attemptTree(const AstNodeCoverOrAssert* assertp,
                                                       AstNodeExpr* bodyp, bool& errored,
                                                       bool& passOverLimitr) {
        // A subroutine call of a match item or a future value is not on a tick of the attempt,
        // and a cover sequence counts each match. A local variable read is a sampled value of
        // a fixed number of ticks before (see AssertNfaMatchItemVisitor), the same for all the
        // attempts reading it on a tick, other than one read per attempt (SvaAttemptLocal),
        // which only this lowering keeps apart.
        const bool cover = VN_IS(assertp, Cover);
        if ((!cover && !VN_IS(assertp, Assert)) || (cover && countsMatches(assertp))
            || bodyp->exists(
                [](const AstNode* np) { return VN_IS(np, ExprStmt) || isFutureValueFn(np); })) {
            return nullptr;
        }
        std::unique_ptr<SvaAttemptNode> treep = SvaNfaBuilder::buildAttemptTree(bodyp);
        if (!treep) return nullptr;
        int implications = 0;
        bool other = false;
        findAttemptKinds(*treep, implications, other);
        // An implication split by the lengths of its antecedent has a pass of each attempt.
        // The merged automaton counts the nonvacuous successes of a cover, but not the vacuous
        // ones of each attempt on which a pass statement also runs, so a cover with one is
        // lowered as an assertion is; one with none where its attempts may be miscounted. It
        // keeps a cover reading a sequence's triggered state.
        const bool lengthsSplit = treep->lengthsJoin || treep->antSeqp;
        const AstCover* const coverp = VN_CAST(assertp, Cover);
        const bool countsOnly
            = coverp && (!coverp->passsp() || coverp->isSeqEvent() || readsTriggered(bodyp));
        const bool coverAttempts
            = coverp && !coverp->isSeqEvent() && !readsTriggered(bodyp)
              && coverMiscounted(*treep, bodyp, implications, other, lengthsSplit);
        // The merged automaton does not lower a sequence 'or' of a multi-cycle operand inside
        // another operator of the sequence of an asserted property or of its consequent (IEEE
        // 1800-2023 16.9.7)
        const AstImplication* const bodyImplp = VN_CAST(bodyp, Implication);
        const AstNodeExpr* const seqp
            = bodyImplp ? (bodyImplp->isFollowedBy() ? nullptr : bodyImplp->rhsp())
                        : (treep->kind == SvaAttemptNode::Kind::SEQUENCE ? bodyp : nullptr);
        const bool innerOr = !cover && seqp && hasInnerMultiCycleOr(seqp);
        // The pass action of an implication into a consequent of several match lengths, which the
        // merged automaton runs at each match, not once at the first match of an attempt (IEEE
        // 1800-2023 16.12.6, 16.14.1)
        // The merged automaton keeps a property reading a sequence's triggered state, which
        // it reads on the tick of the attempt as set there (IEEE 1800-2023 16.13.6); the
        // values this lowering keeps are sampled before it is set
        const bool passAttempts = !countsOnly && assertp->passsp()
                                  && treep->kind == SvaAttemptNode::Kind::IMPLICATION
                                  && treep->lhsp && isVarLenSequence(*treep->lhsp)
                                  && !bodyp->exists([](const AstCMethodHard* methodp) {
                                         return methodp->method() == VCMethod::EVENT_IS_TRIGGERED;
                                     });
        // The pass action of an accept_on, which the merged automaton runs once on a tick where
        // the abort accepts attempts, not once for each (IEEE 1800-2023 16.12.14, 16.14.1); as
        // above, not of a property reading a sequence's triggered state
        const bool acceptPasses = !countsOnly && assertp->passsp()
                                  && hasAttemptKind(*treep, SvaAttemptNode::Kind::ACCEPT)
                                  && !bodyp->exists([](const AstCMethodHard* methodp) {
                                         return methodp->method() == VCMethod::EVENT_IS_TRIGGERED;
                                     });
        // Of several lengths, also under an abort, unless the property reads a sequence's
        // triggered state
        const bool varLen = isVarLenSequence(*treep, !readsTriggered(bodyp));
        const bool mergedTakes = !coverAttempts && !readsAttemptLocal(bodyp)
                                 && !hasVarLenAnd(*treep)
                                 && !SvaNfaBuilder::rangeOperandNeedsEngine(bodyp) && !innerOr
                                 && (countsOnly || !implications || (!other && implications < 2))
                                 && (countsOnly || (!varLen && !lengthsSplit));
        if (mergedTakes && !passAttempts && !acceptPasses) return nullptr;
        if (const SvaAttemptNode* const limitp = findOverLimit(*treep)) {
            // The NFA lowering of an implication with an antecedent of variable length gives
            // the attempts in flight one state, so where another property operator needs the
            // outcome of each attempt, it is unsupported; a pass action it takes as before
            // A pass action the merged automaton would run at each match, see processAssertion
            if (mergedTakes && (passAttempts || acceptPasses)) passOverLimitr = true;
            if (limitp != treep.get() && !mergedTakes) {
                const AstImplication* const implp = limitp->overLimitp;
                std::string limit = "of more than "
                                    + std::to_string(SvaNfaBuilder::MAX_ANTECEDENT_LENGTHS)
                                    + " match lengths";
                if (limitp->overLimit == SvaAttemptNode::OverLimit::LATENCY) {
                    limit
                        = "longer than " + std::to_string(SvaAttemptNode::MAX_LATENCY) + " cycles";
                } else if (limitp->overLimit == SvaAttemptNode::OverLimit::TICKS) {
                    limit = "whose match lengths make implications of more than "
                            + std::to_string(SvaNfaBuilder::MAX_ANTECEDENT_BRANCH_TICKS)
                            + " cycles in all, a consequent cycle counting 1/"
                            + std::to_string(SvaNfaBuilder::CONSEQUENT_TICKS_PER_BRANCH_TICK);
                }
                implp->lhsp()->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: " << (implp->isFollowedBy() ? "followed-by" : "implication")
                                    << " in another property operator with an antecedent " << limit
                                    << " (IEEE 1800-2023 "
                                    << (implp->isFollowedBy() ? "16.12.9" : "16.12.7") << ").");
                errored = true;
            }
            return nullptr;
        }
        if (treep->latency > SvaAttemptNode::MAX_LATENCY) {
            V3Stats::addStatSum("Assertions, NFA per-attempt properties over width limit", 1);
            if (mergedTakes && (passAttempts || acceptPasses)) passOverLimitr = true;
            return nullptr;
        }
        return treep;
    }

    // A sequence of a property decides an attempt at its first match, so an operand of an 'and'
    // of it may match its shortest way: with a match of an operand, the 'and' matches no later
    // with a shorter match of the other (IEEE 1800-2023 16.9.5). So a repetition of a boolean
    // without a bound at the end of such an operand repeats it the fewest times, as it would
    // otherwise keep threads of attempts already matched, paired with those of other attempts.
    void shortenAndOperands(AstNodeExpr* nodep, bool inAnd) {
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            shortenAndOperands(implp->rhsp(), false);
        } else if (AstLogNot* const notp = VN_CAST(nodep, LogNot)) {
            shortenAndOperands(notp->lhsp(), inAnd);
        } else if (AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            shortenAndOperands(andp->lhsp(), true);
            shortenAndOperands(andp->rhsp(), true);
        } else if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            shortenAndOperands(orp->lhsp(), inAnd);
            shortenAndOperands(orp->rhsp(), inAnd);
        } else if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            shortenAndOperands(sexprp->exprp(), inAnd);
        } else if (AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            // A match item runs on each repetition (IEEE 1800-2023 16.10, 16.11)
            if (!inAnd || !repp->unbounded() || VN_AS(repp->countp(), Const)->isZero()
                || repp->exprp()->isMultiCycleSva()
                || repp->exprp()->exists([](const AstExprStmt*) { return true; })) {
                return;
            }
            repp->unbounded(false);
            ++m_statShortenedReps;
        }
    }

    // A sequence 'and', 'intersect' or 'within' of booleans is the logical 'and', and an 'or'
    // of booleans the logical 'or' where its two matches are one, as in an operand of a boolean
    // operator like 'not' (IEEE 1800-2023 16.9.5-16.9.7, 16.9.10), which the lowering of a
    // boolean can emit
    struct BoolSeqInfo final {
        bool oneTick = true;  // Of booleans and sequence operators of booleans
        bool matchItem = false;  // Has a match item, which runs on each match of its operand
    };
    using BoolSeqInfos = std::unordered_map<const AstNode*, BoolSeqInfo>;
    static bool isBoolSeqOp(const AstNode* nodep) {
        return VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect) || VN_IS(nodep, SOr)
               || VN_IS(nodep, SWithin);
    }
    // The information of nodep and of each node under it, once for each node
    static BoolSeqInfo boolSeqInfo(const AstNode* nodep, BoolSeqInfos& infos, size_t& visits) {
        ++visits;
        BoolSeqInfo info;
        const AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr);
        if (exprp
            && ((exprp->isMultiCycleSva() && !isBoolSeqOp(exprp)) || VN_IS(exprp, Implication))) {
            info.oneTick = false;
        }
        const AstExprStmt* const itemp = VN_CAST(nodep, ExprStmt);
        if (itemp && itemp->matchItems()) info.matchItem = true;
        for (const AstNode* const opp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* childp = opp; childp; childp = childp->nextp()) {
                const BoolSeqInfo childInfo = boolSeqInfo(childp, infos, visits);
                info.oneTick &= childInfo.oneTick;
                info.matchItem |= childInfo.matchItem;
            }
        }
        infos.emplace(nodep, info);
        return info;
    }
    // The logical operator a sequence operator of booleans is lowered to, if any
    enum class BoolSeqLowering : uint8_t { NONE, AND, OR };
    // The logical operator nodep is lowered to under backp, or under an operator lowered to a
    // logical operator if underLogical
    static BoolSeqLowering boolSeqLowering(const AstNode* nodep, const AstNode* backp,
                                           bool underLogical, bool countMatches,
                                           const BoolSeqInfos& infos) {
        if (!isBoolSeqOp(nodep)) return BoolSeqLowering::NONE;
        const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
        const AstSAnd* const andp = VN_CAST(biopp, SAnd);
        if (andp && andp->propertyControl()) return BoolSeqLowering::NONE;
        // An 'or' of booleans that both hold is two matches of a sequence, which only count
        // where the matches are counted, in an element of a sequence or an operand of
        // 'within', 'intersect' or 'throughout'
        const bool underBoolean
            = underLogical || VN_IS(backp, LogNot) || VN_IS(backp, LogAnd) || VN_IS(backp, LogOr);
        if (VN_IS(biopp, SOr) && !underBoolean
            && (countMatches
                || !(VN_IS(backp, SExpr) || VN_IS(backp, SWithin) || VN_IS(backp, SIntersect)
                     || VN_IS(backp, SThroughout)))) {
            return BoolSeqLowering::NONE;
        }
        if (infos.at(biopp).matchItem || !infos.at(biopp->lhsp()).oneTick
            || !infos.at(biopp->rhsp()).oneTick) {
            return BoolSeqLowering::NONE;
        }
        return VN_IS(biopp, SOr) ? BoolSeqLowering::OR : BoolSeqLowering::AND;
    }
    // The operands of the operators lowered with nodep to the same logical operator, in order
    static void boolSeqChain(AstNode* nodep, BoolSeqLowering lowering, bool countMatches,
                             const BoolSeqInfos& infos, std::vector<AstNodeExpr*>& leaves,
                             size_t& lowered) {
        const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
        ++lowered;
        for (AstNodeExpr* const operandp : {biopp->lhsp(), biopp->rhsp()}) {
            if (boolSeqLowering(operandp, nodep, true, countMatches, infos) == lowering) {
                boolSeqChain(operandp, lowering, countMatches, infos, leaves, lowered);
            } else {
                leaves.push_back(operandp);
            }
        }
    }
    // The logical operator of leaves[lo, hi), balanced so its depth grows with the logarithm
    // of the number of its operands
    static AstNodeExpr* balancedLogical(const std::vector<AstNodeExpr*>& leaves, size_t lo,
                                        size_t hi, BoolSeqLowering lowering,
                                        const AstNode* dtypeFromp) {
        if (hi - lo == 1) return leaves[lo];
        const size_t mid = lo + (hi - lo) / 2;
        AstNodeExpr* const lhsp = balancedLogical(leaves, lo, mid, lowering, dtypeFromp);
        AstNodeExpr* const rhsp = balancedLogical(leaves, mid, hi, lowering, dtypeFromp);
        FileLine* const flp = lhsp->fileline();
        AstNodeExpr* const logp = lowering == BoolSeqLowering::OR
                                      ? static_cast<AstNodeExpr*>(new AstLogOr{flp, lhsp, rhsp})
                                      : new AstLogAnd{flp, lhsp, rhsp};
        logp->dtypeFrom(dtypeFromp);
        return logp;
    }
    // Lower the operators of nodep and of the nodes under it, from the top, so the boolean
    // operator an operator is lowered to is known to its operands. A chain of operators
    // lowered to one logical operator is balanced, as a long chain of one is costly to
    // optimize later.
    static void lowerBoolSeqOps(AstNode* nodep, bool countMatches, const BoolSeqInfos& infos,
                                size_t& lowered) {
        const BoolSeqLowering lowering
            = boolSeqLowering(nodep, nodep->backp(), false, countMatches, infos);
        if (lowering != BoolSeqLowering::NONE) {
            std::vector<AstNodeExpr*> leaves;
            boolSeqChain(nodep, lowering, countMatches, infos, leaves, lowered);
            for (AstNodeExpr* const leafp : leaves) leafp->unlinkFrBack();
            AstNodeExpr* const logp = balancedLogical(leaves, 0, leaves.size(), lowering, nodep);
            nodep->replaceWith(logp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            for (AstNodeExpr* const leafp : leaves) {
                lowerBoolSeqOps(leafp, countMatches, infos, lowered);
            }
            return;
        }
        for (AstNode* const opp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode *childp = opp, *nextp; childp; childp = nextp) {
                nextp = childp->nextp();
                lowerBoolSeqOps(childp, countMatches, infos, lowered);
            }
        }
    }
    static void lowerBooleanSeqOps(AstNode* propp, bool countMatches) {
        BoolSeqInfos infos;
        size_t visits = 0;
        size_t lowered = 0;
        boolSeqInfo(propp, infos, visits);
        lowerBoolSeqOps(propp, countMatches, infos, lowered);
        V3Stats::addStatSum("Assertions, NFA boolean sequence operators lowered", lowered);
        V3Stats::addStatSum("Assertions, NFA boolean sequence operator visits", visits);
    }

    // At the end of a property, b[=M:N] first matches and fails where b[->M] does, while each
    // later tick it matches on would succeed the attempt again (IEEE 1800-2023 16.9.2)
    void gotoPropertyEndNonCons(AstNodeExpr* nodep) {
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            gotoPropertyEndNonCons(implp->rhsp());
        } else if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            gotoPropertyEndNonCons(sexprp->exprp());
        } else if (AstSNonConsRep* const repp = VN_CAST(nodep, SNonConsRep)) {
            // A zero minimum count also matches empty, which b[->0] does not
            const AstConst* const countp = VN_CAST(repp->countp(), Const);
            if (!countp || countp->isZero()) return;
            AstSGotoRep* const gotop = new AstSGotoRep{
                repp->fileline(), repp->exprp()->unlinkFrBack(), repp->countp()->unlinkFrBack()};
            gotop->dtypeFrom(repp);
            repp->replaceWith(gotop);
            VL_DO_DANGLING(pushDeletep(repp), repp);
        }
    }

    // A bounded ranged cycle delay, which a sequence prefix does not take, see applyRangeDelay
    static bool hasBoundedRangeDelay(const AstNode* nodep) {
        return nodep->exists([](const AstDelay* delayp) {
            return delayp->isCycleDelay() && delayp->isRangeDelay() && !delayp->isUnbounded();
        });
    }
    // Move a bounded ranged cycle delay out of the prefix of sexprp, as sequence concatenation
    // is associative and distributes over 'or' (IEEE 1800-2023 16.9.2, 16.9.7):
    // `(r ##[m:n] x) ##k y` is `r ##[m:n] (x ##k y)`, and `(s1 or s2) ##k y` is
    // `(s1 ##k y) or (s2 ##k y)`. Other prefixes keep the delay.
    void reassociateRangePrefix(AstSExpr* sexprp) {
        while (sexprp->preExprp() && VN_IS(sexprp->delayp(), Delay)
               && hasBoundedRangeDelay(sexprp->preExprp())) {
            FileLine* const flp = sexprp->fileline();
            if (AstSExpr* const innerp = VN_CAST(sexprp->preExprp(), SExpr)) {
                if (!VN_IS(innerp->delayp(), Delay)) return;
                // With an empty x, `(r ##j x) ##k y` is `r ##(j-1) 1 ##k y`, without a match
                // for j 0, and `r ##j (x ##k y)` is `r ##j ##(k-1) y`, without one for k 0
                // (IEEE 1800-2023 16.9.2.1), so an x that can match empty moves only where both
                // minimums are positive
                const auto minZero = [](const AstNodeStmt* stmtp) {
                    const AstConst* const minp = VN_CAST(VN_AS(stmtp, Delay)->lhsp(), Const);
                    return !minp || minp->isZero();
                };
                if ((minZero(sexprp->delayp()) || minZero(innerp->delayp()))
                    && innerp->exprp()->exists([](const AstNodeExpr* np) {
                           const AstNodeExpr* countp = nullptr;
                           if (const AstSConsRep* const repp = VN_CAST(np, SConsRep)) {
                               countp = repp->countp();
                           } else if (const AstSNonConsRep* const repp
                                      = VN_CAST(np, SNonConsRep)) {
                               countp = repp->countp();
                           }
                           const AstConst* const constp = VN_CAST(countp, Const);
                           return countp && (!constp || constp->isZero());
                       })) {
                    return;
                }
                innerp->unlinkFrBack();
                // Each sequence keeps the location of its delay
                AstSExpr* const tailp = new AstSExpr{
                    sexprp->fileline(), innerp->exprp()->unlinkFrBack(),
                    sexprp->delayp()->unlinkFrBack(), sexprp->exprp()->unlinkFrBack()};
                tailp->dtypeFrom(sexprp);
                if (innerp->preExprp()) sexprp->preExprp(innerp->preExprp()->unlinkFrBack());
                sexprp->delayp(innerp->delayp()->unlinkFrBack());
                sexprp->fileline(innerp->fileline());
                sexprp->exprp(tailp);
                VL_DO_DANGLING(pushDeletep(innerp), innerp);
                reassociateRangePrefix(tailp);
            } else if (AstSOr* const orp = VN_CAST(sexprp->preExprp(), SOr)) {
                AstNodeStmt* const delayp = sexprp->delayp()->unlinkFrBack();
                AstNodeExpr* const tailExprp = sexprp->exprp()->unlinkFrBack();
                AstSExpr* const lhsp
                    = new AstSExpr{flp, orp->lhsp()->unlinkFrBack(), delayp->cloneTree(false),
                                   tailExprp->cloneTree(false)};
                AstSExpr* const rhsp
                    = new AstSExpr{flp, orp->rhsp()->unlinkFrBack(), delayp, tailExprp};
                lhsp->dtypeFrom(sexprp);
                rhsp->dtypeFrom(sexprp);
                AstSOr* const newp = new AstSOr{orp->fileline(), lhsp, rhsp};
                newp->dtypeFrom(orp);
                sexprp->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(sexprp), sexprp);
                reassociateRangePrefix(lhsp);
                reassociateRangePrefix(rhsp);
                return;
            } else {
                return;
            }
        }
    }
    void reassociateRangePrefixes(AstNodeExpr* nodep) {
        // Not with match items, whose local variable flow is checked on the sequence as written
        // (IEEE 1800-2023 16.10)
        if (!hasBoundedRangeDelay(nodep) || nodep->exists([](const AstExprStmt*) { return true; }))
            return;
        std::vector<AstSExpr*> sexprps;
        nodep->foreach([&](AstSExpr* sexprp) { sexprps.push_back(sexprp); });
        // Each before the sequences that contain it, which stay in the tree
        for (auto it = sexprps.rbegin(); it != sexprps.rend(); ++it) reassociateRangePrefix(*it);
    }

    // Finish a directive of the outcome counts of each tick of its attempts
    void finishAttemptDirective(AstNodeCoverOrAssert* assertp,
                                const SvaNfaLowering::SignalSet& signals, AstSenTree* senTreep) {
        FileLine* const flp = assertp->fileline();
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        AstNodeExpr* failCountp = signals.threadFailCountp;
        // An assertion without 'else' gets the default fail action, see finishDirective
        if (!assertAssertp) VL_DO_DANGLING(failCountp->deleteTree(), failCountp);
        if (const AstCover* const coverp = VN_CAST(assertp, Cover)) {
            // A cover counts the attempts succeeding nonvacuously, and runs its pass statement
            // also on the others succeeding (IEEE 1800-2023 16.14.3)
            AstNodeExpr* rejectp = signals.requiredStepRejectp;
            AstNodeExpr* passCountp = signals.attemptPassCountp;
            VL_DO_DANGLING(rejectp->deleteTree(), rejectp);
            AstNodeExpr* const countp = signals.attemptNonvacuousPassCountp;
            AstNodeExpr* vacuousCountp = nullptr;
            if (coverp->passsp() && !coverp->isSeqEvent()) {
                // The nonvacuous passes are of the passes, so the difference does not wrap
                vacuousCountp = new AstSub{flp, passCountp, countp->cloneTreePure(false)};
            } else {
                VL_DO_DANGLING(passCountp->deleteTree(), passCountp);
            }
            finishDirective(assertp, PropertyParts{}, senTreep,
                            new AstNeq{flp, countp->cloneTreePure(false),
                                       newTypedConstp(flp, countp->dtypep(), 0)},
                            nullptr, countp, nullptr, nullptr, nullptr, vacuousCountp);
            return;
        }
        finishDirective(assertp, PropertyParts{}, senTreep,
                        SvaNfaLowering::assembleResult(assertp, false, nullptr, signals, nullptr),
                        nullptr, nullptr, failCountp, nullptr, nullptr);
        // After the replays, which clone the fail action without the pass action prefix
        attachAttemptPassActions(assertAssertp, senTreep, signals.attemptPassCountp,
                                 signals.attemptNonvacuousPassCountp);
    }
    // The aborts over the consequent of an implication flattened, see newFlatAntecedentp
    struct FlatConsequent final {
        // Of each, outermost first, its condition, not owned, and whether it is an accept_on,
        // else a reject_on
        std::vector<std::pair<AstNodeExpr*, bool>> aborts;
    };
    // Lower a weak assertion or cover property to attempt groups, if they support it, taking
    // senTreep; false if not
    // bodyp is the body of the property after the 'not's processAssertion took it to negate;
    // negated: the consequent is negated, which groups take for an implication (see
    // groupsNegate)
    // abortp: the aborts over the property of parts, which end every attempt in flight, if any
    // flatp: of a consequent flattened, its aborts, see newFlatAntecedentp
    // matches: of a cover sequence, counting each match of each attempt (see
    // SvaGroupProperty::m_matches)
    bool lowerAttemptGroups(AstNodeCoverOrAssert* assertp, const PropertyParts& parts,
                            AstNodeExpr* bodyp, AstSenTree* senTreep, AstNodeExpr* disableExprp,
                            bool negated, const AstAbortOn* abortp = nullptr,
                            const FlatConsequent* flatp = nullptr, bool matches = false) {
        const bool flatAborts = flatp && !flatp->aborts.empty();
        const AstCover* const coverp = VN_CAST(assertp, Cover);
        UASSERT_OBJ(!matches || countsMatches(assertp), assertp, "Matches of no cover sequence");
        if (coverp ? (coverp->isCoverSeq() && !matches) || coverp->isSeqEvent()
                   : !VN_IS(assertp, Assert)) {
            return false;
        }
        if (parts.isFollowedBy) return false;
        UASSERT_OBJ(!negated || !flatAborts, assertp, "Negated property of a flattened abort");
        // Of a cover sequence, a match counts as it ends, whatever the strength
        if (!matches
            && effectiveAssertPropStrength(VN_AS(assertp->propp(), PropSpec))
                   != VPropStrength::WEAK) {
            return false;
        }
        SvaGroupProperty prop;
        prop.m_negated = negated;
        prop.m_matches = matches;
        if (!prop.build(parts.hasImplication ? parts.triggerExprp : nullptr, parts.isOverlapped,
                        bodyp, flatAborts ? &flatp->aborts : nullptr)) {
            // The merged automaton lowers it instead, which may not count it per attempt
            if (!passCopy()) {
                V3Stats::addStatSum("Assertions, NFA attempt group properties refused", 1);
            }
            m_groupsRefused = !prop.m_overLimit;
            if (prop.m_overLimit && matches && !passCopy()) {
                assertp->v3warn(EC_INFO, "Matches of the attempts of this cover sequence are not"
                                         " told apart, as its sequence exceeds the limits of"
                                         " their states; its pass statement and coverage may"
                                         " count once per tick rather than once per match"
                                         " (IEEE 1800-2023 16.14.3).");
            } else if (prop.m_overLimit && !passCopy()) {
                assertp->v3warn(EC_INFO, "Attempts of this assertion are not told apart, as its"
                                         " property exceeds the limits of their states; its"
                                         " actions may run once per tick rather than once per"
                                         " attempt (IEEE 1800-2023 16.14.1).");
            }
            return false;
        }
        finishAttemptDirective(
            assertp, m_loweringp->lowerGroups(assertp, prop, senTreep, disableExprp, abortp),
            senTreep);
        VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
        UINFO(4, "Attempt group converted assertion at " << assertp->fileline() << endl);
        return true;
    }
    // True if attempt groups take a negated property, of a negated consequent of an
    // implication, whose obligations fail on a match (see SvaGroupProperty::m_negated)
    static bool groupsNegate(const PropertyParts& parts) {
        return parts.hasImplication && !parts.isFollowedBy;
    }
    // The condition of any of the aborts of flat, owned by the caller
    static AstNodeExpr* newFlatAbortCondp(FileLine* flp, const FlatConsequent& flat) {
        AstNodeExpr* condp = nullptr;
        for (const auto& abort : flat.aborts) {
            AstNodeExpr* const abortCondp = abort.first->cloneTreePure(false);
            condp = condp ? new AstLogOr{flp, condp, abortCondp} : abortCondp;
            condp->dtypeSetBit();
        }
        return condp;
    }
    // The antecedent, owned by the caller, of the implication of parts with the antecedents of
    // the implications of booleans in its consequent joined to its own, as `(a ##0 c) |-> q` for
    // `a |-> (c |-> q)` and `(a ##1 c) |-> q` for `a |=> (c |-> q)`, vacuous as either antecedent
    // has no match (IEEE 1800-2023 16.12.7, 16.14.8), also of booleans in fixed cycle delays, as
    // `(a ##0 (c ##1 d)) |-> q`, under the aborts tick by tick, see booleanTicks; and in flatr
    // the conditions of the aborts
    // among them, nested at one point, which end an attempt of their operand on a tick a
    // condition holds, from its start (16.12.14). The implications under the aborts join as a
    // sequence, from the start of the aborts, of the conjunction of the antecedents of each tick,
    // the last implication of `|=>` adding a tick of 1, as the consequent starts on the tick that
    // sequence matches; on each tick before its last, the condition f of any abort ends it as a
    // match, as `f or (c && !f ##1 ...)`, and on its last it joins as `d || f`. So an
    // implication under the aborts which is vacuous on a tick their condition holds starts the
    // consequent, whose obligation the abort then fails, or accepts, on that tick, as it does an
    // obligation in flight. bodyr: the consequent, then the innermost consequent; overlappedr:
    // whether that starts on the tick the antecedent matches. Or nullptr, if the consequent has
    // no such implication or abort.
    static AstNodeExpr* newFlatAntecedentp(const PropertyParts& parts, AstNodeExpr*& bodyr,
                                           bool& overlappedr, FlatConsequent& flatr) {
        flatr = FlatConsequent{};
        AstNodeExpr* flatp = nullptr;
        bool overlapped = parts.isOverlapped;
        // Under the aborts: whether they start on the tick the antecedent before them matches,
        // and the antecedents of each tick from their start, owned, a nullptr for a tick of 1
        bool abortOverlapped = true;
        std::vector<AstNodeExpr*> tickps;
        AstNodeExpr* bodyp = bodyr;
        while (true) {
            if (const AstAbortOn* const abortp = VN_CAST(bodyp, AbortOn)) {
                if (!tickps.empty() || !isBoolean(abortp->condp())) break;
                if (flatr.aborts.empty()) abortOverlapped = overlapped;
                flatr.aborts.emplace_back(abortp->condp(), abortp->kind().isAccept());
                bodyp = abortp->propp();
                continue;
            }
            const AstImplication* const implp = VN_CAST(bodyp, Implication);
            if (!implp || implp->isFollowedBy()) break;
            FileLine* const iflp = implp->fileline();
            // Under the aborts, an antecedent of booleans in fixed cycle delays joins as its
            // ticks, as `(c ##1 d) |-> q` is `c |=> (d |-> q)` (IEEE 1800-2023 16.12.7)
            std::vector<AstNodeExpr*> condps;
            if (isBoolean(implp->lhsp())) {
                condps.push_back(implp->lhsp()->cloneTreePure(false));
            } else if (flatr.aborts.empty()) {
                // Before the aborts, it joins as the sequence
                if (!isBooleanTicks(implp->lhsp())) break;
                condps.push_back(implp->lhsp()->cloneTreePure(false));
            } else if (!booleanTicks(implp->lhsp(), condps)) {
                for (AstNodeExpr* const condp : condps) {
                    if (condp) VL_DO_DANGLING(condp->deleteTree(), condp);
                }
                break;
            }
            if (!flatr.aborts.empty()) {
                for (size_t i = 0; i < condps.size(); ++i) {
                    if (tickps.empty() || i != 0 || !overlapped) {
                        tickps.push_back(condps[i]);
                    } else {
                        tickps.back() = andTicks(iflp, tickps.back(), condps[i]);
                    }
                }
            } else {
                AstNodeExpr* const condp = condps.front();
                if (!flatp) flatp = parts.triggerExprp->cloneTreePure(false);
                AstDelay* const delayp
                    = new AstDelay{iflp, new AstConst{iflp, overlapped ? 0U : 1U}, true};
                flatp = new AstSExpr{iflp, flatp, delayp, condp};
                flatp->dtypeSetBit();
            }
            overlapped = implp->isOverlapped();
            bodyp = implp->rhsp();
        }
        if (!flatp && flatr.aborts.empty()) return nullptr;
        if (!flatp) flatp = parts.triggerExprp->cloneTreePure(false);
        if (!tickps.empty()) {
            FileLine* const flp = bodyp->fileline();
            // A consequent of `|=>` starts a tick after the last antecedent
            if (!overlapped) tickps.push_back(nullptr);
            overlapped = true;
            AstNodeExpr* seqp = tickps.back();
            if (seqp) {
                seqp = new AstLogOr{flp, seqp, newFlatAbortCondp(flp, flatr)};
                seqp->dtypeSetBit();
            } else {
                seqp = new AstConst{flp, AstConst::BitTrue{}};
            }
            for (auto it = std::next(tickps.rbegin()); it != tickps.rend(); ++it) {
                AstNodeExpr* const notCondp = new AstLogNot{flp, newFlatAbortCondp(flp, flatr)};
                notCondp->dtypeSetBit();
                AstNodeExpr* const tickp = andTicks(flp, *it, notCondp);
                AstDelay* const delayp = new AstDelay{flp, new AstConst{flp, 1U}, true};
                AstNodeExpr* const nextp = new AstSExpr{flp, tickp, delayp, seqp};
                nextp->dtypeSetBit();
                seqp = new AstSOr{flp, newFlatAbortCondp(flp, flatr), nextp};
            }
            AstDelay* const delayp
                = new AstDelay{flp, new AstConst{flp, abortOverlapped ? 0U : 1U}, true};
            flatp = new AstSExpr{flp, flatp, delayp, seqp};
            flatp->dtypeSetBit();
        }
        bodyr = bodyp;
        overlappedr = overlapped;
        return flatp;
    }
    // The conjunction of two antecedents of a tick, owned, either a nullptr for a tick of 1
    static AstNodeExpr* andTicks(FileLine* flp, AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        if (!lhsp) return rhsp;
        if (!rhsp) return lhsp;
        AstNodeExpr* const andp = new AstLogAnd{flp, lhsp, rhsp};
        andp->dtypeSetBit();
        return andp;
    }
    // Whether nodep is a sequence of booleans, or of repetitions of a fixed count of them, in
    // cycle delays of a fixed number of ticks, see booleanTicks
    static bool isBooleanTicks(const AstNodeExpr* nodep) {
        if (isBoolean(nodep)) return true;
        if (booleanRepCount(nodep)) return true;
        const AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        const AstDelay* const delayp = sexprp ? VN_CAST(sexprp->delayp(), Delay) : nullptr;
        if (!delayp || !VN_IS(delayp->lhsp(), Const) || delayp->isRangeDelay()
            || delayp->throughoutp()) {
            return false;
        }
        return (!sexprp->preExprp() || isBooleanTicks(sexprp->preExprp()))
               && isBooleanTicks(sexprp->exprp());
    }
    // The count of a consecutive repetition of a fixed count of at least 1 of a boolean, as
    // `c [*2]`, the same as `c ##1 c` (IEEE 1800-2023 16.9.2), or 0
    static uint32_t booleanRepCount(const AstNodeExpr* nodep) {
        const AstSConsRep* const repp = VN_CAST(nodep, SConsRep);
        if (!repp || repp->maxCountp() || repp->unbounded() || !isBoolean(repp->exprp())) {
            return 0;
        }
        const AstConst* const countp = VN_CAST(repp->countp(), Const);
        // A count past this many ticks keeps the repetition as it is
        constexpr uint32_t maxCount = 256;
        if (!countp || countp->toUInt() > maxCount) return 0;
        return countp->toUInt();
    }
    // The ticks of a sequence of booleans, or of repetitions of a fixed count of them, in cycle
    // delays of a fixed number of ticks, each the conjunction of its booleans, a nullptr for a
    // tick of none, appended to ticksr, owned by the caller, as `c`, nullptr, `d` for `c ##2 d`;
    // or false if it is not such a sequence
    static bool booleanTicks(AstNodeExpr* nodep, std::vector<AstNodeExpr*>& ticksr) {
        FileLine* const flp = nodep->fileline();
        if (isBoolean(nodep)) {
            ticksr.push_back(nodep->cloneTreePure(false));
            return true;
        }
        if (const uint32_t count = booleanRepCount(nodep)) {
            AstNodeExpr* const exprp = VN_AS(nodep, SConsRep)->exprp();
            for (uint32_t i = 0; i < count; ++i) ticksr.push_back(exprp->cloneTreePure(false));
            return true;
        }
        AstSExpr* const sexprp = VN_CAST(nodep, SExpr);
        const AstDelay* const delayp = sexprp ? VN_CAST(sexprp->delayp(), Delay) : nullptr;
        const AstConst* const cyclesp = delayp ? VN_CAST(delayp->lhsp(), Const) : nullptr;
        if (!cyclesp || delayp->isRangeDelay() || delayp->throughoutp()) return false;
        if (sexprp->preExprp()) {
            if (!booleanTicks(sexprp->preExprp(), ticksr)) return false;
        } else {
            // A leading delay starts on the tick of the sequence's start
            ticksr.push_back(nullptr);
        }
        const uint32_t cycles = cyclesp->toUInt();
        for (uint32_t i = 1; i < cycles; ++i) ticksr.push_back(nullptr);
        std::vector<AstNodeExpr*> nextps;
        if (!booleanTicks(sexprp->exprp(), nextps)) {
            for (AstNodeExpr* const tickp : nextps) {
                if (tickp) VL_DO_DANGLING(tickp->deleteTree(), tickp);
            }
            return false;
        }
        auto it = nextps.begin();
        if (cycles == 0) {
            // Joined to the tick before
            AstNodeExpr* const firstp = *it;
            ++it;
            ticksr.back() = andTicks(flp, ticksr.back(), firstp);
        }
        ticksr.insert(ticksr.end(), it, nextps.end());
        return true;
    }
    // True if an implication's antecedent has matches after a wait of varying length, or a
    // consecutive repetition with an empty match, as a written-out first_match of a ranged
    // delay has, whose threads the merged automaton shares between attempts
    static bool waitingAntecedent(const PropertyParts& parts) {
        return parts.hasImplication && !parts.isFollowedBy
               && parts.triggerExprp->exists([](const AstNode* np) {
                      const AstDelay* const delayp = VN_CAST(np, Delay);
                      const AstSConsRep* const repp = VN_CAST(np, SConsRep);
                      const AstConst* const minp = repp ? VN_CAST(repp->countp(), Const) : nullptr;
                      return VN_IS(np, SGotoRep) || VN_IS(np, SNonConsRep) || VN_IS(np, SOr)
                             || (delayp && delayp->isRangeDelay()) || (minp && minp->isZero());
                  });
    }
    // True if an implication's antecedent has a consecutive repetition of a boolean with no
    // maximum count and a nonzero minimum, as `a[+]`, whose matches the threads of all the
    // attempts in the repetition share in the merged automaton, so that attempts failing on
    // one tick fail once
    static bool unboundedRepAntecedent(const PropertyParts& parts) {
        return parts.hasImplication && !parts.isFollowedBy
               && parts.triggerExprp->exists([](const AstSConsRep* repp) {
                      const AstConst* const minp = VN_CAST(repp->countp(), Const);
                      return repp->unbounded() && !(minp && minp->isZero())
                             && !repp->exprp()->isMultiCycleSva();
                  });
    }
    // True if an implication's antecedent matches with several lengths, and its consequent waits
    // with no length bound, as `a[*1:2] |-> c[->1] ##0 d`, whose waits the merged automaton
    // shares between the attempts, so that the consequent of one attempt decides another
    static bool variableAntecedentWait(const PropertyParts& parts, const AstNodeExpr* bodyp) {
        return parts.hasImplication && !parts.isFollowedBy
               && SvaNfaBuilder::isVariableLength(parts.triggerExprp) && hasUnboundedWait(bodyp);
    }
    // True if the sequence nodep may have an empty match (IEEE 1800-2023 16.9.2.1), where
    // `empty ##0 s` and `s ##0 empty` never match, and `empty ##1 empty` is empty; true for an
    // operator it does not know
    static bool mayMatchEmpty(const AstNodeExpr* nodep) {
        if (isBoolean(nodep)) return false;
        const auto zeroCount = [](const AstNodeExpr* countp) {
            const AstConst* const constp = VN_CAST(countp, Const);
            return !constp || constp->isZero();
        };
        if (const AstSConsRep* const repp = VN_CAST(nodep, SConsRep)) {
            return zeroCount(repp->countp()) || mayMatchEmpty(repp->exprp());
        }
        if (const AstSGotoRep* const repp = VN_CAST(nodep, SGotoRep)) {
            return zeroCount(repp->countp());
        }
        if (const AstSNonConsRep* const repp = VN_CAST(nodep, SNonConsRep)) {
            return zeroCount(repp->countp());
        }
        if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
            const AstConst* const minp = delayp ? VN_CAST(delayp->lhsp(), Const) : nullptr;
            if (!minp) return true;
            const uint32_t minCycles = minp->toUInt();
            if (!sexprp->preExprp()) return minCycles == 0 && mayMatchEmpty(sexprp->exprp());
            const AstConst* const maxp
                = delayp->isRangeDelay() ? VN_CAST(delayp->rhsp(), Const) : minp;
            const bool oneCycle
                = minCycles <= 1 && (delayp->isUnbounded() || !maxp || maxp->toUInt() >= 1);
            return oneCycle && mayMatchEmpty(sexprp->preExprp()) && mayMatchEmpty(sexprp->exprp());
        }
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return mayMatchEmpty(orp->lhsp()) || mayMatchEmpty(orp->rhsp());
        }
        if (VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect)) {
            const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
            return mayMatchEmpty(biopp->lhsp()) && mayMatchEmpty(biopp->rhsp());
        }
        return true;
    }
    // A sequence of the nonempty matches of the sequence nodep (IEEE 1800-2023 16.9.2.1):
    // nodep itself if it matches no empty sequence, `r[*1:n]` for `r[*0:n]`, an 'or' of those
    // of its operands, else `nodep intersect 1[*1:$]`, of its matches of a tick or more
    // (16.9.6)
    static AstNodeExpr* newNonEmptyp(AstNodeExpr* nodep) {
        if (!mayMatchEmpty(nodep)) return nodep->cloneTreePure(false);
        FileLine* const flp = nodep->fileline();
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            AstSOr* const newp
                = new AstSOr{flp, newNonEmptyp(orp->lhsp()), newNonEmptyp(orp->rhsp())};
            newp->dtypeSetBit();
            return newp;
        }
        AstSConsRep* const repp = VN_CAST(nodep, SConsRep);
        const AstConst* const minp = repp ? VN_CAST(repp->countp(), Const) : nullptr;
        const AstConst* const maxp
            = repp && repp->maxCountp() ? VN_CAST(repp->maxCountp(), Const) : nullptr;
        if (!minp || !minp->isZero() || mayMatchEmpty(repp->exprp())
            || !(repp->unbounded() || (maxp && !maxp->isZero()))) {
            AstSConsRep* const anyp = new AstSConsRep{flp, new AstConst{flp, AstConst::BitTrue{}},
                                                      new AstConst{flp, 1}, nullptr, true};
            anyp->dtypeSetBit();
            return new AstSIntersect{flp, nodep->cloneTreePure(false), anyp};
        }
        AstSConsRep* const newp = repp->cloneTreePure(false);
        AstNodeExpr* const countp = newp->countp();
        countp->replaceWith(new AstConst{countp->fileline(), 1});
        VL_DO_DANGLING(countp->deleteTree(), countp);
        return newp;
    }
    // The antecedent prevp, of an implication overlapped or not, flattened with the antecedent
    // s of the implication implp in its consequent, as `prevp ##0 s` into |-> and `prevp ##1 s`
    // into |=> (IEEE 1800-2023 16.12.7); overlapped becomes the form the result is of. An empty
    // match of s starts no consequent of |->, and one on its start tick of |=>, while
    // `prevp ##0 empty` never matches and `prevp ##1 empty` is `prevp ##0 1` (16.9.2.1). So
    // where the two forms differ, s is its nonempty matches t after a |=>, and the result is
    // `(prevp ##0 t ##1 1) or prevp` into |-> after a |->.
    static AstNodeExpr* newFlatAntecedent(AstNodeExpr* prevp, bool& overlapped,
                                          const AstImplication* implp) {
        FileLine* const flp = implp->fileline();
        const auto newCatp = [&](AstNodeExpr* lhsp, uint32_t cycles, AstNodeExpr* rhsp) {
            AstSExpr* const catp = new AstSExpr{
                flp, lhsp, new AstDelay{flp, new AstConst{flp, cycles}, true}, rhsp};
            catp->dtypeSetBit();
            return catp;
        };
        AstNodeExpr* const nonEmptyp
            = overlapped != implp->isOverlapped() && mayMatchEmpty(implp->lhsp())
                  ? newNonEmptyp(implp->lhsp())
                  : nullptr;
        if (!nonEmptyp) {
            AstNodeExpr* const catp
                = newCatp(prevp, overlapped ? 0 : 1, implp->lhsp()->cloneTreePure(false));
            overlapped = implp->isOverlapped();
            return catp;
        }
        if (!overlapped) {
            // After a |=>, the empty match of s, into |->, starts no consequent
            overlapped = true;
            return newCatp(prevp, 1, nonEmptyp);
        }
        // After a |->, the empty match of s, into |=>, starts its consequent where prevp ends
        AstNodeExpr* const delayedp = newCatp(newCatp(prevp->cloneTreePure(false), 0, nonEmptyp),
                                              1, new AstConst{flp, AstConst::BitTrue{}});
        AstSOr* const orp = new AstSOr{flp, delayedp, prevp};
        orp->dtypeSetBit();
        overlapped = true;
        return orp;
    }
    // True if each attempt of an implication of a waiting antecedent has one thread at a time,
    // so the merged automaton counts its failures, but not its passes
    // bodyp is the body of the property after the 'not's processAssertion took it to negate
    static bool countsWaitingFailures(const PropertyParts& parts, const AstNodeExpr* bodyp) {
        return waitingAntecedent(parts) && oneThreadPerAttempt(parts.triggerExprp, false)
               && oneThreadPerConsequent(bodyp);
    }
    // Whether a sequence has, below the 'or's at its top, an 'or' of a multi-cycle operand
    static bool hasInnerMultiCycleOr(const AstNodeExpr* nodep) {
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return hasInnerMultiCycleOr(orp->lhsp()) || hasInnerMultiCycleOr(orp->rhsp());
        }
        return nodep->exists([](const AstSOr* orp) {
            return hasMultiCycleExpr(orp->lhsp()) || hasMultiCycleExpr(orp->rhsp());
        });
    }
    // Whether nodep has a wait with no length bound: a goto or nonconsecutive repetition, or a
    // consecutive repetition or cycle delay with no upper bound
    static bool hasUnboundedWait(const AstNode* nodep) {
        return nodep->exists([](const AstNode* np) {
            const AstDelay* const delayp = VN_CAST(np, Delay);
            const AstSConsRep* const repp = VN_CAST(np, SConsRep);
            return VN_IS(np, SGotoRep) || VN_IS(np, SNonConsRep) || (repp && repp->unbounded())
                   || (delayp && delayp->isUnbounded());
        });
    }
    // Whether nodep has an until or s_eventually of booleans, which wait with no length bound
    // too, see isStrongBooleanLiveness
    static bool hasBooleanLiveness(const AstNode* nodep) {
        return nodep->exists([](const AstNodeExpr* np) {
            if (const AstUntil* const untilp = VN_CAST(np, Until)) {
                return isBoolean(untilp->lhsp()) && isBoolean(untilp->rhsp());
            }
            const AstEventually* const eventuallyp = VN_CAST(np, Eventually);
            return eventuallyp && isBoolean(eventuallyp->exprp());
        });
    }
    // Whether a sequence has, below the 'or's at its top, an 'or' of an operand of no length
    // bound, which the lowering per attempt does not take
    static bool hasInnerUnboundedOr(const AstNodeExpr* nodep) {
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return hasInnerUnboundedOr(orp->lhsp()) || hasInnerUnboundedOr(orp->rhsp());
        }
        return nodep->exists([](const AstSOr* orp) {
            return hasUnboundedWait(orp->lhsp()) || hasUnboundedWait(orp->rhsp());
        });
    }
    // Whether nodep is, or has at its root, under 'not', if/else and implications, a property
    // 'or' of an implication operand
    static bool implicationOrOperand(const AstNodeExpr* nodep) {
        if (const AstLogNot* const notp = VN_CAST(nodep, LogNot)) {
            return implicationOrOperand(notp->lhsp());
        }
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return implicationOrOperand(implp->rhsp());
        }
        if (const AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            return andp->propertyControl()
                   && (implicationOrOperand(andp->lhsp()) || implicationOrOperand(andp->rhsp()));
        }
        const AstSOr* const orp = VN_CAST(nodep, SOr);
        return orp
               && (VN_IS(orp->lhsp(), Implication) || VN_IS(orp->rhsp(), Implication)
                   || implicationOrOperand(orp->lhsp()) || implicationOrOperand(orp->rhsp()));
    }
    // The operand of no fixed length of a property 'and' at the root of nodep, whose other
    // operand is an implication of a boolean antecedent, or nullptr
    static AstNodeExpr* implicationAndOperandp(AstNodeExpr* nodep) {
        const AstSAnd* const andp = VN_CAST(nodep, SAnd);
        if (!andp || andp->propertyControl()) return nullptr;
        const AstImplication* const lImplp = VN_CAST(andp->lhsp(), Implication);
        const AstImplication* const rImplp = VN_CAST(andp->rhsp(), Implication);
        const AstImplication* const implp = lImplp ? lImplp : rImplp;
        if (!implp || (lImplp && rImplp) || implp->isFollowedBy() || !isBoolean(implp->lhsp())) {
            return nullptr;
        }
        AstNodeExpr* const otherp = lImplp ? andp->rhsp() : andp->lhsp();
        return SvaNfaBuilder::isVariableLength(otherp) ? otherp : nullptr;
    }
    // The first until under a property 'and', 'or' or if/else at the root of nodep, a
    // consequent or a property, or nullptr
    static const AstUntil* untilOperandp(const AstNodeExpr* nodep) {
        if (!VN_IS(nodep, SAnd) && !VN_IS(nodep, SOr)) return nullptr;
        const AstUntil* foundp = nullptr;
        nodep->exists([&](const AstUntil* untilp) {
            foundp = untilp;
            return true;
        });
        return foundp;
    }
    // True if the merged automaton does not tell the attempts of a property apart, which
    // attempt groups do: of a waiting antecedent, unless it counts the failures of a
    // property without a pass action; or of a consequent, or the sequence of a sequence
    // property, which the merged automaton does not support or merges, of an element after a
    // nonconsecutive repetition or a goto repetition range, of several threads after a goto
    // repetition, or an intersect of an operand without a length bound; or of a strong until or
    // s_eventually consequent of booleans of an assertion, whose attempts pending at the end of
    // simulation the merged automaton holds as one
    static bool needsAttemptGroups(const PropertyParts& parts, AstNodeExpr* bodyp,
                                   bool hasPassAction, bool isCover, bool failsAtEnd) {
        // A throughout over a multi-cycle sequence after a ranged delay, whose candidates the
        // merged automaton fails apart (IEEE 1800-2023 16.9.9), which the lowering per attempt
        // did not take folded
        if (!parts.isFollowedBy
            && (parts.hasImplication ? bodyp : parts.seqExprp)->exists([](const AstSExpr* sexprp) {
                   const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
                   const AstSThroughout* const throughp = VN_CAST(sexprp->exprp(), SThroughout);
                   return delayp && delayp->isRangeDelay() && throughp
                          && hasMultiCycleExpr(throughp->rhsp());
               })) {
            return true;
        }
        if (waitingAntecedent(parts) && (hasPassAction || !countsWaitingFailures(parts, bodyp))) {
            return true;
        }
        if (failsAtEnd && parts.hasImplication && !parts.isFollowedBy
            && isStrongBooleanLiveness(bodyp)) {
            return true;
        }
        // A property 'and', 'or' or if/else of an until operand, whose wait the merged
        // automaton shares between the attempts (IEEE 1800-2023 16.12.12)
        if (!parts.isFollowedBy && untilOperandp(bodyp)) return true;
        // A property 'and' of an implication of a boolean and an operand of no fixed length,
        // whose done-latch the merged automaton shares between the attempts, and which does not
        // complete the implication on its vacuous success (IEEE 1800-2023 16.12.5)
        if (!parts.isFollowedBy && implicationAndOperandp(bodyp)) return true;
        // A property 'or' of an implication operand, which the merged automaton does not lower
        // in an assertion (IEEE 1800-2023 16.12.4)
        if (failsAtEnd && !parts.isFollowedBy && implicationOrOperand(bodyp)) return true;
        // An until consequent after an antecedent that is not a boolean, whose wait the merged
        // automaton shares between the attempts (IEEE 1800-2023 16.12.12)
        if (parts.hasImplication && !parts.isFollowedBy && VN_IS(bodyp, Until)
            && !isBoolean(parts.triggerExprp)) {
            return true;
        }
        // The passes of a consequent of a repetition range the lowering per attempt does not
        // take, as with an empty match grouped next to a cycle delay, of matches of several
        // lengths an attempt, which the merged automaton passes at each (IEEE 1800-2023 16.12.6,
        // 16.14.1)
        if (hasPassAction && parts.hasImplication && !parts.isFollowedBy
            && bodyp->exists(
                [](const AstSConsRep* repp) { return repp->maxCountp() || repp->unbounded(); })) {
            return true;
        }
        // The cover of a sequence or a consequent of a repetition range of an empty match, which
        // matches an attempt on several ticks (IEEE 1800-2023 16.9.2.1), and the merged automaton
        // covers at each of them, not once, at its first match (16.14.3)
        if (isCover && !parts.isFollowedBy
            && (parts.hasImplication ? bodyp : parts.seqExprp)
                   ->exists([](const AstSConsRep* repp) {
                       const AstConst* const countp = VN_CAST(repp->countp(), Const);
                       return (repp->maxCountp() || repp->unbounded()) && countp
                              && countp->isZero();
                   })) {
            return true;
        }
        // The passes of a consequent waiting in a goto repetition range, of several threads an
        // attempt, which the merged automaton does not count by attempt
        if ((hasPassAction || isCover) && parts.hasImplication && !parts.isFollowedBy
            && bodyp->exists(
                [](const AstSGotoRep* repp) { return repp->maxCountp() != nullptr; })) {
            return true;
        }
        // The passes of a cover once each attempt, at its first match (IEEE 1800-2023 16.14.3):
        // of a sequence waiting in a goto repetition, whose attempts waiting together succeed
        // together, which the merged automaton counts once a tick; and of a sequence or a
        // consequent with an 'or' of a multi-cycle operand, whose operands match an attempt on
        // several ticks, which the merged automaton counts at each of them, or not before the end
        // of a ranged delay
        const auto multiCycleOrp = [](const AstSOr* orp) {
            return hasMultiCycleExpr(orp->lhsp()) || hasMultiCycleExpr(orp->rhsp());
        };
        if (isCover && !parts.hasImplication && parts.seqExprp->exists([&](const AstNode* np) {
                const AstSOr* const orp = VN_CAST(np, SOr);
                return VN_IS(np, SGotoRep) || (orp && multiCycleOrp(orp));
            })) {
            return true;
        }
        if (isCover && parts.hasImplication && !parts.isFollowedBy
            && bodyp->exists([&](const AstSOr* orp) { return multiCycleOrp(orp); })) {
            return true;
        }
        // A sequence 'or' of an operand of no length bound inside another operator, which the
        // merged automaton does not lower, as it would not see an attempt in which every operand
        // fails (IEEE 1800-2023 16.9.7)
        if (!parts.isFollowedBy
            && hasInnerUnboundedOr(parts.hasImplication ? bodyp : parts.seqExprp)) {
            return true;
        }
        // A consecutive repetition of no length bound, also in an antecedent, whose threads of
        // different attempts the merged automaton merges once they repeat, so neither their
        // passes nor their failures are told apart, nor the first match of each (IEEE 1800-2023
        // 16.9.2, 16.12.7, 16.14.1, 16.14.3); not of an implication in the consequent, which
        // attempt groups do not take, nor reading a sequence's triggered state
        const AstNodeExpr* const repBodyp = parts.hasImplication ? bodyp : parts.seqExprp;
        const auto unboundedRep = [](const AstSConsRep* repp) { return repp->unbounded(); };
        if (!parts.isFollowedBy && !repBodyp->exists([](const AstImplication*) { return true; })
            && !readsTriggered(repBodyp)
            && !(parts.hasImplication && readsTriggered(parts.triggerExprp))
            && (repBodyp->exists(unboundedRep)
                || (parts.hasImplication && parts.triggerExprp->exists(unboundedRep)))) {
            return true;
        }
        SvaNfaBuilder::RepetitionMemo repetitions;
        OneThreadMemo oneThreads;
        const bool several = parts.seqExprp->exists([&](const AstNode* np) {
            const AstSExpr* const sexprp = VN_CAST(np, SExpr);
            // A bounded ranged delay before an element without a length bound, whose
            // candidates the merged automaton rejects on their own misses, see applyRangeDelay
            const AstDelay* const rangep = sexprp ? VN_CAST(sexprp->delayp(), Delay) : nullptr;
            if (rangep && rangep->isRangeDelay() && !rangep->isUnbounded()
                && hasUnboundedWait(sexprp->exprp())) {
                return true;
            }
            if (sexprp && sexprp->preExprp()) {
                const uint8_t reps
                    = SvaNfaBuilder::repetitionFlags(sexprp->preExprp(), repetitions);
                const bool gotoRep = reps & SvaNfaBuilder::REP_GOTO;
                const bool severalMatches
                    = reps & (SvaNfaBuilder::REP_NONCONS | SvaNfaBuilder::REP_GOTO_MAX);
                // Also an element after a goto repetition, of several threads of an attempt,
                // unless after a wait without bound, when only the passes are wrong
                const AstDelay* const delayp = VN_CAST(sexprp->delayp(), Delay);
                return severalMatches
                       || (gotoRep && !oneThreadPerAttempt(sexprp, false, &oneThreads)
                           && (hasPassAction || isCover || !delayp || !delayp->isUnbounded()));
            }
            if (const AstSIntersect* const isectp = VN_CAST(np, SIntersect)) {
                return hasUnboundedWait(isectp->lhsp()) || hasUnboundedWait(isectp->rhsp());
            }
            return false;
        });
        V3Stats::addStatSum("Assertions, NFA prefix repetition nodes walked",
                            repetitions.walked + oneThreads.walked);
        return several;
    }
    // Drop an element that cannot fail from the end of the operand of a bounded ranged cycle
    // delay, sexprp or a sequence at the end of its operand, of a property counting only its
    // failures: a wait for a boolean, as b[->N], b[=N] or ##[k:$] b, cannot fail, and b[*N:$]
    // fails as b[*N], so an attempt fails exactly when it would without it, once no candidate
    // of the range can still reach it (IEEE 1800-2023 16.9.2)
    void dropUnfailingEnd(AstSExpr* sexprp) {
        AstNodeExpr* const exprp = sexprp->exprp();
        FileLine* const flp = exprp->fileline();
        const AstSGotoRep* const gotop = VN_CAST(exprp, SGotoRep);
        const AstSNonConsRep* const nonConsp = VN_CAST(exprp, SNonConsRep);
        if ((gotop && !gotop->exprp()->isMultiCycleSva())
            || (nonConsp && !nonConsp->exprp()->isMultiCycleSva())) {
            exprp->replaceWith(new AstConst{flp, AstConst::BitTrue{}});
            VL_DO_DANGLING(pushDeletep(exprp), exprp);
            return;
        }
        if (AstSConsRep* const repp = VN_CAST(exprp, SConsRep)) {
            const AstConst* const countp = VN_CAST(repp->countp(), Const);
            if (repp->unbounded() && countp && !countp->isZero()
                && !repp->exprp()->isMultiCycleSva()) {
                repp->unbounded(false);
            }
            return;
        }
        AstSExpr* const nextp = VN_CAST(exprp, SExpr);
        if (!nextp) return;
        AstDelay* const delayp = VN_CAST(nextp->delayp(), Delay);
        if (!delayp || !delayp->isCycleDelay()) return;
        AstNodeExpr* const lastp = nextp->exprp();
        if (delayp->isUnbounded()) {
            if (lastp->isMultiCycleSva()) return;
            // ##[k:$] b, for a boolean b, as ##k 1
            pushDeletep(delayp->rhsp()->unlinkFrBack());
            lastp->replaceWith(new AstConst{lastp->fileline(), AstConst::BitTrue{}});
            VL_DO_DANGLING(pushDeletep(lastp), lastp);
            return;
        }
        dropUnfailingEnd(nextp);
    }
    // nodep if a property 'not' (IEEE 1800-2023 16.12.3), also written '!' over a sequence; not a
    // Boolean '!' of an expression (11.4.7), which is part of a Boolean property
    static AstLogNot* propertyNotp(AstNodeExpr* nodep) {
        AstLogNot* const notp = VN_CAST(nodep, LogNot);
        if (!notp) return nullptr;
        if (notp->fromProperty()) return notp;
        return notp->lhsp()->exists(
                   [](const AstNodeExpr* exprp) { return exprp->isMultiCycleSva(); })
                   ? notp
                   : nullptr;
    }

    // Whether nodep has an s_eventually whose operand reads a local variable
    static bool readsLocalInEventually(const AstNode* nodep) {
        return nodep->exists([](const AstEventually* eventuallyp) {
            return eventuallyp->exprp()->exists(
                [](const AstVarRef* refp) { return refp->varp()->isAssertLocal(); });
        });
    }
    // Whether nodep folds to constant false
    static bool foldsFalse(AstNodeExpr* nodep) {
        AstNodeExpr* const foldedp = V3Const::constifyEdit(nodep->cloneTreePure(false));
        const AstConst* const constp = VN_CAST(foldedp, Const);
        const bool isFalse = constp && constp->num().isEqZero();
        VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
        return isFalse;
    }
    // Whether the sequence nodep never matches: a Boolean that folds to false, a concatenation or
    // an and or intersect with one, or an or of two (IEEE 1800-2023 16.9)
    static bool neverMatches(AstNodeExpr* nodep) {
        if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            return (sexprp->preExprp() && neverMatches(sexprp->preExprp()))
                   || neverMatches(sexprp->exprp());
        }
        if (VN_IS(nodep, SAnd) || VN_IS(nodep, SIntersect)) {
            AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
            return neverMatches(biopp->lhsp()) || neverMatches(biopp->rhsp());
        }
        if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return neverMatches(orp->lhsp()) && neverMatches(orp->rhsp());
        }
        // A copy of one with side effects is not folded
        return !nodep->isMultiCycleSva() && nodep->isPure() && foldsFalse(nodep);
    }
    // Mark the s_eventually in the consequent of an implication whose antecedent never matches,
    // so succeeds vacuously (IEEE 1800-2023 16.12.7): the property's outcome does not depend on
    // them, see V3AssertPre, which drops one as an operand of an expression.
    static void markUnusedEventuallys(AstNode* propp) {
        propp->foreach([](AstImplication* implp) {
            if (implp->isFollowedBy()
                || !implp->rhsp()->exists([](const AstEventually*) { return true; })
                || !neverMatches(implp->lhsp())) {
                return;
            }
            implp->rhsp()->foreach([](AstEventually* eventuallyp) { eventuallyp->unused(true); });
        });
    }
    // Most operands and clock offsets of p in a whole property 'always p' whose attempts are
    // counted
    static constexpr size_t MAX_ALWAYS_OPERANDS = 4;
    static constexpr int MAX_ALWAYS_OFFSETS = 32;
    // An operand of p in a whole property 'always p' whose attempts are counted
    struct AlwaysOperand final {
        std::map<int, std::vector<AstNodeExpr*>> checks;  // Boolean leaves by clock offset
        int length = 0;  // Clock offset of its last tick
    };
    // The operands of p, a sequence 'or' of fixed-length sequences of boolean leaves within the
    // limits, or false
    static bool alwaysOperands(AstNodeExpr* bodyp, std::vector<AlwaysOperand>& operands) {
        if (bodyp->exists([](const AstExprStmt*) { return true; })) return false;
        std::vector<AstNodeExpr*> todo{bodyp};
        while (!todo.empty()) {
            AstNodeExpr* const nodep = todo.back();
            todo.pop_back();
            if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
                todo.push_back(orp->rhsp());
                todo.push_back(orp->lhsp());
                continue;
            }
            if (operands.size() == MAX_ALWAYS_OPERANDS) return false;
            operands.emplace_back();
            AlwaysOperand& operand = operands.back();
            if (!SvaNfaBuilder::fixedChecks(nodep, operand.checks, operand.length)) return false;
            if (operand.length >= MAX_ALWAYS_OFFSETS) return false;
        }
        return true;
    }
    // The sampled checks of an operand as a vector, bit d for clock offset d
    static AstNodeExpr* newAlwaysChecksp(FileLine* flp, const AlwaysOperand& operand, int width) {
        AstNodeExpr* checkp = nullptr;
        for (int d = 0; d < width; ++d) {
            AstNodeExpr* bitp = nullptr;
            const auto it = operand.checks.find(d);
            if (it != operand.checks.end()) {
                for (AstNodeExpr* const leafp : it->second) {
                    AstNodeExpr* const leafCondp = sampled(leafp->cloneTreePure(false));
                    bitp = bitp ? new AstLogAnd{flp, bitp, leafCondp} : leafCondp;
                    bitp->dtypeSetBit();
                }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
            }
            if (!bitp) bitp = new AstConst{flp, AstConst::BitTrue{}};
            if (checkp) {
                checkp = new AstConcat{flp, bitp, checkp};
                checkp->dtypeSetLogicSized(d + 1, VSigning::UNSIGNED);
            } else {
                checkp = bitp;
            }
        }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
        return checkp;
    }
    // Lower an assertion of a whole property 'always p', with p a sequence 'or' of fixed-length
    // sequences of boolean leaves, as one attempt starting on every tick and failing on the first
    // tick where an evaluation of p started on or after its start fails (IEEE 1800-2023
    // 16.12.11). An evaluation of p started d ticks ago fails when none of its operands still
    // matching holds; those started on earlier ticks, which had to hold too, end there. So on such
    // a tick the attempts started no later than the latest evaluation failing fail, each running
    // the fail statements (16.14.1). Bit d of a vector per operand keeps whether it still matches
    // in the evaluation started d ticks ago, and bit d of another whether the attempt started d
    // ticks ago is pending, with a count of the earlier ones, so the logic grows with the operands
    // and the leaves, not the offsets. False for another p.
    bool lowerAlwaysAttempts(AstAssert* assertp, const PropertyParts& parts, AstNodeExpr* bodyp,
                             AstSenTree* senTreep, AstNodeExpr* disableExprp) {
        if (!assertp || assertp->passsp()) return false;
        std::vector<AlwaysOperand> operands;
        if (!alwaysOperands(bodyp, operands)) return false;
        int width = 0;  // Bit d for offset d
        for (const AlwaysOperand& operand : operands) width = std::max(width, operand.length + 1);
        FileLine* const flp = assertp->fileline();

        AstNodeDType* const vecDTypep = m_modp->findBitDType(width, width, VSigning::UNSIGNED);
        AstNodeDType* const u32DTypep = m_modp->findBasicDType(VBasicDTypeKwd::UINT32);
        const string baseName = m_alwaysNames.get("");
        const auto newVarp = [&](const string& suffix, AstNodeDType* dtypep) {
            AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, baseName + suffix, dtypep};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(varp);
            return varp;
        };
        const auto readp = [&](AstVar* varp) -> AstNodeExpr* {
            return new AstVarRef{flp, varp, VAccess::READ};
        };
        const auto vecp = [&](uint32_t value) -> AstNodeExpr* {
            return new AstConst{flp, AstConst::WidthedValue{}, width, value};
        };
        const auto u32Constp = [&](uint32_t value) -> AstNodeExpr* {
            return new AstConst{flp, AstConst::WidthedValue{}, 32, value};
        };
        const auto vandp = [&](AstNodeExpr* lhsp, AstNodeExpr* rhsp) -> AstNodeExpr* {
            AstNodeExpr* const newp = new AstAnd{flp, lhsp, rhsp};
            newp->dtypeFrom(vecDTypep);
            return newp;
        };
        const auto vorp = [&](AstNodeExpr* lhsp, AstNodeExpr* rhsp) -> AstNodeExpr* {
            if (!lhsp) return rhsp;
            AstNodeExpr* const newp = new AstOr{flp, lhsp, rhsp};
            newp->dtypeFrom(vecDTypep);
            return newp;
        };
        const auto vnotp = [&](AstNodeExpr* exprp) -> AstNodeExpr* {
            AstNodeExpr* const newp = new AstNot{flp, exprp};
            newp->dtypeFrom(vecDTypep);
            return newp;
        };
        const auto shiftLp = [&](AstNodeExpr* exprp, uint32_t amount) -> AstNodeExpr* {
            return new AstShiftL{flp, exprp, u32Constp(amount), width};
        };
        const auto anyp = [&](AstNodeExpr* exprp) -> AstNodeExpr* {
            AstNodeExpr* const newp = new AstNeq{flp, exprp, vecp(0)};
            newp->dtypeSetBit();
            return newp;
        };
        const auto condp
            = [&](AstNodeExpr* testp, AstNodeExpr* thenp, AstNodeExpr* elsep) -> AstNodeExpr* {
            AstNodeExpr* const newp = new AstCond{flp, testp, thenp, elsep};
            newp->dtypeFrom(thenp);
            return newp;
        };
        const auto addp = [&](AstNodeExpr* lhsp, AstNodeExpr* rhsp) -> AstNodeExpr* {
            AstNodeExpr* const newp = new AstAdd{flp, lhsp, rhsp};
            newp->dtypeFrom(u32DTypep);
            return newp;
        };
        AstNodeStmt* combsp = nullptr;
        const auto addComb = [&](AstVar* varp, AstNodeExpr* valuep) {
            combsp = AstNode::addNext(
                combsp, new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, valuep});
        };
        // The disable condition as a signal, so a rise between ticks clears the attempts too
        AstVar* disableVarp = nullptr;
        if (disableExprp && !VN_IS(disableExprp, Const)) {
            disableVarp = newVarp("__disable", m_modp->findBitDType());
            // V3Width made it a single bit
            AstNodeExpr* const disableCondp = disableExprp->cloneTreePure(false);
            AstAssign* const assignp = new AstAssign{
                flp, new AstVarRef{flp, disableVarp, VAccess::WRITE}, disableCondp};
            m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, assignp));
        }
        const auto disablep = [&]() -> AstNodeExpr* {
            return disableVarp ? readp(disableVarp) : disableExprp->cloneTreePure(false);
        };

        // State, bit 0 unused: the operands still matching in the evaluation started d ticks ago,
        // whether the attempt started d ticks ago is pending, and the pending attempts started
        // 'width' or more ticks ago
        std::vector<AstVar*> liveps;
        for (size_t i = 0; i < operands.size(); ++i) {
            liveps.push_back(newVarp("__live" + cvtToStr(i), vecDTypep));
        }
        AstVar* const pendingp = newVarp("__pending", vecDTypep);
        AstVar* const olderp = newVarp("__older", u32DTypep);
        // An $assertkill ends the attempts in flight (IEEE 1800-2023 20.11): on the tick after
        // one, the count of the kills having changed, the state reads as empty. Reading the
        // count of the design makes the logic run again on a kill.
        AstVar* killSeenp = nullptr;
        AstVar* killedVarp = nullptr;
        AstVar* killCountVarp = nullptr;  // The count of the kills this evaluation saw
        if (m_killEpochp) {
            // Its actions run for the attempts a kill after its evaluation ends on the next tick
            m_loweringp->setAcksKill();
            killSeenp = newVarp("__kill", u32DTypep);
            killedVarp = newVarp("__killed", m_modp->findBitDType());
            AstNodeExpr* const getp
                = V3AssertCommon::newAssertCtlGetp(flp, VAssertCtlQuery::KILL, assertp->userType(),
                                                   assertp->directive(), assertp->controlVarp());
            AstCExpr* const countp = new AstCExpr{flp, AstCExpr::Pure{}, "((void)", 32};
            AstVarRef* const epochRefp = new AstVarRef{flp, m_killEpochp, VAccess::READ};
            epochRefp->classOrPackagep(v3Global.rootp()->dollarUnitPkgp());
            countp->add(epochRefp);
            countp->add(", ");
            countp->add(getp);
            countp->add(")");
            killCountVarp = newVarp("__killcount", u32DTypep);
            addComb(killCountVarp, countp);
            AstNodeExpr* const killedp = new AstNeq{flp, readp(killSeenp), readp(killCountVarp)};
            killedp->dtypeSetBit();
            addComb(killedVarp, killedp);
        }
        // The attempt starting on this tick, bit 0, while the assertion is on (IEEE 1800-2023
        // 20.11)
        AstVar* const startVarp = newVarp("__start", vecDTypep);
        addComb(startVarp,
                condp(m_loweringp->newStartOnp(assertp->controlVarp(), flp, assertp->userType(),
                                               assertp->directive(),
                                               /*attempts=*/true),
                      vecp(1), vecp(0)));
        // A register of the state, empty on the tick after an $assertkill
        const auto stateReadp = [&](AstVar* varp) -> AstNodeExpr* {
            if (!killedVarp) return readp(varp);
            AstNodeExpr* const newp = new AstCond{
                flp, readp(killedVarp),
                new AstConst{flp, AstConst::WidthedValue{}, varp->width(), 0}, readp(varp)};
            newp->dtypeFrom(varp);
            return newp;
        };

        // This tick: the operands holding, and the offsets where an evaluation matches or fails,
        // the evaluation started on this tick having all operands. One starts on every tick, also
        // while the assertion is off, for the attempts in flight (IEEE 1800-2023 20.11).
        std::vector<AstVar*> holdps;
        AstNodeExpr* anyLivep = nullptr;
        AstNodeExpr* anyHoldp = nullptr;
        AstNodeExpr* matchp = nullptr;
        for (size_t i = 0; i < operands.size(); ++i) {
            const int length = operands[i].length;
            const uint32_t validBits = length == 31 ? 0xffffffffU : ((1U << (length + 1)) - 1);
            AstNodeExpr* const livep
                = vandp(vorp(stateReadp(liveps[i]), vecp(1)), vecp(validBits));
            AstNodeExpr* const checkp = newAlwaysChecksp(flp, operands[i], width);
            checkp->dtypeFrom(vecDTypep);
            holdps.push_back(newVarp("__hold" + cvtToStr(i), vecDTypep));
            anyLivep = vorp(anyLivep, livep->cloneTreePure(false));
            addComb(holdps[i], vandp(livep, checkp));
            anyHoldp = vorp(anyHoldp, readp(holdps[i]));
            matchp = vorp(matchp, vandp(readp(holdps[i]), vecp(1U << length)));
        }
        AstVar* const matchVarp = newVarp("__match", vecDTypep);
        addComb(matchVarp, matchp);
        AstVar* const failp = newVarp("__fail", vecDTypep);
        addComb(failp, vandp(anyLivep, vnotp(anyHoldp)));
        // Bit d: an evaluation fails at offset d or lower
        AstVar* const failedp = newVarp("__failed", vecDTypep);
        addComb(failedp, readp(failp));
        for (uint32_t amount = 1; amount < static_cast<uint32_t>(width); amount *= 2) {
            addComb(failedp, vorp(readp(failedp), shiftLp(readp(failedp), amount)));
        }
        // The failed attempts: the pending attempts started no later than the latest evaluation
        // failing, so those started d ticks ago if an evaluation fails at offset d or lower
        AstNodeExpr* const startedp = vorp(stateReadp(pendingp), readp(startVarp));
        AstNodeExpr* const killedp = new AstCountOnes{flp, vandp(startedp, readp(failedp))};
        AstNodeExpr* countp
            = addp(condp(anyp(readp(failp)), stateReadp(olderp), u32Constp(0)), killedp);
        AstVar* const countVarp = newVarp("__fails", u32DTypep);
        addComb(countVarp, countp);
        // The attempts not failing
        AstVar* const survivep = newVarp("__survive", vecDTypep);
        addComb(survivep,
                vandp(vorp(stateReadp(pendingp), readp(startVarp)), vnotp(readp(failedp))));
        m_modp->addStmtsp(newAssertAlways(flp, VAlwaysKwd::ALWAYS_COMB, nullptr, combsp));

        // Next tick: the evaluation started d ticks ago moves to offset d + 1, with the operands
        // that held and have not ended, unless it matched, and the attempts not failed move on
        AstNodeStmt* updatesp = nullptr;
        const auto addUpdate = [&](AstVar* varp, AstNodeExpr* valuep) {
            updatesp = AstNode::addNext(
                updatesp, new AstAssignDly{flp, new AstVarRef{flp, varp, VAccess::WRITE}, valuep});
        };
        for (size_t i = 0; i < operands.size(); ++i) {
            const uint32_t endBit = 1U << operands[i].length;
            addUpdate(
                liveps[i],
                shiftLp(vandp(readp(holdps[i]), vnotp(vorp(readp(matchVarp), vecp(endBit)))), 1));
        }
        addUpdate(pendingp, shiftLp(readp(survivep), 1));
        AstNodeExpr* const lastp = new AstSel{flp, readp(survivep), width - 1, 1};
        AstNodeExpr* const lastU32p = new AstExtend{flp, lastp, 32};
        lastU32p->dtypeFrom(u32DTypep);
        addUpdate(olderp,
                  addp(condp(anyp(readp(failp)), u32Constp(0), stateReadp(olderp)), lastU32p));
        // Acknowledge the kills this evaluation saw, so a later one ends the attempts on the
        // next tick
        if (killSeenp) addUpdate(killSeenp, readp(killCountVarp));
        // A disable condition clears the attempts, also when it holds between ticks
        // (IEEE 1800-2023 16.12)
        const auto clearsp = [&]() {
            AstNodeStmt* stmtsp
                = new AstAssignDly{flp, new AstVarRef{flp, olderp, VAccess::WRITE}, u32Constp(0)};
            stmtsp->addNext(
                new AstAssignDly{flp, new AstVarRef{flp, pendingp, VAccess::WRITE}, vecp(0)});
            for (AstVar* const varp : liveps) {
                stmtsp->addNext(
                    new AstAssignDly{flp, new AstVarRef{flp, varp, VAccess::WRITE}, vecp(0)});
            }  // LCOV_EXCL_LINE -- closing a loop body, instrumented in debug only
            return stmtsp;
        };
        if (disableExprp) { updatesp = new AstIf{flp, disablep(), clearsp(), updatesp}; }
        m_modp->addStmtsp(
            newAssertAlways(flp, VAlwaysKwd::ALWAYS, senTreep->cloneTree(false), updatesp));
        if (disableVarp) {
            m_modp->addStmtsp(
                newAssertAlways(flp, VAlwaysKwd::ALWAYS,
                                new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_POSEDGE,
                                                                   readp(disableVarp)}},
                                clearsp()));
        }

        AstNodeExpr* const outputp = new AstEq{flp, readp(countVarp), u32Constp(0)};
        outputp->dtypeSetBit();
        finishDirective(assertp, parts, senTreep, outputp, nullptr, nullptr, readp(countVarp),
                        nullptr, nullptr);
        return true;
    }

    // Rewrite in nodep, a property, a sequence match item (b, f()) of calls as b && (f(), 1),
    // which runs them only on a match of b (IEEE 1800-2023 16.10), as the automaton evaluates
    // the condition of a step on each tick an attempt reaches it, also where it does not hold
    static void guardMatchItems(AstNodeExpr* nodep) {
        std::vector<AstExprStmt*> itemps;
        nodep->foreach([&](AstExprStmt* itemp) {
            if (!itemp->matchItems() || !itemp->resultp()->isPure()) return;
            if (VN_IS(itemp->resultp(), Const)) return;  // As (1, f()), runs on each attempt
            // Of calls only: an assignment of a local variable holds its value from the match
            for (const AstNode* stmtp = itemp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                if (stmtp->exists([](const AstNodeAssign*) { return true; })) return;
            }
            // Nor one reading a local variable, which the b && (f(), 1) form would read across
            // the composite operator
            if (itemp->exists(
                    [](const AstNodeVarRef* refp) { return refp->varp()->isAssertLocal(); })) {
                return;
            }
            itemps.push_back(itemp);
        });
        for (AstExprStmt* const itemp : itemps) {
            FileLine* const flp = itemp->fileline();
            AstNodeExpr* const condp = itemp->resultp()->unlinkFrBack();
            AstConst* const truep = new AstConst{flp, AstConst::BitTrue{}};
            itemp->resultp(truep);
            VNRelinker relinker;
            itemp->unlinkFrBack(&relinker);
            AstNodeExpr* const andp = new AstLogAnd{flp, condp, itemp};
            andp->dtypeSetBit();
            relinker.relink(andp);
        }
    }
    // True if nodep has sequence match items, each of subroutine calls only, reading no local
    // variable
    static bool callMatchItemsOnly(const AstNodeExpr* nodep) {
        bool any = false;
        const bool other = nodep->exists([&](const AstExprStmt* itemp) {
            if (!itemp->matchItems()) return false;
            any = true;
            return itemp->exists([](const AstNode* np) {
                const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef);
                return VN_IS(np, NodeAssign) || (refp && refp->varp()->isAssertLocal());
            });
        });
        return any && !other;
    }
    enum class ItemsLowering : uint8_t { NONE, LOWERED, ERRORED };
    // Whether nodep has an 'and' of sequences at the end of the property with match items, see
    // tailAndsAsOrs
    static bool hasTailAndItems(const AstNodeExpr* nodep) {
        if (const AstImplication* const implp = VN_CAST(nodep, Implication)) {
            return hasTailAndItems(implp->rhsp());
        }
        if (const AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            return hasTailAndItems(sexprp->exprp());
        }
        if (const AstSOr* const orp = VN_CAST(nodep, SOr)) {
            return hasTailAndItems(orp->lhsp()) || hasTailAndItems(orp->rhsp());
        }
        if (const AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            return !andp->propertyControl() && !SvaNfaBuilder::isPropertyOperand(andp)
                   && andp->exists([](const AstExprStmt* stmtp) { return stmtp->matchItems(); });
        }
        return false;
    }
    // nodep, owned, or the node replacing it: its 'and' of sequences at the end of the
    // property, whose match nothing after it takes, as the 'or' of its operands, for their
    // match items only, which run at the end points of their operand also where the other
    // operand fails (IEEE 1800-2023 16.11)
    static AstNodeExpr* tailAndsAsOrs(AstNodeExpr* nodep) {
        if (AstImplication* const implp = VN_CAST(nodep, Implication)) {
            tailAndsAsOrs(implp->rhsp());
        } else if (AstSExpr* const sexprp = VN_CAST(nodep, SExpr)) {
            tailAndsAsOrs(sexprp->exprp());
        } else if (AstSOr* const orp = VN_CAST(nodep, SOr)) {
            tailAndsAsOrs(orp->lhsp());
            tailAndsAsOrs(orp->rhsp());
        } else if (AstSAnd* const andp = VN_CAST(nodep, SAnd)) {
            if (andp->propertyControl() || SvaNfaBuilder::isPropertyOperand(andp)) return nodep;
            tailAndsAsOrs(andp->lhsp());
            tailAndsAsOrs(andp->rhsp());
            AstSOr* const newp = new AstSOr{andp->fileline(), andp->lhsp()->unlinkFrBack(),
                                            andp->rhsp()->unlinkFrBack()};
            newp->dtypeFrom(andp);
            if (andp->backp()) andp->replaceWith(newp);
            VL_DO_DANGLING(andp->deleteTree(), andp);
            return newp;
        }
        return nodep;
    }
    // Lower the property of assertp for its sequence match items only, the automaton of its
    // attempts running them (see SvaNfaLowering::runMatchItemsOnce), its outputs unused, as the
    // lowering per attempt computes them. The match items of an operand of an 'or', or of an
    // 'and' at the end of the property, run at each end point of their subsequence (IEEE
    // 1800-2023 16.11), also after the attempt is decided: of an 'or' whose other operand has
    // matched, or of an 'and' whose other operand has failed
    ItemsLowering lowerMatchItemsOnly(AstNodeCoverOrAssert* assertp, AstSenTree* senTreep,
                                      AstNodeExpr* disableExprp) {
        FileLine* const flp = assertp->fileline();
        AstNodeExpr* bodyp = VN_AS(assertp->propp(), PropSpec)->propp()->cloneTreePure(false);
        // The copies of a match item the builder makes are told from those of others by it
        tagMatchItems(bodyp);
        bodyp = tailAndsAsOrs(bodyp);
        const PropertyParts parts = decomposeProperty(bodyp);
        SvaGraph graph;
        // Of an assertion too, an 'or' whose operand matched goes on with its other operands, as
        // of a cover, as the outcomes are not used; but not with a match item in a repetition
        // range, which the builder of a cover leaves in combinational logic its calls change
        const bool asCover = VN_IS(assertp, Cover) || !bodyp->exists([](const AstSConsRep* repp) {
            return repp->maxCountp() && repp->exprp()->exists([](const AstExprStmt* itemp) {
                return itemp->matchItems();
            });
        });
        SvaNfaBuilder builder{graph,   m_modp, m_propTempNames, false, false,
                              asCover, false,  false,           false};
        const BuildResult result = buildAssertionGraph(builder, graph, parts.seqExprp, parts, flp);
        if (!result.valid()) {
            VL_DO_DANGLING(pushDeletep(bodyp), bodyp);
            return result.errorEmitted ? ItemsLowering::ERRORED : ItemsLowering::NONE;
        }
        wireMatchAndMidSources(graph, result, flp);
        m_loweringp->itemsOnly(true);
        SvaNfaLowering::SignalSet sigs
            = m_loweringp->lower(assertp, graph, senTreep, result.finalCondp, disableExprp, false,
                                 false, false, false, nullptr, false, false, false, nullptr);
        m_loweringp->itemsOnly(false);
        for (AstNodeExpr* const exprp :
             {sigs.terminalActivep, sigs.matchCountp, sigs.matchCountOverflowp, sigs.rejectBasep,
              sigs.requiredStepRejectp, sigs.throughoutRejectp, sigs.threadFailCountp,
              sigs.vacuousp, sigs.successCountp, sigs.antecedentEndCountp, sigs.attemptPassCountp,
              sigs.attemptNonvacuousPassCountp, sigs.matchCondNoItemsp}) {
            if (exprp && !exprp->backp()) pushDeletep(exprp);
        }
        if (result.finalCondp && !result.finalCondp->backp()) pushDeletep(result.finalCondp);
        VL_DO_DANGLING(pushDeletep(bodyp), bodyp);
        V3Stats::addStatSum("Assertions, NFA match item properties", 1);
        return ItemsLowering::LOWERED;
    }

    // A weak 'always b' of a boolean b holds while b holds, as the weak 'b until 0' (IEEE
    // 1800-2023 16.12.11, 16.12.12), and 'always [m:$] b' as 'b until 0' from m ticks on, as
    // m implications '1 |=> ...' around it, so they are lowered so, as the consequent of an
    // implication, and from 1 tick on as the property, whose attempts each wait as one thread,
    // so their failures are counted for each (16.14.1)
    void alwaysAsUntil(AstPropSpec* specp) {
        // The lower bound of such an always, or -1
        const auto boolAlwaysLo = [](AstNode* nodep) -> int {
            const AstPropAlways* const alwaysp = VN_CAST(nodep, PropAlways);
            // cppcheck-suppress knownConditionTrueFalse // m_isStrong set by the constructor
            if (!alwaysp || alwaysp->isStrong() || !VN_IS(alwaysp->hiBoundp(), Unbounded)
                || !isBoolean(alwaysp->propp())) {
                return -1;
            }
            const AstConst* const loConstp = VN_CAST(alwaysp->loBoundp(), Const);
            // A bound past this many ticks keeps the always as it is
            constexpr uint32_t maxLo = 256;
            if (!loConstp || loConstp->toUInt() > maxLo) return -1;
            return static_cast<int>(loConstp->toUInt());
        };
        const auto replace = [&](AstPropAlways* alwaysp) {
            FileLine* const flp = alwaysp->fileline();
            const uint32_t lo = VN_AS(alwaysp->loBoundp(), Const)->toUInt();
            AstNodeExpr* newp
                = new AstUntil{flp, alwaysp->propp()->unlinkFrBack(),
                               new AstConst{flp, AstConst::BitFalse{}}, false, false};
            for (uint32_t i = 0; i < lo; ++i) {
                newp
                    = new AstImplication{flp, new AstConst{flp, AstConst::BitTrue{}}, newp, false};
                newp->dtypeSetBit();
            }
            alwaysp->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(alwaysp), alwaysp);
        };
        if (AstImplication* const implp = VN_CAST(specp->propp(), Implication)) {
            if (implp->isFollowedBy() || !isBoolean(implp->lhsp())) return;
            if (boolAlwaysLo(implp->rhsp()) >= 0) replace(VN_AS(implp->rhsp(), PropAlways));
        } else if (boolAlwaysLo(specp->propp()) >= 1) {
            replace(VN_AS(specp->propp(), PropAlways));
        }
    }
    // True if m_alwaysp has a blocking timing control or another event control, found once per
    // procedure (IEEE 1800-2023 16.14.6 a), b))
    bool alwaysBlocks() {
        if (!m_alwaysBlocksKnown) {
            m_alwaysBlocks = V3AssertCommon::inferenceBlockerp(m_alwaysp, m_taskBlocks);
            m_alwaysBlocksKnown = true;
        }
        return m_alwaysBlocks;
    }
    // A procedural concurrent assertion whose own clocking event is the only event of its
    // always procedure is reached on each tick of that clock, so it is clocked as the procedure
    // (IEEE 1800-2023 16.14.6), unless an attempt starts only when the procedure reaches it
    void markProcedureClock(AstNodeCoverOrAssert* assertp) {
        const AstPropSpec* const specp = VN_CAST(assertp->propp(), PropSpec);
        if (!m_alwaysp || !specp || !specp->sensesp() || specp->sensesp()->nextp()) return;
        const AstCover* const coverp = VN_CAST(assertp, Cover);
        if (coverp && coverp->isSeqEvent()) return;
        const AstSenTree* const alwaysSenTreep = m_alwaysp->sentreep();
        if (!alwaysSenTreep || !alwaysSenTreep->sensesp() || alwaysSenTreep->sensesp()->nextp()
            || !specp->sensesp()->sameTree(alwaysSenTreep->sensesp())) {
            return;
        }
        if (hasMultiCycleExpr(specp) && isUnderProceduralCondition(assertp)) return;
        // Not a whole property 'always p', whose attempts the clock inferred for the procedure
        // does not count (see V3Assert)
        if (specp->wholeAlways()) return;
        // After a blocking timing control, an attempt starts on a later tick
        if (alwaysBlocks()) return;
        assertp->senFromAlways(true);
    }

    // Whether the assertion lowered is a copy for its pass actions, whose messages and counts
    // the assertion itself has
    bool passCopy() const {
        return m_actionCopy == ActionCopy::PASSES || m_actionCopy == ActionCopy::VACUOUS_PASSES;
    }
    // Whether the actions of the copy of an assertion lowered run as the action control of the
    // start of their attempts, which start under it, enables them
    bool actionsAtStart() const {
        return m_actionCopy != ActionCopy::ALL && m_loweringp->startGated();
    }
    // The pass control of a success of assertp, of a vacuous one if vacuous: of the tick its
    // action runs on, or of the start of its attempt, of a copy for the pass action of such
    // successes, its attempts starting under it (IEEE 1800-2023 20.11)
    AstNodeExpr* newPassOnp(const AstNodeCoverOrAssert* assertp, bool vacuous) const {
        FileLine* const flp = assertp->fileline();
        if (!actionsAtStart()) {
            return assertPassOnCond(assertp->controlVarp(), flp, assertp->userType(),
                                    assertp->directive(), vacuous);
        }
        // One copy is for the passes of both, when their controls do not differ
        if (m_actionCopy == ActionCopy::PASSES && (!vacuous || !m_vacuousCtlMayChange)) {
            return new AstConst{flp, AstConst::BitTrue{}};
        }
        if (m_actionCopy == ActionCopy::VACUOUS_PASSES && vacuous) {
            return new AstConst{flp, AstConst::BitTrue{}};
        }
        return new AstConst{flp, AstConst::BitFalse{}};
    }
    // An if running bodyp, a pass action, when firep holds, under newPassOnp
    AstIf* newPassIf(const AstNodeCoverOrAssert* assertp, AstNodeExpr* firep, AstNodeStmt* bodyp,
                     bool vacuous) const {
        FileLine* const flp = assertp->fileline();
        AstIf* const ifp
            = new AstIf{flp, new AstLogAnd{flp, firep, newPassOnp(assertp, vacuous)}, bodyp};
        ifp->isBoundsCheck(true);
        ifp->isAssertPassGate(true);
        ifp->user1(true);
        return ifp;
    }
    // bodyp, a fail action, under the fail control of the tick it runs on, or of a copy for the
    // fail action, of the start of its attempt, its attempts starting under it
    AstNodeStmt* newFailOnIf(const AstAssert* assertp, AstNodeStmt* bodyp) const {
        if (actionsAtStart()) return bodyp;
        return newIfAssertFailOn(assertp->controlVarp(), bodyp, assertp->directive(),
                                 assertp->userType());
    }
    // Prepend stmtsp, pass actions, to the fail action, see prependFailAction, which a copy for
    // the fail action runs as its attempts start
    void prependPassActions(AstAssert* assertp, AstNodeStmt* stmtsp) const {
        if (actionsAtStart()) assertp->failsGated(true);
        prependFailAction(assertp, stmtsp);
    }

    // True if a task may change the pass, fail or vacuous action control, or of vacuousOnly,
    // the pass control of vacuous successes apart from that of nonvacuous ones: one of the
    // design, or of another model of a hierarchical or library build, which shares its context.
    // A control through the VerilatedContext API only is not seen.
    static bool actionControlsMayChange(AstNetlist* netlistp, bool vacuousOnly) {
        if (v3Global.opt.hierarchical() || v3Global.opt.hierChild()
            || !v3Global.opt.libCreate().empty()) {
            return true;
        }
        return netlistp->exists([vacuousOnly](const AstAssertCtl* ctlp) {
            VAssertCtlType type = ctlp->ctlType();
            if (const AstConst* const constp = VN_CAST(ctlp->controlTypep(), Const)) {
                type = VAssertCtlType{constp->toSInt()};
            }
            switch (type) {
            case VAssertCtlType::_TO_BE_EVALUATED:
            case VAssertCtlType::NONVACUOUS_ON:
            case VAssertCtlType::VACUOUS_OFF: return true;
            case VAssertCtlType::PASS_ON:
            case VAssertCtlType::PASS_OFF:
            case VAssertCtlType::FAIL_ON:
            case VAssertCtlType::FAIL_OFF: return !vacuousOnly;
            default: return false;
            }
        });
    }

    // An action control applies to the attempts of an assertion starting after it, an attempt in
    // flight keeping the pass and fail controls of its start (IEEE 1800-2023 20.11). The
    // lowerings of a multi-cycle assertion do not keep the controls of its attempts apart, so
    // where a task may change them, an assertion lowered here is lowered once for each control
    // of its actions, its attempts starting as that control enables them: itself for its fail
    // action, the default one too, or of a cover, for its coverage, of every attempt, and a copy
    // of it for its pass action, or the pass statement of a cover, of each vacuity of its
    // successes (16.14.3, 16.14.8). Return true if so. A copy evaluates the property again, so
    // not one with a side effect or a match item.
    bool processActionCopies(AstNodeCoverOrAssert* assertp) {
        if (!m_actionCtlMayChange || m_actionCopy != ActionCopy::ALL || assertp->immediate()) {
            return false;
        }
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        AstCover* const coverp = VN_CAST(assertp, Cover);
        if (!assertAssertp && (!coverp || coverp->isSeqEvent() || !coverp->passsp())) {
            return false;
        }
        AstPropSpec* const specp = VN_CAST(assertp->propp(), PropSpec);
        if (!specp || !hasMultiCycleExpr(specp)) return false;
        if (specp->exists([](const AstExprStmt*) { return true; })
            || specp->exists([](AstNodeExpr* exprp) { return !exprp->isPure(); })) {
            return false;
        }
        FileLine* const flp = assertp->fileline();
        // The copies, before their actions, as the assertion is before its lowering
        AstNodeCoverOrAssert* protop = nullptr;
        AstNodeStmt* const passsp = assertp->passsp();
        if (passsp) {
            passsp->unlinkFrBackWithNext();
            AstNodeStmt* const failsp = assertAssertp && assertAssertp->failsp()
                                            ? assertAssertp->failsp()->unlinkFrBackWithNext()
                                            : nullptr;
            protop = assertp->cloneTree(false);
            assertp->addPasssp(passsp);
            if (failsp) assertAssertp->addFailsp(failsp);
        }
        const auto processCopy = [&](AstNodeCoverOrAssert* copyp, ActionCopy kind) {
            VL_RESTORER(m_actionCopy);
            m_actionCopy = kind;
            // The attempts of the assertion itself start under its fail control, or of a cover,
            // for its coverage, every one
            AstNodeExpr* const gatep
                = kind != ActionCopy::FAILS
                      ? assertPassOnCond(copyp->controlVarp(), flp, copyp->userType(),
                                         copyp->directive(), kind == ActionCopy::VACUOUS_PASSES)
                  : assertAssertp ? assertFailOnCond(copyp->controlVarp(), flp, copyp->userType(),
                                                     copyp->directive())
                                  : new AstConst{flp, AstConst::BitTrue{}};
            m_loweringp->startGate(gatep, kind != ActionCopy::FAILS);
            processAssertion(copyp);
            const bool gated = m_loweringp->startGated();
            if (gated && kind == ActionCopy::FAILS && assertAssertp) {
                VN_AS(copyp, Assert)->failsGated(true);
            }
            if (gated && copyp->passsp() && !isPassGate(copyp->passsp())) {
                // One V3Assert would gate by the nonvacuous pass control: of the copy for the
                // pass action of nonvacuous successes, or none of the assertion itself, whose
                // copies run its pass action
                AstNodeStmt* const stmtsp = copyp->passsp()->unlinkFrBackWithNext();
                copyp->addPasssp(newPassIf(copyp, new AstConst{flp, AstConst::BitTrue{}}, stmtsp,
                                           /*vacuous=*/false));
            }
            m_loweringp->startGate(nullptr, false);
            VL_DO_DANGLING(gatep->deleteTree(), gatep);
            return gated;
        };
        // Lowered with no attempts to start under the control, as V3AssertPre lowers it or as
        // its actions run on its start tick, so it keeps its actions under the controls of the
        // tick they run on
        if (!processCopy(assertp, ActionCopy::FAILS) || !passsp) {
            if (protop) VL_DO_DANGLING(pushDeletep(protop), protop);
            return true;
        }
        // Of the pass actions of each vacuity, or of both, when their controls do not differ
        std::vector<ActionCopy> kinds{ActionCopy::PASSES};
        if (m_vacuousCtlMayChange) kinds.push_back(ActionCopy::VACUOUS_PASSES);
        V3Stats::addStatSum("Assertions, NFA pass action control copies", kinds.size());
        for (const ActionCopy kind : kinds) {
            AstNodeCoverOrAssert* const copyp
                = kind == kinds.back() ? protop : protop->cloneTree(false);
            copyp->addPasssp(V3AssertCommon::cloneAction(passsp, m_actionNames));
            // With no fail action, the default one neither, and no coverage
            if (AstAssert* const copyAssertp = VN_CAST(copyp, Assert)) {
                copyAssertp->addFailsp(new AstComment{flp, "pass action copy"});
            } else if (AstNodeStmt* const incsp = VN_AS(copyp, Cover)->coverincsp()) {
                VL_DO_DANGLING(pushDeletep(incsp->unlinkFrBackWithNext()), incsp);
            }
            // The assertion itself reports its warnings
            copyp->foreach([](AstNode* np) {
                FileLine* const copyFlp = new FileLine{np->fileline()};
                copyFlp->warnOff(V3ErrorCode::NEVERMATCH, true);
                copyFlp->warnOff(V3ErrorCode::COVERIGN, true);
                np->fileline(copyFlp);
            });
            // In a process of its own, as a concurrent assertion item is, or beside the
            // assertion in its procedure
            AstAlways* const procp = VN_CAST(assertp->backp(), Always);
            if (procp && procp->keyword() == VAlwaysKwd::ASSERT_COVER && !assertp->nextp()
                && procp->stmtsp() == assertp) {
                procp->addNextHere(new AstAlways{flp, VAlwaysKwd::ASSERT_COVER, nullptr, copyp});
            } else {
                assertp->addNextHere(copyp);
            }
            m_actionCopies.insert(copyp);
            const bool gated = processCopy(copyp, kind);
            UASSERT_OBJ(gated, copyp, "Copy for an action control lowered unlike its assertion");
        }
        return true;
    }
    // Whether V3Assert takes stmtsp, a pass action, as gated by the pass control already
    static bool isPassGate(const AstNodeStmt* stmtsp) {
        const AstIf* const ifp = VN_CAST(stmtsp, If);
        return ifp && ifp->isAssertPassGate();
    }

    void processAssertion(AstNodeCoverOrAssert* assertp) {
        m_loweringp->resetAcksKill();
        if (assertp->immediate()) return;
        markUnusedEventuallys(assertp->propp());
        markProcedureClock(assertp);
        // V3Assert counts the attempts of a whole property 'always p' with p of one tick;
        // lowerAlwaysAttempts counts the attempts
        bool wholeAlways = false;
        if (AstPropSpec* const specp = VN_CAST(assertp->propp(), PropSpec)) {
            wholeAlways = specp->wholeAlways() && hasMultiCycleExpr(specp);
            if (hasMultiCycleExpr(specp)) specp->wholeAlways(false);
        }

        if (!VN_IS(assertp, Cover)) {
            if (AstPropSpec* const specp = VN_CAST(assertp->propp(), PropSpec)) {
                alwaysAsUntil(specp);
            }
        }
        lowerBooleanSeqOps(assertp->propp(), countsMatches(assertp));
        AstPropSpec* const propp = prepareAssertionProp(assertp);
        if (!propp && !assertp->backp()) return;  // Removed after an error
        // An s_eventually V3AssertPre lowers reports its operand's outcome as the property's
        const AstNodeExpr* negBodyp = VN_AS(assertp->propp(), PropSpec)->propp();
        bool negatedBody = false;
        while (const AstLogNot* const notp = VN_CAST(negBodyp, LogNot)) {
            negatedBody = !negatedBody;
            negBodyp = notp->lhsp();
        }
        if (const AstImplication* const implp = VN_CAST(negBodyp, Implication)) {
            // The consequent of the negated implication, as its vacuous successes have no outcome
            // of the s_eventually to invert
            const AstEventually* const eventuallyp = VN_CAST(implp->rhsp(), Eventually);
            if (negatedBody && eventuallyp && !eventuallyp->loBoundp()) {
                eventuallyp->v3warn(E_UNSUPPORTED, "Unsupported: '" << eventuallyp->verilogKwd()
                                                                    << "' in a negated property.");
                replaceBodyOnBuildError(assertp->fileline(), VN_AS(assertp->propp(), PropSpec),
                                        /*errorEmitted=*/true);
                return;
            }
        }

        if (!propp) return;
        // Not of a property V3AssertPre lowers, see below
        if (!countsMatches(assertp) && propp->exists([](const AstSExpr*) { return true; })) {
            gotoPropertyEndNonCons(propp->propp());
        }
        reassociateRangePrefixes(propp->propp());
        // A match item of calls runs only on a match of its sequence, see guardMatchItems
        guardMatchItems(propp->propp());
        // Only the failures of an assertion without a pass action are seen
        if (const AstAssert* const passAssertp = VN_CAST(assertp, Assert)) {
            AstNodeExpr* bodyp = propp->propp();
            if (const AstImplication* const implp = VN_CAST(bodyp, Implication)) {
                bodyp = implp->isFollowedBy() ? nullptr : implp->rhsp();
            }
            // Not of match items, whose subroutine calls and assignments the end may hold
            // (IEEE 1800-2023 16.10, 16.11)
            if (bodyp && !passAssertp->passsp() && !countsMatches(assertp)
                && !bodyp->exists([](const AstExprStmt*) { return true; })) {
                // Of the first range, if its operand then has a fixed length, which the NFA
                // rejects once no candidate of the range can match, rather than per attempt
                AstSExpr* rangep = VN_CAST(bodyp, SExpr);
                while (rangep) {
                    const AstDelay* const delayp = VN_CAST(rangep->delayp(), Delay);
                    if (!delayp || !delayp->isCycleDelay() || delayp->isUnbounded()) break;
                    if (delayp->isRangeDelay()) {
                        AstSExpr* const clonep = rangep->cloneTree(false);
                        dropUnfailingEnd(clonep);
                        if (SvaNfaBuilder::hasFixedLength(clonep->exprp())
                            && !clonep->sameTree(rangep)) {
                            rangep->replaceWith(clonep);
                            VL_DO_DANGLING(pushDeletep(rangep), rangep);
                        } else {
                            VL_DO_DANGLING(pushDeletep(clonep), clonep);
                        }
                        break;
                    }
                    rangep = VN_CAST(rangep->exprp(), SExpr);
                }
            }
        }

        PropertyParts parts = decomposeProperty(propp);
        UASSERT_OBJ(parts.seqExprp, propp, "Property body must be an expression");

        // Unwrap `not` (IEEE 1800-2023 16.12.1); odd count -> negated semantics.
        AstNodeExpr* seqBodyp = parts.seqExprp;
        bool negated = false;
        while (AstLogNot* const notp = propertyNotp(seqBodyp)) {
            negated = !negated;
            seqBodyp = notp->lhsp();
        }

        // A negated unbounded always passes when its operand fails, which the NFA cannot
        // express as it has no pending state for the always
        const AstNode* negAlwaysp = nullptr;
        propp->exists([&](const AstLogNot* notp) {
            return notp->exists([&](const AstPropAlways* alwaysp) {
                if (VN_IS(alwaysp->hiBoundp(), Unbounded)) negAlwaysp = alwaysp;
                return negAlwaysp != nullptr;
            });
        });
        if (negAlwaysp) {
            negAlwaysp->v3warn(E_UNSUPPORTED,
                               "Unsupported: unbounded 'always' in a negated property");
            replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
            return;
        }

        const char* const propertyControlp
            = unsupportedPropertyControl(assertp, seqBodyp, negated);

        if (const AstNode* const futurep = unloweredFuturep(propp, parts)) {
            futurep->v3warn(E_UNSUPPORTED, "Unsupported: future sampled value function in a"
                                           " multi-cycle property, other than in a boolean"
                                           " implication consequent");
            replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
            return;
        }

        std::vector<AstAlways*> localValueps;  // Blocks computing local variable values
        AstVar* impureEpochp = nullptr;  // Count of the clock events for impure values
        if (AssertNfaMatchItemVisitor::lowerFailed(
                m_modp, m_localValueNames, m_ftaskInfo,
                parts.hasImplication ? parts.triggerExprp : nullptr, parts.isOverlapped, seqBodyp,
                propp->propp(), localValueps, impureEpochp)) {
            AstPropSpec* const psp = VN_CAST(assertp->propp(), PropSpec);
            UASSERT_OBJ(psp, assertp, "Concurrent assertion must have PropSpec");
            replaceBodyOnBuildError(assertp->fileline(), psp, /*errorEmitted=*/true);
            return;
        }
        // Lowering replaced each match item with its subsequence
        parts = decomposeProperty(propp);
        seqBodyp = parts.seqExprp;
        while (AstLogNot* const notp = propertyNotp(seqBodyp)) seqBodyp = notp->lhsp();

        AstCover* const coverp = VN_CAST(assertp, Cover);
        AstAssert* const assertAssertp = VN_CAST(assertp, Assert);
        const bool isCoverSeq = coverp && coverp->isCoverSeq();
        // A sequence event control is not an assertion directive; no default
        // disable iff, no assertion control
        const bool isSeqEvent = coverp && coverp->isSeqEvent();
        const bool countMatches = countsMatches(assertp);
        // Inherit module defaults (IEEE 14.12, 16.15) when assertion has none. A clock inferred
        // from the always procedure takes precedence over default clocking (IEEE 1800-2023 16.16).
        if (!propp->sensesp() && m_defaultClockingp && !m_alwaysClockp) {
            propp->addSensesp(m_defaultClockingp->sentreep()->sensesp()->cloneTree(true));
        }
        if (!propp->disablep() && m_defaultDisablep && !isSeqEvent) {
            propp->disablep(m_defaultDisablep->condp()->cloneTreePure(true));
        }
        AstSenItem* sensesp = propp->sensesp();
        if (!sensesp && m_alwaysp && !isSeqEvent) {
            sensesp = m_alwaysClockp;
            if (!sensesp) {
                assertp->v3error("Concurrent assertion has no clock (IEEE 1800-2023 16.16)\n"
                                 << assertp->warnMore()
                                 << "... Suggest provide a clocking event, a default clocking,"
                                    " or a clocked always procedure (IEEE 1800-2023 16.14.6)");
                replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
                return;
            }
            // The NFA starts an attempt on every clock, not only when the procedure reaches the
            // assertion, and the assertion reports each time the procedure runs
            if (isUnderProceduralCondition(assertp)) {
                assertp->v3warn(E_UNSUPPORTED,
                                "Unsupported: multi-cycle procedural concurrent assertion"
                                " under a condition or loop (IEEE 1800-2023 16.14.6)");
                replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
                return;
            }
            if (m_alwaysp->sentreep() && m_alwaysp->sentreep()->sensesp()->nextp()) {
                assertp->v3warn(E_UNSUPPORTED,
                                "Unsupported: multi-cycle procedural concurrent assertion in an"
                                " always procedure with several events (IEEE 1800-2023 16.14.6)");
                replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
                return;
            }
        }
        if (!sensesp) {
            // V3AssertPre reports the missing clock (IEEE 1800-2023 16.16), but cannot lower the
            // multi-cycle body
            replaceBodyOnBuildError(assertp->fileline(), propp, /*errorEmitted=*/true);
            return;
        }
        AstSenTree* senTreep = new AstSenTree{propp->fileline(), sensesp->cloneTree(true)};
        AstNodeExpr* const disableExprp = propp->disablep();
        if (impureEpochp) {
            // Each clock event counts itself, with a blocking assignment, so before the logic
            // reading the count, see AssertNfaMatchItemVisitor::evaluateImpureOnce
            FileLine* const flp = impureEpochp->fileline();
            m_modp->addStmtsp(newAssertAlways(
                flp, VAlwaysKwd::ALWAYS, senTreep->cloneTree(false),
                new AstAssign{flp, new AstVarRef{flp, impureEpochp, VAccess::WRITE},
                              new AstAdd{flp, new AstVarRef{flp, impureEpochp, VAccess::READ},
                                         new AstConst{flp, AstConst::WidthedValue{}, 32, 1}}}));
        }

        // NFA lowering clones repeated operands and may hoist them into an
        // always_comb block. Resolve implicit sampled-value clocks first, while
        // the enclosing assertion clock is still available.
        {
            VL_RESTORER(m_sampledValueClockp);
            m_sampledValueClockp = senTreep;
            iterate(propp->propp());
            for (AstAlways* const alwaysp : localValueps) iterate(alwaysp);
            // The final block clones the action block, so resolve its clocks while in scope
            if (assertAssertp) iterateAndNextNull(assertAssertp->failsp());
        }
        if (wholeAlways && !negated && !parts.hasImplication
            && lowerAlwaysAttempts(VN_CAST(assertp, Assert), parts, seqBodyp, senTreep,
                                   disableExprp)) {
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            return;
        }
        // V3AssertPre runs the action block once per failing attempt of a nonconsecutive
        // repetition, not at each failing match, but does not support it with a cycle delay or
        // in an abort operator. Left after the module defaults are inherited, which
        // V3AssertPre relies on.
        if (!countsMatches(assertp)) shortenAndOperands(propp->propp(), false);
        if (propp->exists([](const AstSNonConsRep*) { return true; })
            && !propp->exists([](const AstSExpr*) { return true; })
            && !propp->exists([](const AstAbortOn*) { return true; })) {
            // Except a multi-cycle consequent of the repetition, which it does not support
            if ((!negated || groupsNegate(parts)) && !propertyControlp && parts.hasImplication
                && VN_IS(parts.triggerExprp, SNonConsRep) && !isBoolean(parts.seqExprp)
                && lowerAttemptGroups(assertp, parts, seqBodyp, senTreep, disableExprp, negated)) {
                return;
            }
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            return;
        }

        FileLine* const flp = assertp->fileline();

        bool attemptErrored = false;
        m_passOverLimit = false;
        // The lowering per attempt takes the empty match of a repetition next to a cycle delay
        // as an alternative of the sequence (IEEE 1800-2023 16.9.2.1)
        AstNodeExpr* expandedp = nullptr;
        if (SvaNfaBuilder::hasEmptyMatchNextToDelay(propp->propp())) {
            expandedp = SvaNfaBuilder::expandEmptyMatches(propp->propp()->cloneTreePure(false));
        }
        std::unique_ptr<SvaAttemptNode> attemptTreep;
        // The lowering per attempt takes a throughout over a fixed-length sequence after a
        // ranged delay folded into the sequence, failing an attempt when its candidates have
        // failed; the NFA keeps it unfolded
        if (!expandedp && SvaNfaBuilder::hasRangeThroughoutSeq(propp->propp())) {
            AstNodeExpr* const foldedp = propp->propp()->cloneTree(false);
            if (SvaNfaBuilder::foldRangeThroughoutSeqs(foldedp)) {
                expandedp = foldedp;
            } else {
                VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
            }
        }
        if (expandedp) {
            attemptTreep = attemptTree(assertp, expandedp, attemptErrored, m_passOverLimit);
            if (attemptTreep) {
                AstNodeExpr* const oldp = propp->propp();
                oldp->replaceWith(expandedp);
                VL_DO_DANGLING(pushDeletep(oldp), oldp);
            } else {
                VL_DO_DANGLING(expandedp->deleteTree(), expandedp);
            }
        }
        if (!attemptTreep && !attemptErrored) {
            attemptTreep = attemptTree(assertp, propp->propp(), attemptErrored, m_passOverLimit);
        }
        // A property whose sequence match items, subroutine calls, keep it from the lowering
        // per attempt is lowered per attempt without them, an automaton of the property running
        // them at each end point of their subsequence (IEEE 1800-2023 16.11)
        if (!attemptTreep && !attemptErrored && !negated && !propertyControlp
            && callMatchItemsOnly(propp->propp())) {
            AstNodeExpr* const freep = withoutMatchItemsp(propp->propp()->cloneTreePure(false));
            attemptTreep = attemptTree(assertp, freep, attemptErrored, m_passOverLimit);
            // Also of an 'and' at the end of the property with match items, which the merged
            // automaton runs only while the 'and' is undecided, the outcomes the merged
            // automaton computes without them
            const bool tailAnd
                = !attemptTreep && !attemptErrored && hasTailAndItems(propp->propp());
            const ItemsLowering items = attemptTreep || tailAnd
                                            ? lowerMatchItemsOnly(assertp, senTreep, disableExprp)
                                            : ItemsLowering::NONE;
            if (items == ItemsLowering::LOWERED) {
                AstNodeExpr* const oldp = propp->propp();
                oldp->replaceWith(freep);
                VL_DO_DANGLING(pushDeletep(oldp), oldp);
                // The outcomes are lowered from the property without its match items
                parts = decomposeProperty(propp);
                seqBodyp = parts.seqExprp;
                while (AstLogNot* const notp = propertyNotp(seqBodyp)) seqBodyp = notp->lhsp();
            } else {
                attemptTreep.reset();
                VL_DO_DANGLING(freep->deleteTree(), freep);
                if (items == ItemsLowering::ERRORED) attemptErrored = true;
            }
        }
        if (const std::unique_ptr<SvaAttemptNode> treep = std::move(attemptTreep)) {
            finishAttemptDirective(
                assertp, m_loweringp->lowerAttempts(assertp, *treep, senTreep, disableExprp),
                senTreep);
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            UINFO(4, "Per-attempt converted assertion at " << flp << endl);
            return;
        }
        if (attemptErrored) {
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            replaceBodyOnBuildError(flp, propp, /*errorEmitted=*/true);
            return;
        }
        // A local variable read per attempt needs the lowering per attempt
        if (reportAttemptLocals(propp)) {
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            replaceBodyOnBuildError(flp, propp, /*errorEmitted=*/true);
            return;
        }
        // A cover sequence of a consecutive repetition of no upper bound, whose matches of
        // several attempts the merged automaton merges in the state of the repetition: attempt
        // groups count each match of each attempt (IEEE 1800-2023 16.14.3); not reading a
        // sequence's triggered state
        if (countsMatches(assertp)
            && parts.seqExprp->exists([](const AstSConsRep* repp) { return repp->unbounded(); })
            && !readsTriggered(parts.seqExprp)
            && lowerAttemptGroups(assertp, parts, seqBodyp, senTreep, disableExprp,
                                  /*negated=*/false, /*abortp=*/nullptr, /*flatp=*/nullptr,
                                  /*matches=*/true)) {
            return;
        }
        // An abort over a property of a wait of no length bound, which the lowering per attempt
        // does not take and the merged automaton merges the attempts of, ends the attempts in
        // flight of the attempt groups of its operand (IEEE 1800-2023 16.12.14). Not an abort
        // in the consequent of an implication, which starts at each match of the antecedent, nor
        // one reading a sequence's triggered state.
        if (const AstAbortOn* const abortp = !negated && !propertyControlp && !parts.hasImplication
                                                 ? VN_CAST(seqBodyp, AbortOn)
                                                 : nullptr) {
            AstNodeExpr* operandp = abortp->propp();
            while (const AstAbortOn* const innerp = VN_CAST(operandp, AbortOn)) {
                operandp = innerp->propp();
            }
            // So of a throughout, whose candidates of an attempt failing on one tick the merged
            // automaton fails once
            const bool hasThroughout
                = operandp->exists([](const AstSThroughout*) { return true; });
            if ((hasUnboundedWait(operandp) || hasBooleanLiveness(operandp) || hasThroughout)
                && !propertyNotp(operandp) && !readsTriggered(abortp)) {
                PropertyParts operandParts = decomposeProperty(operandp);
                AstNodeExpr* operandBodyp = operandParts.seqExprp;
                FlatConsequent flat;
                AstNodeExpr* flatp = nullptr;
                if (operandParts.hasImplication && !operandParts.isFollowedBy) {
                    flatp = newFlatAntecedentp(operandParts, operandBodyp,
                                               operandParts.isOverlapped, flat);
                    if (flatp) operandParts.triggerExprp = flatp;
                }
                const bool grouped
                    = !operandParts.isFollowedBy
                      && lowerAttemptGroups(assertp, operandParts, operandBodyp, senTreep,
                                            disableExprp, false, abortp, &flat);
                if (flatp) VL_DO_DANGLING(flatp->deleteTree(), flatp);
                if (grouped) return;
            }
        }
        // An implication into an abort, also through implications of booleans in its
        // consequent, of a wait of no length bound, which the lowering per attempt does not take
        // and the merged automaton merges the attempts of: attempt groups of the implication
        // flattened, whose obligations a reject_on fails, and an accept_on ends as vacuous
        // successes, on a tick its condition holds (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.8);
        // not reading a sequence's triggered state
        if (!negated && !propertyControlp && parts.hasImplication && !parts.isFollowedBy
            && (hasUnboundedWait(seqBodyp) || hasUnboundedWait(parts.triggerExprp)
                || hasBooleanLiveness(seqBodyp))
            && !readsTriggered(seqBodyp) && !readsTriggered(parts.triggerExprp)) {
            PropertyParts flatParts = parts;
            AstNodeExpr* flatBodyp = seqBodyp;
            FlatConsequent flat;
            AstNodeExpr* const flatp
                = newFlatAntecedentp(parts, flatBodyp, flatParts.isOverlapped, flat);
            if (flatp) {
                flatParts.triggerExprp = flatp;
                flatParts.seqExprp = flatBodyp;
                // Also with implications joined and no abort, after an outer antecedent of no
                // wait of unbounded length
                const bool grouped
                    = (!flat.aborts.empty() || !hasUnboundedWait(parts.triggerExprp))
                      && lowerAttemptGroups(assertp, flatParts, flatBodyp, senTreep, disableExprp,
                                            false, nullptr, &flat);
                VL_DO_DANGLING(flatp->deleteTree(), flatp);
                if (grouped) return;
            }
        }
        // Attempt groups take each negated consequent other than a boolean, as the merged
        // automaton merges the obligations of its attempts, and a boolean one whose passes are
        // counted, which the merged automaton counts once a tick. Without them, a negated until
        // or s_eventually after an antecedent of one match each keeps the merged automaton,
        // which counts the failures of one of booleans by attempt.
        const bool countsPasses = (assertAssertp && assertAssertp->passsp()) || coverp;
        const bool negatedGroups
            = negated && (!isBoolean(seqBodyp) || countsPasses)
              && (countsPasses || !(VN_IS(seqBodyp, Until) || VN_IS(seqBodyp, Eventually))
                  || !oneThreadPerAttempt(parts.triggerExprp, false));
        // An implication into an implication of an antecedent that is not a boolean, into an
        // until, as nexttime [N] is, is `(a ##0 s) |-> p` for `a |-> (s |-> p)`, and
        // `(a ##1 s) |-> p` for `a |=> (s |-> p)`, vacuous as the antecedent of either does not
        // match (IEEE 1800-2023 16.12.7), which attempt groups tell apart
        PropertyParts groupParts = parts;
        AstNodeExpr* groupBodyp = seqBodyp;
        AstNodeExpr* flatTriggerp = nullptr;
        if (!negated && parts.hasImplication && !parts.isFollowedBy) {
            bool multiCycle = false;
            bool followedBy = false;
            bool innerEmpty = false;
            bool overlappedChain = VN_IS(seqBodyp, Implication);
            const AstNodeExpr* bodyp = seqBodyp;
            while (const AstImplication* const implp = VN_CAST(bodyp, Implication)) {
                if (implp->isFollowedBy()) {
                    followedBy = true;
                    break;
                }
                multiCycle = multiCycle || !isBoolean(implp->lhsp());
                innerEmpty = innerEmpty || mayMatchEmpty(implp->lhsp());
                overlappedChain = overlappedChain && implp->isOverlapped();
                bodyp = implp->rhsp();
            }
            // Also an implication of booleans into an until, as of a property if, whose passes
            // the merged automaton counts once a tick
            const bool passChain = overlappedChain && assertAssertp && assertAssertp->passsp();
            // Also any implication after an antecedent of a repetition with no maximum count,
            // whose attempts attempt groups count (see unboundedRepAntecedent), while the
            // merged automaton counts the threads of its matches, doubling them each tick. Not
            // of an inner antecedent that may match empty, whose empty match starts no
            // consequent of |->, or one on its start tick of |=> (16.12.7), unlike in the
            // concatenation (16.9.2.1).
            const bool repChain = !followedBy && !innerEmpty && VN_IS(seqBodyp, Implication)
                                  && unboundedRepAntecedent(parts);
            if (((multiCycle || passChain) && VN_IS(bodyp, Until)) || repChain) {
                flatTriggerp = parts.triggerExprp->cloneTreePure(false);
                bool overlapped = parts.isOverlapped;
                while (AstImplication* const implp = VN_CAST(groupBodyp, Implication)) {
                    flatTriggerp = newFlatAntecedent(flatTriggerp, overlapped, implp);
                    groupBodyp = implp->rhsp();
                }
                groupParts.triggerExprp = flatTriggerp;
                groupParts.isOverlapped = overlapped;
                groupParts.seqExprp = groupBodyp;
            }
        }
        // A strong until as an operand of a property 'and', 'or' or if/else, whose attempts
        // pending at the end of simulation attempt groups do not fail
        if (!negated && !propertyControlp && !parts.isFollowedBy) {
            const AstUntil* strongOperandp = nullptr;
            if (untilOperandp(groupBodyp)) {
                groupBodyp->exists([&](const AstUntil* untilp) {
                    if (untilp->isStrong()) strongOperandp = untilp;
                    return strongOperandp != nullptr;
                });
            }
            if (strongOperandp) {
                strongOperandp->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: '"
                        << (strongOperandp->isOverlapping() ? "s_until_with" : "s_until")
                        << "' as an operand of a property 'and', 'or' or"
                           " 'if', whose attempts would fail once per tick"
                           " (IEEE 1800-2023 16.12.12).");
                if (flatTriggerp) VL_DO_DANGLING(flatTriggerp->deleteTree(), flatTriggerp);
                VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
                replaceBodyOnBuildError(flp, propp, /*errorEmitted=*/true);
                return;
            }
        }
        m_groupsRefused = false;
        // A negation of a sequence of a wait of no length bound, whose attempts the merged
        // automaton merges in the wait, so fail together once (IEEE 1800-2023 16.12.3)
        const bool negatedWait = negated && !parts.hasImplication && !parts.isFollowedBy
                                 && hasUnboundedWait(seqBodyp) && !readsTriggered(seqBodyp);
        const bool groupsPicked
            = (!negated || groupsNegate(parts) || negatedWait) && !propertyControlp
              && (negatedGroups
                  || needsAttemptGroups(groupParts, groupBodyp,
                                        assertAssertp && assertAssertp->passsp(),
                                        coverp != nullptr, assertAssertp != nullptr));
        // Attempt groups count the failures of each attempt of an antecedent of a repetition
        // with no maximum count, and of one of several lengths into a consequent with a wait of
        // no length bound (IEEE 1800-2023 16.12.7, 16.14.1); the merged automaton still lowers
        // what they refuse, as before
        const bool groupsCount = !groupsPicked && (!negated || groupsNegate(parts))
                                 && !propertyControlp
                                 && (unboundedRepAntecedent(groupParts)
                                     || variableAntecedentWait(groupParts, groupBodyp));
        const bool grouped = (groupsPicked || groupsCount)
                             && lowerAttemptGroups(assertp, groupParts, groupBodyp, senTreep,
                                                   disableExprp, negated);
        if (flatTriggerp) VL_DO_DANGLING(flatTriggerp->deleteTree(), flatTriggerp);
        if (grouped) return;
        // The merged automaton does not count apart the attempts of what attempt groups refuse:
        // the obligations of an implication in the consequent, after an antecedent of several
        // matches or with pass actions or a cover counted by attempt (IEEE 1800-2023 16.12.7),
        // and a pass action the lowering per attempt left, which would run at each match of
        // its consequent (16.14.1)
        const AstImplication* nestedp = nullptr;
        if (groupsPicked && m_groupsRefused && !negated && parts.hasImplication
            && !parts.isFollowedBy) {
            const AstNodeExpr* consequentp = seqBodyp;
            while (const AstSClocked* const clockedp = VN_CAST(consequentp, SClocked)) {
                consequentp = clockedp->exprp();
            }
            nestedp = VN_CAST(consequentp, Implication);
        }
        // An assertion with no pass action whose innermost consequent is a goto repetition of
        // a boolean, which never fails, as it waits for its matches (IEEE 1800-2023 16.9.2), has
        // no failure for the merged automaton to count apart
        if (nestedp && assertAssertp && !assertAssertp->passsp() && gotoConsequent(nestedp)) {
            nestedp = nullptr;
        }
        // Of a repetition range: the ring buffer of a ranged delay counts its passes by attempt
        const bool passOverLimit
            = m_passOverLimit && seqBodyp->exists([](const AstSConsRep* repp) {
                  return repp->maxCountp() || repp->unbounded();
              });
        m_passOverLimit = false;
        if (nestedp || passOverLimit) {
            if (nestedp) {
                nestedp->v3warn(E_UNSUPPORTED, "Unsupported: implication in the consequent of an"
                                               " implication whose attempts are counted apart"
                                               " (IEEE 1800-2023 16.12.7).");
            } else {
                assertp->v3warn(E_UNSUPPORTED,
                                "Unsupported: pass action of an implication whose consequent has"
                                " several match lengths, past the limits of telling its attempts"
                                " apart (IEEE 1800-2023 16.14.1).");
            }
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            replaceBodyOnBuildError(flp, propp, /*errorEmitted=*/true);
            return;
        }

        tagMatchItems(propp);
        SvaGraph graph;
        // A vacuous success fails a negated assertion (IEEE 1800-2023 16.12.3), so a cover,
        // counting passes, needs none; a negated property if/case is reported below instead
        const bool trackVacuous = negated && !coverp && !propertyControlp;
        // A concurrent assertion item is the only statement of its own process, inside the
        // implied block of its label if it has one
        const AstNode* processp = assertp->aboveLoopp();
        const AstBegin* const labelp = VN_CAST(processp, Begin);
        if (labelp && labelp->implied()) processp = labelp->aboveLoopp();
        const AstAlways* const alwaysp = VN_CAST(processp, Always);
        const bool isDeclarative = alwaysp && alwaysp->keyword() == VAlwaysKwd::ASSERT_COVER;
        SvaNfaBuilder builder{graph,      m_modp,       m_propTempNames,
                              isCoverSeq, isSeqEvent,   coverp != nullptr,
                              negated,    trackVacuous, isDeclarative};
        const AstSExpr* const repTailp = negated || coverp ? nullptr : repTailRoot(seqBodyp);
        builder.repTailRoot(repTailp);
        // After an antecedent of variable length, the threads of several attempts share states
        const bool variableAntecedent
            = (parts.hasImplication && SvaNfaBuilder::isVariableLength(parts.triggerExprp))
              || seqBodyp->exists([](AstImplication* implp) {
                     return SvaNfaBuilder::isVariableLength(implp->lhsp());
                 });
        builder.variableAntecedent(variableAntecedent);
        // `b or p` whose attempts have one thread each, the antecedent too, counts them, also
        // those passing, see oneThreadPerAttempt; otherwise its passes are unsupported
        const bool countsBoolOrThreads = !variableAntecedent && boolOrAbortOperand(seqBodyp)
                                         && oneThreadPerAttempt(seqBodyp, true);
        // So does a negated abort of a property of one thread an attempt, whose matches, also
        // its acceptances, are the failures (IEEE 1800-2023 16.12.3, 16.12.14)
        const AstAbortOn* const negatedAbortp
            = negated && !parts.hasImplication ? VN_CAST(seqBodyp, AbortOn) : nullptr;
        // Of a body without repetitions or zero delays, whose ends the acceptance at the end of
        // the body would count twice (see SvaNfaBuilder::acceptsByFinal)
        const bool countsNegatedThreads
            = negatedAbortp && oneThreadPerAttempt(negatedAbortp->propp(), false)
              && !negatedAbortp->propp()->exists([](const AstNode* np) {
                     if (const AstDelay* const delayp = VN_CAST(np, Delay)) {
                         const AstConst* const constp = VN_CAST(delayp->lhsp(), Const);
                         return !constp || constp->isZero();
                     }
                     return VN_IS(np, SConsRep) || VN_IS(np, SGotoRep);
                 });
        builder.countsThreads(countsBoolOrThreads || countsNegatedThreads);
        builder.acceptsByFinal(countsNegatedThreads);
        builder.countsPasses(
            negated || (assertAssertp && assertAssertp->passsp() && !countsBoolOrThreads));

        const BuildResult result = buildAssertionGraph(builder, graph, seqBodyp, parts, flp);
        V3Stats::addStatSum("Assertions, NFA build nesting depth maxima", builder.maxDepth());
        if (result.valid()) wireMatchAndMidSources(graph, result, flp);
        if (!result.valid()) {
            // Fall through to V3AssertPre for unsupported constructs; only
            // replace the body on real semantic errors. Any hoisted temps
            // from this attempt become orphan MODULETEMPs; V3Dead removes
            // them along with the dead always_comb driver.
            replaceBodyOnBuildError(flp, propp, result.errorEmitted);
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            return;
        }
        // After the build, so a construct the builder rejects reports itself.
        if (propertyControlp) {
            seqBodyp->v3warn(E_UNSUPPORTED,
                             "Unsupported: temporal property if/case with " << propertyControlp);
            replaceBodyOnBuildError(flp, propp, /*errorEmitted=*/true);
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            return;
        }
        // Without coverage collection, a cover sequence counts matches only for its pass
        // statement, and with assertions the subroutine calls of its sequence match items
        // (IEEE 1800-2023 16.11)
        if (countMatches && !v3Global.opt.coverageUser()
            && ((!assertp->passsp() && !SvaNfaLowering::hasMatchItems(seqBodyp))
                || !v3Global.opt.assertOn())) {
            SvaNfaBuilder::freeUnlinkedCondp(result.finalCondp);
            VL_DO_DANGLING(pushDeletep(senTreep), senTreep);
            AstNode* const innerPropp = propp->propp();
            innerPropp->replaceWith(new AstConst{flp, AstConst::BitFalse{}});
            VL_DO_DANGLING(pushDeletep(innerPropp), innerPropp);
            return;
        }

        const bool splitImplicationPasssp = splitsImplicationPasssp(assertp, parts);
        // Without a split by its antecedent's value, an implication's vacuous successes are
        // its antecedent's threads ending, when each attempt has one, also with a negated
        // consequent, whose nonvacuous successes are its operand failing
        const bool trackAntecedentEnd = assertAssertp && assertAssertp->passsp()
                                        && parts.hasImplication && !parts.isFollowedBy
                                        && !splitImplicationPasssp
                                        && oneThreadPerAttempt(parts.triggerExprp, false);
        const bool needMatch = assertAssertp && assertAssertp->passsp();
        // The pass action runs once per attempt succeeding (IEEE 1800-2023 16.14.1), where the
        // threads tell how many do, and how many of them vacuously
        AstNodeExpr* const vacuousTriggerp
            = parts.hasImplication && splitImplicationPasssp ? parts.triggerExprp : nullptr;
        const bool countAttemptPasses
            = needMatch && !negated && !parts.isFollowedBy
              && (!parts.hasImplication || vacuousTriggerp || trackAntecedentEnd);
        // A cover of an implication runs its pass statement also on its vacuous successes,
        // which its coverage does not count (IEEE 1800-2023 16.14.3): of the antecedent false
        // when an attempt starts, or of its thread ending without a match
        const bool coverVacuous = coverp && !coverp->isCoverSeq() && !coverp->isSeqEvent()
                                  && coverp->passsp() && !negated && parts.hasImplication
                                  && !parts.isFollowedBy;
        const bool coverVacuousStart = coverVacuous && canSplitImplicationPassActions(parts);
        const bool coverAntecedentEnd
            = coverVacuous && !coverVacuousStart && oneThreadPerAttempt(parts.triggerExprp, false);

        // The rejected threads of a negated property's operand are passes of the property. An
        // assertion without 'else' gets the default fail action, see finishDirective, replayed
        // as an explicit one is, unless counting the threads failing would evaluate again what
        // must be evaluated once: a side effect (see SIDEEFFECT), or an s_eventually V3AssertPre
        // lowers
        const bool failActions
            = assertAssertp
              && (assertAssertp->failsp() || !propp->propp()->exists([](AstNodeExpr* np) {
                     return !np->isPure() || VN_IS(np, Eventually);
                 }));
        const bool replayFails = failActions && !negated;
        const bool replayPasses
            = assertAssertp && assertAssertp->passsp() && !parts.hasImplication && negated;
        const bool replayThreads = replayFails || replayPasses;
        // Counting threads counts the failed attempts when each attempt has one thread, and
        // the passing ones of an implication whose consequent has one too.
        // The wait state of an until or a goto repetition holds the threads of several attempts,
        // so they are counted, also after an antecedent starting at most one thread of the
        // attempt, a boolean
        // So does the sequence lowered as an until, also after antecedents of one match each
        const bool repTail = repTailp && oneThreadPerImplication(seqBodyp);
        const bool countsConsequent
            = !parts.hasImplication
              || (!parts.isFollowedBy
                  && (((isUntilConsequent(seqBodyp)
                        || seqBodyp->exists([](const AstSGotoRep*) { return true; }))
                       && isBoolean(parts.triggerExprp))
                      || (repTail && oneThreadPerAttempt(parts.triggerExprp, false))));
        // A cover of a property counts its attempts succeeding (IEEE 1800-2023 16.14.3)
        const bool countCovered = coverp && !isCoverSeq && !negated
                                  && (v3Global.opt.coverageUser() || coverp->passsp());
        // A match and a vacuous success of its operand on one tick both fail a negated property
        const bool replaySuccesses = failActions && negated;
        // A negated consequent fails where its operand matches, once for each attempt, so its
        // failures are counted as the nonvacuous passes of an asserted implication are; of an
        // implication only after an antecedent matching once an attempt, as each of several
        // matches starts a consequent while the attempt fails once (IEEE 1800-2023 16.12.7)
        const bool countAttemptFails
            = replaySuccesses && !parts.isFollowedBy
              && (parts.hasImplication ? oneThreadPerAttempt(parts.triggerExprp, false)
                                             && oneThreadPerConsequent(seqBodyp)
                                       : countsNegatedThreads);
        const bool exactCounts
            = (replayFails && countsConsequent && (repTail || oneThreadPerAttempt(seqBodyp, true)))
              || ((countAttemptPasses || countCovered) && parts.hasImplication
                  && oneThreadPerConsequent(seqBodyp))
              || countAttemptFails || (replayFails && countsWaitingFailures(parts, seqBodyp));
        // An antecedent of several matches, also of an implication in the consequent, starts a
        // wait for each
        const auto severalMatches = [](const AstImplication* implp) {
            return implp->isFollowedBy() || !isBoolean(implp->lhsp());
        };
        if ((parts.hasImplication && (parts.isFollowedBy || !isBoolean(parts.triggerExprp)))
            || parts.seqExprp->exists(severalMatches)) {
            for (V3GraphVertex& vtxr : graph.m_graph.vertices()) {
                static_cast<SvaStateVertex&>(vtxr).m_pendingAttemptThreads = false;
            }
        }
        auto signals = m_loweringp->lower(
            assertp, graph, senTreep, result.finalCondp, disableExprp, replayThreads,
            replayThreads, replaySuccesses, exactCounts,
            exactCounts ? VN_CAST(seqBodyp, AbortOn) : nullptr, countCovered,
            trackAntecedentEnd || coverAntecedentEnd, countAttemptPasses || countAttemptFails,
            countAttemptFails ? nullptr : vacuousTriggerp);
        AstNodeExpr* attemptFailCountp = nullptr;
        if (countAttemptFails && signals.attemptPassCountp) {
            attemptFailCountp = signals.attemptNonvacuousPassCountp;
            AstNodeExpr* passCountp = signals.attemptPassCountp;
            VL_DO_DANGLING(passCountp->deleteTree(), passCountp);
            signals.attemptPassCountp = nullptr;
            signals.attemptNonvacuousPassCountp = nullptr;
        }
        const bool attemptPasses = signals.attemptPassCountp;
        AstNodeExpr* matchExprp = nullptr;
        AstNodeExpr* const finalCondp
            = signals.matchCondNoItemsp ? signals.matchCondNoItemsp : result.finalCondp;
        AstNodeExpr* const outputExprp
            = m_loweringp->assembleResult(assertp, negated, finalCondp, signals,
                                          needMatch && !attemptPasses ? &matchExprp : nullptr);
        if (result.finalCondp && !result.finalCondp->backp()) pushDeletep(result.finalCondp);
        if (signals.matchCondNoItemsp && !signals.matchCondNoItemsp->backp()) {
            pushDeletep(signals.matchCondNoItemsp);
        }
        AstNodeExpr* failCountp = replayFails ? signals.threadFailCountp : signals.successCountp;
        if (attemptFailCountp) {
            if (failCountp) VL_DO_DANGLING(failCountp->deleteTree(), failCountp);
            failCountp = attemptFailCountp;
        }
        AstNodeExpr* const passCountp = replayPasses ? signals.threadFailCountp : nullptr;
        // Exact counts count the failed threads also of an implication counting its passes
        if (signals.threadFailCountp && !replayThreads) {
            AstNodeExpr* unusedp = signals.threadFailCountp;
            VL_DO_DANGLING(unusedp->deleteTree(), unusedp);
        }
        AstNodeExpr* coverVacuousCountp = nullptr;
        if (coverVacuousStart) {
            AstNodeExpr* condp = new AstLogAnd{
                flp,
                m_loweringp->newStartOnp(assertp->controlVarp(), flp, assertp->userType(),
                                         assertp->directive(), /*attempts=*/false),
                newStartVacuousp(flp, parts.triggerExprp, parts.isOverlapped, parts.seqExprp)};
            if (disableExprp) {
                condp = new AstLogAnd{flp, new AstLogNot{flp, disableExprp->cloneTreePure(false)},
                                      condp};
            }
            AstNodeDType* const u32p = m_modp->findBasicDType(VBasicDTypeKwd::UINT32);
            coverVacuousCountp = new AstCond{flp, condp, newTypedConstp(flp, u32p, 1),
                                             newTypedConstp(flp, u32p, 0)};
        } else if (coverAntecedentEnd) {
            coverVacuousCountp = signals.antecedentEndCountp;
            signals.antecedentEndCountp = nullptr;
        }
        // Without the counts, a vacuous success of some attempts
        AstNodeExpr* antecedentEndp = signals.antecedentEndCountp;
        if (antecedentEndp && attemptPasses) {
            VL_DO_DANGLING(antecedentEndp->deleteTree(), antecedentEndp);
        } else if (antecedentEndp) {
            antecedentEndp = new AstNeq{flp, antecedentEndp,
                                        newTypedConstp(flp, antecedentEndp->dtypep(), 0)};
        }
        // A negated property passes only when its operand fails (IEEE 1800-2023 16.12.3), so
        // never if the operand cannot fail, as an implication of an unbounded consequent
        if (negated && needMatch && !parts.isFollowedBy
            && !(replayPasses ? passCountp : matchExprp)) {
            AstNode* const passsp = assertAssertp->passsp()->unlinkFrBackWithNext();
            VL_DO_DANGLING(pushDeletep(passsp), passsp);
            if (antecedentEndp)
                VL_DO_CLEAR(antecedentEndp->deleteTree(), antecedentEndp = nullptr);
        }
        if (attemptPasses) {
            finishDirective(assertp, PropertyParts{}, senTreep, outputExprp, nullptr,
                            signals.matchCountp, failCountp, passCountp, nullptr);
            // After the replays, which clone the fail action without the pass action prefix
            attachAttemptPassActions(assertAssertp, senTreep, signals.attemptPassCountp,
                                     signals.attemptNonvacuousPassCountp);
        } else {
            finishDirective(assertp, parts, senTreep, outputExprp, matchExprp, signals.matchCountp,
                            failCountp, passCountp, antecedentEndp, coverVacuousCountp);
        }
        VL_DO_DANGLING(pushDeletep(senTreep), senTreep);

        UINFO(4, "NFA converted assertion at " << flp << endl);

        if (dumpGraphLevel() >= 6) graph.m_graph.dumpDotFilePrefixed("assert-nfa");
    }

    // Each match item points to itself, which the copies of it the builder makes keep, so
    // SvaNfaLowering::runMatchItemsOnce tells them from the match items of other operands, as of
    // 's or s' (IEEE 1800-2023 16.10)
    static void tagMatchItems(AstNode* propp) {
        propp->foreach([](AstExprStmt* stmtp) {
            if (stmtp->matchItems()) stmtp->user2p(stmtp);
        });
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        VL_RESTORER(m_containerp);
        VL_RESTORER(m_loweringp);
        VL_RESTORER(m_defaultClockingp);
        VL_RESTORER(m_defaultDisablep);
        VL_RESTORER_COPY(m_localValueNames);
        m_modp = nodep;
        m_containerp = nodep;
        m_localValueNames.reset();
        // A class nested in a module is in the scope of the module's default clocking
        if (!VN_IS(nodep, Class)) {
            m_defaultClockingp = V3AssertCommon::moduleDefaultClockingp(nodep);
        }
        m_defaultDisablep = nodep->defaultDisablep();
        SvaNfaLowering lowering{nodep, m_actionNames, m_mayKill, m_killEpochp};
        m_loweringp = &lowering;
        iterateChildren(nodep);
    }
    void visit(AstAlways* nodep) override {
        VL_RESTORER_CLEAR(m_namedBeginps);
        VL_RESTORER(m_procSuspends);
        // The process of a concurrent assertion item is not a procedural context
        if (nodep->keyword() == VAlwaysKwd::ASSERT_COVER) {
            m_procSuspends = false;
            iterateChildren(nodep);
            return;
        }
        m_procSuspends = V3AssertCommon::procSuspends(nodep->stmtsp());
        VL_RESTORER(m_alwaysp);
        VL_RESTORER(m_alwaysClockp);
        VL_RESTORER(m_alwaysBlocks);
        VL_RESTORER(m_alwaysBlocksKnown);
        m_alwaysp = nodep;
        m_alwaysClockp = V3AssertCommon::inferredClock(nodep);
        m_alwaysBlocksKnown = false;
        iterateChildren(nodep);
    }
    void visit(AstClocking* nodep) override {
        if (nodep->isDefault() && !m_defaultClockingp) m_defaultClockingp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {
        VL_RESTORER(m_defaultDisablep);
        VL_RESTORER(m_containerp);
        m_defaultDisablep = nodep->defaultDisablep();
        m_containerp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER_CLEAR(m_namedBeginps);
        VL_RESTORER(m_procSuspends);
        m_procSuspends = V3AssertCommon::procSuspends(nodep->stmtsp());
        iterateChildren(nodep);
    }
    // A fork branch is a process of its own, which also suspends if its own statements may
    void visit(AstForkItem* nodep) override {
        VL_RESTORER(m_procSuspends);
        if (!nodep->disableWrapper()) {
            m_procSuspends = m_procSuspends || V3AssertCommon::procSuspends(nodep->stmtsp());
        }
        iterateChildren(nodep);
    }
    void visit(AstBegin* nodep) override {
        if (!nodep->name().empty()) m_namedBeginps.push_back(nodep);
        iterateChildren(nodep);
        if (!nodep->name().empty()) m_namedBeginps.pop_back();
    }
    void visit(AstDefaultDisable* nodep) override {}
    void visit(AstFell* nodep) override { visitSampledValue(nodep); }
    void visit(AstPast* nodep) override { visitSampledValue(nodep); }
    void visit(AstRose* nodep) override { visitSampledValue(nodep); }
    void visit(AstStable* nodep) override { visitSampledValue(nodep); }
    void visit(AstAssert* nodep) override {
        if (m_actionCopies.count(nodep) || processActionCopies(nodep)) return;
        processAssertion(nodep);
    }
    void visit(AstCover* nodep) override {
        if (m_actionCopies.count(nodep) || processActionCopies(nodep)) return;
        processAssertion(nodep);
    }
    void visit(AstRestrict* nodep) override {
        // Restrict property is ignored by simulators (IEEE 1800-2023 16.12.2).
        // Remove here so temporal SExpr don't leak to V3AssertPre.
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstAssertIntrinsic* nodep) override {}
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    static bool mayKill(const AstAssertCtl* ctlp) {
        if (ctlp->ctlType() != VAssertCtlType::_TO_BE_EVALUATED) {
            return ctlp->ctlType() == VAssertCtlType::KILL;
        }
        // Not yet evaluated, but a constant, e.g. of $asserton, is known
        const AstConst* const constp = VN_CAST(ctlp->controlTypep(), Const);
        return !constp || constp->toUInt() == VAssertCtlType::KILL;
    }
    void visit(AstAssertCtl* nodep) override {
        iterateChildren(nodep);
        if (!mayKill(nodep)) return;
        FileLine* const flp = nodep->fileline();
        AstPackage* const unitp = v3Global.rootp()->dollarUnitPkgp();
        AstVarRef* const writep = new AstVarRef{flp, m_killEpochp, VAccess::WRITE};
        writep->classOrPackagep(unitp);
        AstVarRef* const readp = new AstVarRef{flp, m_killEpochp, VAccess::READ};
        readp->classOrPackagep(unitp);
        nodep->addNextHere(new AstAssignDly{
            flp, writep,
            new AstAdd{flp, readp, new AstConst{flp, AstConst::WidthedValue{}, 32, 1}}});
    }

public:
    explicit AssertNfaVisitor(AstNetlist* nodep)
        : m_actionCtlMayChange{actionControlsMayChange(nodep, false)}
        , m_vacuousCtlMayChange{actionControlsMayChange(nodep, true)} {
        if (nodep->exists([](const AstAssertCtl* ctlp) { return mayKill(ctlp); })) {
            AstVar* const epochp = new AstVar{nodep->fileline(), VVarType::MODULETEMP,
                                              "__VassertKillEpoch", nodep->findUInt32DType()};
            epochp->isInternal(true);
            epochp->lifetime(VLifetime::STATIC_EXPLICIT);
            nodep->dollarUnitPkgp()->addStmtsp(epochp);
            m_killEpochp = epochp;
            m_mayKill = true;
        }
        s_attemptLocalsp = &m_attemptLocals;
        iterate(nodep);
        // Every local variable read per attempt is lowered per attempt or reported above
        if (!m_attemptLocals.empty()) {
            nodep->foreach([&](const AstVarRef* refp) {
                UASSERT_OBJ(!m_attemptLocals.count(refp->varp()), refp,
                            "Local variable read per attempt left unlowered");
            });
        }
    }
    ~AssertNfaVisitor() override {
        s_attemptLocalsp = nullptr;
        V3Stats::addStatSum("Assertions, local variable state summaries over limit",
                            m_ftaskInfo.statStateVarsUnknown);
        V3Stats::addStatSum("Assertions, NFA 'and' operand repetitions shortened",
                            m_statShortenedReps);
    }
};

//######################################################################
// Top entry point

void V3AssertNfa::assertNfaAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":" << endl);
    { AssertNfaFirstMatchVisitor{nodep}; }
    { AssertNfaVisitor{nodep}; }
    V3Global::dumpCheckGlobalTree("assertnfa", 0, dumpTreeEitherLevel() >= 3);
}
