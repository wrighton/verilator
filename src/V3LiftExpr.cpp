// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Lift expressions out of statements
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
//
// V3LiftExpr's Transformations:
//
// Lift impure sub-expressions and function calls out of expressions,
// turning them into additional statements. This has several benefits
// that enable further downstream optimizations:
// - Impure expressions always appear on the RHS of a simple assignment,
//   reducing the size of impure expressions. This also eliminates
//   later needs for cloning impure expressions, preserving side effects
// - Lifted function calls can be inlined without the use of AstExprStmt,
//   which is poorly handled by optimizations, especially Dfg
// - Reduces complexity of downstream lowering passes as they need to deal
//   with fewer special cases.
//
// The generic transformation applies for all AstNodeStmt. Using AstAssign
// as an example:
//    x[impure_x] = impure_y + func(impure_z);
// is transformed into:
//    __VleImpure_0 = impure_y;
//    __VleImpure_1 = impure_z;
//    __VleCall_0 = func(__VleImpure_1);
//    __VleImpure_2 = impure_x;
//    x[__VleImpure_2] = __VleImpure_0 + __VleCall_0;
// All parts of the assignment is now pure, and the function call can be
// inlined by V3Task without the use of AstExprStmt.
//
// Care must be taken for the 4 short-circuiting operators: && || -> ?:
// For example AstLogAnd:
//    z = x && func(y)
// is transformed into:
//    __VleLogAnd_0 = x;
//    if (__VleLogAnd_0) {
//      __VleCall_0 = func(y);
//      __VleLogAnd_0 = __VleCall_0;
//    }
//    z = __VleLogAnd_1;
// Similar patterns are used for AstLogOr, AstLogIf and AstCond to preserve
// the short-circuiting semantics and side effects.
//
// Care must be taken for impure LValues as well. While, all LValue expressions
// permitted by IEEE-1800 are themselves pure (except possibly for the non-lvalue
// sub-expressions like array indices, which are not a problem), we support a
// non-standard but common extension where a function call returning a class
// handle, under a member select can be an LValue, e.g.:
//    'getInstance().member = foo;'
// Fortunately we can discover these via MemberRef, and we can transform them
// to the IEEE-1800 compliant form:
//    __VleLvalCall_0 = getInstance();
//    __VleLvalCall_0.member = foo;
// Selects that can insert an element when written (AssocSel, QueueSel and
// WildcardSel) are also impure LValues. For this reason only we still need to
// special case their handling via AstNodeExpr::isLValue().
//
// $fscanf/$sscanf: the call is always lifted into a statement of its own,
// and non-addressable destinations (part-selects, members, array elements)
// are written through a temporary that is written back after the call, if
// the call matched it.
// Calls in contexts that cannot be lifted are rejected.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "verilatedos.h"

#include "V3LiftExpr.h"

#include "V3Ast.h"
#include "V3Error.h"
#include "V3FileLine.h"
#include "V3Inst.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

class LiftExprVisitor final : public VNVisitor {
    // NODE STATE
    // AstNodeStmt::user1()  -> bool. Statement already processed
    // AstVar::user1()       -> bool. Variable is a lifted temporary
    // AstNodeExpr::user1p() -> AstVar*. Existing temporary variable usable for this expression
    const VNUser1InUse m_user1InUse;

    // STATE
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    bool m_lift = false;  // Lift encountered expressions
    bool m_forceRhs = false;  // Keep random draws in the force's RHS evaluation
    bool m_forceConsBelow = false;  // An aggregate with side effects is below, left in the force
    AstNodeStmt* m_newStmtps = nullptr;  // Statements lifted out of current node
    // Expressions in some special locations need not, or should not be lifted
    AstNodeExpr* m_doNotLiftp = nullptr;
    size_t m_nTmps = 0;  // Sequence numbers for temporary variables
    // Statistics
    VDouble0 m_statLiftedExprs;
    VDouble0 m_statLiftedCalls;  // Statistic, calls lifted
    VDouble0 m_statLiftedLvalCalls;  // Statistic, lvalue calls lifted
    VDouble0 m_statLiftedConds;  // Statistic, conditionals lifted
    VDouble0 m_statLiftedLogAnds;  // Statistic, logical ANDs lifted
    VDouble0 m_statLiftedLogOrs;  // Statistic, logical ORs lifted
    VDouble0 m_statLiftedLogIfs;  // Statistic, logical implications lifted
    VDouble0 m_statLiftedExprStmts;  // Statistic, expression statements lifted
    VDouble0 m_statLiftedCaseConds;  // Statistic, case conditions lifted
    VDouble0 m_statScanfDests;  // Statistic, $fscanf/$sscanf destinations rewritten
    VDouble0 m_statStringDests;  // Statistic, destinations of $sformat and such rewritten
    VDouble0 m_statUnknownDests;  // Statistic, parts of destinations of a kind not known
    VDouble0 m_statTemporariesCreated;  // Statistic, temporaries created
    VDouble0 m_statTemporariesReused;  // Statistic, temporaries reused

    // METHODS
    AstVar* newVar(const char* baseName, const AstNodeExpr* exprp,
                   const std::string& suffix = "") {
        // Reuse existing temporary if available
        if (exprp->user1p()) {
            ++m_statTemporariesReused;
            return VN_AS(exprp->user1p(), Var);
        }

        // Need a separate name in functions vs modules, as module inlining
        // can otherwise cause spurious VARHIDDEN warnings
        std::string name = m_ftaskp ? "__Vlef" : "__Vlem";
        name += baseName;
        name += "_" + std::to_string(m_nTmps++);
        if (!suffix.empty()) name += "__" + suffix;

        // Create variable
        ++m_statTemporariesCreated;
        AstVar* const varp = new AstVar{exprp->fileline(), VVarType::MODULETEMP, name,
                                        exprp->dtypep()->skipRefp()};
        varp->isInternal(true);
        varp->noReset(true);
        varp->user1(1);  // Mark as lifted temporary so it can be reused

        if (m_ftaskp) {
            varp->funcLocal(true);
            m_ftaskp->prependDeclsp(varp);
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        } else {
            m_modp->prependStmtsp(varp);
            // 'automatic' on a variable inside a class actually means 'member'
            varp->lifetime(VN_IS(m_modp, Class) ? VLifetime::STATIC_EXPLICIT
                                                : VLifetime::AUTOMATIC_EXPLICIT);
        }
        return varp;
    }

    // If the expression is a reference to an existing temporary, return it, otherwise nullptr
    AstVar* getExistingVar(AstNodeExpr* nodep) {
        if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            if (refp->varp()->user1()) return refp->varp();
        }
        return nullptr;
    }

    // Unlink and assign given expression to temporary, unless the expression
    // is a reference to the same temporary
    AstAssign* assignIfDifferent(FileLine* flp, AstVar* varp, AstNodeExpr* nodep) {
        if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            if (refp->varp() == varp) return nullptr;
        }
        return new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, nodep->unlinkFrBack()};
    }

    void addStmtps(AstNodeStmt* stmtp) {
        if (!stmtp) return;
        // No need to process again, so mark
        for (AstNode* const nodep : VNList<AstNode>{stmtp}) nodep->user1(1);
        m_newStmtps = AstNode::addNext(m_newStmtps, stmtp);
    }

    // Lift expressions from destination 'nodep', and all positions with side effects in it, so
    // those of each part are evaluated before those of the next
    void iterateDest(AstNodeExpr* nodep) {
        if (AstConcat* const concatp = VN_CAST(nodep, Concat)) {
            iterateDest(concatp->lhsp());
            iterateDest(concatp->rhsp());
            return;
        }
        iterate(nodep);
        addStmtps(liftPositions(nodep));
    }

    // Lift expressions from expression, return lifted statements. If 'isDest', see iterateDest.
    AstNodeStmt* lift(AstNodeExpr* nodep, bool isDest = false) {
        if (!nodep) return nullptr;
        VL_RESTORER(m_lift);
        VL_RESTORER(m_newStmtps);
        m_lift = true;
        m_newStmtps = nullptr;
        if (isDest) {
            iterateDest(nodep);
        } else {
            iterate(nodep);
        }
        return m_newStmtps;
    }

    // Lift expressions from children of given statement, return lifted statements
    AstNodeStmt* liftChildren(AstNodeStmt* nodep) {
        VL_RESTORER(m_lift);
        VL_RESTORER(m_newStmtps);
        m_lift = true;
        m_newStmtps = nullptr;
        iterateChildren(nodep);
        return m_newStmtps;
    }

    // Extract expression into a temporary variable
    void liftToTemporary(AstNodeExpr* nodep) {
        ++m_statLiftedExprs;
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = newVar("Expr", nodep);
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, nodep});
    }

    // Lift each position with side effects of the selects 'nodep' is made of, the first one first
    void liftSelectPositions(AstNodeExpr* nodep) {
        AstNodeExpr* posp = nullptr;
        if (AstSel* const selp = VN_CAST(nodep, Sel)) {
            liftSelectPositions(selp->fromp());
            posp = selp->lsbp();
        } else if (AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            liftSelectPositions(selp->fromp());
            posp = selp->bitp();
        } else if (AstMemberRef* const selp = VN_CAST(nodep, MemberRef)) {
            liftSelectPositions(selp->fromp());
        } else if (AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
            liftSelectPositions(selp->fromp());
        }
        if (posp && !posp->isPure()) liftToTemporary(posp);
    }

    // Lift from the operands of expression 'nodep'. The position of an element of a fixed-size
    // array or of bits is only read, so lift it even if it is a method call, such as
    // 'q.pop_front()', which is otherwise left in place. As the positions of the selects of an
    // element are evaluated in order, lift those before it that were left in place first.
    //
    // Returns whether 'nodep' had side effects then. If it is only read it is to be lifted, so
    // what is evaluated next does not change its value.
    bool iterateOperands(AstNodeExpr* nodep) {
        AstNodeExpr* fromp = nullptr;
        AstNodeExpr* posp = nullptr;
        if (AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
            fromp = selp->fromp();
            posp = selp->bitp();
        } else if (AstSel* const selp = VN_CAST(nodep, Sel)) {
            fromp = selp->fromp();
            posp = selp->lsbp();
        } else {
            iterateChildren(nodep);
            return !nodep->isPure();
        }
        iterate(fromp);
        AstNodeStmt* const posStmtps = lift(posp);
        const bool impure = !nodep->isPure();
        if (posStmtps) {
            liftSelectPositions(VN_AS(nodep->op1p(), NodeExpr));
            addStmtps(posStmtps);
        }
        if (nodep->isLValue()) liftSelectPositions(nodep);
        return impure;
    }

    template <class T>
    void visitScanf(T* nodep) {
        if (!m_lift) {
            nodep->v3error("Unsupported: $fscanf/$sscanf in this context");
            return;
        }
        iterateNull(nodep->op2p());
        if (AstNode* const inputp = nodep->op2p()) {
            if (!inputp->isPure()) liftToTemporary(VN_AS(inputp, NodeExpr));
        }
        iterateNull(nodep->formatp());
        if (AstNodeExpr* const formatp = nodep->formatp()) {
            if (!formatp->isPure()) liftToTemporary(formatp);
        }
        // Positions with side effects in the destinations are evaluated before the call, so from
        // left to right, and also if nothing is written
        for (AstNodeExpr* const destp : nodep->exprspList()) iterateDest(destp);
        // Lift the call into a statement of its own, ignoring any
        // doNotLift, so the write-backs below can follow it
        ++m_statLiftedExprs;
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = newVar("Expr", nodep);
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, nodep});
        // Redirect the non-addressable destinations to temporary variables
        // and write those back to the destinations, if the call matched them
        uint32_t numBefore = 0;  // Number of destinations before this one
        for (AstNodeExpr* const destp : nodep->exprspList()) {
            if (!VN_IS(destp, VarRef)) {
                AstVar* const tmp = newVar("Scanf", destp);
                destp->replaceWith(new AstVarRef{flp, tmp, VAccess::WRITE});
                AstAssign* const assignp
                    = new AstAssign{flp, destp, new AstVarRef{flp, tmp, VAccess::READ}};
                ++m_statScanfDests;
                ++numBefore;
                AstIf* const ifp = new AstIf{
                    flp,
                    new AstGtS{flp, new AstVarRef{flp, varp, VAccess::READ},
                               new AstConst{flp, AstConst::WidthedValue{}, 32, numBefore - 1}},
                    assignp};
                ifp->isBoundsCheck(true);  // To avoid LATCH warning
                addStmtps(ifp);
            } else {
                ++numBefore;
            }
        }
    }

    // Whether a function of the runtime library can write 'destp' by its address. Not a part of a
    // packed variable, nor several parts, and not a wide element of a queue or such, which would
    // be a copy: those need an assignment.
    static bool isAddressable(const AstNodeExpr* destp) {
        if (!destp->dtypep()->skipRefp()->isIntegralOrPacked()) return true;
        while (const AstArraySel* const selp = VN_CAST(destp, ArraySel)) destp = selp->fromp();
        return VN_IS(destp, NodeVarRef) || VN_IS(destp, MemberRef);
    }
    // Whether 'destp' has storage of its own in C++, also if not isAddressable(): a member of an
    // unpacked struct, or an element of a queue or such, unless that is wide
    static bool hasOwnStorage(const AstNodeExpr* destp) {
        if (VN_IS(destp, NodeVarRef) || VN_IS(destp, MemberRef)) return true;
        if (const AstArraySel* const selp = VN_CAST(destp, ArraySel)) {
            return hasOwnStorage(selp->fromp());
        }
        if (const AstStructSel* const selp = VN_CAST(destp, StructSel)) {
            const AstNodeUOrStructDType* const dtypep
                = VN_CAST(selp->fromp()->dtypep()->skipRefp(), NodeUOrStructDType);
            return dtypep && !dtypep->packed() && hasOwnStorage(selp->fromp());
        }
        if (VN_IS(destp, QueueSel) || VN_IS(destp, DynArraySel) || VN_IS(destp, AssocSel)
            || VN_IS(destp, WildcardSel)) {
            return !destp->isWide() && hasOwnStorage(VN_AS(destp, NodeSel)->fromp());
        }
        return false;
    }
    // Call 'f' for each position with a side effect in destination 'destp', from left to right
    void foreachImpurePosition(AstNodeExpr* destp, const std::function<void(AstNodeExpr*)>& f) {
        if (AstCMethodHard* const callp = VN_CAST(destp, CMethodHard)) {
            // A slice of a queue
            foreachImpurePosition(callp->fromp(), f);
            for (AstNodeExpr *argp = callp->pinsp(), *nextp; argp; argp = nextp) {
                nextp = VN_AS(argp->nextp(), NodeExpr);
                if (!argp->isPure()) f(argp);
            }
            return;
        }
        AstNodeExpr* fromp = nullptr;
        AstNodeExpr* positionp = nullptr;
        if (AstNodeSel* const selp = VN_CAST(destp, NodeSel)) {
            fromp = selp->fromp();
            positionp = selp->bitp();
        } else if (AstSel* const selp = VN_CAST(destp, Sel)) {
            fromp = selp->fromp();
            positionp = selp->lsbp();
        } else if (AstSliceSel* const selp = VN_CAST(destp, SliceSel)) {
            fromp = selp->fromp();
            positionp = selp->lsbp();
        } else if (AstGetcRefN* const refp = VN_CAST(destp, GetcRefN)) {
            fromp = refp->lhsp();
            positionp = refp->rhsp();
        } else if (AstStructSel* const selp = VN_CAST(destp, StructSel)) {
            fromp = selp->fromp();
        } else if (AstMemberRef* const refp = VN_CAST(destp, MemberRef)) {
            fromp = refp->fromp();
        } else if (AstConcat* const concatp = VN_CAST(destp, Concat)) {
            foreachImpurePosition(concatp->lhsp(), f);
            fromp = concatp->rhsp();
        } else if (!VN_IS(destp, NodeVarRef)) {
            ++m_statUnknownDests;
        }
        if (fromp) foreachImpurePosition(fromp, f);
        if (positionp && !positionp->isPure()) f(positionp);
    }
    // Whether 'destp' is a wide element of a queue or such, with several side effects in its
    // positions, one of them maybe in that of a fixed-size array. V3Unknown decides on their
    // order, by whether that needs a bounds check, so a temporary might write another element.
    bool hasUnknownOrder(AstNodeExpr* destp) {
        if (!VN_IS(destp, NodeSel) || VN_IS(destp, ArraySel) || !destp->isWide()) return false;
        if (!destp->exists([](const AstArraySel*) { return true; })) return false;
        int impure = 0;
        foreachImpurePosition(destp, [&](AstNodeExpr*) { ++impure; });
        return impure > 1;
    }
    // Assign the positions with a side effect in destination 'destp' to temporaries, so all are
    // evaluated once, from left to right, whether or not the destination is written then.
    // Return the assignments, or null.
    AstNodeStmt* liftPositions(AstNodeExpr* destp) {
        AstNodeStmt* stmtsp = nullptr;
        foreachImpurePosition(destp, [&](AstNodeExpr* positionp) {
            FileLine* const flp = positionp->fileline();
            AstVar* const varp = newVar("Position", positionp);
            positionp->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
            stmtsp = AstNode::addNext(
                stmtsp, new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, positionp});
        });
        return stmtsp;
    }
    // Redirect destination 'destp' to a temporary variable, and return the assignment of that
    AstAssign* redirectDest(AstNodeExpr* destp) {
        FileLine* const flp = destp->fileline();
        AstVar* const varp = newVar("Dest", destp);
        destp->replaceWith(new AstVarRef{flp, varp, VAccess::WRITE});
        ++m_statStringDests;
        return new AstAssign{flp, destp, new AstVarRef{flp, varp, VAccess::READ}};
    }
    // $fgets, $fread, $ferror or $value$plusargs 'nodep', which writes to 'destp'
    void visitStringDest(AstNodeExpr* nodep, AstNodeExpr* destp, const char* namep) {
        // What has storage of its own is written directly, so its positions are evaluated in the
        // order that C++ has. V3EmitC supports $fread only into a variable.
        if (isAddressable(destp) || hasUnknownOrder(destp)
            || (hasOwnStorage(destp) && !(m_lift && VN_IS(nodep, FRead)))) {
            visit(nodep);
            return;
        }
        iterateChildren(nodep);
        if (!m_lift) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: " << namep
                                          << " into a part of a variable in this context");
            return;
        }
        // Lift the call into a statement of its own, so the assignment can follow it
        ++m_statLiftedExprs;
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = newVar("Expr", nodep);
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, nodep});
        if (AstNodeStmt* const positionsp = liftPositions(destp)) addStmtps(positionsp);
        AstNodeStmt* stmtp = redirectDest(destp);
        if (!VN_IS(nodep, FError)) {
            // Without a character read, or an argument found, the destination keeps its value
            AstNodeExpr* const condp
                = new AstNeq{flp, new AstVarRef{flp, varp, VAccess::READ},
                             new AstConst{flp, AstConst::DTyped{}, varp->dtypep()}};
            AstIf* const ifp = new AstIf{flp, condp, stmtp};
            ifp->isBoundsCheck(true);  // To avoid LATCH warning
            stmtp = ifp;
        }
        addStmtps(stmtp);
    }

    // VISITORS - non-statement, non-expression
    void visit(AstNode* nodep) override {
        VL_RESTORER(m_lift);
        m_lift = false;  // Conservatively do not lift if unknown construct
        iterateChildren(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        // Reset names on root module only (there can be classes nested in modules)
        if (!m_modp) m_nTmps = 0;
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        VL_RESTORER(m_nTmps);
        m_ftaskp = nodep;
        m_nTmps = 0;
        iterateChildren(nodep);
    }
    void visit(AstCaseItem* nodep) override {
        for (AstNode* const condp : nodep->condspList()) {
            // Lift under the AstExprStmt that will hold the lifted statements, as lifting
            // may replace the condition
            VNRelinker relinker;
            condp->unlinkFrBack(&relinker);
            AstExprStmt* const exprStmtp
                = new AstExprStmt{condp->fileline(), nullptr, VN_AS(condp, NodeExpr)};
            if (AstNodeStmt* const newStmtps = lift(exprStmtp->resultp())) {
                ++m_statLiftedCaseConds;
                exprStmtp->addStmtsp(newStmtps);
                relinker.relink(exprStmtp);
            } else {
                relinker.relink(exprStmtp->resultp()->unlinkFrBack());
                VL_DO_DANGLING(exprStmtp->deleteTree(), exprStmtp);
            }
        }
        iterateAndNextNull(nodep->stmtsp());
    }
    // The values of an aggregate constructed are expressions as others are, except in a force,
    // where calls in them are given temporaries later (V3Task), so the aggregate, and what holds
    // it, is left there
    void visit(AstNodeConsItem* nodep) override {
        VL_RESTORER(m_lift);
        if (m_forceRhs) m_lift = false;
        iterateChildren(nodep);
    }
    void visit(AstCell* nodep) override {
        // No need to fix up port connections, V3Tristate called pinReconnectSimple,
        // so all writes are to simple AstVars, assuming it did it right ...
    }
    void visit(AstAlias* nodep) override {}
    void visit(AstArg* nodep) override {
        // An output or inout actual to a string or real formal, or a real actual to an
        // integral formal, which V3Width converts, is still written by the call: lift only from
        // within the actual
        AstNodeExpr* const exprp = nodep->exprp();
        if (m_lift
            && (VN_IS(exprp, CvtPackString) || VN_IS(exprp, IToRD) || VN_IS(exprp, ISToRD)
                || VN_IS(exprp, RToIRoundS) || VN_IS(exprp, RToIS))) {
            AstNodeExpr* const actualp = VN_AS(exprp, NodeUniop)->lhsp();
            if (actualp->isLValue()) {
                iterate(actualp);
                return;
            }
        }
        // Likewise one of a reversed fixed-size array to a dynamic array or queue formal
        const AstCvtUnpackToQueue* const queuep = VN_CAST(nodep->exprp(), CvtUnpackToQueue);
        const AstCvtUnpackToUnpack* const orderp
            = queuep ? VN_CAST(queuep->fromp(), CvtUnpackToUnpack) : nullptr;
        if (m_lift && orderp && orderp->fromp()->isLValue()) {
            iterate(orderp->fromp());
            return;
        }
        // Lift argument expressions
        iterateChildren(nodep);
    }
    void visit(AstResizeLValue* nodep) override {
        if (!m_lift) return;
        // An output or inout actual of another width than its formal, which V3Width converts
        // by an extension or a select (of replications of one, of concatenations), is still
        // written by the call: lift only from within the actual
        AstNodeExpr* actualp = nodep->lhsp();
        if (AstSel* const selp = VN_CAST(actualp, Sel)) {
            actualp = selp->fromp();
        } else if (VN_IS(actualp, Extend) || VN_IS(actualp, ExtendS) || VN_IS(actualp, RToIRoundS)
                   || VN_IS(actualp, RToIS)) {
            actualp = VN_AS(actualp, NodeUniop)->lhsp();
        }
        while (AstReplicate* const replicatep = VN_CAST(actualp, Replicate)) {
            actualp = replicatep->srcp();
        }
        iterate(actualp);
    }

    // VISITORS - statements
    void visit(AstWait* nodep) override {
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_doNotLiftp);
        m_doNotLiftp = nullptr;
        // Keep lifted statements inside the repeatedly evaluated condition.
        if (AstNodeStmt* const newStmtps = lift(nodep->condp())) {
            AstNodeExpr* const condp = nodep->condp()->unlinkFrBack();
            nodep->condp(new AstExprStmt{nodep->fileline(), newStmtps, condp});
        }
        iterateAndNextNull(nodep->stmtsp());
    }
    void visit(AstNodeStmt* nodep) override {
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_doNotLiftp);
        m_doNotLiftp = nullptr;
        if (AstNode* const newStmtps = liftChildren(nodep)) nodep->addHereThisAsNext(newStmtps);
    }
    void visit(AstSFormat* nodep) override {
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_doNotLiftp);
        m_doNotLiftp = nullptr;
        if (AstNode* const newStmtps = liftChildren(nodep)) nodep->addHereThisAsNext(newStmtps);
        if (isAddressable(nodep->lhsp()) || hasOwnStorage(nodep->lhsp())
            || hasUnknownOrder(nodep->lhsp())) {
            return;
        }
        AstNodeStmt* stmtsp = liftPositions(nodep->lhsp());
        stmtsp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(stmtsp, redirectDest(nodep->lhsp()));
        for (AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
            stmtp->user1(1);  // No need to process
        }
        nodep->addNextHere(stmtsp);
    }
    void visit(AstFireEvent* nodep) override {
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_doNotLiftp);
        m_doNotLiftp = nullptr;
        // Not from its timing control, which must stay one statement. V3Timing evaluates it.
        if (AstNode* const newStmtps = lift(nodep->operandp())) {
            nodep->addHereThisAsNext(newStmtps);
        }
    }
    void visit(AstNodeAssign* nodep) override {
        if (nodep->user1SetOnce()) return;
        VL_RESTORER(m_doNotLiftp);
        const bool isForce = VN_IS(nodep, AssignForce);
        AstNodeExpr* const rhsp = nodep->rhsp();
        m_doNotLiftp = !isForce && VN_IS(nodep->lhsp(), NodeVarRef) ? rhsp : nullptr;
        AstNodeStmt* rhsStmtps;
        {
            VL_RESTORER(m_forceRhs);
            VL_RESTORER(m_forceConsBelow);
            m_forceRhs = isForce;
            m_forceConsBelow = false;
            rhsStmtps = lift(rhsp);
        }
        if (rhsStmtps) {
            if (isForce) {
                AstNodeExpr* const resultp = nodep->rhsp()->unlinkFrBack();
                nodep->rhsp(new AstExprStmt{nodep->fileline(), rhsStmtps, resultp});
            } else {
                nodep->addHereThisAsNext(rhsStmtps);
            }
        }

        // Lifting from NBA LHS is safe as it evaluates at the same time as the RHS
        if (nodep->timingControlp() && !VN_IS(nodep, AssignDly)) return;

        // V3Const splits an assignment to a concatenation, so its parts can have no side effects
        AstNodeExpr* const lhsp = nodep->lhsp();
        if (AstNode* const newStmtps = lift(lhsp, VN_IS(lhsp, Concat))) {
            nodep->addHereThisAsNext(newStmtps);
        }
    }
    void visit(AstStmtExpr* nodep) override {
        if (nodep->user1SetOnce()) return;
        // Ignore super class constructor calls - can't insert statements before them
        if (VN_IS(nodep->exprp(), New)) return;
        VL_RESTORER(m_doNotLiftp);
        // Do not lift if the expression itself. This AstStmtExpr is required to
        // throw away the return value if any, and V3Task can inline without using
        // AstExprStmt in this case. Can still lift all sub-expressions though.
        m_doNotLiftp = nodep->exprp();
        if (AstNode* const newStmtps = liftChildren(nodep)) nodep->addHereThisAsNext(newStmtps);
    }
    // Don't know whether these are sensitive to lifting, assume so
    void visit(AstCStmt* nodep) override {}
    void visit(AstCStmtUser* nodep) override {}

    // VISITORS - expressions
    void visit(AstNodeExpr* nodep) override {
        if (!m_lift) return;

        bool consBelow;
        bool impure;
        {
            VL_RESTORER(m_forceConsBelow);
            m_forceConsBelow = false;
            impure = iterateOperands(nodep);
            consBelow
                = m_forceConsBelow || (m_forceRhs && VN_IS(nodep, NodeCons) && !nodep->isPure());
        }
        if (consBelow) {
            m_forceConsBelow = true;
            return;
        }

        // Do not lift if already in normal form
        if (m_doNotLiftp == nodep) return;
        // No need to lift void expressions, these should be under StmtExpr, but just in case ...
        if (VN_IS(nodep->dtypep()->skipRefp(), VoidDType)) return;
        // A force RHS is copied for immediate and scheduled evaluation. Sample random
        // draws in the enclosing process even when their AST nodes are marked pure.
        if (!impure && !(m_forceRhs && (VN_IS(nodep, Rand) || VN_IS(nodep, RandRNG)))) { return; }
        // Do not lift if LValue
        if (nodep->isLValue()) return;

        liftToTemporary(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (!m_lift) return;

        iterateChildren(nodep);

        // Do not lift if already in normal form
        if (m_doNotLiftp == nodep) return;
        // No need to lift void functions, these should be under StmtExpr, but just in case ...
        if (VN_IS(nodep->dtypep()->skipRefp(), VoidDType)) return;
        // Do not lift Taskref, it's always in statement position and cleanly inlineable.
        if (VN_IS(nodep, TaskRef)) return;

        // Extract expression into a temporary variable
        ++m_statLiftedCalls;
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = newVar("Call", nodep, nodep->taskp()->name());
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, nodep});
    }
    void visit(AstMemberRef* nodep) override {
        if (!m_lift) return;
        // MemberRef is special as it can appear as an LValue selecting from a call
        // that returns a class handle. Note this is not in IEEE-1800, but is supported
        // for compatibility. Here we turn it into an IEEE-1800 compliant LValue by
        // lifting the call and use the return value via a temporary variable.

        VL_RESTORER(m_doNotLiftp);
        // If it's an LValue call, do not lift the fromp, will do it explicitly below
        m_doNotLiftp = nodep->access().isWriteOrRW() && VN_IS(nodep->fromp(), NodeFTaskRef)
                           ? nodep->fromp()
                           : nullptr;
        iterateChildren(nodep);
        // Done if not a special case
        if (!m_doNotLiftp) return;

        // Extract LValue call into a temporary variable
        ++m_statLiftedLvalCalls;
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = newVar("LvalCall", nodep->fromp());
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                nodep->fromp()->unlinkFrBack()});
        // This one is a WRITE or READWRITE, same as the MemberRef
        nodep->fromp(new AstVarRef{flp, varp, nodep->access()});
    }

    // VISITORS - $fscanf/$sscanf
    void visit(AstFScanF* nodep) override { visitScanf(nodep); }
    void visit(AstSScanF* nodep) override { visitScanf(nodep); }

    // VISITORS - $fgets/$fread/$ferror/$value$plusargs
    void visit(AstValuePlusArgs* nodep) override {
        visitStringDest(nodep, nodep->outp(), "$value$plusargs");
    }
    void visit(AstFRead* nodep) override { visitStringDest(nodep, nodep->memp(), "$fread"); }
    void visit(AstFGetS* nodep) override { visitStringDest(nodep, nodep->strgp(), "$fgets"); }
    void visit(AstFError* nodep) override { visitStringDest(nodep, nodep->strp(), "$ferror"); }

    // VISITORS - RValue expressions
    void visit(AstCond* nodep) override {
        if (!m_lift) return;

        // Lift from condition
        iterate(nodep->condp());

        // Temporary variable to use for this expression
        AstVar* varp = nullptr;

        const bool sameType
            = nodep->thenp()->dtypep()->skipRefp()->sameTree(nodep->elsep()->dtypep()->skipRefp());

        // Lift from the Then branch
        AstNodeStmt* const thenStmtps = lift(nodep->thenp());
        // If lifted the Then branch, we can reuse the temporary if same type
        if (sameType) varp = getExistingVar(nodep->thenp());
        if (varp) nodep->elsep()->user1p(varp);

        // Lift from the Else branch
        AstNodeStmt* const elseStmtps = lift(nodep->elsep());
        // If lifted the Else branch, we can reuse the temporary if same type
        if (sameType && !varp) varp = getExistingVar(nodep->elsep());

        // If nothing lifted, then nothing to do
        if (!thenStmtps && !elseStmtps) return;

        // Otherwise convert to an AstIf with a temporary variable
        ++m_statLiftedConds;
        FileLine* const flp = nodep->fileline();
        if (!varp) varp = newVar("Cond", nodep);
        // Create the AstIf
        AstIf* const ifp = new AstIf{flp, nodep->condp()->unlinkFrBack()};
        addStmtps(ifp);
        ifp->addThensp(thenStmtps);
        ifp->addThensp(assignIfDifferent(flp, varp, nodep->thenp()));
        ifp->addElsesp(elseStmtps);
        ifp->addElsesp(assignIfDifferent(flp, varp, nodep->elsep()));
        // Replace the expression with a reference to the temporary variable
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstLogAnd* nodep) override {
        if (!m_lift) return;

        // Lift from LHS
        iterate(nodep->lhsp());

        // Temporary variable to use for this expression
        AstVar* varp = getExistingVar(nodep->lhsp());
        // If lifted the LHS, we can reuse the temporary
        if (varp) nodep->rhsp()->user1p(varp);

        // Lift from RHS, if nothing lifted, then nothing to do
        AstNodeStmt* const rhsStmtps = lift(nodep->rhsp());
        if (!rhsStmtps) return;

        // Otherwise convert to an AstIf with a temporary variable
        ++m_statLiftedLogAnds;
        FileLine* const flp = nodep->fileline();
        if (!varp) varp = getExistingVar(nodep->rhsp());
        if (!varp) varp = newVar("LogAnd", nodep);
        addStmtps(assignIfDifferent(flp, varp, nodep->lhsp()));
        AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, varp, VAccess::READ}};
        addStmtps(ifp);
        ifp->addThensp(rhsStmtps);
        ifp->addThensp(assignIfDifferent(flp, varp, nodep->rhsp()));
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstLogOr* nodep) override {
        if (!m_lift) return;

        // Lift from LHS
        iterate(nodep->lhsp());

        // Temporary variable to use for this expression
        AstVar* varp = getExistingVar(nodep->lhsp());
        // If lifted the LHS, we can reuse the temporary
        if (varp) nodep->rhsp()->user1p(varp);

        // Lift from RHS, if nothing lifted, then nothing to do
        AstNodeStmt* const rhsStmtps = lift(nodep->rhsp());
        if (!rhsStmtps) return;

        // Otherwise convert to an AstIf with a temporary variable
        ++m_statLiftedLogOrs;
        FileLine* const flp = nodep->fileline();
        if (!varp) varp = getExistingVar(nodep->rhsp());
        if (!varp) varp = newVar("LogOr", nodep);
        addStmtps(assignIfDifferent(flp, varp, nodep->lhsp()));
        AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, varp, VAccess::READ}};
        addStmtps(ifp);
        ifp->addElsesp(rhsStmtps);
        ifp->addElsesp(assignIfDifferent(flp, varp, nodep->rhsp()));
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstLogIf* nodep) override {
        if (!m_lift) return;

        // Lift from LHS
        iterate(nodep->lhsp());

        // Lift from RHS, if nothing lifted, then nothing to do
        AstNodeStmt* const rhsStmtps = lift(nodep->rhsp());
        if (!rhsStmtps) return;

        // Otherwise convert to an AstIf with a temporary variable
        ++m_statLiftedLogIfs;
        FileLine* const flp = nodep->fileline();
        AstVar* varp = getExistingVar(nodep->rhsp());
        if (!varp) varp = newVar("LogIf", nodep);
        addStmtps(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                new AstLogNot{flp, nodep->lhsp()->unlinkFrBack()}});
        AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, varp, VAccess::READ}};
        addStmtps(ifp);
        ifp->addElsesp(rhsStmtps);
        ifp->addElsesp(assignIfDifferent(flp, varp, nodep->rhsp()));
        nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstExprStmt* nodep) override {
        if (!m_lift) return;

        // Eliminate AstExprStmt by lifting the content entirely
        ++m_statLiftedExprStmts;
        iterate(nodep->stmtsp());
        addStmtps(nodep->stmtsp()->unlinkFrBackWithNext());
        iterate(nodep->resultp());
        nodep->replaceWith(nodep->resultp()->unlinkFrBack());
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }

    // VISITORS - Accelerate pure leaf expressions
    void visit(AstConst*) override {}
    void visit(AstVarRef*) override {}
    void visit(AstVarXRef*) override {}

    // VISITORS - Expression special cases
    // These return C++ references rather than values, cannot be lifted
    void visit(AstAssocSel* nodep) override { iterateChildren(nodep); }
    void visit(AstDynArraySel* nodep) override { iterateChildren(nodep); }
    void visit(AstQueueSel* nodep) override { iterateChildren(nodep); }
    void visit(AstWildcardSel* nodep) override { iterateChildren(nodep); }
    void visit(AstCMethodHard* nodep) override { iterateChildren(nodep); }
    // Don't know whether these may return non-values, assume so
    void visit(AstCExpr* nodep) override { iterateChildren(nodep); }
    void visit(AstCExprUser* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit LiftExprVisitor(AstNetlist* nodep) {
        // Extracting expressions can effect purity
        VIsCached::clearCacheTree();
        iterate(nodep);
        VIsCached::clearCacheTree();
        if (m_newStmtps) m_newStmtps->dumpTreeAndNext(std::cout, "Leftover:");
        UASSERT_OBJ(!m_newStmtps, m_newStmtps, "Failed to insert statements");
    }
    ~LiftExprVisitor() override {
        V3Stats::addStat("LiftExpr, lifted impure expressions", m_statLiftedExprs);
        V3Stats::addStat("LiftExpr, lifted calls", m_statLiftedCalls);
        V3Stats::addStat("LiftExpr, lifted calls as lvalue", m_statLiftedLvalCalls);
        V3Stats::addStat("LiftExpr, lifted Cond", m_statLiftedConds);
        V3Stats::addStat("LiftExpr, lifted LogAnd", m_statLiftedLogAnds);
        V3Stats::addStat("LiftExpr, lifted LogOr", m_statLiftedLogOrs);
        V3Stats::addStat("LiftExpr, lifted LogIf", m_statLiftedLogIfs);
        V3Stats::addStat("LiftExpr, lifted ExprStmt", m_statLiftedExprStmts);
        V3Stats::addStat("LiftExpr, lifted case conditions", m_statLiftedCaseConds);
        V3Stats::addStat("LiftExpr, $fscanf/$sscanf destinations rewritten", m_statScanfDests);
        V3Stats::addStat("LiftExpr, string destinations rewritten", m_statStringDests);
        V3Stats::addStat("LiftExpr, unknown destinations", m_statUnknownDests);
        V3Stats::addStat("LiftExpr, temporaries created", m_statTemporariesCreated);
        V3Stats::addStat("LiftExpr, temporaries reused", m_statTemporariesReused);
    }
};

//######################################################################
// Unknown class functions

void V3LiftExpr::liftExprAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { LiftExprVisitor{nodep}; }
    V3Global::dumpCheckGlobalTree("lift_expr", 0, dumpTreeEitherLevel() >= 3);
}
