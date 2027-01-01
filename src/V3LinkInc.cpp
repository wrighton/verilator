// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Lower increments, decrements and compound assignments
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
// V3LinkInc's Transformations:
//
//      lowerIncDec
//        ++/-- used as a value in an expression is replaced in place by an
//        expression statement, so it is evaluated only where and when its
//        expression is, e.g. not when short-circuited by && or ||.
//        A temporary __VincrementN holds the result, as the variable may
//        change again before the result is used, e.g. 'a[++i][--i]'.
//        PREINC/PREDEC
//          '++x' becomes '(x += 1; __Vincrement1 = x; __Vincrement1)'
//        POSTINC/POSTDEC
//          'x++' becomes '(__Vincrement1 = x; x += 1; __Vincrement1)'
//        The temporary is declared in the enclosing function/task, generate
//        block or module, so it is cloned with it.
//
//      lowerCompound
//        A compound assignment 'x op= e' becomes 'x = x op e'.
//
//      hoistIndices
//        Each part of an index in the lvalue of a compound assignment or ++/-- that may give
//        another value when evaluated again is evaluated once, into a temporary __VtempIndexN;
//        the operators around it stay:
//          '__VtempIndex1 = f();
//           array[__VtempIndex1 + i] = array[__VtempIndex1 + i] + e'
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3LinkInc.h"

#include "V3LinkLValue.h"
#include "V3MemberMap.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

class LinkIncVisitor final : public VNVisitor {
    // STATE
    AstNodeModule* m_modp = nullptr;  // Module we're inside
    AstNode* m_containerp = nullptr;  // Module, generate block or function/task to add vars to
    int m_tmpNum = 0;  // Temporary variable name counter
    const char* m_illegalReasonp = nullptr;  // Where ++/-- is illegal, if under such
    bool m_staticTemps = false;  // Temporaries must be static
    VMemberMap m_memberMap;  // Struct members by name, for V3LinkLValue

    // METHODS
    // Return a new temporary of the type of 'typeExprp', declared in the current container
    AstVar* newTempVarp(FileLine* flp, const char* prefixp, AstNodeExpr* typeExprp) {
        const string name = prefixp + cvtToStr(++m_tmpNum);
        AstVar* const varp = new AstVar{
            flp, VVarType::BLOCKTEMP, name, VFlagChildDType{},
            new AstRefDType{flp, AstRefDType::FlagTypeOfExpr{}, typeExprp->cloneTree(true)}};
        // Declare at the top of the container. Must not unlink the statements,
        // as one of them is being iterated.
        if (AstNodeFTask* const ftaskp = VN_CAST(m_containerp, NodeFTask)) {
            varp->lifetime(m_staticTemps ? VLifetime::STATIC_EXPLICIT
                                         : VLifetime::AUTOMATIC_EXPLICIT);
            varp->funcLocal(true);
            // After the ports, as the expression may call the function they are of, which V3Width
            // then needs the types of while it resolves that of the temporary
            ftaskp->addDeclsp(varp);
        } else if (AstClass* const classp = VN_CAST(m_containerp, Class)) {
            varp->varType(VVarType::MEMBER);
            if (m_staticTemps) varp->lifetime(VLifetime::STATIC_EXPLICIT);
            classp->prependMembersp(varp);
        } else {
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            if (AstGenBlock* const genBlockp = VN_CAST(m_containerp, GenBlock)) {
                genBlockp->prependItemsp(varp);
            } else if (AstGenFor* const genForp = VN_CAST(m_containerp, GenFor)) {
                genForp->prependItemsp(varp);
            } else {
                VN_AS(m_containerp, NodeModule)->prependStmtsp(varp);
            }
        }
        return varp;
    }
    // '++'/'--' as '+= 1'/'-= 1'
    static AstAssignCompound* newIncAssignp(AstNodeUniop* nodep, AstNodeExpr* lhsp) {
        FileLine* const flp = nodep->fileline();
        AstConst* const onep = new AstConst{flp, AstConst::Unsized32{}, 1};
        return VN_IS(nodep, PreInc) || VN_IS(nodep, PostInc)
                   ? new AstAssignCompound{AstAssignCompound::Add, flp, lhsp, onep}
                   : new AstAssignCompound{AstAssignCompound::Sub, flp, lhsp, onep};
    }
    static AstNodeExpr* newOperationp(AstAssignCompound* nodep, AstNodeExpr* lhsp,
                                      AstNodeExpr* rhsp) {
        FileLine* const flp = nodep->fileline();
        switch (nodep->operation()) {
        case AstAssignCompound::operation::Add: return new AstAdd{flp, lhsp, rhsp};
        case AstAssignCompound::operation::And: return new AstAnd{flp, lhsp, rhsp};
        case AstAssignCompound::operation::Div: return new AstDiv{flp, lhsp, rhsp};
        case AstAssignCompound::operation::ModDiv: return new AstModDiv{flp, lhsp, rhsp};
        case AstAssignCompound::operation::Mul: return new AstMul{flp, lhsp, rhsp};
        case AstAssignCompound::operation::Or: return new AstOr{flp, lhsp, rhsp};
        case AstAssignCompound::operation::ShiftL: return new AstShiftL{flp, lhsp, rhsp};
        case AstAssignCompound::operation::ShiftR: return new AstShiftR{flp, lhsp, rhsp};
        case AstAssignCompound::operation::ShiftRS: return new AstShiftRS{flp, lhsp, rhsp};
        case AstAssignCompound::operation::Sub: return new AstSub{flp, lhsp, rhsp};
        case AstAssignCompound::operation::Xor: return new AstXor{flp, lhsp, rhsp};
        default:;  // Error below  // LCOV_EXCL_LINE
        }
        nodep->v3fatalSrc("Unhandled compound assignment operation");
    }
    using VarSet = std::unordered_set<const AstVar*>;
    VarSet m_takenps;  // Temporaries of indices, which are only written before they are read
    bool m_underCast = false;  // Taking parts of the operand of a cast to an integral type
    // Whether evaluating the expression has an effect, or may give another value each time, as
    // that of a random number, or of a function writing through a class handle
    static bool hasEffect(AstNodeExpr* exprp) {
        return !exprp->isPure() || !exprp->isRepeatable()
               || exprp->exists([](const AstRand*) { return true; });
    }
    // Whether the expression reads something an effect may change
    bool readsState(const AstNodeExpr* exprp) const {
        return exprp->exists([&](const AstNode* np) {
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                return !m_takenps.count(refp->varp());
            }
            return VN_IS(np, NodeFTaskRef) || VN_IS(np, MemberRef);
        });
    }
    // The parts of a target, in the order evaluated
    struct TargetParts final {
        std::vector<AstNodePreSel*> m_selps;  // Selects
        std::vector<AstNodeExpr*> m_baseps;  // What is selected from, if not a variable
        VarSet m_varps;  // Variables that are, or hold, the target
    };
    static void addTargetParts(AstNodeExpr* nodep, TargetParts& parts) {
        if (AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            parts.m_varps.emplace(refp->varp());
        } else if (AstMemberRef* const memberRefp = VN_CAST(nodep, MemberRef)) {
            addTargetParts(memberRefp->fromp(), parts);
        } else if (AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
            addTargetParts(repp->srcp(), parts);
        } else if (AstConcat* const catp = VN_CAST(nodep, Concat)) {
            addTargetParts(catp->lhsp(), parts);
            addTargetParts(catp->rhsp(), parts);
        } else if (AstNodePreSel* const selp = VN_CAST(nodep, NodePreSel)) {
            addTargetParts(selp->fromp(), parts);
            parts.m_selps.push_back(selp);
        } else {
            parts.m_baseps.push_back(nodep);
        }
    }
    // Take what may differ when evaluated a second time, to write target 'lhsp' after it is read,
    // into temporaries, so it is evaluated once (IEEE 1800-2023 11.4.1). 'valuep' is the value of
    // a compound assignment, nullptr for ++/--, whose target is read again after it is written.
    //
    // IEEE does not order the parts of a target, which are evaluated as those of an expression:
    // each index with an effect as a whole, in order, its calls first, and then what is left.
    AstNodeStmt* hoistIndices(AstNodeExpr* lhsp, AstNodeExpr* valuep = nullptr) {
        const auto isCallp = [](AstNodeExpr* partp) {
            if (hasEffect(partp)
                && !partp->exists([](const AstMethodCall* np) { return isInPlace(np); }))
                return true;
            return partp->exists([](const AstNodeFTaskRef* refp) { return !isInPlace(refp); });
        };
        const auto isStatep
            = [this](AstNodeExpr* partp) { return hasEffect(partp) || readsState(partp); };
        TargetParts parts;
        addTargetParts(lhsp, parts);
        size_t effectsLeft = valuep && hasEffect(valuep);  // Parts with an effect left to evaluate
        for (AstNodePreSel* const selp : parts.m_selps) effectsLeft += hasEffect(selp->rhsp());
        for (AstNodeExpr* const basep : parts.m_baseps) effectsLeft += hasEffect(basep);
        AstNodeStmt* stmtsp = nullptr;
        std::vector<AstNodePreSel*> plainps;  // Selects with nothing left in the index to change
        for (AstNodePreSel* const selp : parts.m_selps) {
            const bool effect = hasEffect(selp->rhsp());
            effectsLeft -= effect;
            for (AstNodeExpr* const exprp : {selp->rhsp(), selp->thsp()}) {
                if (!exprp) continue;
                // The width of an indexed part select and a bound of a range are constant, and
                // '$' stands for the last element of a queue: taken whole only with an effect
                if (exprp != selp->rhsp() || VN_IS(selp, SelExtract)
                    || exprp->exists([](const AstUnbounded*) { return true; })) {
                    if (!exprp->isPure()) stmtsp = AstNode::addNext(stmtsp, newTakenp(exprp));
                } else {
                    if (effect) {
                        stmtsp = AstNode::addNextNull(stmtsp, takeParts(exprp, isCallp));
                    }
                    // What is left is evaluated now if anything after it might change it
                    if (effect && (effectsLeft || hasEffect(selp->rhsp()))) {
                        stmtsp = AstNode::addNextNull(stmtsp, takeParts(selp->rhsp(), isStatep));
                    } else {
                        plainps.push_back(selp);
                    }
                }
            }
        }
        // As a call returning the object of a member
        for (AstNodeExpr* const basep : parts.m_baseps) {
            if (hasEffect(basep)) stmtsp = AstNode::addNext(stmtsp, newTakenp(basep));
        }
        // The other indices are evaluated after all effects, those of the value included. They are
        // the same again unless the value changes what they read in between, or they read the
        // target.
        const VarSet changedps = valuep ? changedInPlace(valuep) : std::move(parts.m_varps);
        const bool anyChange = !valuep || hasEffect(valuep);
        const auto mayDiffer = [&](const AstNodeExpr* partp) {
            return partp->exists([&](const AstNode* np) {
                if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                    return changedps.count(refp->varp()) != 0;
                }
                return (anyChange && VN_IS(np, NodeFTaskRef)) || (!valuep && VN_IS(np, MemberRef));
            });
        };
        if (valuep) {
            // Evaluate the effects of the value before them then
            const bool any = std::any_of(plainps.begin(), plainps.end(), [&](AstNodePreSel* selp) {
                return mayDiffer(selp->rhsp());
            });
            return any ? AstNode::addNextNull(stmtsp, takeParts(valuep, hasEffect)) : stmtsp;
        }
        for (AstNodePreSel* const selp : plainps) {
            stmtsp = AstNode::addNextNull(stmtsp, takeParts(selp->rhsp(), mayDiffer));
        }
        return stmtsp;
    }
    // Whether the node is a built-in method that reads or changes its object, which is done where
    // it is evaluated, not before the statement, as functions are called and other effects done.
    // The type of the object is not known yet, unless it is a variable.
    static bool isInPlace(const AstNodeFTaskRef* nodep) {
        static const std::unordered_set<std::string> s_names{
            "and",      "atobin", "atohex",  "atoi",    "atooct",    "atoreal",
            "compare",  "exists", "first",   "getc",    "len",       "last",
            "icompare", "max",    "min",     "name",    "next",      "num",
            "or",       "prev",   "product", "size",    "pop_front", "pop_back",
            "substr",   "sum",    "xor",     "tolower", "toupper"};
        const AstMethodCall* const callp = VN_CAST(nodep, MethodCall);
        if (!callp || !s_names.count(callp->name())) return false;
        const AstNodeVarRef* const refp = VN_CAST(callp->fromp(), NodeVarRef);
        const AstNodeDType* const dtypep = refp ? refp->varp()->subDTypep() : nullptr;
        return !dtypep || !VN_IS(dtypep->skipRefp(), ClassRefDType);
    }
    // The queues 'exprp' removes an element of, see isInPlace
    static VarSet changedInPlace(const AstNodeExpr* exprp) {
        VarSet varps;
        exprp->foreach([&](const AstMethodCall* callp) {
            if (callp->name() != "pop_front" && callp->name() != "pop_back") return;
            callp->fromp()->foreach([&](const AstNodeVarRef* refp) {  //
                varps.emplace(refp->varp());
            });
        });
        return varps;
    }
    static bool isIndexOperator(const AstNode* nodep) {
        return VN_IS(nodep, Add) || VN_IS(nodep, Sub) || VN_IS(nodep, Mul) || VN_IS(nodep, Div)
               || VN_IS(nodep, ModDiv) || VN_IS(nodep, Pow) || VN_IS(nodep, And)
               || VN_IS(nodep, Or) || VN_IS(nodep, Xor) || VN_IS(nodep, ShiftL)
               || VN_IS(nodep, ShiftR) || VN_IS(nodep, ShiftRS);
    }
    // Take each part of 'exprp', an index or value, that 'pred' holds for into a temporary of its
    // own type, in order, so the operators around it, which have no effect of their own and whose
    // width the select or assignment gives, stay there (IEEE 1800-2023 7.8.4, 11.6.1). An arm of
    // '?:' is taken only where chosen.
    AstNodeStmt* takeParts(AstNodeExpr* exprp, const std::function<bool(AstNodeExpr*)>& pred) {
        if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            AstNodeStmt* const thensp = takeParts(condp->thenp(), pred);
            AstNodeStmt* const elsesp = takeParts(condp->elsep(), pred);
            if (!thensp && !elsesp) return takeParts(condp->condp(), pred);
            // The arms may change what the condition reads. Take it whole, as a bit.
            AstNodeStmt* const stmtsp = pred(condp->condp()) || readsState(condp->condp())
                                            ? newTakenp(condp->condp())
                                            : nullptr;
            return AstNode::addNextNull<AstNodeStmt>(
                stmtsp, new AstIf{condp->fileline(), condp->condp()->cloneTreePure(false), thensp,
                                  elsesp});
        }
        if (isIndexOperator(exprp)) {
            AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
            AstNodeStmt* const lhsStmtsp = takeParts(biopp->lhsp(), pred);
            return AstNode::addNextNull(lhsStmtsp, takeParts(biopp->rhsp(), pred));
        }
        if (VN_IS(exprp, Negate) || VN_IS(exprp, Not)) {
            return takeParts(VN_AS(exprp, NodeUniop)->lhsp(), pred);
        }
        // V3WidthSel must see a size cast in an index. A stream only has a type with its cast.
        const AstCastParse* const sizep = VN_CAST(exprp, CastParse);
        const AstCast* const typep = VN_CAST(exprp, Cast);
        AstNodeExpr* const castedp = sizep ? sizep->lhsp() : typep ? typep->fromp() : nullptr;
        if (castedp && !VN_IS(castedp, NodeStream)) {
            VL_RESTORER(m_underCast);
            const AstNodeDType* const dtypep
                = sizep ? VN_CAST(sizep->dtp(), NodeDType) : typep->subDTypep();
            m_underCast = !dtypep || dtypep->skipRefp()->isIntegralOrPacked();
            return takeParts(castedp, pred);
        }
        return pred(exprp) ? newTakenp(exprp) : nullptr;
    }
    // Replace 'exprp' with a temporary of its type, returning the assignment of it
    AstAssign* newTakenp(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        const AstCond* const condp = VN_CAST(exprp->backp(), Cond);
        if (condp && condp->condp() == exprp) {
            // As a bit, as the condition may be a method with a wider result
            VNRelinker relinker;
            exprp->unlinkFrBack(&relinker);
            exprp = new AstCond{flp, exprp, new AstConst{flp, AstConst::BitTrue{}},
                                new AstConst{flp, AstConst::BitFalse{}}};
            relinker.relink(exprp);
        }
        FileLine* const varFlp = new FileLine{flp};
        varFlp->warnOff(V3ErrorCode::UNUSEDSIGNAL, true);  // A cast may only use some bits
        AstVar* const varp = newTempVarp(varFlp, "__VtempIndex", exprp);
        m_takenps.emplace(varp);
        varp->underCast(m_underCast);
        const AstNodePreSel* const selp = VN_CAST(exprp->backp(), NodePreSel);
        if (selp && selp->fromp() != exprp) {
            // The whole index. Assigned as the select took it, self-determined.
            varp->selfDetermined(true);
        }
        exprp->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
        return new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, exprp};
    }
    void lowerCompound(AstAssignCompound* nodep) {
        AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
        AstNodeExpr* const writep = nodep->lhsp()->cloneTreePure(true);
        AstNodeExpr* const readp = nodep->lhsp()->unlinkFrBack();
        V3LinkLValue::linkLValueSet(readp, VAccess::READ, &m_memberMap);
        AstAssign* const assignp
            = new AstAssign{nodep->fileline(), writep, newOperationp(nodep, readp, rhsp)};
        nodep->replaceWith(assignp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void lowerIncDec(AstNodeUniop* nodep) {
        iterateChildren(nodep);
        if (m_illegalReasonp) {
            nodep->v3error("Pre/post increment/decrement operator not allowed in "
                           << m_illegalReasonp);
            return;
        }
        AstNodeStmt* const hoistedp = hoistIndices(nodep->lhsp());
        AstNodeExpr* const readp = nodep->lhsp();
        AstNodeExpr* const writep = readp->cloneTreePure(true);
        V3LinkLValue::linkLValueSet(writep, VAccess::WRITE, &m_memberMap);
        V3LinkLValue::linkLValueSet(readp, VAccess::READ, &m_memberMap);

        FileLine* const flp = nodep->fileline();

        // Temporary holding the result
        AstVar* const varp = newTempVarp(flp, "__Vincrement", readp);

        // The increment, and saving the value into the temporary, after it for PreInc/PreDec,
        // before it for PostInc/PostDec
        const bool pre = VN_IS(nodep, PreInc) || VN_IS(nodep, PreDec);
        // PreInc/PreDec have the value assigned (IEEE 1800-2023 11.4.2), which an element out of
        // range does not keep, so increment the temporary instead, and then assign it
        const bool incTemp = pre && writep->exists([](const AstNodePreSel*) { return true; });
        AstAssignCompound* const incp
            = newIncAssignp(nodep, incTemp ? new AstVarRef{flp, varp, VAccess::WRITE} : writep);
        AstAssign* const savep
            = new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, readp->unlinkFrBack()};
        AstNodeStmt* stmtsp;
        if (pre && !incTemp) {
            stmtsp = incp;
            stmtsp->addNext(savep);
        } else {
            stmtsp = savep;
            stmtsp->addNext(incp);
            if (incTemp) {
                stmtsp->addNext(
                    new AstAssign{flp, writep, new AstVarRef{flp, varp, VAccess::READ}});
            }
        }

        // Replace the node with the temporary, after the statements
        stmtsp = AstNode::addNextNull(hoistedp, stmtsp);
        nodep->replaceWith(new AstExprStmt{flp, stmtsp, new AstVarRef{flp, varp, VAccess::READ}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        lowerCompound(incp);
    }

    // VISITORS -- containers
    void visit(AstNodeModule* nodep) override {
        if (nodep->dead()) return;
        VL_RESTORER(m_modp);
        VL_RESTORER(m_containerp);
        VL_RESTORER(m_tmpNum);
        m_modp = nodep;
        m_containerp = nodep;
        m_tmpNum = 0;
        iterateChildren(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        {
            // Default argument values are evaluated in the scope containing the declaration
            // (IEEE 1800-2023 13.5.3), not in the function, and at a call site maybe without
            // 'this', so use static temporaries there
            VL_RESTORER(m_staticTemps);
            m_staticTemps = true;
            for (AstNode* const declp : nodep->declspList()) {
                AstVar* const varp = VN_CAST(declp, Var);
                if (varp && varp->isIO()) iterateAndNextNull(varp->valuep());
            }
        }
        VL_RESTORER(m_containerp);
        m_containerp = nodep;
        iterateChildren(nodep);
    }
    // V3Covergroup moves a covergroup's expressions to its constructor
    // or sample(), so their variables are members of its class
    void visit(AstNodeFuncCovItem* nodep) override {
        VL_RESTORER(m_containerp);
        m_containerp = m_modp;
        iterateChildren(nodep);
    }
    void visit(AstCgOptionAssign* nodep) override {
        VL_RESTORER(m_containerp);
        m_containerp = m_modp;
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {
        VL_RESTORER(m_containerp);
        m_containerp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstGenFor* nodep) override {
        VL_RESTORER(m_containerp);
        m_containerp = nodep;
        iterateChildren(nodep);
    }
    // Temporaries of static variable initializers must be static
    void visit(AstInitialStatic* nodep) override {
        VL_RESTORER(m_staticTemps);
        m_staticTemps = true;
        iterateChildren(nodep);
    }
    void visit(AstInitialStaticStmt* nodep) override {
        VL_RESTORER(m_staticTemps);
        m_staticTemps = true;
        iterateChildren(nodep);
    }
    // VISITORS -- illegal
    void visit(AstAssignW* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a continuous assignment (IEEE 1800-2023 11.3.6)";
        iterateChildren(nodep);
    }
    void visit(AstAssignCont* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a procedural continuous assignment (IEEE 1800-2023 11.3.6)";
        iterateChildren(nodep);
    }
    void visit(AstAssignForce* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a procedural continuous assignment (IEEE 1800-2023 11.3.6)";
        iterateChildren(nodep);
    }
    void visit(AstCell* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "an instance connection (IEEE 1800-2023 11.3.6)";
        iterateChildren(nodep);
    }
    void visit(AstSenTree* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "an event expression (IEEE 1800-2023 11.3.6)";
        iterateChildren(nodep);
    }
    void visit(AstPropSpec* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a property (IEEE 1800-2023 16.6)";
        iterateChildren(nodep);
    }
    void visit(AstSequence* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a sequence (IEEE 1800-2023 16.6)";
        iterateChildren(nodep);
    }
    void visit(AstConstraintExpr* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a constraint (IEEE 1800-2023 18.5)";
        iterateChildren(nodep);
    }
    void visit(AstConstraintIf* nodep) override {
        VL_RESTORER(m_illegalReasonp);
        m_illegalReasonp = "a constraint (IEEE 1800-2023 18.5)";
        iterateChildren(nodep);
    }
    // VISITORS -- lowering
    void visit(AstStmtExpr* nodep) override {
        AstNodeExpr* const exprp = nodep->exprp();
        if (!VN_IS(exprp, PostInc) && !VN_IS(exprp, PostDec) && !VN_IS(exprp, PreInc)
            && !VN_IS(exprp, PreDec)) {
            iterateChildren(nodep);
            return;
        }
        // A standalone ++/-- is the same as += 1 or -= 1
        AstNodeUniop* const unip = VN_AS(exprp, NodeUniop);
        AstAssignCompound* const newp = newIncAssignp(unip, unip->lhsp()->unlinkFrBack());
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        visit(newp);
    }
    void visit(AstPreInc* nodep) override { lowerIncDec(nodep); }
    void visit(AstPostInc* nodep) override { lowerIncDec(nodep); }
    void visit(AstPreDec* nodep) override { lowerIncDec(nodep); }
    void visit(AstPostDec* nodep) override { lowerIncDec(nodep); }
    void visit(AstAssignCompound* nodep) override {
        iterateChildren(nodep);
        if (AstNodeStmt* const stmtsp = hoistIndices(nodep->lhsp(), nodep->rhsp())) {
            nodep->addHereThisAsNext(stmtsp);
        }
        lowerCompound(nodep);
    }
    // Whether 'readp' reads target 'lhsp', as the value of an assignment in an expression
    bool readsTarget(const AstNodeExpr* readp, AstNodeExpr* lhsp) {
        AstNodeExpr* const asReadp = lhsp->cloneTree(false);
        V3LinkLValue::linkLValueSet(asReadp, VAccess::READ, &m_memberMap);
        const bool same = readp->sameTree(asReadp);
        VL_DO_DANGLING(asReadp->deleteTree(), asReadp);
        return same;
    }
    void visit(AstExprStmt* nodep) override {
        // The value of an assignment in an expression, '(x = e)' or '(x op= e)', is the value
        // assigned, cast to the type of 'x' (IEEE 1800-2023 11.3.6), so a temporary of that type,
        // not 'x' read again, whose index may since differ, be out of range or have side effects
        // A target without an index that may change, be out of range or have a side effect is
        // read again as before, as is one indexed by an item of an array method's 'with'
        // clause, which a temporary's type cannot read
        AstNodeAssign* const assignp = VN_CAST(nodep->stmtsp(), NodeAssign);
        if (!assignp || assignp->nextp() || assignp->timingControlp()
            || !readsTarget(nodep->resultp(), assignp->lhsp())
            || assignp->lhsp()->exists([](const AstLambdaArgRef*) { return true; })
            || (assignp->lhsp()->isRepeatable()
                && !assignp->lhsp()->exists([](const AstNodePreSel* selp) {
                       return !VN_IS(selp->rhsp(), Const)
                              || (selp->thsp() && !VN_IS(selp->thsp(), Const));
                   }))) {
            iterateChildren(nodep);
            return;
        }
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const readp = nodep->resultp()->unlinkFrBack();
        // Typed as the target read, without the side effects of its indices, which the type of
        // an element does not read and this visitor does not see there
        std::vector<AstNode*> effectps;
        readp->foreach([&](AstNode* np) {
            if (VN_IS(np, PostInc) || VN_IS(np, PreInc) || VN_IS(np, PostDec) || VN_IS(np, PreDec)
                || VN_IS(np, ExprStmt)) {
                effectps.push_back(np);
            }
        });
        // In reverse, so one is replaced before one it is under
        for (auto it = effectps.rbegin(); it != effectps.rend(); ++it) {
            AstNode* const np = *it;
            AstNode* const valuep = VN_IS(np, ExprStmt) ? VN_AS(np, ExprStmt)->resultp()
                                                        : VN_AS(np, NodeUniop)->lhsp();
            np->replaceWith(valuep->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(np), np);
        }
        AstVar* const varp = newTempVarp(flp, "__Vassign", readp);
        VL_DO_DANGLING(pushDeletep(readp), readp);
        nodep->resultp(new AstVarRef{flp, varp, VAccess::READ});
        iterateChildren(nodep);
        // The assignment is now the last statement, after any index evaluated before it
        AstNode* stmtp = nodep->stmtsp();
        while (stmtp->nextp()) stmtp = stmtp->nextp();
        AstAssign* const lastp = VN_AS(stmtp, Assign);
        AstNodeExpr* const rhsp = lastp->rhsp()->unlinkFrBack();
        lastp->rhsp(new AstVarRef{flp, varp, VAccess::READ});
        lastp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, rhsp});
    }
    // VISITORS -- recursion
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit LinkIncVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~LinkIncVisitor() override = default;
};

//######################################################################
// Task class functions

void V3LinkInc::linkIncrements(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { LinkIncVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("linkinc", 0, dumpTreeEitherLevel() >= 3);
}
