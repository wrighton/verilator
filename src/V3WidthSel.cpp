// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Expression width calculations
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
// V3WidthSel's Transformations:
//      Top down traversal:
//          Replace SELPLUS/SELMINUS with SEL
//          Replace SELEXTRACT with SEL
//          Replace SELBIT with SEL or ARRAYSEL
//
// This code was once in V3LinkResolve, but ascending bit range vectors won't
// work that early.  It was considered for V3Width and V3Param, but is
// fairly ugly both places as the nodes change in too strongly
// interconnected ways.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Const.h"
#include "V3Width.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Width state, as a visitor of each AstNode

class WidthSelVisitor final : public VNVisitor {
    // A 32-bit position wraps modulo this
    static constexpr int64_t WRAP = 1LL << 32;
    // Largest scale of an element whose positions are bounded
    static constexpr uint32_t MAX_BOUNDED_SCALE = 1U << 20;
    // IMPORTANT
    //**** This is not a normal visitor, in that all iteration is instead
    //  done by the caller (V3Width).  This avoids duplicating much of the
    //  complicated GenCase/GenFor/Cell/Function call logic that all depends
    //  on if widthing top-down or just for parameters.
#define iterateChildren DO_NOT_iterateChildern_IN_V3WidthSel

    // STATE
    const bool m_padQueue;  // A queue slice keeps a constant size, as streamed by with[]

    // METHODS

    // Value of constant slice position 'constp', and whether it has one as a 64-bit int
    static std::pair<bool, int64_t> slicePosition(const AstConst* constp) {
        const V3Number& num = constp->num();
        if (num.isFourState() || constp->width() > VL_QUADSIZE) return {false, 0};
        if (constp->width() == VL_IDATASIZE) return {true, num.toSInt()};
        if (constp->isSigned()) return {true, num.toSQuad()};
        const uint64_t value = num.toUQuad();
        if (value > static_cast<uint64_t>(std::numeric_limits<int64_t>::max())) return {false, 0};
        return {true, static_cast<int64_t>(value)};
    }
    // Whether 'nodep' is a known constant position, so a slice it bounds can have a constant size
    static bool isConstPosition(const AstNode* nodep) {
        const AstConst* const constp = VN_CAST(nodep, Const);
        return constp && !constp->num().isFourState();
    }
    // Size of the slice from constant position lsbp to msbp, or nullptr if it is empty or not
    // a 32-bit int
    static AstConst* newSliceSizep(const AstConst* lsbp, const AstConst* msbp) {
        const std::pair<bool, int64_t> lsb = slicePosition(lsbp);
        const std::pair<bool, int64_t> msb = slicePosition(msbp);
        if (!lsb.first || !msb.first || msb.second < lsb.second) return nullptr;
        const uint64_t size
            = static_cast<uint64_t>(msb.second) - static_cast<uint64_t>(lsb.second) + 1;
        if (size > static_cast<uint64_t>(std::numeric_limits<int32_t>::max())) return nullptr;
        return new AstConst{lsbp->fileline(), AstConst::Signed32{}, static_cast<int32_t>(size)};
    }

    void checkConstantOrReplace(AstNode* nodep, const string& message) {
        // See also V3Width::checkConstantOrReplace
        // Note can't call V3Const::constifyParam(nodep) here, as constify may change nodep on us!
        if (!VN_IS(nodep, Const)) {
            nodep->v3error(message);
            nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::Unsized32{}, 1});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }

    // RETURN TYPE
    struct FromData final {
        AstNodeDType* const m_errp;  // Node that was found, for error reporting if not known type
        AstNodeDType* const m_dtypep;  // Data type for the 'from' slice
        VNumRange m_fromRange;  // Numeric range bounds for the 'from' slice
        FromData(AstNodeDType* errp, AstNodeDType* dtypep, const VNumRange& fromRange)
            : m_errp{errp}
            , m_dtypep{dtypep}
            , m_fromRange{fromRange} {}
        ~FromData() = default;
    };
    static FromData fromDataForArray(AstNode* nodep, AstNode* basefromp) {
        // What is the data type and information for this SEL-ish's from()?
        UINFO(9, "  fromData start ddtypep = " << basefromp);
        VNumRange fromRange;  // constructs to isRanged(false)
        UASSERT_OBJ(basefromp && basefromp->dtypep(), nodep, "Select with no from dtype");
        AstNodeDType* const ddtypep = basefromp->dtypep()->skipRefp();
        AstNodeDType* const errp = ddtypep;
        UINFO(9, "  fromData.ddtypep = " << ddtypep);
        if (const AstNodeArrayDType* const adtypep = VN_CAST(ddtypep, NodeArrayDType)) {
            fromRange = adtypep->declRange();
        } else if (VN_IS(ddtypep, AssocArrayDType)) {
        } else if (VN_IS(ddtypep, WildcardArrayDType)) {
        } else if (VN_IS(ddtypep, DynArrayDType)) {
        } else if (VN_IS(ddtypep, QueueDType)) {
        } else if (const AstNodeUOrStructDType* const adtypep
                   = VN_CAST(ddtypep, NodeUOrStructDType)) {
            fromRange = adtypep->declRange();
        } else if (const AstBasicDType* const adtypep = VN_CAST(ddtypep, BasicDType)) {
            if (adtypep->isString() && VN_IS(nodep, SelBit)) {
            } else if (adtypep->isRanged()) {
                UASSERT_OBJ(
                    !(adtypep->rangep()
                      && (!VN_IS(adtypep->rangep()->leftp(), Const)
                          || !VN_IS(adtypep->rangep()->rightp(), Const))),
                    nodep,
                    "Non-constant variable range; errored earlier");  // in constifyParam(bfdtypep)
                fromRange = adtypep->declRange();
            } else {
                nodep->v3error("Illegal bit or array select; type does not have a bit range, or "
                               << "bad dimension: data type is " << errp->prettyDTypeNameQ());
            }
        } else {
            nodep->v3error("Illegal bit or array select; type already selected, or bad dimension: "
                           << "data type is " << errp->prettyDTypeNameQ());
        }
        return FromData(errp, ddtypep, fromRange);
    }

    AstNodeExpr* newSubNeg(AstNodeExpr* lhsp, int32_t rhs, bool signedRhs = false) {
        // Return lhs-rhs, but if rhs is negative use an add, so we won't
        // have to deal with signed math and related 32bit sign extension problems
        if (rhs == 0) {
            return lhsp;
        } else if (VN_IS(lhsp, Const)) {
            // Optional vs just making add/sub below, but saves constification some work
            // At least 32 bits, as V3Width makes the add/sub below, so the result does not wrap
            const int width = std::max(lhsp->width(), 32);
            const V3Number& lhsNum = VN_AS(lhsp, Const)->num();
            V3Number lhsExtNum{lhsp, width};
            if (lhsp->isSigned()) {
                lhsExtNum.opExtendS(lhsNum, lhsNum.width());
            } else {
                lhsExtNum.opAssign(lhsNum);
            }
            V3Number rhsNum{lhsp, width};
            rhsNum.opExtendS(V3Number(lhsp, 32, rhs), 32);
            V3Number num{lhsp, width};
            num.opSub(lhsExtNum, rhsNum);
            num.isSigned(lhsp->isSigned());
            return new AstConst{lhsp->fileline(), num};
        }
        // Unsized, as a literal; a signed constant sign extends a narrower signed lhs
        if (signedRhs && rhs == std::numeric_limits<int32_t>::min()) {
            // The most negative int has no signed magnitude, so subtract it, sign extended to a
            // wider lhs
            V3Number bound{lhsp, 32, static_cast<uint32_t>(rhs)};
            bound.width(32, false);
            bound.isSigned(true);
            AstNodeExpr* const newp
                = new AstSub{lhsp->fileline(), lhsp, new AstConst{lhsp->fileline(), bound}};
            newp->dtypeFrom(lhsp);
            return newp;
        }
        // Negated in 64 bits, as a low bound may be the most negative int
        V3Number offset{lhsp, 32,
                        static_cast<uint32_t>(rhs < 0 ? -static_cast<int64_t>(rhs) : rhs)};
        offset.width(32, false);
        offset.isSigned(signedRhs);
        AstConst* const offsetp = new AstConst{lhsp->fileline(), offset};
        if (rhs > 0) {
            AstNodeExpr* const newp = new AstSub{lhsp->fileline(), lhsp, offsetp};
            // We must make sure sub gets sign of original value, not from the constant
            newp->dtypeFrom(lhsp);
            return newp;
        } else {  // rhs < 0;
            AstNodeExpr* const newp = new AstAdd{lhsp->fileline(), lhsp, offsetp};
            // We must make sure sub gets sign of original value, not from the constant
            newp->dtypeFrom(lhsp);
            return newp;
        }
    }
    // Return the position of a packed select at an index with X or Z bits, which selects no bit
    // (IEEE 1800-2023 11.5.1): one far above the value. The caller deletes the index.
    static AstNodeExpr* newUnknownPosition(const AstConst* indexp) {
        return new AstConst{indexp->fileline(), AstConst::WidthedValue{}, VL_IDATASIZE,
                            0xffffffffU};
    }
    // The constant value of parameter 'refp', else nullptr
    static AstConst* paramValuep(AstVarRef* refp) {
        if (!refp->varp()->isParam()) return nullptr;
        return VN_CAST(refp->varp()->valuep(), Const);
    }
    // Return constant index 'indexp' as its value, if a parameter in it has X or Z bits, so that
    // it selects nothing also when no V3Const pass folds it first (-fno-const-before-dfg) if the
    // value has X or Z bits. The value is folded on a copy with the values of its parameters,
    // which keep their Z bits, e.g. for case equality (IEEE 1800-2023 11.4.5); its Z bits are
    // then made X, as an index takes them alike and V3Tristate would take them for tristate. An
    // index that also reads a variable, or does not fold, is kept.
    AstNodeExpr* newUnknownParamsFolded(AstNodeExpr* indexp) {
        bool unknown = false;
        bool constant = indexp->isPure();
        indexp->foreach([&](AstNodeVarRef* refp) {
            AstVarRef* const varRefp = VN_CAST(refp, VarRef);
            const AstConst* const valuep = varRefp ? paramValuep(varRefp) : nullptr;
            if (!valuep) {
                constant = false;
            } else if (valuep->num().isFourState()) {
                unknown = true;
            }
        });
        if (!unknown || !constant) return indexp;
        AstNodeExpr* clonep = indexp->cloneTree(false);
        std::vector<AstVarRef*> refps;
        clonep->foreach([&](AstVarRef* refp) { refps.push_back(refp); });
        for (AstVarRef* const refp : refps) {
            AstConst* const newp = paramValuep(refp)->cloneTree(false);
            if (refp == clonep) {
                clonep = newp;
            } else {
                refp->replaceWith(newp);
            }
            VL_DO_DANGLING(refp->deleteTree(), refp);
        }
        clonep = V3Const::constifyEdit(clonep);
        AstConst* const constp = VN_CAST(clonep, Const);
        if (!constp) {
            VL_DO_DANGLING(clonep->deleteTree(), clonep);
            return indexp;
        }
        for (int bit = 0; bit < constp->width(); ++bit) {
            if (constp->num().bitIsZ(bit)) constp->num().setBit(bit, 'x');
        }
        VL_DO_DANGLING(pushDeletep(indexp), indexp);
        return constp;
    }
    // A select at an index with X or Z bits, out of range, is not reported as such
    static void unknownIndexNoSelRange(AstNode* nodep, const AstNodeExpr* indexp) {
        const AstConst* const constp = VN_CAST(indexp, Const);
        if (!constp || !constp->num().isFourState()) return;
        FileLine* const flp = new FileLine{nodep->fileline()};
        flp->warnOff(V3ErrorCode::SELRANGE, true);
        nodep->fileline(flp);
    }
    // Return an unsigned index one bit wider
    static AstNodeExpr* newIndexExtendp(AstNodeExpr* indexp) {
        // Adding the offset of a negative low bound to an index near its maximum would
        // wrap to a valid element. A narrower index is added at 32 bits, so cannot wrap.
        AstConst* const constp = VN_CAST(indexp, Const);
        if (!constp) return new AstExtend{indexp->fileline(), indexp, indexp->width() + 1};
        // Still a constant, for the SELRANGE check. The caller deletes the unlinked index.
        V3Number num{constp, constp->width() + 1};
        num.opAssign(constp->num());
        return new AstConst{constp->fileline(), num};
    }
    // Return an index to subtract 'offset' from, which can't wrap to a valid element
    AstNodeExpr* newOffsetIndex(AstNodeExpr* indexp, int32_t offset) {
        if (offset < 0 && !indexp->isSigned() && indexp->width() >= VL_IDATASIZE) {
            return newIndexExtendp(indexp);
        }
        return newSelfDeterminedIndex(indexp);
    }
    AstNodeExpr* newSubNeg(int32_t lhs, AstNodeExpr* rhsp) {
        // Return lhs-rhs
        // We must make sure sub gets sign of original value
        AstNodeExpr* const newp = new AstSub{
            rhsp->fileline(), new AstConst(rhsp->fileline(), AstConst::Unsized32{}, lhs), rhsp};
        newp->dtypeFrom(rhsp);  // Important as AstSub default is lhs's sign
        return newp;
    }

    AstNodeExpr* newSubLsbOf(AstNodeExpr* underp, const VNumRange& fromRange) {
        // Account for a variable's LSB in bit selections
        // Will likely become SUB(underp, lsb_of_signal).
        // Don't report WIDTH warnings etc here, as may be inside a
        // generate branch that will be deleted.
        // SUB #'s Not needed when LSB==0 and MSB>=0 (ie [0:-13] must still get added!)
        if (!fromRange.ranged()) {
            // vector without range, or 0 lsb is ok, for example a INTEGER x; y = x[21:0];
            return underp;
        } else {
            if (fromRange.ascending()) {
                // reg [1:3] was swapped to [3:1] (lsbEndianedp==3) and needs a SUB(3,under)
                return newSubNeg(fromRange.hi(), underp);
            } else {
                // reg [3:1] needs a SUB(under,1)
                return newSubNeg(underp, fromRange.lo());
            }
        }
    }
    AstNodeExpr* newMulConst(FileLine* fl, uint32_t elwidth, AstNodeExpr* indexp) {
        AstNodeExpr* extendp;
        const int widthMin = std::max(V3Number::log2b(elwidth) + 1, indexp->widthMin());
        if (indexp->width() > 32) {
            extendp = new AstSel{fl, indexp, 0, 32, widthMin};
        } else {
            extendp = new AstExtend{fl, indexp, 32, widthMin};
        }
        AstNodeExpr* const mulp
            = new AstMul{fl, new AstConst{fl, AstConst::Unsized32{}, elwidth},
                         // Extend needed as index might be e.g. 3 bits but constant e.g. 5 bits
                         extendp};
        return mulp;
    }

    // Return self-determined index 'indexp' as a value of 'toWidth' bits, extended as signed if
    // 'isSigned'. The extension, or cast, is a boundary that keeps the index's own arithmetic at
    // its width and signedness, which the width pass would otherwise take from around it.
    static AstNodeExpr* newWidenedIndex(AstNodeExpr* indexp, int toWidth, bool isSigned) {
        if (indexp->width() == toWidth && isSigned == indexp->isSigned() && !isOperator(indexp)) {
            return indexp;
        }
        AstNodeExpr* extendp;
        if (indexp->width() == toWidth) {
            // A cast to the signedness, as an extension must widen
            if (isSigned) {
                extendp = new AstSigned{indexp->fileline(), indexp};
            } else {
                extendp = new AstUnsigned{indexp->fileline(), indexp};
            }
        } else if (isSigned) {
            extendp = new AstExtendS{indexp->fileline(), indexp, toWidth};
        } else {
            extendp = new AstExtend{indexp->fileline(), indexp, toWidth};
        }
        extendp->dtypeSetLogicSized(toWidth, VSigning::fromBool(isSigned));
        return extendp;
    }
    // Whether 'nodep' is an operator, which takes its width and signedness from around it
    static bool isOperator(const AstNodeExpr* nodep) {
        return VN_IS(nodep, NodeUniop) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop);
    }
    // Return index 'indexp', extended to an integer as it is signed if it is an operator narrower
    // than one. The index is self-determined (IEEE 1800-2023 11.5.1), so the 32-bit subtraction
    // of an array's low bound from it must not widen its own arithmetic.
    static AstNodeExpr* newSelfDeterminedIndex(AstNodeExpr* indexp) {
        if (!isOperator(indexp) || indexp->width() >= VL_IDATASIZE) return indexp;
        return newWidenedIndex(indexp, VL_IDATASIZE, indexp->isSigned());
    }
    // Return index 'indexp' of a queue or dynamic array, extended to an integer as it is signed,
    // as later passes may replace it with an expression of another signedness
    static AstNodeExpr* newQueueIndex(AstNodeExpr* indexp) {
        if (indexp->width() >= VL_IDATASIZE) return indexp;
        return newWidenedIndex(indexp, VL_IDATASIZE, indexp->isSigned());
    }
    // Whether index 'indexp' is read as signed. An index of up to 32 bits is an integer, so a
    // 32-bit unsigned index with its top bit set is negative, as other simulators take it.
    static bool indexSigned(const AstNodeExpr* indexp) {
        return indexp->isSigned() || indexp->width() == VL_IDATASIZE;
    }

    // Return the bit position of 'indexp' in a packed select of 'width' bits: 'addend' minus
    // 'indexp' if 'negate', else 'indexp' plus 'addend', times 'scale'. A non-constant position
    // is signed like its index, and computed in 64 or more bits if 32-bit arithmetic could wrap
    // it into the selected value, so that V3Unknown's bounds check sees where it selects.
    AstNodeExpr* newPosition(AstNodeExpr* indexp, bool negate, int64_t addend, uint32_t scale,
                             int width, bool partSelect = false) {
        FileLine* const flp = indexp->fileline();
        if (const AstConst* const constp = VN_CAST(indexp, Const)) {
            // The caller deletes the unused index
            if (!constp->num().isFourState()) {
                return newConstPosition(constp, negate, addend, scale);
            }
            return newUnknownPosition(constp);
        }
        int64_t lo = 0;
        int64_t hi = 0;
        const bool bounded = positionBounds(indexp, negate, addend, scale, lo, hi);
        const bool wide = !bounded || hi >= WRAP || lo <= -WRAP + width;
        // A part-select from an unsigned index may start below the value, which a reader of its
        // bits in range needs to tell from a large position
        const bool isSigned = indexSigned(indexp) || (partSelect && (!bounded || lo < 0));
        // The 32-bit arithmetic below needs the addend and its negation as integers
        const bool addendFits = addend > std::numeric_limits<int32_t>::min()
                                && addend <= std::numeric_limits<int32_t>::max();
        if (VN_IS(indexp, Const) || (!isSigned && !wide && addendFits)) {
            AstNodeExpr* const widenedp
                = newWidenedIndex(indexp, indexp->width(), indexSigned(indexp));
            AstNodeExpr* posp = negate ? newSubNeg(static_cast<int32_t>(addend), widenedp)
                                       : newSubNeg(widenedp, static_cast<int32_t>(-addend));
            if (scale != 1) posp = newMulConst(flp, scale, posp);
            return posp;
        }
        if (!negate && addend == 0 && scale == 1 && isSigned == indexp->isSigned()) {
            // A narrower signed index is an integer, so a negative one stays out of range
            if (isSigned && indexp->width() < VL_IDATASIZE) {
                return newWidenedIndex(indexp, VL_IDATASIZE, indexSigned(indexp));
            }
            return indexp;
        }
        // A signed bit position wraps in 32 bits only far out of range, where it stays; a
        // part-select tells a position below the value by its sign, so needs its whole range as an
        // integer
        const bool fitsInt = (indexSigned(indexp) && !partSelect)
                             || (bounded && lo >= std::numeric_limits<int32_t>::min()
                                 && hi <= std::numeric_limits<int32_t>::max());
        const int posWidth = !wide && fitsInt
                                 ? VL_IDATASIZE
                                 : std::max(VL_QUADSIZE, std::max(indexp->width(), 33) + 2
                                                             + V3Number::log2b(scale) + 1);
        // Unsized, so the arithmetic widens to it without warning, as with an integer
        const auto newConst = [flp, posWidth, isSigned](int64_t value) {
            V3Number quad{flp, VL_QUADSIZE, 0};
            quad.setQuad(static_cast<uint64_t>(value));
            quad.isSigned(true);
            V3Number num{flp, posWidth, 0};
            num.opExtendS(quad, VL_QUADSIZE);
            num.isSigned(isSigned);
            num.width(posWidth, false);
            return new AstConst{flp, num};
        };
        AstNodeExpr* posp = newWidenedIndex(indexp, posWidth, indexSigned(indexp));
        // An unsigned index of a part-select below the value is made signed after extending
        if (isSigned && posp != indexp) posp->dtypeSetLogicSized(posWidth, VSigning::SIGNED);
        if (negate) {
            posp = new AstSub{flp, newConst(addend), posp};
        } else if (addend > 0) {
            posp = new AstAdd{flp, posp, newConst(addend)};
        } else if (addend < 0) {
            posp = new AstSub{flp, posp, newConst(-addend)};
        }
        if (scale != 1) {
            posp = new AstMul{flp, newConst(scale), posp};
            posp->dtypeSetLogicSized(posWidth, VSigning::fromBool(isSigned));
        }
        return posp;
    }
    // Return the position of constant index 'constp', as newPosition describes, computed exactly.
    // A non-negative position under 2^31 of an element is scaled after; an unsigned position
    // keeps the index's width if it fits there and that is at most 32 bits, else takes 32 bits;
    // a negative integer one is in 32 bits. One far above any value, or below the integers, is
    // given as is, wider than an integer, all out of range.
    AstNodeExpr* newConstPosition(const AstConst* constp, bool negate, int64_t addend,
                                  uint32_t scale) {
        FileLine* const flp = constp->fileline();
        const int indexWidth = constp->width();
        // Wide enough for any such position
        const int posWidth
            = std::max(indexWidth, VL_IDATASIZE + 1) + 2 + V3Number::log2b(scale) + 1;
        const auto newNum = [flp, posWidth](int64_t value) {
            V3Number quad{flp, VL_QUADSIZE, 0};
            quad.setQuad(static_cast<uint64_t>(value));
            V3Number num{flp, posWidth, 0};
            num.opExtendS(quad, VL_QUADSIZE);
            return num;
        };
        V3Number index{flp, posWidth, 0};
        if (indexSigned(constp)) {
            index.opExtendS(constp->num(), indexWidth);
        } else {
            index.opAssign(constp->num());
        }
        V3Number offset{flp, posWidth, 0};
        if (negate) {
            offset.opSub(newNum(addend), index);
        } else {
            offset.opAdd(index, newNum(addend));
        }
        V3Number pos{flp, posWidth, 0};
        pos.opMul(offset, newNum(scale));
        pos.isSigned(true);
        const uint32_t posBits = pos.isNegative() ? 0 : pos.mostSetBitP1();
        // V3Width reports a position far above any value, or below the integers, as it is, then
        // reads it as an integer out of range
        V3Number farAbove{flp, 1, 0};
        farAbove.opGteS(pos, newNum(AstSel::FAR_POSITION));
        V3Number belowInt{flp, 1, 0};
        belowInt.opLtS(pos, newNum(std::numeric_limits<int32_t>::min()));
        if (farAbove.isNeqZero() || belowInt.isNeqZero()) return new AstConst{flp, pos};
        if (scale != 1 && !pos.isNegative() && posBits < static_cast<uint32_t>(VL_IDATASIZE)) {
            // An element in or above range, scaled without wrapping, as V3Const reports it
            return newMulConst(flp, scale,
                               new AstConst{flp, AstConst::WidthedValue{}, VL_IDATASIZE,
                                            static_cast<uint32_t>(offset.toUQuad())});
        }
        if (!pos.isNegative() && posBits <= static_cast<uint32_t>(indexWidth)
            && indexWidth <= VL_IDATASIZE) {
            V3Number num{flp, indexWidth, 0};
            num.opAssign(pos);
            return new AstConst{flp, num};
        }
        if (!pos.isNegative() && posBits <= VL_IDATASIZE) {
            return new AstConst{flp, AstConst::WidthedValue{}, VL_IDATASIZE,
                                static_cast<uint32_t>(pos.toUQuad())};
        }
        // A negative integer, as later passes read a constant position
        UASSERT_OBJ(pos.isNegative(), constp, "Constant position not handled above");
        V3Number num{flp, VL_IDATASIZE, 0};
        num.opAssign(pos);
        num.isSigned(true);
        return new AstConst{flp, num};
    }
    // Whether a position as newPosition describes may wrap, in 32 bits, from out of range into
    // a value of 'width' bits
    static bool positionMayWrap(const AstNodeExpr* indexp, bool negate, int64_t addend,
                                uint32_t scale, int width) {
        int64_t lo = 0;
        int64_t hi = 0;
        if (!positionBounds(indexp, negate, addend, scale, lo, hi)) return true;
        return hi >= WRAP || lo <= -WRAP + width;
    }
    // Set the bounds of a position as newPosition describes, unless its index is too wide or
    // its scale too large to be worth it
    static bool positionBounds(const AstNodeExpr* indexp, bool negate, int64_t addend,
                               uint32_t scale, int64_t& lo, int64_t& hi) {
        if (indexp->width() > VL_IDATASIZE || scale > MAX_BOUNDED_SCALE) return false;
        const int64_t indexMin = indexSigned(indexp) ? -(1LL << (indexp->width() - 1)) : 0;
        const int64_t indexMax = indexSigned(indexp) ? (1LL << (indexp->width() - 1)) - 1
                                                     : (1LL << indexp->width()) - 1;
        lo = (negate ? addend - indexMax : indexMin + addend) * scale;
        hi = (negate ? addend - indexMin : indexMax + addend) * scale;
        return true;
    }

    // Return the bit position of element 'indexp' of 'scale' bits in a packed range 'fromRange'
    // of 'width' bits. An index of up to 32 bits whose position could wrap, or is signed, takes
    // its offset from the low end of the range modulo its width, unsigned, if it can hold every
    // index in range: this maps the indices it can hold one to one onto offsets, and those in
    // range onto the offsets in range, so only the scaling needs checking.
    AstNodeExpr* newElementPosition(AstNodeExpr* indexp, const VNumRange& fromRange,
                                    uint32_t scale, int width) {
        const bool negate = fromRange.ascending();
        // Widened before negating, as the bound may be the most negative integer
        const int64_t addend = negate ? int64_t{fromRange.hi()} : -int64_t{fromRange.lo()};
        const int indexWidth = indexp->width();
        if (VN_IS(indexp, Const) || indexWidth > VL_IDATASIZE
            || (!indexSigned(indexp) && !positionMayWrap(indexp, negate, addend, scale, width))) {
            return newPosition(indexp, negate, addend, scale, width);
        }
        const int64_t indexMin = indexSigned(indexp) ? -(1LL << (indexWidth - 1)) : 0;
        const int64_t indexMax
            = indexSigned(indexp) ? (1LL << (indexWidth - 1)) - 1 : (1LL << indexWidth) - 1;
        // Scaling may wrap, unless the offset is first checked in range, which needs it twice
        const bool mayWrap = scale != 1 && indexWidth + V3Number::log2b(scale) + 1 > VL_IDATASIZE;
        // The index must be able to hold every index in range
        if (fromRange.lo() < indexMin || fromRange.hi() > indexMax
            || (mayWrap && !indexp->isRepeatable())) {
            return newPosition(indexp, negate, addend, scale, width);
        }
        // The end of the range the offset counts from
        const int64_t base = negate ? fromRange.hi() : fromRange.lo();
        FileLine* const flp = indexp->fileline();
        const auto newConst = [flp](int constWidth, uint64_t value) {
            V3Number num{flp, constWidth, 0};
            num.setQuad(value);
            return new AstConst{flp, num};
        };
        // The arithmetic and comparisons below are unsigned whatever the index's signedness
        AstNodeExpr* offsetp = newWidenedIndex(indexp, indexWidth, indexSigned(indexp));
        if (negate || base != 0) {
            offsetp = negate ? new AstSub{flp, newConst(indexWidth, static_cast<uint64_t>(base)),
                                          offsetp}
                             : new AstSub{flp, offsetp,
                                          newConst(indexWidth, static_cast<uint64_t>(base))};
            offsetp->dtypeSetLogicSized(indexWidth, VSigning::UNSIGNED);
        }
        AstNodeExpr* posp = mayWrap ? offsetp->cloneTreePure(false) : offsetp;
        if (indexWidth < VL_IDATASIZE) {
            posp = new AstExtend{flp, posp, VL_IDATASIZE};
            posp->dtypeSetLogicSized(VL_IDATASIZE, VSigning::UNSIGNED);
        }
        if (scale != 1) {
            posp = new AstMul{flp, newConst(VL_IDATASIZE, scale), posp};
            posp->dtypeSetLogicSized(VL_IDATASIZE, VSigning::UNSIGNED);
        }
        if (mayWrap) {
            // Scaled only if in range, so the scaling does not wrap; else the end of the value,
            // a multiple of the scale, so aligned, which stays out of range with a position
            // within the element added, as a select of the element composes
            AstNodeExpr* const inRangep = new AstGte{
                flp, newConst(indexWidth, static_cast<uint64_t>(fromRange.elements() - 1)),
                offsetp};
            inRangep->dtypeSetBit();
            posp = new AstCond{flp, inRangep, posp,
                               newConst(VL_IDATASIZE, static_cast<uint64_t>(width))};
            posp->dtypeSetLogicSized(VL_IDATASIZE, VSigning::UNSIGNED);
        }
        return posp;
    }
    // Return the bit position of bit 'indexp' of a vector with range 'fromRange'
    AstNodeExpr* newBitPosition(AstNodeExpr* indexp, const VNumRange& fromRange, int width) {
        if (!fromRange.ranged()) {
            const AstConst* const constp = VN_CAST(indexp, Const);
            return constp && constp->num().isFourState() ? newUnknownPosition(constp) : indexp;
        }
        return newElementPosition(indexp, fromRange, 1, width);
    }

    AstNodeDType* sliceDType(AstPackArrayDType* nodep, int msb, int lsb) {
        // Return slice needed for msb/lsb, either as original dtype or a new slice dtype
        // A part-select is unsigned even when it selects the whole array (IEEE 1800-2023 11.8.1)
        if (nodep->declRange().elements() == (msb - lsb + 1)  // Extracting whole of original array
            && nodep->declRange().lo() == lsb && !nodep->isSigned()) {
            return nodep;
        } else {
            // Need a slice data type, which is an array of the extracted
            // type, but with (presumably) different size
            const VNumRange newRange{msb, lsb, nodep->declRange().ascending()};
            AstNodeDType* const vardtypep
                = new AstPackArrayDType{nodep->fileline(),
                                        nodep->subDTypep(),  // Need to strip off array reference
                                        new AstRange{nodep->fileline(), newRange}};
            v3Global.rootp()->typeTablep()->addTypesp(vardtypep);
            return vardtypep;
        }
    }

    // Return if 'nodep' is '$', also when extended to the width of a wider index
    static bool isUnbounded(const AstNode* nodep) {
        while (VN_IS(nodep, Extend) || VN_IS(nodep, ExtendS)) {
            nodep = VN_AS(nodep, NodeUniop)->lhsp();
        }
        return VN_IS(nodep, Unbounded);
    }
    AstNodeExpr* selQueueBackness(AstNode* nodep) {
        if (isUnbounded(nodep)) {  // e.g. "[$]"
            return new AstConst{nodep->fileline(), AstConst::Signed32{}, 0};
        } else if (VN_IS(nodep, Sub) && isUnbounded(VN_CAST(nodep, Sub)->lhsp())) {
            // e.g. "q[$ - 1]", where 1 is subnodep
            AstNodeExpr* subrhsp = VN_CAST(nodep, Sub)->rhsp()->unlinkFrBack();
            return subrhsp;
        } else if (AstAdd* const addp = VN_CAST(nodep, Add)) {
            // e.g. "q[$ + 1]" or "q[1 + $]": the index with '$' as 0 is how far past the back it
            // is. Negate it as a signed value, so an unsigned 'k' in '$ + k' counts past the back.
            AstNode* const unboundedp = isUnbounded(addp->lhsp())   ? addp->lhsp()
                                        : isUnbounded(addp->rhsp()) ? addp->rhsp()
                                                                    : nullptr;
            if (!unboundedp) return nullptr;
            unboundedp->replaceWith(
                new AstConst{unboundedp->fileline(), AstConst::StringToParse{}, "0"});
            VL_DO_DANGLING(pushDeletep(unboundedp), unboundedp);
            AstSigned* const offsetp = new AstSigned{nodep->fileline(), addp->cloneTree(false)};
            offsetp->dtypeFrom(addp);
            offsetp->dtypeChgSigned();
            return new AstNegate{nodep->fileline(), offsetp};
        } else {
            return nullptr;
        }
    }

    // Report a selection index that is a constant with X or Z bits
    static void warnTri(const AstNodeExpr* nodep) {
        nodep->v3error("Selection index is constantly unknown or tristated: " << nodep->name());
    }

    // VISITORS
    // If adding new visitors, ensure V3Width's visit(TYPE) calls into here

    void visit(AstSelBit* nodep) override {
        // Select of a non-width specified part of an array, i.e. "array[2]"
        // This select style has a lsb and msb (no user specified width)
        UINFO(6, "SELBIT " << nodep);
        UINFOTREE(9, nodep->backp(), "", "SELBT0");
        // lhsp/rhsp do not need to be constant
        AstNodeExpr* const fromp = nodep->fromp()->unlinkFrBack();
        // bit we're extracting
        AstNodeExpr* const rhsp = newUnknownParamsFolded(nodep->bitp()->unlinkFrBack());
        UINFOTREE(9, nodep, "", "SELBT2");
        const FromData fromdata = fromDataForArray(nodep, fromp);
        AstNodeDType* const ddtypep = fromdata.m_dtypep;
        const VNumRange fromRange = fromdata.m_fromRange;
        // An associative array key with X or Z bits keeps its own warning (V3Unknown)
        if (!VN_IS(ddtypep, AssocArrayDType) && !VN_IS(ddtypep, WildcardArrayDType)) {
            unknownIndexNoSelRange(nodep, rhsp);
        }
        UINFO(6, "  ddtypep " << ddtypep);
        if (VN_IS(ddtypep, UnpackArrayDType)) {
            // SELBIT(array, index) -> ARRAYSEL(array, index)
            AstNodeExpr* subp = rhsp;
            if (fromRange.lo() != 0 || fromRange.hi() < 0) {
                // Signed for a signed index, as V3Width keeps the index's full value
                AstNodeExpr* const extp = subp = newOffsetIndex(subp, fromRange.lo());
                subp = newSubNeg(subp, fromRange.lo(), subp->isSigned());
                // A constant is folded into a new one; the index itself is deleted below
                if (extp != rhsp && extp != subp && !extp->backp()) {
                    VL_DO_DANGLING(pushDeletep(extp), extp);
                }
            }
            AstArraySel* const newp = new AstArraySel{nodep->fileline(), fromp, subp};
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (const AstPackArrayDType* const adtypep = VN_CAST(ddtypep, PackArrayDType)) {
            // SELBIT(array, index) -> SEL(array, index*width-of-subindex, width-of-subindex)
            UASSERT_OBJ(!(!fromRange.elements() || (adtypep->width() % fromRange.elements()) != 0),
                        adtypep,
                        "Array extraction with width miscomputed " << adtypep->width() << "/"
                                                                   << fromRange.elements());
            // cppcheck-suppress zerodivcond
            const int elwidth = adtypep->width() / fromRange.elements();
            AstSel* const newp = new AstSel{
                nodep->fileline(), fromp,
                newElementPosition(rhsp, fromRange, elwidth, adtypep->width()), elwidth};
            newp->declRange(fromRange);
            newp->declElWidth(elwidth);
            newp->dtypeFrom(adtypep->subDTypep());  // Need to strip off array reference
            if (VN_IS(adtypep->subDTypep(), BasicDType)) {
                // IEEE 1800-2023 7.4.1 Packed arrays says:
                //   The individual elements of the array are unsigned
                //   unless they are of a named type declared as signed.
                newp->dtypep()->numeric(VSigning::fromBool(false));
            }
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, AssocArrayDType)) {
            // SELBIT(array, index) -> ASSOCSEL(array, index)
            AstAssocSel* const newp = new AstAssocSel{nodep->fileline(), fromp, rhsp};
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, WildcardArrayDType)) {
            // SELBIT(array, index) -> WILDCARDSEL(array, index)
            AstWildcardSel* const newp = new AstWildcardSel{nodep->fileline(), fromp, rhsp};
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, DynArrayDType)) {
            // SELBIT(array, index) -> DYNARRAYSEL(array, index)
            AstDynArraySel* const newp
                = new AstDynArraySel{nodep->fileline(), fromp, newQueueIndex(rhsp)};
            UINFOTREE(9, newp, "", "SELBTq");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, QueueDType)) {
            // SELBIT(queue, index) -> QUEUESEL(queue, index)
            AstQueueSel* newp;
            if (AstNodeExpr* const backnessp = selQueueBackness(rhsp)) {
                newp = new AstQueueSel{nodep->fileline(), fromp, newQueueIndex(backnessp), true};
            } else {
                newp = new AstQueueSel{nodep->fileline(), fromp, newQueueIndex(rhsp)};
            }
            UINFOTREE(9, newp, "", "SELBTq");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, BasicDType) && ddtypep->isString()) {
            // SELBIT(string, index) -> GETC(string, index)
            AstNodeExpr* newp;
            if (fromp->isLValue()) {
                newp = new AstGetcRefN{nodep->fileline(), fromp, rhsp};
            } else {
                newp = new AstGetcN{nodep->fileline(), fromp, rhsp};
            }
            UINFO(6, "   new " << newp);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, BasicDType)) {
            // SELBIT(range, index) -> SEL(array, index, 1)
            AstSel* const newp = new AstSel{nodep->fileline(), fromp,
                                            newBitPosition(rhsp, fromRange, fromp->width()), 1};
            newp->declRange(fromRange);
            UINFO(6, "   new " << newp);
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, NodeUOrStructDType)) {  // A bit from the packed struct
            // SELBIT(range, index) -> SEL(array, index, 1)
            AstSel* const newp = new AstSel{nodep->fileline(), fromp,
                                            newBitPosition(rhsp, fromRange, fromp->width()), 1};
            newp->declRange(fromRange);
            UINFO(6, "   new " << newp);
            UINFOTREE(9, newp, "", "SELBTn");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else {  // nullptr=bad extract, or unknown node type
            nodep->v3error("Illegal bit or array select; type already selected, or bad dimension: "
                           << "data type is " << fromdata.m_errp->prettyDTypeNameQ());
            // How to recover?  We'll strip a dimension.
            nodep->replaceWith(fromp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        if (!rhsp->backp()) VL_DO_DANGLING(pushDeletep(rhsp), rhsp);
    }
    void visit(AstSelExtract* nodep) override {
        // Select of a range specified part of an array, i.e. "array[2:3]"
        // SELEXTRACT(from,msb,lsb) -> SEL(from, lsb, 1+msb-lsb)
        // This select style has a (msb or lsb) and width
        UINFO(6, "SELEXTRACT " << nodep);
        // UINFOTREE(9, nodep, "", "SELEX0");
        // Queue bounds need ordinary folding, not constant-function evaluation
        // (IEEE 1800-2023 7.10.1).
        if (VN_IS(nodep->fromp()->dtypep()->skipRefp(), QueueDType)) {
            V3Width::widthParamsEdit(nodep->leftp());  // May relink pointed to node
            V3Width::widthParamsEdit(nodep->rightp());  // May relink pointed to node
            V3Const::constifyEdit(nodep->leftp());  // May relink pointed to node
            V3Const::constifyEdit(nodep->rightp());  // May relink pointed to node
        } else {
            V3Const::constifyParamsNoWarnEdit(nodep->leftp());  // May relink pointed to node
            V3Const::constifyParamsNoWarnEdit(nodep->rightp());  // May relink pointed to node
        }
        // UINFOTREE(9, nodep, "", "SELEX3");
        AstNodeExpr* const fromp = nodep->fromp()->unlinkFrBack();
        const FromData fromdata = fromDataForArray(nodep, fromp);
        AstNodeDType* const ddtypep = fromdata.m_dtypep;
        const VNumRange fromRange = fromdata.m_fromRange;
        if (VN_IS(ddtypep, QueueDType) || VN_IS(ddtypep, DynArrayDType)) {
            AstNodeExpr* const qleftp = nodep->leftp()->unlinkFrBack();
            AstNodeExpr* const qrightp = nodep->rightp()->unlinkFrBack();
            AstNodeExpr* const qleftBacknessp = selQueueBackness(qleftp);
            AstNodeExpr* const qrightBacknessp = selQueueBackness(qrightp);
            // A slice keeps the size its positions give, an index outside the array reading the
            // default value: a dynamic array slice of constant size (IEEE 1800-2023 7.4.5), and
            // a slice streamed by with[], also from the front to the back, and also at runtime
            // (IEEE 1800-2023 11.4.14.4). Any other slice is limited to the array, as a queue
            // slice is (IEEE 1800-2023 7.10.1). A slice with an unknown position selects nothing.
            const bool constSize = isConstPosition(qleftBacknessp ? qleftBacknessp : qleftp)
                                   && isConstPosition(qrightBacknessp ? qrightBacknessp : qrightp);
            bool pad = (!qleftBacknessp || qrightBacknessp)
                       && (m_padQueue || (VN_IS(ddtypep, DynArrayDType) && constSize));
            if (pad && constSize && !qleftBacknessp && !qrightBacknessp) {
                // As its first position and size, so the size stays exact when a position does
                // not fit the runtime's 32 bits
                if (AstConst* const sizep
                    = newSliceSizep(VN_AS(qleftp, Const), VN_AS(qrightp, Const))) {
                    AstCMethodHard* const newp = new AstCMethodHard{
                        nodep->fileline(), fromp, VCMethod::DYN_SLICE_PLUS_PAD, qleftp};
                    newp->addPinsp(sizep);
                    VL_DO_DANGLING(pushDeletep(qrightp), qrightp);
                    newp->dtypep(ddtypep);
                    newp->didWidth(true);
                    newp->protect(false);
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
                pad = false;  // Empty, or too large to read padded
            }
            // Use special methods to refer to back rather than math using
            // queue size, this allows a single queue reference, to support
            // for equations in side effects that select the queue to
            // operate upon.
            const VCMethod method
                = qleftBacknessp
                      ? (pad ? VCMethod::DYN_SLICE_PAD_BACK_BACK : VCMethod::DYN_SLICE_BACK_BACK)
                  : qrightBacknessp
                      ? (pad ? VCMethod::DYN_SLICE_PAD_FRONT_BACK : VCMethod::DYN_SLICE_FRONT_BACK)
                      : (pad ? VCMethod::DYN_SLICE_PAD : VCMethod::DYN_SLICE);
            AstCMethodHard* const newp = new AstCMethodHard{nodep->fileline(), fromp, method};
            if (qleftBacknessp) {
                VL_DO_DANGLING(pushDeletep(qleftp), qleftp);
                newp->addPinsp(qleftBacknessp);
            } else {
                newp->addPinsp(qleftp);
            }
            if (qrightBacknessp) {
                VL_DO_DANGLING(pushDeletep(qrightp), qrightp);
                newp->addPinsp(qrightBacknessp);
            } else {
                newp->addPinsp(qrightp);
            }
            newp->dtypep(ddtypep);
            newp->didWidth(true);
            newp->protect(false);
            UINFO(6, "   new " << newp);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        // Non-queue
        checkConstantOrReplace(nodep->leftp(),
                               "First value of [a:b] isn't a constant, maybe you want +: or -:");
        checkConstantOrReplace(nodep->rightp(),
                               "Second value of [a:b] isn't a constant, maybe you want +: or -:");
        // A bound with X or Z bits gives no width; it is reported, then taken as the low bound
        for (AstNodeExpr* const boundp : {nodep->leftp(), nodep->rightp()}) {
            if (VN_AS(boundp, Const)->num().isFourState()) {
                warnTri(boundp);
                boundp->replaceWith(
                    new AstConst{boundp->fileline(), AstConst::Signed32{}, fromRange.lo()});
                VL_DO_DANGLING(pushDeletep(boundp), boundp);
            }
        }
        AstNodeExpr* msbp = nodep->leftp()->unlinkFrBack();
        AstNodeExpr* lsbp = nodep->rightp()->unlinkFrBack();
        // A bound of a packed select beyond an integer is out of range like any other
        // (IEEE 1800-2023 11.5.1), if an integer still gives the width in bits
        int64_t msb;
        int64_t lsb;
        const std::pair<bool, int64_t> msbPos = slicePosition(VN_AS(msbp, Const));
        const std::pair<bool, int64_t> lsbPos = slicePosition(VN_AS(lsbp, Const));
        const uint64_t posDiff
            = msbPos.second > lsbPos.second
                  ? static_cast<uint64_t>(msbPos.second) - static_cast<uint64_t>(lsbPos.second)
                  : static_cast<uint64_t>(lsbPos.second) - static_cast<uint64_t>(msbPos.second);
        const AstPackArrayDType* const packArrayp = VN_CAST(ddtypep, PackArrayDType);
        const uint64_t bitsPerElem
            = packArrayp && fromRange.elements() ? packArrayp->width() / fromRange.elements() : 1;
        constexpr uint64_t maxWidth = std::numeric_limits<int32_t>::max();
        if (msbPos.first && lsbPos.first && !VN_IS(ddtypep, UnpackArrayDType) && posDiff < maxWidth
            && (posDiff + 1) * bitsPerElem <= maxWidth) {
            msb = msbPos.second;
            lsb = lsbPos.second;
        } else {
            msb = VN_AS(msbp, Const)->toSInt();
            lsb = VN_AS(lsbp, Const)->toSInt();
        }
        // Elements selected; the difference of the bounds is known to fit
        const int64_t elem = ((msb > lsb) ? (msb - lsb) : (lsb - msb)) + 1;
        // Whether an integer gives each bound, for a slice data type
        const bool intBounds
            = msb == static_cast<int32_t>(msb) && lsb == static_cast<int32_t>(lsb);
        if (VN_IS(ddtypep, UnpackArrayDType)) {
            // Slice extraction
            if (fromRange.elements() == elem
                && fromRange.lo() == lsb) {  // Extracting whole of original array
                nodep->replaceWith(fromp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {  // Slice
                AstSliceSel* const newp
                    = new AstSliceSel{nodep->fileline(), fromp,
                                      VNumRange{static_cast<int>(msb - fromRange.lo()),
                                                static_cast<int>(lsb - fromRange.lo())}};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            }
        } else if (AstPackArrayDType* const adtypep = VN_CAST(ddtypep, PackArrayDType)) {
            // SELEXTRACT(array, msb, lsb) -> SEL(array,
            //             lsb*width-of-subindex, width-of-subindex*(msb-lsb))
            UASSERT_OBJ(!(!fromRange.elements() || (adtypep->width() % fromRange.elements()) != 0),
                        adtypep,
                        "Array extraction with width miscomputed " << adtypep->width() << "/"
                                                                   << fromRange.elements());
            // Below code assumes descending bit range; just works out if we swap
            if (fromRange.ascending()) std::swap(msb, lsb);
            if (lsb > msb) {
                nodep->v3warn(
                    SELRANGE,
                    "[" << msb << ":" << lsb
                        << "] Slice range has ascending bit ordering, perhaps you wanted [" << lsb
                        << ":" << msb << "]");
                std::swap(msb, lsb);
                std::swap(msbp, lsbp);  // Select starts at the new lsb
            }
            const int elwidth = adtypep->width() / fromRange.elements();
            // A width in bits beyond an integer is given as zero, with no slice data type, for
            // V3Width to report as it reports any width that is not positive
            const bool widthFits = elem * elwidth <= static_cast<int64_t>(maxWidth);
            AstSel* const newp
                = new AstSel{nodep->fileline(), fromp,
                             newPosition(lsbp, fromRange.ascending(),
                                         fromRange.ascending() ? int64_t{fromRange.hi()}
                                                               : -int64_t{fromRange.lo()},
                                         elwidth, adtypep->width()),
                             widthFits ? static_cast<int>(elem) * elwidth : 0};
            newp->declRange(fromRange);
            newp->declElWidth(elwidth);
            // A slice with a bound beyond an integer numbers its elements from 0
            if (widthFits) {
                newp->dtypeFrom(intBounds ? sliceDType(adtypep, msb, lsb)
                                          : sliceDType(adtypep, msb - lsb, 0));
            }
            // UINFOTREE(9, newp, "", "EXTBTn");
            UASSERT_OBJ(newp->widthMin() == newp->widthConst(), nodep, "Width mismatch");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, BasicDType)) {
            // Below code assumes descending bit range; just works out if we swap
            if (fromRange.ascending()) std::swap(msb, lsb);
            if (lsb > msb) {
                nodep->v3warn(
                    SELRANGE,
                    "[" << msb << ":" << lsb
                        << "] Slice range has ascending bit ordering, perhaps you wanted [" << lsb
                        << ":" << msb << "]");
                std::swap(msb, lsb);
                std::swap(msbp, lsbp);  // Select starts at the new lsb
            }
            AstSel* const newp = new AstSel{nodep->fileline(), fromp,
                                            newBitPosition(lsbp, fromRange, fromp->width()),
                                            static_cast<int>(elem)};
            newp->declRange(fromRange);
            UINFO(6, "   new " << newp);
            // UINFOTREE(9, newp, "", "SELEXnew");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, NodeUOrStructDType)) {
            // Classes don't have an ascending range
            if (lsb > msb) {
                nodep->v3warn(
                    SELRANGE,
                    "[" << msb << ":" << lsb
                        << "] Slice range has ascending bit ordering, perhaps you wanted [" << lsb
                        << ":" << msb << "]");
                std::swap(msb, lsb);
                std::swap(msbp, lsbp);  // Select starts at the new lsb
            }
            AstSel* const newp = new AstSel{nodep->fileline(), fromp, newSubLsbOf(lsbp, fromRange),
                                            static_cast<int>(elem)};
            newp->declRange(fromRange);
            UINFO(6, "   new " << newp);
            // UINFOTREE(9, newp, "", "SELEXnew");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else {  // nullptr=bad extract, or unknown node type
            nodep->v3error("Illegal range select; type already selected, or bad dimension: "
                           << "data type is " << fromdata.m_errp->prettyDTypeNameQ());
            UINFO(1, "    Related ddtype: " << ddtypep);
            // How to recover?  We'll strip a dimension.
            nodep->replaceWith(fromp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        // delete whatever we didn't use in reconstruction
        if (!fromp->backp()) VL_DO_DANGLING(pushDeletep(fromp), fromp);
        if (!msbp->backp()) VL_DO_DANGLING(pushDeletep(msbp), msbp);
        if (!lsbp->backp()) VL_DO_DANGLING(pushDeletep(lsbp), lsbp);
    }

    void replaceSelPlusMinus(AstNodePreSel* nodep) {
        // Select of a range specified with +: or -:, i.e. "array[2+:3], [2-:3]"
        // This select style has a lsb and width
        UINFO(6, "SELPLUS/MINUS " << nodep);
        // Below 2 lines may change nodep->widthp()
        UINFOTREE(9, nodep, "", "SELPM0");
        V3Width::widthParamsEdit(nodep->rhsp());  // constifyEdit doesn't ensure widths finished
        V3Const::constifyEdit(nodep->rhsp());  // May relink pointed to node, ok if not const
        // The width of a with[] range of a queue or dynamic array may vary, as it is evaluated
        // just before the array is streamed (IEEE 1800-2023 11.4.14.4)
        const AstNodeDType* const fromDtp = nodep->fromp()->dtypep()->skipRefp();
        const bool varWidth
            = m_padQueue && (VN_IS(fromDtp, QueueDType) || VN_IS(fromDtp, DynArrayDType));
        if (varWidth) {
            V3Const::constifyEdit(nodep->thsp());  // May relink pointed to node
        } else {
            V3Const::constifyParamsEdit(nodep->thsp());  // May relink pointed to node
            checkConstantOrReplace(nodep->thsp(),
                                   "Width of :+ or :- bit slice range isn't a constant");
        }
        UINFOTREE(9, nodep, "", "SELPM3");
        // Now replace it with an AstSel
        AstNodeExpr* const fromp = nodep->fromp()->unlinkFrBack();
        AstNodeExpr* rhsp = nodep->rhsp()->unlinkFrBack();
        AstNodeExpr* const widthp = nodep->thsp()->unlinkFrBack();
        unknownIndexNoSelRange(nodep, rhsp);
        const AstConst* const widthConstp = VN_CAST(widthp, Const);
        const int width = widthConstp ? widthConstp->toSInt() : 0;
        if (width > (1 << 28)) {
            nodep->v3error("Width of :+ or :- is huge; vector of over 1 billion bits: "
                           << widthp->prettyName());
        }
        if (width < 0) nodep->v3error("Width of :+ or :- is < 0: " << widthp->prettyName());
        const FromData fromdata = fromDataForArray(nodep, fromp);
        const AstNodeDType* const ddtypep = fromdata.m_dtypep;
        const VNumRange fromRange = fromdata.m_fromRange;
        if (VN_IS(ddtypep, UnpackArrayDType) && VN_IS(rhsp, Const)
            && VN_AS(rhsp, Const)->num().isFourState()) {
            // A slice at a position with X or Z bits is reported. Select from the low bound
            // instead, as no integer gives this position. A packed select keeps it, and so
            // selects no bit.
            warnTri(rhsp);
            VL_DO_DANGLING(pushDeletep(rhsp), rhsp);
            const int32_t lsb = fromRange.lo() + (VN_IS(nodep, SelMinus) ? width - 1 : 0);
            rhsp = new AstConst{nodep->fileline(), AstConst::Signed32{}, lsb};
        }
        if (VN_IS(ddtypep, UnpackArrayDType)) {
            // Slice +: and -: extraction
            if (fromRange.elements() == width && VN_IS(rhsp, Const)
                && VN_AS(rhsp, Const)->toSInt()
                       == fromRange.lo()) {  // Extracting whole of original array
                nodep->replaceWith(fromp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (VN_IS(rhsp, Const)) {  // Slice
                const int32_t rhs = VN_AS(rhsp, Const)->toSInt();
                // down array: lsb/lo +: width
                // down array: msb/hi -: width
                // up array:   msb/lo +: width
                // up array:   lsb/hi -: width
                const int32_t msb
                    = (VN_IS(nodep, SelPlus) ? rhs + width - 1 : rhs) - fromRange.lo();
                const int32_t lsb
                    = (VN_IS(nodep, SelPlus) ? rhs : rhs - width + 1) - fromRange.lo();
                AstSliceSel* const newp = new AstSliceSel{
                    nodep->fileline(), fromp, VNumRange{msb, lsb, fromRange.ascending()}};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {  // Slice with a variable position (IEEE 1800-2023 7.4.6)
                const int32_t offset = (VN_IS(nodep, SelPlus) ? 0 : width - 1) + fromRange.lo();
                // Signed for a signed position, so a negative one stays out of range
                const bool isSigned = rhsp->isSigned();
                AstNodeExpr* const lsbp
                    = newSubNeg(newOffsetIndex(rhsp, offset), offset, isSigned);
                AstSliceSel* const newp
                    = new AstSliceSel{nodep->fileline(), fromp,
                                      VNumRange{width - 1, 0, fromRange.ascending()}, lsbp};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            }
        } else if (VN_IS(ddtypep, BasicDType) || VN_IS(ddtypep, PackArrayDType)
                   || (VN_IS(ddtypep, NodeUOrStructDType)
                       && VN_AS(ddtypep, NodeUOrStructDType)->packedUnsup())) {
            int elwidth = 1;
            int newwidth = width;
            if (const AstPackArrayDType* const adtypep = VN_CAST(ddtypep, PackArrayDType)) {
                elwidth = adtypep->width() / fromRange.elements();
                newwidth = width * elwidth;
            }
            const bool ascending = fromRange.ascending();
            int64_t addend = 0;
            if (VN_IS(nodep, SelPlus)) {
                // SELPLUS(from,lsb,width) -> SEL(from, (vector_msb-width+1)-sel, width) or
                // SEL(from, lsb-vector_lsb, width)
                addend
                    = ascending ? int64_t{fromRange.hi()} - width + 1 : -int64_t{fromRange.lo()};
            } else if (VN_IS(nodep, SelMinus)) {
                // SELMINUS(from,msb,width) -> SEL(from, msb-[bit]) or
                // SEL(from, msb-(width-1)-lsb#)
                addend = ascending ? int64_t{fromRange.hi()}
                                   : -(int64_t{fromRange.lo()} + (width - 1));
            } else {
                nodep->v3fatalSrc("Bad Case");
            }
            AstNodeExpr* const newlsbp
                = newPosition(rhsp, ascending, addend, elwidth, ddtypep->width(), width > 1);
            AstSel* const newp = new AstSel{nodep->fileline(), fromp, newlsbp, newwidth};
            newp->declRange(fromRange);
            newp->declElWidth(elwidth);
            UINFO(6, "   new " << newp);
            UINFOTREE(9, newp, "", "SELNEW");
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (VN_IS(ddtypep, QueueDType) || VN_IS(ddtypep, DynArrayDType)) {
            // SELPLUS(from,lsb,width) -> CMETHODHARD(from, slicePlus, lsb, width), so the position
            // is evaluated once. A base of '$ - k' is given by its offset k from the back.
            // V3Width reported '$' in the base of a with[] part-select as unsupported
            AstNodeExpr* const backnessp
                = VN_IS(ddtypep, QueueDType) && !m_padQueue ? selQueueBackness(rhsp) : nullptr;
            AstNodeExpr* lsbp = backnessp ? backnessp : rhsp;
            if (VN_IS(nodep, SelMinus)) {
                // Subtract in 64 signed bits, so a position of up to 32 bits may go below 0 or
                // past the int range of the runtime position, which then is converted as an
                // index that does not fit
                if (lsbp->width() <= VL_IDATASIZE) {
                    if (lsbp->isSigned()) {
                        lsbp = new AstExtendS{lsbp->fileline(), lsbp, VL_QUADSIZE};
                    } else {
                        lsbp = new AstExtend{lsbp->fileline(), lsbp, VL_QUADSIZE};
                    }
                    lsbp->dtypeSetLogicSized(VL_QUADSIZE, VSigning::SIGNED);
                }
                if (backnessp) {
                    // 'q[$-k-:w]' is 'q[$-(k+w-1):$-k]', so its offset from the back grows. Add
                    // in one more bit than the offset, so an offset near its maximum cannot wrap,
                    // and an addend of that width, so a wide constant offset stays exact.
                    FileLine* const flp = lsbp->fileline();
                    const int addWidth = lsbp->width() + 1;
                    const VSigning signing
                        = lsbp->isSigned() ? VSigning::SIGNED : VSigning::UNSIGNED;
                    AstNodeExpr* widep;
                    if (lsbp->isSigned()) {
                        widep = new AstExtendS{flp, lsbp, addWidth};
                    } else {
                        widep = new AstExtend{flp, lsbp, addWidth};
                    }
                    widep->dtypeSetLogicSized(addWidth, signing);
                    AstNodeExpr* const addp
                        = new AstAdd{flp, widep,
                                     new AstConst{flp, AstConst::WidthedValue{}, addWidth,
                                                  static_cast<uint32_t>(width - 1)}};
                    addp->dtypeSetLogicSized(addWidth, signing);
                    lsbp = addp;
                } else if (widthConstp) {
                    lsbp = newSubNeg(lsbp, width - 1);
                } else {
                    // lsb - width + 1, of a width evaluated twice, once for the slice
                    FileLine* const flp = lsbp->fileline();
                    if (!widthp->isPure()) {
                        widthp->v3warn(E_UNSUPPORTED, "Unsupported: with[] stream expression"
                                                      " '-:' width with side effects.");
                    }
                    AstNodeExpr* widep = widthp->cloneTree(false);
                    if (widep->isSigned()) {
                        widep = new AstExtendS{flp, widep, VL_QUADSIZE};
                    } else {
                        widep = new AstExtend{flp, widep, VL_QUADSIZE};
                    }
                    widep->dtypeSetLogicSized(VL_QUADSIZE, VSigning::SIGNED);
                    lsbp = new AstSub{flp, lsbp, widep};
                    lsbp->dtypeSetLogicSized(VL_QUADSIZE, VSigning::SIGNED);
                    lsbp = new AstAdd{flp, lsbp,
                                      new AstConst{flp, AstConst::WidthedValue{}, VL_QUADSIZE, 1}};
                    lsbp->dtypeSetLogicSized(VL_QUADSIZE, VSigning::SIGNED);
                }
            }
            const VCMethod method = backnessp ? VCMethod::DYN_SLICE_PLUS_BACK
                                    : (VN_IS(ddtypep, DynArrayDType) || m_padQueue)
                                        ? VCMethod::DYN_SLICE_PLUS_PAD
                                        : VCMethod::DYN_SLICE_PLUS;
            AstCMethodHard* const newp
                = new AstCMethodHard{nodep->fileline(), fromp, method, lsbp};
            newp->addPinsp(widthp);
            newp->dtypep(fromdata.m_dtypep);
            newp->didWidth(true);
            newp->protect(false);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else {  // nullptr=bad extract, or unknown node type
            nodep->v3error("Illegal +: or -: select; type already selected, or bad dimension: "
                           << "data type is " << fromdata.m_errp->prettyDTypeNameQ());
            // How to recover?  We'll strip a dimension.
            nodep->replaceWith(fromp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        // delete whatever we didn't use in reconstruction
        if (!fromp->backp()) VL_DO_DANGLING(pushDeletep(fromp), fromp);
        if (!rhsp->backp()) VL_DO_DANGLING(pushDeletep(rhsp), rhsp);
        if (!widthp->backp()) VL_DO_DANGLING(pushDeletep(widthp), widthp);
    }
    void visit(AstSelPlus* nodep) override { replaceSelPlusMinus(nodep); }
    void visit(AstSelMinus* nodep) override { replaceSelPlusMinus(nodep); }
    // If adding new visitors, ensure V3Width's visit(TYPE) calls into here

    //--------------------
    // Default
    void visit(AstNode* nodep) override {  // LCOV_EXCL_LINE
        // See notes above; we never iterate
        nodep->v3fatalSrc("Shouldn't iterate in V3WidthSel");
    }

public:
    // CONSTRUCTORS
    explicit WidthSelVisitor(bool padQueue)
        : m_padQueue{padQueue} {}
    ~WidthSelVisitor() override = default;
    AstNode* mainAcceptEdit(AstNode* nodep) { return iterateSubtreeReturnEdits(nodep); }
};

//######################################################################
// Width class functions

AstNode* V3Width::widthSelNoIterEdit(AstNode* nodep, bool padQueue) {
    UINFO(4, __FUNCTION__ << ": " << nodep);
    WidthSelVisitor visitor{padQueue};
    nodep = visitor.mainAcceptEdit(nodep);
    return nodep;
}

#undef iterateChildren
