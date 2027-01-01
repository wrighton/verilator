// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Add temporaries, such as for premit nodes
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
// V3Premit's Transformations:
//
// Each module:
//      For each wide OP, make a a temporary variable with the wide value
//      For each deep expression, assign expression to temporary.
//
// Each display (independent transformation; here as Premit is a good point)
//      If autoflush, insert a flush
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Premit.h"

#include "V3ConstPool.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

constexpr int STATIC_CONST_MIN_WIDTH = 256;  // Minimum size to extract to static constant

//######################################################################
// Premit state, as a visitor of each AstNode

class PremitVisitor final : public VNVisitor {
    // NODE STATE
    //  AstNodeExpr::user()     -> bool.  True if iterated already
    //  AstNode::user2()        -> int.  Flags of what the tree reads.  See elementReads
    //  *::user3()              -> bool.  Used when visiting AstNodeAssign
    //  AstNodeExpr::user4()    -> int.  See notePurity
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser4InUse m_inuser4;

    // STATE - across all visitors
    VDouble0 m_extractedToConstPool;  // Statistic tracking
    VDouble0 m_temporaryVarsCreated;  // Statistic tracking
    VDouble0 m_elementReadsComputed;  // Statistic tracking

    const bool m_arrayOfContainers = hasArrayOfContainers();  // See there
    const uint64_t m_purityCntStart = VIsCached::setCntGbl();  // Purities computed before this

    // STATE - for current visit position (use VL_RESTORER)
    AstCFunc* m_cfuncp = nullptr;  // Current block
    size_t m_tmpVarCnt = 0;  // Number of temporary variables created inside a function
    AstNode* m_stmtp = nullptr;  // Current statement
    // Expression statement whose result is under visit, evaluated after its statements
    AstExprStmt* m_resultOfp = nullptr;
    bool m_assignLhs = false;  // Inside assignment lhs, don't breakup extracts
    bool m_inCons = false;  // Inside a NodeCons, so not the root of a value
    bool m_inGuarded = false;  // Inside an expression evaluated only conditionally, or only after
                               // other parts of the statement
    bool m_inOperand = false;  // Inside an operand whose statements may need its guard
    // Statements the operands under visit made before the current one, in order
    std::vector<AstNodeStmt*> m_madeps;
    size_t m_guardedEnd = 0;  // Index after the last of these that needs the guard
    bool m_marked = false;  // A marker is before the current statement, see insertBeforeStmt
    // Such markers, deleted once the function is done
    std::vector<AstNodeStmt*> m_markerps;

    // METHODS
    bool needsTemp(AstNodeExpr* nodep) {
        // Consider adding a temp for this expression.
        if (!m_stmtp) return false;  // Not under a statement
        if (nodep->user1SetOnce()) return false;  // Already processed
        if (!nodep->isWide()) return false;  // Not wide
        if (m_assignLhs) return false;  // This is an lvalue!
        // An array selected from, e.g. a queue element, is referenced in place
        if (VN_IS(nodep->firstAbovep(), ArraySel)) return false;
        return true;
    }

    void checkNode(AstNodeExpr* nodep) {
        if (needsTemp(nodep)) createTemp(nodep);
    }

    // True if the value should be in the constant pool, rather than built where it is used
    static bool useConstPool(const AstNodeExpr* nodep) {
        uint64_t width = 0;
        bool hasData = false;
        bool hasDynamic = false;
        bool hasDefault = false;  // An array default, which stands for each element not given
        // Must be a tree of constants (see AstNodeExpr::isConstantTree), which can be emitted
        const bool emittable = nodep->forall([&](const AstNodeExpr* exprp) {
            if (VN_IS(exprp, NodeCons)) {
                const AstNodeDType* const dtypep = exprp->dtypep()->skipRefp();
                // A bounded queue discards and warns on overflow, which must happen at the
                // assignment, not once when the pool is constructed
                const AstQueueDType* const queueDtypep = VN_CAST(dtypep, QueueDType);
                if (queueDtypep && queueDtypep->boundp()) return false;
                hasDynamic |= dtypep->isDynamicallySized();
                const AstConsArray* const consp = VN_CAST(exprp, ConsArray);
                hasDefault |= consp && consp->defaultp();
                return true;
            }
            const AstConst* const constp = VN_CAST(exprp, Const);
            if (!constp) return false;
            width += static_cast<uint64_t>(constp->widthWords()) * VL_EDATASIZE;
            hasData = true;
            return !constp->num().isFourState();
        });
        if (!emittable) return false;
        // Dynamically sized values allocate when built with data, so use the pool for them
        if (hasDynamic) return hasData;
        // With a default, the size of the value built at each use is that of its whole type
        if (hasDefault) {
            width = std::max(width, static_cast<uint64_t>(nodep->dtypep()->widthTotalBytes()) * 8);
        }
        return width >= static_cast<uint64_t>(STATIC_CONST_MIN_WIDTH);
    }

    // True if the design has an array whose elements may be or contain a dynamic array or queue.
    // Else there is nothing for elementReads to find.
    static bool hasArrayOfContainers() {
        for (const AstNodeDType* dtypep = v3Global.rootp()->typeTablep()->typesp(); dtypep;
             dtypep = VN_AS(dtypep->nextp(), NodeDType)) {
            const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
            if (!arrayp) continue;
            const AstNodeDType* const elemp = arrayp->subDTypep()->skipRefp();
            // An inner array is a type of its own
            if (!VN_IS(elemp, UnpackArrayDType) && !VN_IS(elemp, BasicDType)
                && !elemp->isIntegralOrPacked()) {
                return true;
            }
        }
        return false;
    }

    // Flags of what a tree reads, computed once for each node
    static constexpr int READS_KNOWN = 1;  // The other flags are valid
    static constexpr int READS_INDEXED = 2;  // An element of an array, at an index not known
    // A wide element of a dynamic array or queue which itself is such an element, as 'a[i][j]'
    static constexpr int READS_WIDE = 4;
    int elementReads(AstNode* nodep) {
        if (nodep->user2()) return nodep->user2();
        ++m_elementReadsComputed;
        int reads = READS_KNOWN;
        for (AstNode* listp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (; listp; listp = listp->nextp()) reads |= elementReads(listp);
        }
        if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
            if (!VN_IS(selp->bitp(), Const)) reads |= READS_INDEXED;
        } else if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            if (selp->isWide() && !VN_IS(selp, WordSel)
                && (selp->fromp()->user2() & READS_INDEXED)) {
                reads |= READS_WIDE;
            }
        }
        nodep->user2(reads);
        return reads;
    }
    // True if an arm of 'nodep' reads 'a[i][j]' as above. A temporary for it before the statement
    // would be read even if the condition finds 'i' out of range, so where there is no such
    // object.
    bool hasGuardedElement(AstCond* nodep) {
        if (!m_arrayOfContainers) return false;
        return (elementReads(nodep->thenp()) | elementReads(nodep->elsep())) & READS_WIDE;
    }

    AstVarRef* isRhsOfAssignToVar(AstNodeExpr* nodep) {
        // If enclosing statement is an assign
        AstNodeAssign* const assignp = VN_CAST(m_stmtp, NodeAssign);
        if (!assignp) return nullptr;
        // of which 'nodep' is the RHS of
        if (assignp->rhsp() != nodep) return nullptr;
        // and the LHS is a sipmple variable reference
        AstVarRef* const lRefp = VN_CAST(assignp->lhsp(), VarRef);
        if (!lRefp) return nullptr;
        AstVar* const varp = lRefp->varp();
        // And the RHS does not use the same variable
        if (nodep->exists([varp](const AstVarRef* refp) { return refp->varp() == varp; })) {
            return nullptr;
        }
        // Then return the LHS reference
        return lRefp;
    }

    // Create a new temporary that can hold the value of the given expression
    AstVar* newTmpFor(AstNodeExpr* nodep) {
        FileLine* const flp = nodep->fileline();
        const std::string name = "__Vtemp_" + std::to_string(++m_tmpVarCnt);
        AstVar* const varp = new AstVar{flp, VVarType::STMTTEMP, name, nodep->dtypep()};
        varp->funcLocal(true);
        varp->noReset(true);
        m_cfuncp->addVarsp(varp);
        ++m_temporaryVarsCreated;
        return varp;
    }

    AstVar* createTemp(AstNodeExpr* nodep) {
        UASSERT_OBJ(m_stmtp, nodep, "Attempting to create temporary with no insertion point");
        UINFO(4, "createTemp: " << nodep);

        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);

        FileLine* const flp = nodep->fileline();
        AstVar* varp = nullptr;

        if (useConstPool(nodep)) {
            // Extract into constant pool.
            AstVarRef* const refp = V3ConstPool::find(nodep);
            varp = refp->varp();
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            ++m_extractedToConstPool;
            // Replace node with reference to the constant pool entry
            relinker.relink(refp);
        } else {
            // Keep as local temporary.
            varp = newTmpFor(nodep);
            // Assignment to put before the referencing statement
            AstVarRef* const refp = new AstVarRef{flp, varp, VAccess::WRITE};
            const bool guarded = m_inOperand && !isHarmless(nodep);
            insertBeforeValue(new AstAssign{flp, refp, nodep}, guarded);
            // Replace node with VarRef to new Var
            relinker.relink(new AstVarRef{flp, varp, VAccess::READ});
        }

        // Return the temporary variable
        return varp;
    }

    // Insert a statement computing part of the value under visit, so before it is evaluated.
    // 'guarded' if it needs the guard of the operand under visit, see isHarmless.
    void insertBeforeValue(AstNodeStmt* stmtp, bool guarded) {
        if (m_resultOfp) {
            m_resultOfp->addStmtsp(stmtp);
        } else {
            insertBeforeStmt(stmtp, guarded);
        }
    }
    void insertBeforeStmt(AstNodeStmt* stmtp, bool guarded) {
        if (m_inOperand && !m_marked) {
            // The iteration continues at the first statement inserted, so that must not be one
            // moved under an AstIf later
            m_marked = true;
            m_markerps.push_back(new AstComment{m_stmtp->fileline(), ""});
            m_stmtp->addHereThisAsNext(m_markerps.back());
        }
        m_stmtp->addHereThisAsNext(stmtp);
        if (!m_inOperand) return;
        m_madeps.push_back(stmtp);
        if (guarded) m_guardedEnd = m_madeps.size();
    }

    void replaceWithOvrShift(AstNodeBiop* nodep) {
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
        AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
        AstNodeExpr* newp = nullptr;
        if (VN_IS(nodep, ShiftL)) {
            newp = new AstShiftLOvr{flp, lhsp, rhsp};
        } else if (VN_IS(nodep, ShiftR)) {
            newp = new AstShiftROvr{flp, lhsp, rhsp};
        } else {
            newp = new AstShiftRSOvr{flp, lhsp, rhsp};
        }
        nodep->replaceWithKeepDType(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visitShift(AstNodeBiop* nodep) {
        UINFO(4, "  ShiftFix  " << nodep);
        UASSERT_OBJ(VN_IS(nodep, ShiftL) || VN_IS(nodep, ShiftR) || VN_IS(nodep, ShiftRS), nodep,
                    "Bad case");
        // Shift larger than the width of the type (overshift) is undefined behavour in C++
        // (in practice will shift by the wrapped shift amount). These are requierd to go to
        // zero/msbs, so replacing them here.
        FileLine* const flp = nodep->fileline();
        if (const AstConst* const shiftp = VN_CAST(nodep->rhsp(), Const)) {
            // Shift amount known to be constant. If oversized shift, replace with zero/msbs.
            // Otherwise we can leave the original shifts which have better constant folding
            // than the *Ovr versions.
            const bool isOversized
                = shiftp->num().mostSetBitP1() > 32
                  || (shiftp->num().toUInt() >= static_cast<uint32_t>(nodep->width()));
            if (isOversized) {
                // If signed shift, replace with replicated MSB
                if (VN_IS(nodep, ShiftRS)) {
                    AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
                    AstNodeExpr* const msbp = new AstSel{flp, lhsp, lhsp->widthMin() - 1, 1};
                    nodep->replaceWithKeepDType(new AstExtendS{flp, msbp, nodep->width()});
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
                // Unsigned. If pure, replace with zero
                if (nodep->lhsp()->isPure()) {
                    nodep->replaceWithKeepDType(
                        new AstConst{flp, AstConst::DTyped{}, nodep->dtypep()});
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
                // Impure. Keep shift
                if (!nodep->isWide()) {
                    replaceWithOvrShift(nodep);
                    return;
                }
            }
        } else {
            // Shift amount not known at compile time. Convert to *Ovr version. Don't need to do
            // if it would use a wide operation which works correctly at runtime, or if the max
            // value of the shift amount, 2**widthMin - 1, is less than the width of the shifted
            // value. Any amount of at least 32 bits can exceed every width.
            const int amountWidth = nodep->rhsp()->widthMin();
            if (!nodep->isWide()
                && (amountWidth >= VL_IDATASIZE || nodep->width() < (1LL << amountWidth))) {
                replaceWithOvrShift(nodep);
                return;
            }
        }
        iterateChildren(nodep);
        checkNode(nodep);
    }

    static bool rhsReadsLhs(const AstNodeAssign* nodep) {
        const VNUser3InUse user3InUse;
        nodep->lhsp()->foreach([](const AstVarRef* refp) {
            if (refp->access().isWriteOrRW()) refp->varp()->user3(true);
        });
        return nodep->rhsp()->exists([](const AstVarRef* refp) {
            return refp->access().isReadOnly() && refp->varp()->user3();
        });
    }
    // Whether evaluating 'exprp' may observe an element being inserted: other than a constant or
    // the value of a variable
    static bool mayObserveInsert(const AstNodeExpr* exprp) {
        return !VN_IS(exprp, Const) && !VN_IS(exprp, VarRef);
    }
    // The positions in target 'lhsp' that C++ evaluates after an element is reached that writing
    // it may insert, of an associative array or a queue: those selecting from that element, as the
    // element is reached first. Returns whether the target is such an element, or a part of one,
    // and sets 'callr' if it is a part select, written by one call taking the value too, whose
    // arguments C++ evaluates in no set order.
    static bool insertingTarget(AstNodeExpr* lhsp, std::vector<AstNodeExpr*>& afterps,
                                bool& callr) {
        callr = VN_IS(lhsp, Sel);
        std::vector<AstNodeExpr*> posps;  // From the target down
        size_t afterCount = 0;  // Of 'posps', those above the lowest inserting element
        bool inserting = false;
        AstNodeExpr* fromp = lhsp;
        while (true) {
            if (AstSel* const selp = VN_CAST(fromp, Sel)) {
                posps.push_back(selp->lsbp());
                fromp = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(fromp, NodeSel)) {
                if (VN_IS(selp, AssocSel) || VN_IS(selp, WildcardSel) || VN_IS(selp, QueueSel)) {
                    inserting = true;
                    afterCount = posps.size();
                }
                posps.push_back(selp->bitp());
                fromp = selp->fromp();
            } else if (AstStructSel* const selp = VN_CAST(fromp, StructSel)) {
                fromp = selp->fromp();
            } else {
                break;
            }
        }
        for (size_t i = 0; i < afterCount; ++i) {
            if (mayObserveInsert(posps[i])) afterps.push_back(posps[i]);
        }
        return inserting;
    }

    // VISITORS
    void visit(AstCFunc* nodep) override {
        UASSERT_OBJ(!m_cfuncp, nodep, "Should not nest");
        VL_RESTORER(m_cfuncp);
        VL_RESTORER(m_tmpVarCnt);
        m_cfuncp = nodep;
        m_tmpVarCnt = 0;
        iterateChildren(nodep);
        for (AstNodeStmt* const markerp : m_markerps) {
            VL_DO_DANGLING(pushDeletep(markerp->unlinkFrBack()), markerp);
        }
        m_markerps.clear();
    }

    // VISITORS - Statements
#define START_STATEMENT_OR_RETURN(stmtp) \
    if (!m_cfuncp) return; \
    if ((stmtp)->user1SetOnce()) return; \
    VL_RESTORER(m_assignLhs); \
    VL_RESTORER(m_stmtp); \
    VL_RESTORER(m_resultOfp); \
    VL_RESTORER(m_inGuarded); \
    VL_RESTORER(m_inOperand); \
    VL_RESTORER(m_marked); \
    m_assignLhs = false; \
    m_inGuarded = false; \
    m_inOperand = false; \
    m_marked = false; \
    m_stmtp = (stmtp); \
    m_resultOfp = nullptr;

    void visit(AstNodeAssign* nodep) override {
        START_STATEMENT_OR_RETURN(nodep);

        if (AstCvtArrayToPacked* const packedp = VN_CAST(nodep->lhsp(), CvtArrayToPacked)) {
            // AstCvtArrayToPacked is converted to VL_PACK, which returns rvalue,
            // so it shouldn't be on the LHS. It is now replaced with unpacking of RHS.
            AstNodeExpr* const exprLhsp = packedp->fromp()->unlinkFrBack();
            packedp->replaceWith(exprLhsp);
            VL_DO_DANGLING(pushDeletep(packedp), packedp);
            AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
            nodep->rhsp(new AstCvtPackedToArray{rhsp->fileline(), rhsp, exprLhsp->dtypep()});
            nodep->dtypeFrom(exprLhsp);
        }
        // Direct assignment to a simple variable
        if (VN_IS(nodep->lhsp(), VarRef) && !AstVar::scVarRecurse(nodep->lhsp())) {
            AstNode* const rhsp = nodep->rhsp();
            // Rhs is already a var ref, so nothing to do
            if (VN_IS(rhsp, VarRef) && !AstVar::scVarRecurse(rhsp)) return;
            if (VN_IS(rhsp, Cond)) {
                // Do replace Cond on RHS, even if a simple assignment
            } else if (!VN_IS(rhsp, Const)) {
                // Don't replace the rhs, it's already a simple assignment
                rhsp->user1(true);
            } else if (rhsp->widthWords() * VL_EDATASIZE < STATIC_CONST_MIN_WIDTH) {
                // It's a small constant, so nothing to do, otherwise will be put to const pool
                return;
            }
        }

        // If the RHS reads the LHS, we need a temporary unless the update is atomic. A target that
        // writing may insert an element of is reached before the positions selecting from it, and
        // written with the value by one call if a part, whose arguments C++ evaluates in no set
        // order. So those positions and that value are evaluated first, into temporaries kept
        // from substitution, which tracks variables, not what a handle refers to, before the
        // element may be inserted, as an assignment
        // evaluates its right-hand side and its target's indices before writing
        // (IEEE 1800-2023 10.4.1).
        const bool isAtomic = VN_IS(nodep->lhsp(), VarRef) && !nodep->lhsp()->isWide();
        std::vector<AstNodeExpr*> afterps;
        bool call = false;
        const bool inserting = insertingTarget(nodep->lhsp(), afterps, call);
        const bool valueFirst = inserting && call && mayObserveInsert(nodep->rhsp());
        if (!isAtomic && (valueFirst || rhsReadsLhs(nodep))) {
            AstVar* const varp = createTemp(nodep->rhsp());
            if (inserting && call) varp->noSubst(true);
        } else {
            iterateAndNextNull(nodep->rhsp());
        }
        for (AstNodeExpr* const posp : afterps) createTemp(posp)->noSubst(true);

        m_assignLhs = true;  // Restored by VL_RESTORER in START_STATEMENT_OR_RETURN
        iterateAndNextNull(nodep->lhsp());

        // It's possible we end up with an 'a' = 'a' after expanding an AstCond
        if (AstVarRef* const rhsp = VN_CAST(nodep->rhsp(), VarRef)) {
            if (AstVarRef* const lhsp = VN_CAST(nodep->lhsp(), VarRef)) {
                if (lhsp->varp() == rhsp->varp()) {
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                }
            }
        }
    }
    void visit(AstDisplay* nodep) override {
        START_STATEMENT_OR_RETURN(nodep);
        iterateChildren(nodep);
        if (v3Global.opt.autoflush()) {
            const AstNode* searchp = nodep->nextp();
            while (searchp && VN_IS(searchp, Comment)) searchp = searchp->nextp();
            if (searchp && VN_IS(searchp, Display)
                && AstNode::sameGateTree(nodep->filep(), VN_AS(searchp, Display)->filep())) {
                // There's another display next; we can just wait to flush
            } else {
                UINFO(4, "Autoflush " << nodep);
                nodep->addNextHere(
                    new AstFFlush{nodep->fileline(),
                                  nodep->filep() ? nodep->filep()->cloneTreePure(true) : nullptr});
            }
        }
    }
    void visit(AstWriteMem* nodep) override {
        // Task lowering and scheduling put every memory dump inside a C++ function.
        UASSERT_OBJ(m_cfuncp, nodep, "Memory dump not under CFunc");
        START_STATEMENT_OR_RETURN(nodep);
        iterateChildren(nodep);
        // Memory dumps take an address, so force-aware reads need stable storage.
        // Keep temporaries created here or while visiting a wide memory expression.
        if (const AstVarRef* const refp = VN_CAST(nodep->memp(), VarRef)) {
            refp->varp()->noSubst(true);
        } else {
            createTemp(nodep->memp())->noSubst(true);
        }
    }
    void visit(AstNodeStmt* nodep) override {
        START_STATEMENT_OR_RETURN(nodep);
        iterateChildren(nodep);
    }

#undef START_STATEMENT_OR_RETURN

    // VISITORS - Expressions
    void visit(AstShiftL* nodep) override { visitShift(nodep); }
    void visit(AstShiftR* nodep) override { visitShift(nodep); }
    void visit(AstShiftRS* nodep) override { visitShift(nodep); }

    void visit(AstConst* nodep) override { checkNode(nodep); }
    void visit(AstExprStmt* nodep) override {
        iterateAndNextNull(nodep->stmtsp());
        VL_RESTORER(m_resultOfp);
        VL_RESTORER(m_inGuarded);
        m_resultOfp = nodep;
        m_inGuarded = true;
        iterate(nodep->resultp());
    }
    // Operators
    void visit(AstNodeTermop* nodep) override { checkNode(nodep); }
    void visit(AstNodeUniop* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstNodeBiop* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstRand* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstRandRNG* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstCExprUser* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        iterateChildren(nodep);
        // An element passed by reference must not be copied
        if (nodep->method().isRefElementAccess()) return;
        checkNode(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        // A ref argument binds to its actual, so the actual must not be copied to a temporary.
        // Actuals match the argument variables in order, but either list may end first
        // (e.g. DPI and trace calls pass some arguments as text, or a result is returned).
        std::vector<AstNodeExpr*> inputps;  // Actuals of input arguments
        std::vector<AstNodeExpr*> refps;  // Actuals of ref arguments
        AstNode* argp = nodep->argsp();
        AstVar* portp = nodep->funcp()->argsp();
        for (; argp && portp; argp = argp->nextp(), portp = VN_AS(portp->nextp(), Var)) {
            const VDirection dir = portp->declDirection();
            if (dir.isRef() || dir.isConstRef()) {
                argp->user1(true);
                refps.push_back(VN_AS(argp, NodeExpr));
            } else if (dir == VDirection::INPUT) {
                inputps.push_back(VN_AS(argp, NodeExpr));
            }
        }
        // An element passed by reference, or one containing it, of an associative array or a
        // queue, may be inserted by binding to it in the call, which takes the other arguments
        // too and which C++ evaluates in no set order. So that the result does not depend on the
        // C++ compiler, as the order is undefined (IEEE 1800-2023 13.5), the input arguments and
        // the indices of the elements passed by reference that may observe an element inserted,
        // reading its array or calling something with a side effect, are evaluated first, into
        // temporaries kept from substitution.
        std::unordered_set<const AstVar*> arrayps;  // Arrays an element of which may be inserted
        std::vector<AstNodeExpr*> indexps;  // Indices of the elements passed by reference
        for (AstNodeExpr* exprp : refps) {
            while (true) {
                if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                    const bool inserts = VN_IS(selp, QueueSel) ? selp->isLValue()
                                         : VN_IS(selp, AssocSel) || VN_IS(selp, WildcardSel)
                                             ? selp->writesAccessor()
                                             : false;
                    if (inserts) {
                        if (const AstNodeVarRef* const refp = VN_CAST(selp->fromp(), NodeVarRef)) {
                            arrayps.emplace(refp->varp());
                        } else if (const AstMemberRef* const memberp
                                   = VN_CAST(selp->fromp(), MemberRef)) {
                            arrayps.emplace(memberp->varp());
                        }
                    }
                    indexps.push_back(selp->bitp());
                    exprp = selp->fromp();
                } else if (AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                    exprp = selp->fromp();
                } else if (AstCMethodHard* const methodp = VN_CAST(exprp, CMethodHard)) {
                    exprp = methodp->fromp();
                } else {
                    break;
                }
            }
        }
        if (!arrayps.empty()) {
            const auto observes = [&](AstNode* exprp) {
                return !exprp->isPure() || exprp->exists([&](const AstNode* np) {
                    const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef);
                    const AstMemberRef* const memberp = VN_CAST(np, MemberRef);
                    return (refp && arrayps.count(refp->varp()))
                           || (memberp && arrayps.count(memberp->varp()));
                });
            };
            for (AstNodeExpr* const exprp : inputps) {
                if (observes(exprp)) createTemp(exprp)->noSubst(true);
            }
            for (AstNodeExpr* const exprp : indexps) {
                if (observes(exprp)) createTemp(exprp)->noSubst(true);
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstCvtArrayToPacked* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstCvtPackedToArray* nodep) override {
        // A right stream of a packed value is that value, as it does not reorder it, so needs no
        // temporary of all its bits
        if (AstStreamR* const streamp = VN_CAST(nodep->fromp(), StreamR)) {
            if (streamp->lhsp()->dtypep()->skipRefp()->isIntegralOrPacked()) {
                streamp->replaceWith(streamp->lhsp()->unlinkFrBack());
                VL_DO_DANGLING(pushDeletep(streamp), streamp);
            }
        }
        iterateChildren(nodep);
        checkNode(nodep);
        if (!VN_IS(nodep->backp(), NodeAssign)) createTemp(nodep);
    }
    void visit(AstCvtQueueToUnpack* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstCvtUnpackToQueue* nodep) override {
        iterateChildren(nodep);
        checkNode(nodep);
    }
    void visit(AstSel* nodep) override {
        iterateAndNextNull(nodep->fromp());
        {  // Only the 'from' is part of the assignment LHS
            VL_RESTORER(m_assignLhs);
            m_assignLhs = false;
            iterateAndNextNull(nodep->lsbp());
            // AstSel::widthp() must remain a constant, so not iterating
        }
        checkNode(nodep);
    }
    void visit(AstArraySel* nodep) override {
        iterateAndNextNull(nodep->fromp());
        {  // Only the 'from' is part of the assignment LHS
            VL_RESTORER(m_assignLhs);
            m_assignLhs = false;
            iterateAndNextNull(nodep->bitp());
        }
        // ArraySel are just pointer arithmetic and should never be replaced
    }
    void visit(AstNodeSel* nodep) override {
        // Associative, dynamic array, queue, wildcard and word selects
        iterateAndNextNull(nodep->fromp());
        {  // Only the 'from' is part of the assignment LHS
            VL_RESTORER(m_assignLhs);
            m_assignLhs = false;
            iterateAndNextNull(nodep->bitp());
        }
        // An element passed by reference must not be copied
        if (nodep->refPin()) return;
        checkNode(nodep);
    }
    void visit(AstNodeCons* nodep) override {
        // Only lift whole values, as editing the parts of a constant would make it non-constant
        if (!m_inCons && nodep->isConstantTree()) {
            if (m_stmtp && useConstPool(nodep)) {
                nodep->replaceWith(V3ConstPool::find(nodep));
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                ++m_extractedToConstPool;
            }
            return;
        }
        VL_RESTORER(m_inCons);
        m_inCons = true;
        iterateChildren(nodep);
    }
    // Const associative array keys are emitted as initializers, so need no temporary
    void visit(AstConsAssocItem* nodep) override {
        if (!VN_IS(nodep->keyp(), Const)) iterate(nodep->keyp());
        iterate(nodep->valuep());
    }
    void visit(AstMatchMasked* nodep) override {
        iterateChildren(nodep);
        if (!nodep->user1SetOnce()) {
            // Don't want this replicated by V3Expand
            AstVar* const varp = createTemp(nodep);
            varp->noSubst(true);  // Do not re-inline in V3Subst
        }
    }
    void visit(AstCond* nodep) override {
        // Convert AstCond to AstIf in order to avoid evaluating
        // sub-expressions in both branches unconditionally.
        if (needsTemp(nodep)
            || (m_stmtp && !m_assignLhs && !nodep->isWide() && hasGuardedElement(nodep))) {
            const bool guarded = m_inOperand && !isHarmlessCond(nodep);
            // Check if LHS variable could be used directly
            AstVarRef* const lRefp = isRhsOfAssignToVar(nodep);
            // If not, create a new temporary variable
            AstVar* varp = lRefp ? lRefp->varp() : newTmpFor(nodep);
            // Can't substitute across basic blocks
            varp->noSubst(true);
            // Statements the condition makes are before the 'if', so are of the operand under
            // visit
            if (m_inOperand && !m_resultOfp) iterateAndNextNull(nodep->condp());

            FileLine* const flp = nodep->fileline();
            // Create 'then' assignment
            AstVarRef* const thenRefp = new AstVarRef{flp, varp, VAccess::WRITE};
            if (lRefp) thenRefp->selfPointer(lRefp->selfPointer());
            AstNodeExpr* const thenExprp = nodep->thenp()->unlinkFrBack();
            AstAssign* const thenAsspp = new AstAssign{flp, thenRefp, thenExprp};
            // Create 'else' assignment
            AstVarRef* const elseRefp = new AstVarRef{flp, varp, VAccess::WRITE};
            if (lRefp) elseRefp->selfPointer(lRefp->selfPointer());
            AstNodeExpr* const elseExprp = nodep->elsep()->unlinkFrBack();
            AstAssign* const elseAsspp = new AstAssign{flp, elseRefp, elseExprp};
            // Creae 'if' and insert it before the statement
            AstNodeExpr* const condp = nodep->condp()->unlinkFrBack();
            AstIf* const ifp = new AstIf{flp, condp, thenAsspp, elseAsspp};
            insertBeforeValue(ifp, guarded);
            // Replace the AstCond with the result variable
            nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            // Splitting to multiple statements can change purity
            VIsCached::clearCacheTree();
            // Iterate the resulting assignments
            iterate(ifp);
            return;
        }
        // Else convert it where an arm makes statements that must come after the condition, as
        // '&&' and '||'
        if (!mayNeedGuard(nodep)) {
            iterateGuarded(nodep);
            return;
        }
        iterateAndNextNull(nodep->condp());
        const bool guardPure = isGuardPure(nodep, nodep->condp());
        if (guardPure && isNotedPure(nodep, 1) && isNotedPure(nodep, 2)) {
            iterateAndNextNull(nodep->thenp());
            iterateAndNextNull(nodep->elsep());
            return;
        }
        const size_t thenBegin = m_madeps.size();
        const size_t guardedEnd = m_guardedEnd;
        iterateOperand(nodep->thenp());
        const size_t elseBegin = m_madeps.size();
        iterateOperand(nodep->elsep());
        if (needsGuard(thenBegin, guardPure)) {
            FileLine* const flp = nodep->fileline();
            AstVar* const varp = newTmpFor(nodep);
            // Can't substitute across basic blocks
            varp->noSubst(true);
            AstNodeStmt* const elseStmtsp = AstNode::addNext(
                unlinkMade(elseBegin), new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                                     nodep->elsep()->unlinkFrBack()});
            AstNodeStmt* const thenStmtsp = AstNode::addNext(
                unlinkMade(thenBegin), new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                                     nodep->thenp()->unlinkFrBack()});
            insertBeforeStmt(
                new AstIf{flp, nodep->condp()->unlinkFrBack(), thenStmtsp, elseStmtsp}, true);
            nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            // Splitting to multiple statements can change purity
            VIsCached::clearCacheTree();
        }
        forgetMade(thenBegin, guardedEnd);
    }
    // Whether a statement setting a temporary to 'nodep' may come before the guard of the operand
    // it is in: it has no side effects
    static bool isHarmless(AstNodeExpr* nodep) { return nodep->isPure(); }
    // Keep of each '&&', '||' and '?:' in 'nodep' which operands have no side effects: bit N of
    // user4() for operand N, and OPERANDS_NOTED. Asked of all before a statement is inserted, as
    // each such edit makes every node forget its answer. What is pure stays so when changed here.
    static constexpr int OPERANDS_NOTED = 8;
    static void notePurity(AstNodeExpr* nodep) {
        nodep->foreach([](AstNodeExpr* exprp) {
            if (AstCond* const condp = VN_CAST(exprp, Cond)) {
                condp->user4(OPERANDS_NOTED | (condp->condp()->isPure() ? 1 : 0)
                             | (condp->thenp()->isPure() ? 2 : 0)
                             | (condp->elsep()->isPure() ? 4 : 0));
            } else if (VN_IS(exprp, LogAnd) || VN_IS(exprp, LogOr)) {
                AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
                biopp->user4(OPERANDS_NOTED | (biopp->lhsp()->isPure() ? 1 : 0)
                             | (biopp->rhsp()->isPure() ? 2 : 0));
            }
        });
    }
    static bool isNotedPure(const AstNodeExpr* nodep, int operand) {
        return nodep->user4() & (1 << operand);
    }
    // Whether the first operand of 'nodep', once iterated, has no side effects: where it had, it
    // still does unless converted. Asking it again would walk all of a chain at each operator.
    static bool isGuardPure(const AstNodeExpr* nodep, const AstNodeExpr* guardp) {
        return isNotedPure(nodep, 0) || VN_IS(guardp, VarRef);
    }
    static bool isHarmlessCond(AstCond* nodep) {
        if (!nodep->user4()) return isHarmless(nodep);
        return isNotedPure(nodep, 0) && isNotedPure(nodep, 1) && isNotedPure(nodep, 2);
    }
    // Whether statements an operand of '&&', '||' or '?:' 'nodep' makes may need its guard. Not in
    // a guarded expression, as the statements would be evaluated outside of its guard.
    bool mayNeedGuard(AstNodeExpr* nodep) {
        if (!m_stmtp || m_inGuarded) return false;
        if (nodep->user4()) return true;
        if (isHarmless(nodep)) return false;
        notePurity(nodep);
        return true;
    }
    // Iterate a guarded expression, or one with no operand that needs its guard
    void iterateGuarded(AstNodeExpr* nodep) {
        VL_RESTORER(m_inGuarded);
        m_inGuarded = true;
        iterateChildren(nodep);
    }
    void iterateOperand(AstNodeExpr* nodep) {
        VL_RESTORER(m_inOperand);
        m_inOperand = true;
        iterateAndNextNull(nodep);
    }
    // Whether the statements made since 'begin' must come after the guard of the operand making
    // them: any where the guard has side effects, which may change what they read
    bool needsGuard(size_t begin, bool guardPure) const {
        return guardPure ? m_guardedEnd > begin : m_madeps.size() > begin;
    }
    // Unlink the statements made since 'begin'
    AstNodeStmt* unlinkMade(size_t begin) {
        AstNodeStmt* stmtsp = nullptr;
        for (size_t i = begin; i < m_madeps.size(); ++i) {
            stmtsp = AstNode::addNext(stmtsp, m_madeps[i]->unlinkFrBack());
        }
        m_madeps.resize(begin);
        return stmtsp;
    }
    // Forget the statements made since 'begin', unless in an operand of another operator
    void forgetMade(size_t begin, size_t guardedEnd) {
        if (m_inOperand) return;
        m_madeps.resize(begin);
        m_guardedEnd = guardedEnd;
    }
    // Convert '&&' and '||' whose right operand makes statements, as for its temporaries, that
    // must come after the left operand (see needsGuard) to an AstIf, so they run only after it and
    // when it does not decide the result; C++ evaluates the operand itself only then already.
    void visitLogAndOr(AstNodeBiop* nodep, const bool isAnd) {
        if (!mayNeedGuard(nodep)) {
            iterateGuarded(nodep);
            return;
        }
        iterateAndNextNull(nodep->lhsp());
        const bool guardPure = isGuardPure(nodep, nodep->lhsp());
        if (guardPure && isNotedPure(nodep, 1)) {
            iterateAndNextNull(nodep->rhsp());
            return;
        }
        const size_t begin = m_madeps.size();
        const size_t guardedEnd = m_guardedEnd;
        iterateOperand(nodep->rhsp());
        if (needsGuard(begin, guardPure)) {
            FileLine* const flp = nodep->fileline();
            AstVar* const varp = newTmpFor(nodep);
            // Can't substitute across basic blocks
            varp->noSubst(true);
            AstNodeExpr* condp = new AstVarRef{flp, varp, VAccess::READ};
            if (!isAnd) condp = new AstLogNot{flp, condp};
            AstNodeStmt* const rhsStmtsp = AstNode::addNext(
                unlinkMade(begin), new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                                 nodep->rhsp()->unlinkFrBack()});
            insertBeforeStmt(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                           nodep->lhsp()->unlinkFrBack()},
                             false);
            insertBeforeStmt(new AstIf{flp, condp, rhsStmtsp}, true);
            nodep->replaceWith(new AstVarRef{flp, varp, VAccess::READ});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            // Splitting to multiple statements can change purity
            VIsCached::clearCacheTree();
        }
        forgetMade(begin, guardedEnd);
    }
    void visit(AstLogAnd* nodep) override { visitLogAndOr(nodep, true); }
    void visit(AstLogOr* nodep) override { visitLogAndOr(nodep, false); }
    void visit(AstSFormatF* nodep) override {
        iterateChildren(nodep);
        // Any strings sent to a display must be var of string data type,
        // to avoid passing a pointer to a temporary.
        AstNodeExpr* exprsp = nodep->exprsp();
        if (nodep->exprFormat()) {
            exprsp = VN_AS(exprsp->nextp(), NodeExpr);
            for (AstNode* const argp : VNList<AstNode>{exprsp}) {
                const AstSFormatArg* const fargp = VN_CAST(argp, SFormatArg);
                if (fargp && fargp->formatAttr().isEnum()) {
                    // Evaluate the format before materializing enum arguments.
                    AstVar* const varp = createTemp(nodep->exprsp());
                    varp->noSubst(true);
                    break;
                }
            }
        }
        for (AstNodeExpr* const argp : VNList<AstNodeExpr>{exprsp}) {
            AstSFormatArg* const fargp = VN_CAST(argp, SFormatArg);
            AstNodeExpr* const subargp = fargp ? fargp->exprp() : argp;
            if (fargp && fargp->formatAttr().isEnum()) {
                // The name lookup must see the same value as the numeric argument.
                AstVar* const valueVarp = createTemp(subargp);
                valueVarp->noSubst(true);
                if (!VN_IS(fargp->namep(), VarRef)) {
                    AstVar* const nameVarp = createTemp(fargp->namep());
                    nameVarp->noSubst(true);
                }
                continue;
            }
            // Must avoid taking address of rvalue, so even Const needs a temp
            if (subargp->isString() && !VN_IS(subargp, VarRef)) {
                AstVar* const varp = createTemp(subargp);
                // Do not remove VarRefs to this in V3Const
                varp->noSubst(true);
            }
        }
    }

    //--------------------
    // Default: Just iterate
    void visit(AstVar*) override {}  // Don't hit varrefs under vars
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit PremitVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~PremitVisitor() override {
        V3Stats::addStat("Optimizations, Prelim extracted value to ConstPool",
                         m_extractedToConstPool);
        V3Stats::addStat("Optimizations, Prelim purities computed",
                         VIsCached::setCntGbl() - m_purityCntStart);
        V3Stats::addStat("Optimizations, Prelim temporary variables created",
                         m_temporaryVarsCreated);
        V3Stats::addStat("Optimizations, Prelim element reads computed", m_elementReadsComputed);
    }
};

//######################################################################
// Premit class functions

void V3Premit::premitAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { PremitVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("premit", 0, dumpTreeEitherLevel() >= 3);
}
