// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Parse module/signal name references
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
// Slice TRANSFORMATIONS:
//      Top-down traversal (SliceVisitor):
//        NODEASSIGN
//          ARRAYSEL
//            Compare the dimensions to the Var to check for implicit slices.
//            Using ->length() calculate the number of clones needed.
//          VARREF
//            Check the dimensions of the Var for an implicit slice.
//            Replace with ArraySel nodes if needed.
//          SEL, EXTEND
//            We might be assigning a 1-D packed array to a 2-D packed array,
//            this is unsupported.
//          SliceCloneVisitor (called if this node is a slice):
//            NODEASSIGN
//              Clone and iterate the clone:
//                ARRAYSEL
//                  Modify bitp() for the new value and set ->length(1)
//
// TODO: This code was written before SLICESEL was a type, it might be
// simplified to look primarily for SLICESELs.
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Slice.h"

#include "V3SharedTmps.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//*************************************************************************

class SliceVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on netlist
    //  AstNodeAssign::user1()      -> bool.  True if find is complete
    //  AstNodeUniop::user1()       -> bool.  True if find is complete
    //  AstArraySel::user1p()       -> AstVarRef. The VarRef that the final ArraySel points to
    const VNUser1InUse m_inuser1;

    // STATE - across all visitors
    V3SharedTmps m_tmps{"__Vslice", VVarType::MODULETEMP};  // Temporaries of impure operands
    VDouble0 m_statAssigns;  // Statistic tracking
    VDouble0 m_statSliceElementSkips;  // Statistic tracking
    VDouble0 m_statRhsReadOnce;  // Statistic tracking
    VDouble0 m_statRhsLocals;  // Statistic tracking
    V3SharedTmps m_cvtTmps{"__VsliceCvt", VVarType::MODULETEMP};  // Converted slice sources
    V3SharedTmps m_rhsTmps{"__VsliceRhs", VVarType::BLOCKTEMP};  // Sources of split assignments
    size_t m_localNum = 0;  // Number of the next source variable local to a function or fork item

    // STATE - for current visit position (use VL_RESTORER)
    AstScope* m_scopep = nullptr;  // Current scope
    AstCFunc* m_cfuncp = nullptr;  // Current function
    AstForkItem* m_forkItemp = nullptr;  // Current fork item
    AstNode* m_assignp = nullptr;  // Assignment we are under
    bool m_assignError = false;  // True if the current assign already has an error
    bool m_okConsArray = false;  // Allow ConsArray children

    // METHODS
    AstNodeExpr* cloneAndSel(AstNodeExpr* const nodep, uint64_t elements, uint64_t elemIdx,
                             const bool needPure, const bool rvalue) {
        // Insert an ArraySel, except for a few special cases
        const AstUnpackArrayDType* const arrayp
            = VN_CAST(nodep->dtypep()->skipRefp(), UnpackArrayDType);
        if (!arrayp) {  // V3Width should have complained, but...
            if (!m_assignError && !nodep->fileline()->erroringOn()) {
                nodep->v3error(
                    nodep->prettyTypeNameQ()
                    << " is not an unpacked array, but is in an unpacked array context");
            } else {
                V3Error::incErrors();  // Otherwise might infinite loop
            }
            m_assignError = true;
            // Likely will cause downstream errors
            return nodep->cloneTree(false, needPure);
        }
        if (static_cast<uint64_t>(arrayp->rangep()->elementsConst()) != elements) {
            if (!m_assignError) {
                nodep->v3error(
                    "Slices of arrays in assignments have different unpacked dimensions, "
                    << elements << " versus " << arrayp->rangep()->elementsConst());
            }
            m_assignError = true;
            elements = 1;
            elemIdx = 0;
        }
        if (rvalue && !nodep->isRepeatable() && !VN_IS(nodep, ExprStmt)) {
            // Evaluate a value that is not repeatable once, for the first element, into a
            // temporary that replaces it, so the other elements read the temporary
            UASSERT_OBJ(m_scopep, nodep, "Not under scope");
            FileLine* const flp = nodep->fileline();
            AstVarScope* const vscp = m_tmps.make(flp, m_scopep, nodep->dtypep());
            AstVarRef* const refp = new AstVarRef{flp, vscp, VAccess::READ};
            nodep->replaceWith(refp);
            AstAssign* const assignp
                = new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, nodep};
            assignp->user1(true);  // Copied as a whole, not sliced
            {
                VL_RESTORER(m_okConsArray);
                m_okConsArray = true;
                iterateChildren(assignp);
            }
            return new AstExprStmt{flp, assignp,
                                   cloneAndSel(refp, elements, elemIdx, needPure, rvalue)};
        }
        AstNodeExpr* newp;
        if (AstConsArray* const consp = VN_CAST(nodep, ConsArray)) {
            UINFO(9, "  cloneConsArray(" << elements << "," << elemIdx << ") " << nodep);
            const uint64_t index
                = arrayp->rangep()->ascending() ? elemIdx : elements - 1 - elemIdx;
            newp = consp->valuep(index)->cloneTree(false, needPure);
        } else if (const AstCvtUnpackToUnpack* const cvtp = VN_CAST(nodep, CvtUnpackToUnpack)) {
            UINFO(9, "  cloneCvtUnpackToUnpack(" << elements << "," << elemIdx << ") " << nodep);
            // The element in the same left-to-right position of the source
            AstNodeExpr* const elemp
                = cloneAndSel(cvtp->fromp(), elements, elemIdx, needPure, rvalue);
            AstNodeDType* const subDTypep = arrayp->subDTypep();
            const AstUnpackArrayDType* const subArrayp
                = VN_CAST(subDTypep->skipRefp(), UnpackArrayDType);
            if (!subArrayp || !subArrayp->isReverseOf(elemp->dtypep())) return elemp;
            return new AstCvtUnpackToUnpack{nodep->fileline(), elemp, subDTypep};
        } else if (const AstCvtPackedToArray* const cvtp = VN_CAST(nodep, CvtPackedToArray)) {
            UINFO(9, "  cloneCvtPackedToArray(" << elements << "," << elemIdx << ") " << nodep);
            // The leftmost element takes the most significant bits
            AstNodeDType* const subDTypep = arrayp->subDTypep();
            const int elemWidth = subDTypep->widthStream();
            const int lsb = static_cast<int>(elements - 1 - elemIdx) * elemWidth;
            AstNodeExpr* fromp = cvtp->fromp()->cloneTree(false, needPure);
            if (fromp->width() < lsb + elemWidth) {
                fromp = new AstExtend{fromp->fileline(), fromp, lsb + elemWidth};
            }
            AstNodeExpr* const selp = new AstSel{nodep->fileline(), fromp, lsb, elemWidth};
            if (!VN_IS(subDTypep->skipRefp(), UnpackArrayDType)) return selp;
            return new AstCvtPackedToArray{nodep->fileline(), selp, subDTypep};
        } else if (AstCond* const snodep = VN_CAST(nodep, Cond)) {
            UINFO(9, "  cloneCond(" << elements << "," << elemIdx << ") " << nodep);
            return new AstCond{snodep->fileline(), snodep->condp()->cloneTree(false, needPure),
                               cloneAndSel(snodep->thenp(), elements, elemIdx, needPure, rvalue),
                               cloneAndSel(snodep->elsep(), elements, elemIdx, needPure, rvalue)};
        } else if (const AstSliceSel* const snodep = VN_CAST(nodep, SliceSel)) {
            UINFO(9, "  cloneSliceSel(" << elements << "," << elemIdx << ") " << nodep);
            // Offset from the lowest selected element
            const int offset = !snodep->declRange().ascending()
                                   ? snodep->declRange().elements() - 1 - elemIdx
                                   : elemIdx;
            AstNodeExpr* const fromp = snodep->fromp()->cloneTree(false, needPure);
            if (const AstConst* const lsbConstp = VN_CAST(snodep->lsbp(), Const)) {
                newp = new AstArraySel{nodep->fileline(), fromp, lsbConstp->toSInt() + offset};
            } else {
                AstNodeExpr* const lsbp = snodep->lsbp()->cloneTree(false, needPure);
                AstNodeExpr* const indexp
                    = new AstAdd{nodep->fileline(), lsbp,
                                 new AstConst{nodep->fileline(), AstConst::WidthedValue{},
                                              lsbp->width(), static_cast<uint32_t>(offset)}};
                indexp->dtypeFrom(lsbp);
                newp = new AstArraySel{nodep->fileline(), fromp, indexp};
            }
        } else if (const AstSampled* const snodep = VN_CAST(nodep, Sampled)) {
            UINFO(9, "  cloneSliceSel(" << elements << "," << elemIdx << ") " << nodep);
            AstNodeExpr* const exprp = VN_AS(snodep->exprp(), NodeExpr);
            AstNodeExpr* const selp = cloneAndSel(exprp, elements, elemIdx, needPure, rvalue);
            AstSampled* const sampledp
                = new AstSampled{nodep->fileline(), selp, selp->dtypep(), snodep->internal()};
            sampledp->timed(snodep->timed());
            return sampledp;
        } else if (AstExprStmt* const snodep = VN_CAST(nodep, ExprStmt)) {
            UINFO(9, "  cloneExprStmt(" << elements << "," << elemIdx << ") " << nodep);
            AstNodeExpr* const resultSelp
                = cloneAndSel(snodep->resultp(), elements, elemIdx, needPure, rvalue);
            if (snodep->stmtsp()) {
                return new AstExprStmt{nodep->fileline(), snodep->stmtsp()->unlinkFrBackWithNext(),
                                       resultSelp};
            } else {
                return resultSelp;
            }
        } else if (VN_IS(nodep, NodeVarRef) || VN_IS(nodep, NodeSel) || VN_IS(nodep, CMethodHard)
                   || VN_IS(nodep, MemberRef) || VN_IS(nodep, StructSel)
                   || VN_IS(nodep, CvtQueueToUnpack)) {
            UINFO(9, "  cloneSel(" << elements << "," << elemIdx << ") " << nodep);
            const int leOffset = !arrayp->rangep()->ascending()
                                     ? arrayp->rangep()->elementsConst() - 1 - elemIdx
                                     : elemIdx;
            newp = new AstArraySel{nodep->fileline(), nodep->cloneTree(false, needPure), leOffset};
        } else {
            if (!m_assignError) {
                nodep->v3error(nodep->prettyTypeNameQ()
                               << " unexpected in assignment to unpacked array");
            }
            m_assignError = true;
            // Likely will cause downstream errors
            newp = nodep->cloneTree(false, needPure);
        }
        return newp;
    }

    // The variable read or written by a reference, or nullptr. A class member is the same
    // variable through any handle.
    static const AstVar* refVarp(const AstNode* nodep) {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) return refp->varp();
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) return refp->varp();
        return nullptr;
    }
    // Whether a variable may be the storage of another, as a 'ref' argument
    static bool isAlias(const AstVar* varp) {
        return varp->direction().isRef() || varp->direction().isConstRef();
    }
    // The variables the left side of an assignment writes, conservatively, as also for disjoint
    // parts of the same variable
    class TargetVars final {
        std::unordered_set<const AstVar*> m_writtenps;
        bool m_writesAlias = false;  // Whether one may be the storage of another variable

    public:
        explicit TargetVars(const AstNodeAssign* nodep) {
            nodep->lhsp()->foreach([&](const AstNode* const np) {
                const AstVarRef* const refp = VN_CAST(np, VarRef);
                if (refp && !refp->access().isWriteOrRW()) return;  // E.g. an index
                if (const AstVar* const varp = refVarp(np)) {
                    m_writtenps.emplace(varp);
                    m_writesAlias |= isAlias(varp);
                }
            });
        }
        // Whether 'readp', the right side or an index selecting the target, may read storage the
        // left side writes
        bool readBy(const AstNode* readp) const {
            return readp->exists([&](const AstNode* const np) {
                const AstVar* const varp = refVarp(np);
                return varp
                       && (m_writtenps.count(varp)
                           || ((m_writesAlias || isAlias(varp)) && !m_writtenps.empty()));
            });
        }
    };

    // Create the variable a split assignment reads its converted queue or an index into. Each call
    // of a function, and each process a fork item starts, has its own automatic variables (IEEE
    // 1800-2023 6.21, 9.3.2), and calls can run at the same time, so there it is a local.
    AstVarScope* newConvertedVarScope(FileLine* flp, AstNodeDType* dtypep) {
        if (!m_cfuncp && !m_forkItemp) return m_rhsTmps.make(flp, m_scopep, dtypep);
        AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP,
                                        "__VsliceLocal_" + std::to_string(m_localNum++), dtypep};
        varp->funcLocal(true);
        if (m_forkItemp) {
            m_forkItemp->addDeclsp(varp);
        } else {
            m_cfuncp->addVarsp(varp);
        }
        AstVarScope* const vscp = new AstVarScope{flp, m_scopep, varp};
        m_scopep->addVarsp(vscp);
        return vscp;
    }

    // Read the source of procedural assignment 'nodep', which is about to be split, once into a
    // temporary, which the split then reads, when it is not repeatable, converts a queue into a
    // slice, which each element would otherwise convert whole, or a blocking assignment waits
    // for an intra-assignment timing control, which the temporary's assignment then waits for
    // once, so the elements or members are all written together (IEEE 1800-2023 9.4.5). A
    // continuous or forced source is not read once.
    void readRhsOnce(AstNodeAssign* nodep) {
        if (!VN_IS(nodep, Assign) && !VN_IS(nodep, AssignDly)) return;
        const bool delayed = VN_IS(nodep, Assign) && nodep->timingControlp();
        // A delayed or not repeatable source is read once in any case
        const bool already = delayed || !nodep->rhsp()->isRepeatable();
        if (!already
            && !(VN_IS(nodep->lhsp(), SliceSel)
                 && nodep->rhsp()->exists([](const AstCvtQueueToUnpack*) { return true; }))) {
            return;
        }
        UASSERT_OBJ(m_scopep, nodep, "Not under scope");
        FileLine* const flp = nodep->rhsp()->fileline();
        AstVarScope* const vscp = already ? m_rhsTmps.make(flp, m_scopep, nodep->rhsp()->dtypep())
                                          : newConvertedVarScope(flp, nodep->rhsp()->dtypep());
        if (vscp->varp()->isFuncLocal()) ++m_statRhsLocals;
        AstAssign* const assignp = new AstAssign{
            flp, new AstVarRef{flp, vscp, VAccess::WRITE}, nodep->rhsp()->unlinkFrBack(),
            delayed ? nodep->timingControlp()->unlinkFrBack() : nullptr};
        assignp->user1(true);  // Copied as a whole, not split
        nodep->addHereThisAsNext(assignp);
        nodep->rhsp(new AstVarRef{flp, vscp, VAccess::READ});
        ++m_statRhsReadOnce;
        VL_RESTORER(m_okConsArray);
        m_okConsArray = true;
        iterateChildren(assignp);
    }

    // Whether 'rhsp' converts into the target a stream typed with zero width, left-justified in a
    // fill of zeros and reordered for a target streamed right to left, as V3Width types some
    // streams of fixed-size unpacked arrays: it writes zeros, not the values of the stream. Such
    // an assignment keeps its earlier lowering, reading its indices for each element, until that
    // typing is fixed.
    static bool zeroFilledStream(const AstNodeExpr* rhsp) {
        const AstCvtPackedToArray* const cvtp = VN_CAST(rhsp, CvtPackedToArray);
        const AstNodeExpr* fromp = cvtp ? cvtp->fromp() : nullptr;
        if (const AstStreamL* const streamp = VN_CAST(fromp, StreamL)) fromp = streamp->lhsp();
        const AstConcat* const catp = VN_CAST(fromp, Concat);
        const AstConst* const fillp = catp ? VN_CAST(catp->rhsp(), Const) : nullptr;
        return fillp && fillp->isZero() && VN_IS(catp->lhsp(), NodeStream)
               && VN_IS(catp->lhsp()->dtypep(), StreamDType);
    }

    // Read once into a variable each index or position selecting the target of blocking assignment
    // 'nodep', which is about to be split, that may read storage the target writes. The target is
    // determined before any of it is written (IEEE 1800-2023 4.9.3, 10.4.1), but writing one
    // element can change which elements the others write, e.g. in 'a[a[1]+:3] = q'.
    void readIndicesOnce(AstNodeAssign* nodep, const TargetVars& targetVars) {
        if (!VN_IS(nodep, Assign)) return;
        for (AstNodeExpr* exprp = nodep->lhsp(); exprp;) {
            AstNodeExpr* indexp = nullptr;
            if (AstSliceSel* const selp = VN_CAST(exprp, SliceSel)) {
                indexp = selp->lsbp();
                exprp = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                indexp = selp->bitp();
                exprp = selp->fromp();
            } else if (AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
                exprp = selp->fromp();
            } else if (AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                exprp = selp->fromp();
            } else {
                break;
            }
            if (!indexp || !targetVars.readBy(indexp)) continue;
            FileLine* const flp = indexp->fileline();
            AstVarScope* const vscp = newConvertedVarScope(flp, indexp->dtypep());
            indexp->replaceWith(new AstVarRef{flp, vscp, VAccess::READ});
            AstAssign* const assignp
                = new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, indexp};
            assignp->user1(true);  // Iterated here
            nodep->addHereThisAsNext(assignp);
            iterateChildren(assignp);
        }
    }

    bool assignOptimize(AstNodeAssign* nodep) {
        // Return true if did optimization
        AstNodeDType* const dtp = nodep->lhsp()->dtypep()->skipRefp();
        AstNode* stp = nodep->rhsp();
        const AstUnpackArrayDType* const arrayp = VN_CAST(dtp, UnpackArrayDType);
        if (!arrayp) return false;
        // A slice target can only be written element by element
        const bool lhsSlice = VN_IS(nodep->lhsp(), SliceSel);
        if (VN_IS(stp, CvtPackedToArray) && !lhsSlice) return false;
        if (VN_IS(stp, CvtArrayToArray)) {
            if (!lhsSlice) return false;
            if (VN_IS(nodep, AssignForce) || VN_IS(nodep, AssignCont)) {
                // Would need the temporary below to follow the stream continuously
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: force or procedural continuous "
                                             "assignment of a stream of a dynamically sized "
                                             "array to an unpacked array slice");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return true;
            }
            // Convert into a temporary of the slice's type, then copy that element by element
            FileLine* const flp = stp->fileline();
            AstVarScope* const tmpp = m_cvtTmps.make(flp, m_scopep, nodep->lhsp()->dtypep());
            AstVarRef* const tmpRefp = new AstVarRef{flp, tmpp, VAccess::WRITE};
            AstNodeExpr* const cvtp = VN_AS(stp, NodeExpr)->unlinkFrBack();
            AstNodeAssign* const cvtAssignp
                = VN_IS(nodep, AssignW)
                      ? static_cast<AstNodeAssign*>(new AstAssignW{flp, tmpRefp, cvtp})
                      : new AstAssign{flp, tmpRefp, cvtp};
            nodep->addHereThisAsNext(cvtAssignp);
            nodep->rhsp(new AstVarRef{flp, tmpp, VAccess::READ});
            stp = nodep->rhsp();
        }
        if (VN_IS(stp, CvtQueueToUnpack) && !lhsSlice) return false;
        if (VN_IS(stp, CReset)) return false;

        // Any isSc variables must be expanded regardless of --fno-slice. So must an array
        // constructor target (e.g. an output port connected to '{a, b}), as it has no whole
        // array representation that could be assigned.
        const bool hasSc
            = nodep->exists([&](const AstVarRef* refp) -> bool { return refp->varp()->isSc(); });
        const bool consLhs = VN_IS(nodep->lhsp(), ConsArray);
        // V3Force forces the elements of an unpacked array, so a force is expanded too
        const bool force = VN_IS(nodep, AssignForce);
        // Slicing would evaluate a side that is not repeatable once per element, or wait for an
        // intra-assignment timing control once per element, so copy the whole array, unless
        // writing a slice, which is only done element by element
        const bool impure = !nodep->lhsp()->isRepeatable() || !nodep->rhsp()->isRepeatable();
        if (!hasSc && !lhsSlice && !consLhs
            && (impure || (!force && (!v3Global.opt.fSlice() || nodep->timingControlp())))) {
            m_okConsArray = true;  // VL_RESTORER in visit(AstNodeAssign)
            return false;
        }

        // Skip optimization if array is too large
        const int elements = arrayp->rangep()->elementsConst();
        const int elementLimit = v3Global.opt.fSliceElementLimit();
        if (!lhsSlice && !consLhs && elements > elementLimit && elementLimit > 0) {
            if (force) {
                forceLimitError(nodep);
                return true;
            }
            ++m_statSliceElementSkips;
            m_okConsArray = true;  // VL_RESTORER in visit(AstNodeAssign)
            return false;
        }

        // Skip if this is a simple a = b assignment of identical arrays
        if (AstVarRef* const lhsp = VN_CAST(nodep->lhsp(), VarRef)) {
            if (AstVarRef* const rhsp = VN_CAST(nodep->rhsp(), VarRef)) {
                if (!hasSc && !force
                    && lhsp->dtypep()->skipRefp()->sameTree(rhsp->dtypep()->skipRefp())) {
                    m_okConsArray = true;  // VL_RESTORER in visit(AstNodeAssign)
                    return false;
                }
            }
        }

        // A blocking assignment evaluates its right side before writing (IEEE 1800-2023 10.4.1),
        // but writing element by element can change an element the right side reads later,
        // e.g. in 'a[1:3] = a[0:2]', so then copy the array whole. A nonblocking assignment
        // reads before any write, and continuous assignments of the elements settle to the
        // values of the whole assignment, so they are expanded.
        const TargetVars targetVars{nodep};
        if (VN_IS(nodep, Assign) && !hasSc && !VN_IS(nodep->lhsp(), ConsArray)
            && targetVars.readBy(nodep->rhsp())) {
            m_okConsArray = true;  // VL_RESTORER in visit(AstNodeAssign)
            return false;
        }

        UINFO(4, "Slice optimizing " << nodep);
        ++m_statAssigns;
        const bool zeroFilled = zeroFilledStream(nodep->rhsp());
        readRhsOnce(nodep);
        if (!zeroFilled) readIndicesOnce(nodep, targetVars);

        // Left and right could have different ascending/descending range,
        // but #elements is common and all variables are realigned to start at zero
        // Assign of an ascending range slice to a descending range one must reverse
        // the elements
        AstNodeAssign* newlistp = nullptr;
        for (uint64_t elemIdx = 0; elemIdx < static_cast<uint64_t>(elements); ++elemIdx) {
            // Original node is replaced, so it is safe to copy it one time even if it is impure.
            AstNodeAssign* const newp = nodep->cloneType(
                cloneAndSel(nodep->lhsp(), elements, elemIdx, elemIdx != 0, false),
                cloneAndSel(nodep->rhsp(), elements, elemIdx, elemIdx != 0, true));
            UINFOTREE(9, newp, "", "new");
            newlistp = AstNode::addNext(newlistp, newp);
        }
        UINFOTREE(9, nodep, "", "Deslice-Dn");
        nodep->replaceWith(newlistp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        // Normal edit iterator will now iterate on all of the expansion assignments
        // This will potentially call this function again to resolve next level of slicing
        return true;
    }

    // Split an assignment to a structure pattern into an assignment per member
    bool assignConsStruct(AstNodeAssign* nodep) {
        // Such an lvalue comes e.g. from an output port connection (IEEE 1800-2023 23.3.3)
        AstConsStruct* const consp = VN_CAST(nodep->lhsp(), ConsStruct);
        if (!consp) return false;
        readRhsOnce(nodep);
        AstNodeAssign* newlistp = nullptr;
        for (AstConsStructItem* itemp = consp->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), ConsStructItem)) {
            // Original node is replaced, so it is safe to copy it one time even if it is impure.
            AstNodeExpr* const fromp = nodep->rhsp()->cloneTree(false, newlistp != nullptr);
            AstStructSel* const selp
                = new AstStructSel{fromp->fileline(), fromp, itemp->memberp()};
            selp->dtypeFrom(itemp->memberp()->dtypep());
            newlistp = AstNode::addNext(newlistp,
                                        nodep->cloneType(itemp->valuep()->unlinkFrBack(), selp));
        }
        nodep->replaceWith(newlistp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        return true;
    }

    void visit(AstScope* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_cfuncp);
        VL_RESTORER(m_forkItemp);
        m_cfuncp = nodep;
        m_forkItemp = nullptr;
        iterateChildren(nodep);
    }
    void visit(AstForkItem* nodep) override {
        VL_RESTORER(m_forkItemp);
        m_forkItemp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeAssign* nodep) override {
        // Called recursively on newly created assignments
        if (nodep->user1SetOnce()) return;  // Process once
        UINFOTREE(9, nodep, "", "Deslice-In");
        VL_RESTORER(m_assignError);
        VL_RESTORER(m_assignp);
        VL_RESTORER(m_okConsArray);  // Set in assignOptimize
        m_assignError = false;
        m_assignp = nodep;
        if (VN_IS(nodep->rhsp(), ConsArray)
            && !VN_IS(nodep->lhsp()->dtypep()->skipRefp(), UnpackArrayDType)) {
            // V3Task updates the value of a call in a force from the whole right-hand side
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: force of an unpacked array by a pattern "
                                         "with function calls.");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        if (assignOptimize(nodep) || assignConsStruct(nodep)) return;
        // Not sliced, so an array value below, e.g. formatted or the receiver of an array
        // method, is assigned or consumed whole
        m_okConsArray = true;
        iterateChildren(nodep);
    }

    // V3Force handles the elements of an unpacked array, so a force or release of the whole
    // array is expanded per element, up to the element limit
    void forceLimitError(AstNode* nodep) {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: force or release of an unpacked array of "
                                     "more elements than --fslice-element-limit.");
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstRelease* nodep) override {
        // V3Force releases the elements of an unpacked array, as it forces them
        const AstUnpackArrayDType* const arrayp
            = VN_CAST(nodep->lhsp()->dtypep()->skipRefp(), UnpackArrayDType);
        if (!arrayp) return;
        const uint64_t elements = arrayp->rangep()->elementsConst();
        const int elementLimit = v3Global.opt.fSliceElementLimit();
        if (elements > static_cast<uint64_t>(elementLimit) && elementLimit > 0) {
            forceLimitError(nodep);
            return;
        }
        AstRelease* newlistp = nullptr;
        for (uint64_t elemIdx = 0; elemIdx < elements; ++elemIdx) {
            newlistp = AstNode::addNext(
                newlistp,
                new AstRelease{nodep->fileline(), cloneAndSel(nodep->lhsp(), elements, elemIdx,
                                                              elemIdx != 0, false)});
        }
        nodep->replaceWith(newlistp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstNodeCons* nodep) override {
        VL_RESTORER(m_okConsArray);
        m_okConsArray = true;
        iterateChildren(nodep);
    }
    void visit(AstConsArray* nodep) override {
        UASSERT_OBJ(!m_assignp || m_okConsArray, nodep,
                    "Array initialization should have been removed earlier");
        iterateChildren(nodep);
    }
    // An array value, e.g. from a cast, may be selected from, or converted whole, e.g. in a stream
    void iterateOkConsArray(AstNodeExpr* const nodep) {
        VL_RESTORER(m_okConsArray);
        m_okConsArray = true;
        iterateChildren(nodep);
    }
    void visit(AstCvtArrayToArray* nodep) override { iterateOkConsArray(nodep); }
    void visit(AstCvtArrayToPacked* nodep) override { iterateOkConsArray(nodep); }
    void visit(AstCvtUnpackToQueue* nodep) override { iterateOkConsArray(nodep); }

    template <typename T_NodeBiop>
    void expandBiOp(T_NodeBiop* biopp) {
        AstNodeBiop* nodep = biopp;
        if (nodep->user1SetOnce()) return;  // Process once
        UINFO(9, "  Bi-Eq/Neq expansion " << nodep);

        // Only expand if lhs is an unpacked array (we assume type checks already passed)
        const AstNodeDType* const fromDtp = nodep->lhsp()->dtypep()->skipRefp();
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(fromDtp, UnpackArrayDType)) {
            AstNodeBiop* logp = nullptr;

            const int elements = adtypep->rangep()->elementsConst();
            for (int elemIdx = 0; elemIdx < elements; ++elemIdx) {
                // EQ(a,b) -> LOGAND(EQ(ARRAYSEL(a,0), ARRAYSEL(b,0)), ...[1])
                // Original node is replaced, so it is safe to copy it one time even if it is
                // impure.
                T_NodeBiop* const clonep = new T_NodeBiop{
                    nodep->fileline(),
                    cloneAndSel(nodep->lhsp(), elements, elemIdx, elemIdx != 0, true),
                    cloneAndSel(nodep->rhsp(), elements, elemIdx, elemIdx != 0, true)};
                if (!logp) {
                    logp = clonep;
                } else {
                    switch (nodep->type()) {
                    case VNType::Eq:  // FALLTHRU
                    case VNType::EqCase:
                        logp = new AstLogAnd{nodep->fileline(), logp, clonep};
                        break;
                    case VNType::Neq:  // FALLTHRU
                    case VNType::NeqCase:
                        logp = new AstLogOr{nodep->fileline(), logp, clonep};
                        break;
                    default: nodep->v3fatalSrc("Unknown node type processing array slice"); break;
                    }
                }
            }
            UASSERT_OBJ(logp, nodep, "Unpacked array with empty indices range");
            nodep->replaceWith(logp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            nodep = logp;
        }

        iterateChildren(nodep);
    }

    void visit(AstEq* nodep) override { expandBiOp(nodep); }
    void visit(AstNeq* nodep) override { expandBiOp(nodep); }
    void visit(AstEqCase* nodep) override { expandBiOp(nodep); }
    void visit(AstNeqCase* nodep) override { expandBiOp(nodep); }

    void visit(AstArraySel* nodep) override {
        // Select an element of a slice from the sliced array, so that it can be written
        AstSliceSel* const slicep = VN_CAST(nodep->fromp(), SliceSel);
        if (slicep) {
            // The index is the offset from the lowest selected element, at most as wide as
            // needed to index the slice (V3Width), so not wider than the 32-bit position
            FileLine* const fl = nodep->fileline();
            AstNodeExpr* const lsbp = slicep->lsbp()->unlinkFrBack();
            AstNodeExpr* offsetp = nodep->bitp()->unlinkFrBack();
            UASSERT_OBJ(offsetp->width() <= lsbp->width(), nodep, "Index wider than position");
            if (offsetp->width() < lsbp->width()) {
                offsetp = new AstExtend{fl, offsetp, lsbp->width()};
            }
            AstNodeExpr* const indexp = new AstAdd{fl, lsbp, offsetp};
            indexp->dtypeFrom(lsbp);
            AstArraySel* const newp = new AstArraySel{fl, slicep->fromp()->unlinkFrBack(), indexp};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            iterate(newp);  // The sliced array may be a slice too
            return;
        }
        iterateOkConsArray(nodep);
    }

    void visit(AstSliceSel* nodep) override {
        // Slice used as a bare value, e.g. a $display argument. Build it via
        // VlUnpacked::slice<N_Out>(loIdx), as DYN_SLICE already does for Queues.
        // As the target of an assignment, use VlUnpacked::sliceRef<N_Out>(loIdx) instead,
        // which writes through to the array rather than to a copy.
        const bool isTarget = m_assignp && VN_AS(m_assignp, NodeAssign)->lhsp() == nodep;
        iterateChildren(nodep);
        AstNodeExpr* const fromp = nodep->fromp()->unlinkFrBack();
        AstCMethodHard* const newp
            = new AstCMethodHard{nodep->fileline(), fromp,
                                 isTarget ? VCMethod::ARRAY_SLICE_REF : VCMethod::ARRAY_SLICE};
        newp->addPinsp(nodep->lsbp()->unlinkFrBack());
        newp->dtypeFrom(nodep);  // Reuse the already-correct sliced array dtype
        newp->didWidth(true);
        newp->protect(false);
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit SliceVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~SliceVisitor() override {
        V3Stats::addStat("Optimizations, Slice array assignments", m_statAssigns);
        V3Stats::addStat("Optimizations, Slice array skips due to size limit",
                         m_statSliceElementSkips);
        V3Stats::addStat("Optimizations, Slice sources read once", m_statRhsReadOnce);
        V3Stats::addStat("Optimizations, Slice sources read once into locals", m_statRhsLocals);
    }
};

//######################################################################
// Link class functions

void V3Slice::sliceAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { SliceVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("slice", 0, dumpTreeEitherLevel() >= 3);
}
