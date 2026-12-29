// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Add C++ casts across expression size changes
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2004-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
// V3Cast's Transformations:
//
// Each module:
//      For each expression, if above expression requires 32 bits,
//      and this isn't, cast to 32 bits.
//      Likewise for 64 bit expressions.
//
// C++ rules:
//      Integral promotions allow conversion to larger int.  Unsigned is only
//      used if a int would not fit the value.
//
//      Bools converts to int, not unsigned.
//
//      Most operations return unsigned if either operand is unsigned.
//
//      Unsignedness can be lost on results of the below operations, as they
//      may need the sign bit for proper operation:
//              /, %, /=, %=, <, <=, >, or >=
//
//      Signed values are always sign extended on promotion or right shift,
//      even if assigning to a unsigned.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Cast.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Cast state, as a visitor of each AstNode

class CastVisitor final : public VNVisitor {
    // NODE STATE
    // Entire netlist:
    //   AstNode::user1()               // bool.  Node needs no cast to compute with it as unsigned
    //                                  // of its castSize()
    const VNUser1InUse m_inuser1;

    // STATE
    const AstNodeDType* m_consArrayElemDTypep = nullptr;  // Current array constructor element type
    // Arguments of enclosing 'with' clauses, by name, index arguments in [1]
    std::map<std::string, const AstLambdaArgRef*> m_argps[2];

    // METHODS

    void insertCast(AstNodeExpr* nodep, int needsize) {  // We'll insert ABOVE passed node
        VNRelinker relinkHandle;
        nodep->unlinkFrBack(&relinkHandle);
        // A cast to fewer bits than the value needs keeps only those bits, e.g. of a position
        // added up in a quad indexing a word
        AstCCast* const castp = new AstCCast{nodep->fileline(), nodep, needsize,
                                             std::min(nodep->widthMin(), needsize)};
        UINFO(4, "  MadeCast " << static_cast<void*>(castp) << " for " << nodep);
        relinkHandle.relink(castp);
        // UINFOTREE(9, castp, "", "castins");
        //
        ensureLower32Cast(castp);
        nodep->user1(1);  // Now must be of known size
        castp->user1(isKnownSize(castp));
    }
    // Smaller ones are promoted to an int
    static bool isKnownSize(const AstCCast* nodep) { return nodep->size() >= VL_IDATASIZE; }
    // Whether the C++ type of a value may be, or be promoted to, an int, as it may be if it is
    // integral and has at most 'width' bits
    static bool mayBeInt(const AstNodeExpr* nodep, int width) {
        return nodep->dtypep()->skipRefp()->isIntegralOrPacked() && nodep->widthMin() <= width;
    }
    // Whether the C++ type of an operator may be bool, whatever its operands are. All of those
    // with a result of one bit may be, but for bitwise ones and VL_REDXOR.
    static bool mayBeBool(const AstNodeExpr* nodep) {
        return nodep->widthMin() == 1 && !VN_IS(nodep, And) && !VN_IS(nodep, Or)
               && !VN_IS(nodep, Xor) && !VN_IS(nodep, Not) && !VN_IS(nodep, RedXor);
    }
    static int castSize(int width) {
        if (width > VL_IDATASIZE && width <= VL_QUADSIZE) {
            return VL_QUADSIZE;
        } else if (width <= 8) {
            return 8;
        } else if (width <= 16) {
            return 16;
        } else {
            return VL_IDATASIZE;
        }
    }
    static int castSize(const AstNode* nodep) { return castSize(nodep->width()); }
    // The C type of a variable follows its widthMin (see cTypeRecurse), which is below its
    // width for a temporary made from an expression after V3Clean
    static int castSizeByWidthMin(const AstVar* varp) { return castSize(varp->widthMin()); }
    // The widthMin of the argument of an enclosing 'with' clause that a reference is to
    int declWidthMin(const AstLambdaArgRef* refp) const {
        const auto& argps = m_argps[refp->index()];
        const auto it = argps.find(refp->name());
        // Not found outside its 'with' clause, e.g. in a 'randomize() with' in the clause
        return it == argps.end() ? refp->widthMin() : it->second->widthMin();
    }
    void ensureCast(AstNodeExpr* nodep) {
        if (castSize(nodep->backp()) != castSize(nodep) || !nodep->user1()) {
            if (!nodep->isNull() && !nodep->isString() && !nodep->isDouble())
                insertCast(nodep, castSize(nodep->backp()));
        }
    }
    // Cast a constructor value to the C type of the element or member 'dtypep' it is stored in,
    // as V3Clean widened the value to its C++ width
    void ensureCastValue(AstNodeExpr* valuep, const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (dtypep->isIntegralOrPacked() && dtypep->width() <= VL_QUADSIZE) {
            insertCast(valuep, castSize(dtypep->width()));
        }
    }
    // cppcheck-suppress constParameterPointer // lhsp might be changed
    void ensureLower32Cast(AstCCast* nodep) {
        // If we have uint64 = CAST(uint64(x)) then the upcasting
        // really needs to be CAST(uint64(CAST(uint32(x))).
        // Otherwise a (uint64)(a>b) would return wrong value, as
        // less than has nondeterministic signedness.
        if (nodep->isQuad() && !nodep->lhsp()->isQuad() && !VN_IS(nodep->lhsp(), CCast)) {
            insertCast(nodep->lhsp(), VL_IDATASIZE);
        }
    }
    void ensureNullChecked(AstNodeExpr* nodep) {
        // TODO optimize to track null checked values and avoid where possible
        if (!VN_IS(nodep->backp(), NullCheck)) {
            VNRelinker relinkHandle;
            nodep->unlinkFrBack(&relinkHandle);
            relinkHandle.relink(new AstNullCheck{nodep->fileline(), nodep});
        }
    }
    void markCallArgs(AstNode* argsp) {
        // A variable may bind to a reference parameter, so it must not be cast
        for (AstNode* argp = argsp; argp; argp = argp->nextp())
            if (VN_IS(argp, VarRef)) argp->user1(true);
    }

    // VISITORS
    void visit(AstNodeUniop* nodep) override {
        iterateChildren(nodep);
        if (nodep->sizeMattersLhs()) ensureCast(nodep->lhsp());
        nodep->user1(nodep->lhsp()->user1() && !mayBeBool(nodep));
    }
    void visit(AstNodeBiop* nodep) override {
        iterateChildren(nodep);
        if (nodep->sizeMattersLhs()) ensureCast(nodep->lhsp());
        if (nodep->sizeMattersRhs()) ensureCast(nodep->rhsp());
        // A right shift or a select has the C++ type of the value it shifts, not of the count
        const bool isRShift = VN_IS(nodep, ShiftR) || VN_IS(nodep, Sel);
        nodep->user1((nodep->lhsp()->user1() || (nodep->rhsp()->user1() && !isRShift))
                     && !mayBeBool(nodep));
    }
    void visit(AstGetcN* nodep) override {
        iterateChildren(nodep);
        nodep->user1(0);  // VL_GETC_N returns a CData
    }
    void visit(AstNodeSel* nodep) override {
        visit(static_cast<AstNodeBiop*>(nodep));
        nodep->user1(!mayBeInt(nodep, VL_SHORTSIZE));
    }
    void visit(AstCond* nodep) override {
        // All class types are castable to each other. If they are of different types,
        // a compilation error will be thrown, so an explicit cast is required. Types were
        // already checked by V3Width and dtypep of a condition operator is a type of their
        // common base class, so both classes can be safely casted.
        const AstClassRefDType* const thenClassDtypep
            = VN_CAST(nodep->thenp()->dtypep()->skipRefp(), ClassRefDType);
        const AstClassRefDType* const elseClassDtypep
            = VN_CAST(nodep->elsep()->dtypep()->skipRefp(), ClassRefDType);
        const bool castRequired = thenClassDtypep && elseClassDtypep
                                  && (thenClassDtypep->classp() != elseClassDtypep->classp());
        if (castRequired) {
            const AstClass* const commonBaseClassp
                = VN_AS(nodep->dtypep()->skipRefp(), ClassRefDType)->classp();
            if (thenClassDtypep->classp() != commonBaseClassp) {
                AstNodeExpr* thenp = nodep->thenp()->unlinkFrBack();
                nodep->thenp(new AstCCast{thenp->fileline(), thenp, nodep});
            }
            if (elseClassDtypep->classp() != commonBaseClassp) {
                AstNodeExpr* elsep = nodep->elsep()->unlinkFrBack();
                nodep->elsep(new AstCCast{elsep->fileline(), elsep, nodep});
            }
        }
        visit(static_cast<AstNodeTriop*>(nodep));
        // The type is not that of the condition
        nodep->user1(nodep->thenp()->user1() || nodep->elsep()->user1());
    }
    void visit(AstNodeTriop* nodep) override {
        iterateChildren(nodep);
        nodep->user1(nodep->lhsp()->user1() | nodep->rhsp()->user1() | nodep->thsp()->user1());
        if (nodep->sizeMattersLhs()) ensureCast(nodep->lhsp());
        if (nodep->sizeMattersRhs()) ensureCast(nodep->rhsp());
        if (nodep->sizeMattersThs()) ensureCast(nodep->thsp());
    }
    void visit(AstNodeQuadop* nodep) override {
        iterateChildren(nodep);
        nodep->user1(nodep->lhsp()->user1() | nodep->rhsp()->user1() | nodep->thsp()->user1()
                     | nodep->fhsp()->user1());
        if (nodep->sizeMattersLhs()) ensureCast(nodep->lhsp());
        if (nodep->sizeMattersRhs()) ensureCast(nodep->rhsp());
        if (nodep->sizeMattersThs()) ensureCast(nodep->thsp());
        if (nodep->sizeMattersFhs()) ensureCast(nodep->fhsp());
    }
    void visit(AstCCast* nodep) override {
        iterateChildren(nodep);
        ensureLower32Cast(nodep);
        nodep->user1(isKnownSize(nodep));
    }
    void visit(AstConsArray* nodep) override {
        VL_RESTORER(m_consArrayElemDTypep);
        m_consArrayElemDTypep = nodep->dtypep()->skipRefp()->subDTypep();
        iterateChildren(nodep);
        if (nodep->defaultp()) ensureCastValue(nodep->defaultp(), m_consArrayElemDTypep);
        nodep->user1(1);
    }
    void visit(AstConsArrayItem* nodep) override {
        iterateChildren(nodep);
        // V3Clean widened valuep()->dtypep(), so use the parent array's element type
        // to avoid narrowing conversions in C++ aggregate initialization.
        ensureCastValue(nodep->valuep(), m_consArrayElemDTypep);
    }
    void visit(AstConsAssoc* nodep) override {
        iterateChildren(nodep);
        if (nodep->defaultp()) {
            ensureCastValue(nodep->defaultp(), nodep->dtypep()->skipRefp()->subDTypep());
        }
        nodep->user1(1);
    }
    void visit(AstConsDynArray* nodep) override {
        iterateChildren(nodep);
        if (nodep->defaultp()) {
            ensureCastValue(nodep->defaultp(), nodep->dtypep()->skipRefp()->subDTypep());
        }
        nodep->user1(1);
    }
    void visit(AstConsQueue* nodep) override {
        iterateChildren(nodep);
        if (nodep->defaultp()) {
            ensureCastValue(nodep->defaultp(), nodep->dtypep()->skipRefp()->subDTypep());
        }
        nodep->user1(1);
    }
    void visit(AstConsStructItem* nodep) override {
        iterateChildren(nodep);
        ensureCastValue(nodep->valuep(), nodep->memberp());
    }
    void visit(AstConsWildcard* nodep) override {
        iterateChildren(nodep);
        if (nodep->defaultp()) {
            ensureCastValue(nodep->defaultp(), nodep->dtypep()->skipRefp()->subDTypep());
        }
        nodep->user1(1);
    }
    void visit(AstExprStmt* nodep) override {
        iterateChildren(nodep);
        nodep->user1(nodep->resultp()->user1());
    }
    void visit(AstNegate* nodep) override {
        iterateChildren(nodep);
        if (nodep->lhsp()->widthMin() == 1 && !nodep->lhsp()->isWide()) {
            // We want to avoid a GCC "converting of negative value" warning
            // from our expansion of
            //    out = {32{a<b}}  =>   out = - (a<b)
            insertCast(nodep->lhsp(), castSize(nodep));
        } else {
            if (nodep->sizeMattersLhs()) ensureCast(nodep->lhsp());
        }
        nodep->user1(nodep->lhsp()->user1());
    }
    void visit(AstVarRef* nodep) override {
        if (nodep->user1()) return;
        // Call arguments, which may be passed by reference, and $c text take the variable itself.
        // abovep is null for a later element of a list, such as of arguments or C text.
        const AstNode* const abovep = nodep->firstAbovep();
        if (nodep->access().isReadOnly() && VN_IS(abovep, NodeExpr) && !VN_IS(abovep, CCast)
            && !VN_IS(abovep, NodeCCall) && !VN_IS(abovep, CMethodHard) && !VN_IS(abovep, SFormatF)
            && !VN_IS(abovep, ArraySel) && !VN_IS(abovep, StructSel) && !VN_IS(abovep, RedXor)
            && !VN_IS(abovep, CExprUser)
            && (nodep->varp()->basicp() && !nodep->varp()->basicp()->isForkSync()
                && !nodep->varp()->basicp()->isProcessRef() && !nodep->varp()->basicp()->isEvent())
            && abovep->width() && castSize(nodep) != castSizeByWidthMin(nodep->varp())) {
            // Cast vars to IData first, else below has upper bits wrongly set
            //  CData x=3; out = (QData)(x<<30);
            insertCast(nodep, castSize(nodep));
        }
        nodep->user1(1);
    }
    // Bind the arguments of 'with' clause 'nodep' for its expression, restoring after
    // each name alone, as copying the whole map per clause costs memory quadratic in depth
    void visit(AstWith* nodep) override {
        const AstLambdaArgRef* const argps[2] = {nodep->valueArgRefp(), nodep->indexArgRefp()};
        const AstLambdaArgRef* prevps[2] = {nullptr, nullptr};
        for (int i = 0; i < 2; ++i) {
            const AstLambdaArgRef*& boundp = m_argps[i][argps[i]->name()];
            prevps[i] = boundp;
            boundp = argps[i];
        }
        iterateChildren(nodep);
        for (int i = 0; i < 2; ++i) {
            if (prevps[i]) {
                m_argps[i][argps[i]->name()] = prevps[i];
            } else {
                m_argps[i].erase(argps[i]->name());
            }
        }
    }
    void visit(AstLambdaArgRef* nodep) override {
        // A lambda argument is declared as its 'with' clause's argument is, so like a variable,
        // cast it where it is used wider, else C++ promotes a 16-bit one to a signed int
        const AstNode* const abovep = nodep->firstAbovep();
        if (VN_IS(abovep, NodeExpr) && !VN_IS(abovep, CCast)
            && castSize(nodep) != castSize(declWidthMin(nodep))) {
            insertCast(nodep, castSize(nodep));
        }
        nodep->user1(1);
    }
    void visit(AstNodeCCall* nodep) override {
        markCallArgs(nodep->argsp());
        iterateChildren(nodep);
    }
    void visit(AstConst* nodep) override {
        // Constants are of unknown size if smaller than 33 bits, because
        // we're too lazy to wrap every constant in the universe in
        // ((IData)#).
        nodep->user1(nodep->isQuad() || nodep->isWide() || nodep->isNull());
    }

    // Null dereference protection
    void visit(AstNullCheck* nodep) override {
        iterateChildren(nodep);
        nodep->user1(nodep->lhsp()->user1());
    }
    void visit(AstCMethodCall* nodep) override {
        markCallArgs(nodep->argsp());
        iterateChildren(nodep);
        ensureNullChecked(nodep->fromp());
        nodep->user1(!mayBeInt(nodep, VL_SHORTSIZE));
    }
    void visit(AstCMethodHard* nodep) override {
        iterateChildren(nodep);
        // Some return a C++ int, such as size()
        nodep->user1(!mayBeInt(nodep, VL_IDATASIZE));
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildren(nodep);
        ensureNullChecked(nodep->fromp());
        nodep->user1(!mayBeInt(nodep, VL_SHORTSIZE));
    }
    void visit(AstStructSel* nodep) override {
        iterateChildren(nodep);
        nodep->user1(!mayBeInt(nodep, VL_SHORTSIZE));
    }

    // NOPs
    void visit(AstVar*) override {}

    //--------------------
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit CastVisitor(AstNetlist* nodep) { iterate(nodep); }
    ~CastVisitor() override = default;
};

//######################################################################
// Cast class functions

void V3Cast::castAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { CastVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("cast", 0, dumpTreeEitherLevel() >= 3);
}
