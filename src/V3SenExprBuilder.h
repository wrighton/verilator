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
        // Aliases of destructive post updates (for example event clearFired) that may need
        // to run once before entering a fresh dynamic wait loop.
        std::vector<AstNodeStmt*> m_destructivePostUpdates;
        std::vector<AstVar*> m_vars;  // Created temporary variables
    };

private:
    class GuardVisitor;

    // STATE
    AstScope* const m_scopep;  // The scope

    Results m_results;  // The builder result

    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_prev;  // The 'previous value' signals
    // The arguments of a function and the variables it writes (see funcVars)
    struct FuncVars final {
        std::unordered_set<const AstVar*> m_args;
        std::unordered_set<const AstVar*> m_written;
    };
    std::unordered_map<const AstCFunc*, FuncVars> m_funcVars;
    const AstCFunc* m_waitFuncp = nullptr;  // The function holding the wait being built, if any
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_curr;  // The 'current value' signals
    std::unordered_set<VNRef<AstNode>> m_hasPreUpdate;  // Whether the given sen expression already
                                                        // has an update statement in m_preUpdates
    std::unordered_set<VNRef<AstNode>> m_hasPostUpdate;  // Likewise for m_postUpdates
    // The copies of events a dynamic wait reads, taken when it starts
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_captured;
    bool m_captureEvents = false;  // Whether waits read the events they started on, see setter

    V3UniqueNames m_prevNames;  // For generating unique temporary names

    // The drivers of kept ports (see V3Inst) and of variables computed from them, which a
    // 'previous value' starts from
    const std::unordered_map<const AstVarScope*, AstNodeExpr*>* const m_keptPortDriversp;
    size_t m_keptPortInits = 0;  // Number of 'previous value' initializers using them
    size_t m_inPlaceEvents = 0;  // Number of events not simple read in place (see getEvent)
    size_t m_funcScans = 0;  // Number of functions scanned by funcVars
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
    // Whether the node accesses a member or calls a method through a nullable reference
    static bool hasNullableBase(const AstNode* nodep) VL_MT_DISABLED;
    // Run the statement only as far as its nullable references are not null
    AstNodeStmt* guardStmt(AstNodeStmt* stmtp) VL_MT_DISABLED;

    AstVarScope* createTemp(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstNodeExpr* getCurr(AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether 'exprp' compares simple operands, as V3Unknown's check of an index against the
    // bound of an array
    static bool isSimpleCompare(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // The arguments of the function, and the variables it writes directly, scanned once
    const FuncVars& funcVars(const AstCFunc* funcp) VL_MT_DISABLED;
    // Whether the expression keeps its value while the wait lasts, as it only reads constants
    // and input arguments of the function holding the wait that the function never writes
    // directly
    static bool isUnchanging(const AstNodeExpr* exprp, const FuncVars& vars) VL_MT_DISABLED;
    // Whether the event is a member, as a clocking block event, of an element of a fixed array of
    // virtual interface or class handles, which V3Unknown reads as '(bound >= i) ? a[i] : null'
    // to keep the index in range, the only thing making it not simple, selected by an index that
    // keeps its value while the wait lasts from an array the function holding the wait never
    // writes directly. Such an event is read as a simple one would be. Were the index to change
    // while waiting, the event it selects next could have fired before.
    bool isInRangeMember(const AstNodeExpr* senp) VL_MT_DISABLED;
    // The event an event control waits on, as an expression reading the event itself, not a copy
    // of it: clearing its fired state must clear the event's, and a copy of an event, unless the
    // design assigns events, so they share their state, has its own (see VlEvent). This holds for
    // simple expressions, and for a member of an element of a fixed array of handles selected by
    // a simple index kept in range (see isInRangeMember). Other events are still read through a
    // copy.
    AstNodeExpr* getEvent(AstNodeExpr* senp) VL_MT_DISABLED;
    AstVarScope* getPrev(AstNodeExpr* exprp) VL_MT_DISABLED;
    AstVarScope* getCaptured(AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether an expression names one event object throughout a wait: a variable, or a member of
    // a fork's dynamic scope
    static bool isFixedEvent(const AstNodeExpr* exprp) VL_MT_DISABLED;
    std::pair<AstNodeExpr*, bool> createTerm(const AstSenItem* senItemp) VL_MT_DISABLED;

public:
    // Returns whether a value differs from its previous value. A real compares by its bits, as
    // -0.0 == 0.0 though they differ, and so that an unchanged NaN is no change.
    static AstNodeExpr* newChangedp(FileLine* flp, AstNodeExpr* currp, AstNodeExpr* prevp) {
        if (!currp->dtypep()->skipRefp()->isDouble()) return AstNeq::newTyped(flp, currp, prevp);
        return new AstNeq{flp, new AstRealToBits{flp, currp}, new AstRealToBits{flp, prevp}};
    }

    // Returns the expression computing the trigger, and a bool indicating that
    // this trigger should be fired on the first evaluation (at initialization)
    std::pair<AstNodeExpr*, bool> build(const AstSenItem* senItemp) VL_MT_DISABLED;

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
    // outside the trigger update statements.
    AstNodeExpr* guardExpr(AstNodeExpr* exprp) VL_MT_DISABLED;

    Results getResultsAndClearUpdates() VL_MT_DISABLED;
    Results getAndClearResults() VL_MT_DISABLED;

    size_t keptPortInits() const { return m_keptPortInits; }
    size_t inPlaceEvents() const { return m_inPlaceEvents; }
    size_t funcScans() const { return m_funcScans; }
    // Set the function holding the waits built next, so their events may be read in place
    void waitFunc(const AstCFunc* funcp) { m_waitFuncp = funcp; }
    // Set that the expressions built are for waits that start, as of dynamic triggers, which
    // wait on the events their expressions hold when they start
    void captureEvents(bool flag) { m_captureEvents = flag; }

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
