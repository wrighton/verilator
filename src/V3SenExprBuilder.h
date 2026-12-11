// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Builder for sensitivity checking expressions.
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

#ifndef VERILATOR_V3SENEXPRBUILDER_H_
#define VERILATOR_V3SENEXPRBUILDER_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"
#include "V3Const.h"
#include "V3UniqueNames.h"

//######################################################################
// SenExprBuilder constructs the expressions used to compute if an
// AstSenTree have triggered

class SenExprBuilder final {
public:
    // TYPES
    struct Results final {
        std::vector<AstNodeStmt*> m_inits;  // Initialization statements for previous values
        std::vector<AstNodeStmt*> m_preUpdates;  // Pre update assignments
        std::vector<AstNodeStmt*> m_postUpdates;  // Post update assignments
        std::vector<AstVar*> m_vars;  // Created temporary variables
        // The wait sequence a dynamic wait on events has consumed, see VlEvent::firedSince
        AstVarScope* m_consumedSeqp = nullptr;
    };

private:
    class GuardVisitor;
    class NullGuardVisitor;
    class NullSafeVisitor;

    // STATE
    AstScope* const m_scopep;  // The scope

    Results m_results;  // The builder result

    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_prev;  // The 'previous value' signals
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_curr;  // The 'current value' signals
    // Whether the last capture of a sen expression with statements read through null
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_nullHit;
    std::unordered_set<VNRef<AstNode>> m_hasPreUpdate;  // Whether the given sen expression already
                                                        // has an update statement in m_preUpdates
    std::unordered_set<VNRef<AstNode>> m_hasPostUpdate;  // Likewise for m_postUpdates
    // The copies of events a dynamic wait reads, taken when it starts
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_captured;
    bool m_captureEvents = false;  // Whether waits read the events they started on, see setter
    // The wait sequence each static event trigger consumed, see newConsumeStmtp
    std::unordered_map<VNRef<const AstSenItem>, AstVarScope*> m_consumedSeqs;
    // The wait sequence after which fires set the static event triggers built, see setter
    AstVarScope* m_eventSeqAfterp = nullptr;
    // The wait sequence of the last fire with the condition true of each static 'iff' event
    // trigger that every fire latches the condition of, see setIffLatched
    std::unordered_map<VNRef<const AstSenItem>, AstVarScope*> m_iffLatchedSeqs;
    bool m_samplesIff = false;  // Whether a static event trigger samples its condition, see setter
    // Event variables whose static triggers are one term without a condition, see setter
    std::unordered_set<const AstVarScope*> m_plainEvents;

    V3UniqueNames m_prevNames;  // For generating unique temporary names

    // The drivers of kept ports (see V3Inst) and of variables computed from them, which a
    // 'previous value' starts from
    const std::unordered_map<const AstVarScope*, AstNodeExpr*>* const m_keptPortDriversp;
    size_t m_keptPortInits = 0;  // Number of 'previous value' initializers using them
    size_t m_inPlaceEvents = 0;  // Number of events not simple read in place (see getEvent)
    // Largest initializer read through to the connections, against reconverging paths
    static constexpr int MAX_CONNECTION_NODES = 1000;

    // A kept port is a copy of its connection, and so are the variables computed from it only
    // once the logic is first evaluated. A 'previous value' is initialized before that, so read
    // through to the connections, as the instance would without the copy. Returns the given
    // expression when this does not end in a small expression reading a variable.
    AstNodeExpr* keptPortConnection(AstNodeExpr* exprp) VL_MT_DISABLED;

public:
    // Whether changes of a value of the given type can be detected
    static bool isSupportedDType(AstNodeDType* dtypep) VL_MT_DISABLED;

private:
    // METHODS
    static bool isSimpleExpr(const AstNode* exprp) VL_MT_DISABLED;
    // Whether a reference may be null: a class reference or a virtual interface
    static bool isNullableRef(const AstNodeExpr* refp) VL_MT_DISABLED;
    // Whether an expression contains statements, as an inlined call
    static bool hasStmts(const AstNode* exprp) VL_MT_DISABLED;
    // Whether the node accesses a member or calls a method through a nullable reference
    static bool hasNullableBase(const AstNode* nodep) VL_MT_DISABLED;
    // Run the statement only as far as its nullable references are not null
    AstNodeStmt* guardStmt(AstNodeStmt* stmtp) VL_MT_DISABLED;

    // Statements assigning 'exprp', which has statements, to 'valuep', setting 'nullHitp' if it
    // reads through a null reference, see NullSafeVisitor. Consumes 'exprp'.
    AstNodeStmt* newNullSafeCapturep(AstNodeExpr* exprp, AstVarScope* nullHitp,
                                     AstVarScope* valuep) VL_MT_DISABLED;
    // Statements assigning the value of 'exprp', which has statements, to 'dstp' unless it
    // reads through a null reference, setting 'nullHitp' if it does
    void addNullSafeCapture(std::vector<AstNodeStmt*>& stmtps, AstNodeExpr* exprp,
                            AstVarScope* nullHitp, AstVarScope* dstp) VL_MT_DISABLED;

    AstVarScope* createTemp(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstVarScope* createTemp(const string& name, AstNodeDType* dtypep) VL_MT_DISABLED;
    AstVarScope* getCreateNullHit(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstVarScope* getConsumedSeq(const AstSenItem* senItemp) VL_MT_DISABLED;
    AstVarScope* getIffLatchedSeq(const AstSenItem* senItemp) VL_MT_DISABLED;
    bool isIffLatched(const AstSenItem* senItemp) const VL_MT_DISABLED;
    static AstNodeExpr* newNotFinishp(FileLine* flp) VL_MT_DISABLED;
    // Returns a statement clearing the 'fired' state of 'clearFromp', the event of 'senItemp'
    AstNodeStmt* newClearFiredStmtp(const AstSenItem* senItemp,
                                    AstNodeExpr* clearFromp) VL_MT_DISABLED;
    AstNodeExpr* getCurr(AstNodeExpr* exprp) VL_MT_DISABLED;
    // The event an event control waits on, as an expression reading the event itself, not a copy
    // of it: a static trigger clearing its fired state must clear the event's, and a copy of an
    // event, unless the design assigns events, so they share their state, has its own (see
    // VlEvent). So an event is read in place, also when selected by more than variables and
    // selects, as through the '?:' keeping an index in range. A copy is read where the design
    // assigns events, as it then shares the state and reads the expression once, and where
    // reading the event has effects or runs statements, as a call of a function. Were the index
    // of a static trigger to change while waiting, as for a simple one, the event it selects next
    // could have fired before.
    AstNodeExpr* getEvent(AstNodeExpr* senp) VL_MT_DISABLED;
    AstVarScope* getPrev(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstVarScope* getCaptured(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstVarScope* getCapturedElement(AstNodeExpr* exprp) VL_MT_DISABLED;
    // Collect the indices of the element 'exprp' (see isFixedElement), and the conditions
    // guarding them, which select the event read at an index out of range otherwise
    static void collectSelectors(AstNodeExpr* exprp,
                                 std::vector<AstNodeExpr*>& selectorps) VL_MT_DISABLED;
    // Whether an expression names one event object throughout a wait: a variable, or a member of
    // a fork's dynamic scope
    static bool isFixedEvent(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // The event 'exprp', modified or replaced, with each element of an associative or wildcard
    // array it is selected from through such arrays and arrays of fixed size accessed without
    // creating it: a missing element's state is that of the array's default value
    static AstNodeExpr* stateAccessp(AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether an expression computes its value from variables by operators without effects, so
    // changes only with the variables
    static bool isComputedFromVars(AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether an expression may be the event V3Unknown reads at an index out of range: a module
    // temporary, as that event, a clocking block event or a sequence event is, or an element of
    // an array of it
    static bool isNeverFiredEvent(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether an expression is an element of a fixed array of fixed events, at indices computed
    // from variables by operators, also guarded by a check of the indices against the bounds
    static bool isFixedElement(const AstNodeExpr* exprp) VL_MT_DISABLED;
    std::pair<AstNodeExpr*, bool> createTerm(const AstSenItem* senItemp) VL_MT_DISABLED;

public:
    // Returns whether a value differs from its previous value. A real compares by its bits, as
    // -0.0 == 0.0 though they differ, and so that an unchanged NaN is no change.
    static AstNodeExpr* newChangedp(FileLine* flp, AstNodeExpr* currp, AstNodeExpr* prevp) {
        if (!currp->dtypep()->skipRefp()->isDouble()) return AstNeq::newTyped(flp, currp, prevp);
        return new AstNeq{flp, new AstRealToBits{flp, currp}, new AstRealToBits{flp, prevp}};
    }

    // Returns the condition under which evaluating 'exprp' reads through no null class or
    // virtual interface reference, or nullptr if it reads through none
    static AstNodeExpr* newNullGuard(AstNodeExpr* exprp) VL_MT_DISABLED;

    // Returns the expression computing the trigger, and a bool indicating that
    // this trigger should be fired on the first evaluation (at initialization)
    std::pair<AstNodeExpr*, bool> build(const AstSenItem* senItemp) VL_MT_DISABLED;

    // Returns the 'iff' condition of an event, false while it would read through a null
    // reference
    AstNodeExpr* newIffCondp(const AstSenItem* senItemp) VL_MT_DISABLED;

    // Returns the trigger value at initialization with --x-initial-edge, or nullptr if none
    AstNodeExpr* buildXInitialEdge(const AstSenItem* senItemp) {
        // Emulate a transition from X to the value the expression has at the first trigger
        // evaluation: a posedge if it is 1, a negedge if it is 0 (IEEE 1800-2023 9.4.2),
        // qualified by 'iff' (9.4.2.3). Named events and level triggers have no X state.
        FileLine* const flp = senItemp->fileline();
        AstNodeExpr* const senp = senItemp->sensp();
        // An unevaluable value is no edge, not the value from a previous evaluation
        const auto lsbp = [&]() {
            return new AstSel{flp, hasNullableBase(senp) ? senp->cloneTree(false) : getCurr(senp),
                              0, 1};
        };
        AstNodeExpr* termp = nullptr;
        switch (senItemp->edgeType()) {
        case VEdgeType::ET_CHANGED:
        case VEdgeType::ET_BOTHEDGE: termp = new AstConst{flp, AstConst::BitTrue{}}; break;
        case VEdgeType::ET_POSEDGE: termp = guardExpr(lsbp()); break;
        case VEdgeType::ET_NEGEDGE: termp = guardExpr(new AstNot{flp, lsbp()}); break;
        default: return nullptr;
        }
        if (AstNodeExpr* const condp = senItemp->condp()) {
            termp = new AstAnd{flp, guardExpr(condp->cloneTreePure(false)), termp};
        }
        return termp;
    }

    // Like above, but for a whole SenTree
    std::pair<AstNodeExpr*, bool> build(const AstSenTree* senTreep) VL_MT_DISABLED;

    // Guard an expression against nullable bases, for consumers that evaluate it
    // outside the trigger update statements. With statements, it is false if it reads through
    // a null reference, see addNullSafeCapture.
    AstNodeExpr* guardExpr(AstNodeExpr* exprp) VL_MT_DISABLED;

    Results getResultsAndClearUpdates() VL_MT_DISABLED;
    Results getAndClearResults() VL_MT_DISABLED;

    size_t keptPortInits() const { return m_keptPortInits; }
    size_t inPlaceEvents() const { return m_inPlaceEvents; }
    // Set that the expressions built are for waits that start, as of dynamic triggers, which
    // wait on the events their expressions hold when they start, for fires after they start
    void captureEvents(bool flag) { m_captureEvents = flag; }
    // Set the variable holding the wait sequence after which fires set the static event triggers
    // built: that the previous computation of the triggers took, for a computation, or the last,
    // for a wait starting (see VlEvent::firedSince)
    void eventSeqAfterp(AstVarScope* vscp) { m_eventSeqAfterp = vscp; }
    // Returns a statement making the static event trigger 'senItemp' consume the fires so far, for
    // a wait starting on it
    AstNodeStmt* newConsumeStmtp(const AstSenItem* senItemp) VL_MT_DISABLED;
    // Returns a statement clearing the 'fired' state of the event of the static event trigger
    // 'senItemp', for a wait starting on it, or nullptr if no trigger reads that state (see
    // setSamplesIff)
    AstNodeStmt* newClearStmtp(const AstSenItem* senItemp) VL_MT_DISABLED;
    // Returns the statement that, right after a fire of the event of the static 'iff' event
    // trigger 'senItemp', latches whether its condition qualifies the occurrence (IEEE 1800-2023
    // 9.4.2.3), see setIffLatched
    AstNodeStmt* newIffLatchStmtsp(const AstSenItem* senItemp) VL_MT_DISABLED;
    // Set that every fire of the event of the static 'iff' event trigger 'senItemp' latches its
    // condition, so the trigger reads only the latched occurrences. Call before building the
    // trigger or the latches.
    void setIffLatched(const AstSenItem* senItemp) VL_MT_DISABLED;
    // Set that a static event trigger samples its 'iff' condition with the trigger, on the
    // 'fired' state of its event
    void setSamplesIff() { m_samplesIff = true; }
    // Set that the triggers without a condition naming the event variable 'vscp' read the
    // 'fired' state of the event, cleared once evaluated, rather than the fires after their last
    // evaluation. The variable is waited on only directly, so these all see the same
    // occurrences, and a statically scheduled wait starting on it, with a condition or not,
    // evaluates them first.
    void setPlainEvent(const AstVarScope* vscp) { m_plainEvents.insert(vscp); }
    // Whether 'senItemp' is a static trigger on an event set by setPlainEvent
    bool isPlainEventTrigger(const AstSenItem* senItemp) const VL_MT_DISABLED;

    // CONSTRUCTOR
    // The prefix must differ between builders that add temporaries to the same module
    SenExprBuilder(AstScope* scopep, const std::string& prevNamePrefix,
                   const std::unordered_map<const AstVarScope*, AstNodeExpr*>* keptPortDriversp
                   = nullptr)
        : m_scopep{scopep}
        , m_prevNames{prevNamePrefix}
        , m_keptPortDriversp{keptPortDriversp} {}
};

#endif  // Guard
