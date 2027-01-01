// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Generate randomization procedures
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
// V3Randomize's Transformations:
//
// Each randomize() method call:
//      Mark class of object on which randomize() is called
// Mark all classes that inherit from previously marked classed
// Mark all classes whose instances are randomized member variables of marked classes
// Each marked class:
//      * define a virtual randomize() method that randomizes its random variables
// Each call to randomize():
//      * define __Vrandwith### functions for randomize() calls with inline constraints and
//        put then into randomized classes
//      * replace calls to randomize() that use inline constraints with calls to __Vrandwith###
//        functions
// The constraints of each randomize() are lowered by the constraint solver
// back-end (V3SolverBackend.h); this file is the solver-neutral front end.
// Classes reached along many more paths of rand class handles than the distinct handles on
// them (a class graph of many paths to the same classes, or a tree of objects of the same
// classes) are merged at runtime: their objects' constraints are set up by their own class
// and merged into the solve one object at a time (see RandDispatch), rather than cloned
// along every path.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "verilatedos.h"

#include "V3Randomize.h"

#include "V3Ast.h"
#include "V3ConstPool.h"
#include "V3Error.h"
#include "V3File.h"
#include "V3FileLine.h"
#include "V3Global.h"
#include "V3Graph.h"
#include "V3MemberMap.h"
#include "V3SolverBackend.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"

#include <algorithm>
#include <array>
#include <cctype>
#include <queue>
#include <set>
#include <tuple>
#include <unordered_set>
#include <utility>

VL_DEFINE_DEBUG_FUNCTIONS;

// ######################################################################
// General file-level definitions

using ActiveSet = std::unordered_set<const AstClass*>;

// Parts of __VBasicRand (BASIC_RANDOMIZE_FUNC_NAME), see addBasicRandomizeBody
static constexpr const char* BASIC_RANDOMIZE_VARS_FUNC_NAME = "__VBasicRandVars";
static constexpr const char* BASIC_RANDOMIZE_OBJS_FUNC_NAME = "__VBasicRandObjs";
static constexpr const char* BASIC_RANDOMIZE_OBJS_PRE_FUNC_NAME = "__VBasicRandObjsPre";
static constexpr const char* BASIC_RANDOMIZE_ELEMS_FUNC_NAME = "__VBasicRandElems";
static constexpr const char* BASIC_RANDOMIZE_ELEMS_FAIL_PRE_FUNC_NAME = "__VBasicRandElemsFailPre";
static constexpr const char* BASIC_RANDOMIZE_SOLVED_ELEMS_FUNC_NAME = "__VBasicRandSolvedElems";
// Parts of randomize(): its pre-randomize phase, then the rest, which ends with its
// post-randomize phase if successful (IEEE 1800-2023 18.6)
static constexpr const char* PRE_RANDOMIZE_TASK_NAME = "__VrandPre";
static constexpr const char* NOCB_RANDOMIZE_FUNC_NAME = "__VrandNoCb";
// How the randomize() of the object's class resizes arrays, see V3SolverLowering::arraySizing
static constexpr const char* ARRAY_SIZING_FUNC_NAME = "__VrandSizes";
static constexpr const char* POST_RANDOMIZE_TASK_NAME = "__VrandPost";
// The task setting the modes of the static constraints of an object, see
// getCreateStaticModesTask
static constexpr const char* STATIC_MODES_TASK_NAME = "__Vset_static_constraint_modes";
// The task setting the modes an object holds apart from its per-instance rand_mode array, see
// getCreateObjectModesTask
static constexpr const char* OBJECT_MODES_TASK_NAME = "__Vset_object_rand_modes";

// ######################################################################
// Determines if a class is used with randomization

enum ClassRandom : uint8_t {
    NONE,  // randomize() is not called
    IS_RANDOMIZED,  // randomize() is called
    IS_RANDOMIZED_GLOBAL,  // randomize() is called with global constraints
    IS_RANDOMIZED_INLINE,  // randomize() with args is called
    IS_STD_RANDOMIZED,  // std::randomize() is called
};

// ######################################################################
// Establishes the target of a rand_mode() call

// Check if two expressions select the same data, however their variables are referenced
static bool sameSelection(const AstNode* ap, const AstNode* bp, bool withNext = false) {
    // Not sameTree(): a std::randomize() argument is a read-write reference, and a 'with'
    // clause reference is a read, with the class of a static variable
    do {
        if (!ap || !bp) return ap == bp;
        if (ap->type() != bp->type()) return false;
        if (const AstNodeVarRef* const refp = VN_CAST(ap, NodeVarRef)) {
            if (refp->varp() != VN_AS(bp, NodeVarRef)->varp()) return false;
        } else if (const AstMemberRef* const selp = VN_CAST(ap, MemberRef)) {
            const AstMemberRef* const bselp = VN_AS(bp, MemberRef);
            if (selp->varp() != bselp->varp() || !sameSelection(selp->fromp(), bselp->fromp())) {
                return false;
            }
        } else if (!ap->isSame(bp) || !sameSelection(ap->op1p(), bp->op1p(), true)
                   || !sameSelection(ap->op2p(), bp->op2p(), true)
                   || !sameSelection(ap->op3p(), bp->op3p(), true)
                   || !sameSelection(ap->op4p(), bp->op4p(), true)) {
            return false;
        }
        ap = ap->nextp();
        bp = bp->nextp();
    } while (withNext);
    return true;
}

// Array of the one-dimensional integral or handle element selected by fromp, else nullptr
static AstVar* randModeElemArrayp(AstNodeExpr* fromp) {
    AstNodeExpr* arrayp = nullptr;
    if (const AstArraySel* const arraySelp = VN_CAST(fromp, ArraySel)) {
        arrayp = arraySelp->fromp();
    } else if (const AstDynArraySel* const selp = VN_CAST(fromp, DynArraySel)) {
        arrayp = selp->fromp();
    } else if (const AstQueueSel* const selp = VN_CAST(fromp, QueueSel)) {
        if (!selp->fromBack()) arrayp = selp->fromp();
    } else if (const AstAssocSel* const selp = VN_CAST(fromp, AssocSel)) {
        arrayp = selp->fromp();
    } else if (const AstWildcardSel* const selp = VN_CAST(fromp, WildcardSel)) {
        arrayp = selp->fromp();
    }
    AstVar* varp = nullptr;
    if (const AstVarRef* const varrefp = VN_CAST(arrayp, VarRef)) {
        varp = varrefp->varp();
    } else if (const AstMemberRef* const memberRefp = VN_CAST(arrayp, MemberRef)) {
        varp = memberRefp->varp();
    }
    // One dimension of an array of integral or class handle elements
    if (!varp) return nullptr;
    const AstNodeDType* const elemDtp = fromp->dtypep()->skipRefp();
    if (!elemDtp->isIntegralOrPacked() && !VN_IS(elemDtp, ClassRefDType)) return nullptr;
    return varp;
}

// Whether a packed type is an enum or a packed array of enums. An enum member of a packed
// struct or union is not restricted to its values (IEEE 1800-2023 18.4).
static bool packedHasEnum(const AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefToEnump();
    if (VN_IS(dtypep, EnumDType)) return true;
    if (const AstPackArrayDType* const arrayDtp = VN_CAST(dtypep, PackArrayDType)) {
        return packedHasEnum(arrayDtp->subDTypep());
    }
    return false;
}

// A class-handle expression controls its object's fields unless it selects a rand variable.
static AstClass* randModeObjectClassp(const AstNodeExpr* const fromp) {
    if (!fromp || VN_IS(fromp, VarRef) || VN_IS(fromp, MemberRef)) return nullptr;
    const AstClassRefDType* const classRefp = VN_CAST(fromp->dtypep()->skipRefp(), ClassRefDType);
    if (!classRefp) return nullptr;
    const AstNodeExpr* basep = fromp;
    while (true) {
        if (VN_IS(basep, StructSel)) return nullptr;
        if (const AstNodeSel* const selp = VN_CAST(basep, NodeSel)) {
            basep = selp->fromp();
        } else {
            break;
        }
    }
    if (const AstVarRef* const refp = VN_CAST(basep, VarRef)) {
        if (refp->varp()->isRand()) return nullptr;
    } else if (const AstMemberRef* const refp = VN_CAST(basep, MemberRef)) {
        if (refp->varp()->isRand()) return nullptr;
    }
    return classRefp->classp();
}

struct RandModeTarget final {
    // MEMBERS
    AstVar* const receiverp;  // Variable that is the target of the rand_mode() call
    AstNodeExpr* const fromp;  // Expression from which the rand_mode() call originates
    AstClass* const classp;  // Class in which rand_mode should be set

    // METHODS
    static RandModeTarget get(AstNodeExpr* fromp, AstNodeModule* modp) {
        if (!fromp) return {nullptr, nullptr, VN_AS(modp, Class)};
        if (AstClass* const classp = randModeObjectClassp(fromp)) return {nullptr, fromp, classp};
        if (AstDynArraySel* const selp = VN_CAST(fromp, DynArraySel)) {
            return RandModeTarget::get(selp->fromp(), modp);
        }
        if (AstQueueSel* const selp = VN_CAST(fromp, QueueSel)) {
            return RandModeTarget::get(selp->fromp(), modp);
        }
        if (AstArraySel* const arraySelp = VN_CAST(fromp, ArraySel)) {
            return RandModeTarget::get(arraySelp->fromp(), modp);
        }
        AstVar* receiverp = nullptr;
        AstClass* classp = VN_CAST(modp, Class);
        if (AstVarRef* const varrefp = VN_CAST(fromp, VarRef)) {
            receiverp = varrefp->varp();
            if (receiverp->isRand()) {
                fromp = nullptr;
                if (receiverp->lifetime().isStatic()) {
                    classp = VN_AS(varrefp->classOrPackagep(), Class);
                }
            }
        } else if (AstMemberRef* const memberRefp = VN_CAST(fromp, MemberRef)) {
            receiverp = memberRefp->varp();
            if (receiverp->isRand()) {
                fromp = memberRefp->fromp();
                classp = VN_AS(fromp->dtypep()->skipRefp(), ClassRefDType)->classp();
            }
        }
        UASSERT_OBJ(receiverp, fromp, "Unknown rand_mode() receiver");
        if (!receiverp->isRand()) {
            AstClassRefDType* const classRefDtp
                = VN_CAST(receiverp->dtypep()->skipRefp(), ClassRefDType);
            classp = classRefDtp ? classRefDtp->classp() : nullptr;
        }
        return {receiverp, fromp, classp};
    }
};

// Check a rand/randc variable's type against IEEE 1800-2023 18.4's
// allowed list. Purely diagnostic: codegen sites that would otherwise
// mishandle one of these types guard themselves on V3Error::errorCount()
// rather than relying on anything checked here.
static void checkRandTypeEligibility(AstNode* contextp, AstNodeDType* dtypep, bool isRandc) {
    dtypep = dtypep->skipRefp();
    if (AstNodeDType* const subp = dtypep->subDTypep()) {
        checkRandTypeEligibility(contextp, subp, isRandc);  // Containers inherit rand/randc kind
        return;
    }
    if (VN_IS(dtypep, ClassRefDType)) {
        // rand on a class handle is legal (recursive randomization).
        // Only randc is disallowed.
        if (isRandc) {
            contextp->v3error("'randc' on an object handle (IEEE 1800-2023 18.4: object "
                              "handles shall not be declared randc)");
        }
        return;
    }
    if (const AstIfaceRefDType* const ifacep = VN_CAST(dtypep, IfaceRefDType)) {
        // A class property can only hold a *virtual* interface handle --
        // a plain interface can't be a class member at all -- so a
        // rand-qualified var landing here is always the virtual kind.
        UASSERT_OBJ(ifacep->isVirtual(), dtypep, "Non-virtual interface as class property type");
        // Not in 18.4's enumerated random-variable domain, same reasoning
        // as chandle/string/event; also generates C++ that does not
        // compile if left unchecked.
        contextp->v3error("'rand'/'randc' on a virtual interface handle (not "
                          "in IEEE 1800-2023 18.4's random-variable type domain)");
        return;
    }
    if (const AstNodeUOrStructDType* const structp = VN_CAST(dtypep, NodeUOrStructDType)) {
        if (structp->packed()) return;  // Integral by construction; members checked separately
        if (VN_IS(structp, UnionDType)) {
            contextp->v3error("'rand'/'randc' on an unpacked union (IEEE "
                              "1800-2023 18.4: unpacked unions shall not be declared as rand "
                              "or randc)");
            return;
        }
        for (AstMemberDType* const memberp : structp->memberspList()) {
            // Each unpacked-struct member independently declares its own rand/randc.
            if (memberp->rand().isRandomizable()) {
                checkRandTypeEligibility(memberp, memberp->subDTypep(), memberp->rand().isRandC());
            }
        }
        return;
    }
    const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType);
    // V3Width has already resolved every dtype by this pass, and every
    // other leaf kind (class handle, virtual interface, struct/union) was
    // already dispatched above, so a rand-qualified var's dtype can only
    // be a BasicDType here.
    UASSERT_OBJ(basicp, dtypep, "Unexpected non-basic leaf dtype for rand var");
    if (basicp->isDouble()) {
        // rand on a real variable is legal; only randc is disallowed.
        if (isRandc) {
            contextp->v3error("'randc' on a real variable (IEEE 1800-2023 18.4: "
                              "real variables shall not be declared randc)");
        }
        return;
    }
    switch (basicp->keyword()) {
    case VBasicDTypeKwd::STRING:
    case VBasicDTypeKwd::CHANDLE:
    case VBasicDTypeKwd::EVENT: {
        const char* const articlep = basicp->keyword() == VBasicDTypeKwd::EVENT ? "an" : "a";
        contextp->v3error("'rand'/'randc' on " << articlep << " " << basicp->keyword().typeName()
                                               << " variable (not in IEEE 1800-2023 18.4's "
                                                  "random-variable type domain)");
        break;
    }
    default: break;
    }
}

// True if the class handle, or array of handles, opp reads depends on the value of a rand
// variable through what selects it: a random index of a select, a method of an object so
// selected, or a node other than a select with a state index, a member or the variable, that
// depends on one, as a slice at a random index or a function of a random argument
static bool handleRandDependent(const AstNode* opp) {
    const AstNode* curp = opp;
    while (true) {
        if (const AstNodeSel* const selp = VN_CAST(curp, NodeSel)) {
            if (selp->bitp()->user1()) return true;
            curp = selp->fromp();
        } else if (const AstMemberRef* const memberp = VN_CAST(curp, MemberRef)) {
            curp = memberp->fromp();
        } else if (const AstStructSel* const structSelp = VN_CAST(curp, StructSel)) {
            curp = structSelp->fromp();
        } else if (const AstMethodCall* const callp = VN_CAST(curp, MethodCall)) {
            // Of the arguments, see visit(AstNodeFTaskRef); then the object it is called on
            if (callp->user1()) return true;
            curp = callp->fromp();
        } else {
            return !VN_IS(curp, NodeVarRef) && curp->user1();
        }
    }
}

// True if opp depends on the value of a rand variable
static bool dependsOnRandValue(const AstNode* opp) {
    // A class handle is not a solver variable, only its rand members are (see
    // visit(AstMemberRef)), so e.g. a 'handle != null' guard is evaluated as state. But a
    // handle whose value depends on a random variable through what selects it does too.
    if (!opp) return false;
    // A method of an object a random index selects is not marked by its object, see
    // visit(AstNodeFTaskRef)
    if (opp->isClassHandleValue()) return handleRandDependent(opp);
    return opp->user1();
}

// True if opp is an array of class handles, or of arrays of them
static bool isHandleArray(const AstNode* opp) {
    const AstNodeDType* dtypep = opp->dtypep()->skipRefp();
    if (!dtypep->isNonPackedArray()) return false;
    while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
    return VN_IS(dtypep, ClassRefDType);
}

// True if any operand depends on the value of a rand variable
static bool anyOpRandDependent(const AstNode* nodep) {
    // A comparison of arrays of class handles compares handles, as of single ones above
    if (VN_IS(nodep, Eq) || VN_IS(nodep, Neq) || VN_IS(nodep, EqCase) || VN_IS(nodep, NeqCase)) {
        const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
        const AstNodeExpr* const lhsp = biopp->lhsp();
        const AstNodeExpr* const rhsp = biopp->rhsp();
        if (isHandleArray(lhsp) && isHandleArray(rhsp)) {
            return (lhsp->user1() && handleRandDependent(lhsp))
                   || (rhsp->user1() && handleRandDependent(rhsp));
        }
    }
    return dependsOnRandValue(nodep->op1p()) || dependsOnRandValue(nodep->op2p())
           || dependsOnRandValue(nodep->op3p()) || dependsOnRandValue(nodep->op4p());
}

// For a static member of a class that is neither a base nor a derived class of classp,
// return that class, else nullptr
static const AstClass* foreignStaticClassp(const AstClass* classp, const AstVar* varp) {
    if (!varp->lifetime().isStatic()) return nullptr;
    const AstClass* const declClassp = VN_CAST(varp->aboveLoopp(), Class);
    return declClassp && !AstClass::isClassRelated(classp, declClassp) ? declClassp : nullptr;
}

// Class of a class handle, or of an array/assoc/queue of class handles, else nullptr
static AstClass* handleClassp(const AstVar* varp) {
    const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
    while (const AstNodeDType* const subp = dtypep->subDTypep()) dtypep = subp->skipRefp();
    const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
    return classRefp ? classRefp->classp() : nullptr;
}

// True if classp reaches declClassp's members through rand class handles
static bool reachesThroughRandHandle(const AstClass* classp, const AstClass* declClassp,
                                     ActiveSet& visited) {
    return classp->existsMember([&](const AstClass*, const AstVar* varp) {
        // A handle an argument list made randomizable is random only in that call
        if (!varp->rand().isRand()) return false;
        const AstClass* const memberClassp = handleClassp(varp);
        if (!memberClassp) return false;
        if (AstClass::isClassExtendedFrom(memberClassp, declClassp)) return true;
        return visited.insert(memberClassp).second
               && reachesThroughRandHandle(memberClassp, declClassp, visited);
    });
}

using ClassDeclModMap = std::unordered_map<const AstClass*, const AstNodeModule*>;

// A class handle in a rand unpacked struct, as its struct variable, then the struct members
// selected to it, outermost first
using StructHandlePath = std::vector<AstNode*>;
// The handles whose objects are solved with the objects holding their structs, see
// RandomizeMarkVisitor::cloneStructHandleConstraints; only looked up
using SolvedStructHandles = std::set<StructHandlePath>;

// The path of handlep, a handle of RandomizeUtil::solvedStructHandlep
static StructHandlePath structHandlePath(const AstStructSel* handlep) {
    StructHandlePath path;
    const AstNodeExpr* exprp = handlep;
    while (const AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
        path.push_back(selp->memberp());
        exprp = selp->fromp();
    }
    const AstVarRef* const refp = VN_CAST(exprp, VarRef);
    path.push_back(refp ? refp->varp() : VN_AS(exprp, MemberRef)->varp());
    std::reverse(path.begin(), path.end());
    return path;
}

//######################################################################
// Visitor that marks classes needing a randomize() method

// Whether a constraint selects members of array elements in a way a constraint cloned for an
// object of its class does not support: by an index other than a constant, an enclosing foreach
// constraint's index, or an expression of those, or by two such expressions in the constraint.
// The foreach indices are tracked top-down, so the cost is linear in the constraint's size.
class ElementIndexVisitor final : public VNVisitorConst {
    // STATE
    std::unordered_set<const AstVar*> m_idxVarps;  // Indices of the enclosing foreach constraints
    int m_exprs = 0;  // Selects by an expression of constants and foreach indices
    bool m_other = false;  // A select by another index
    VDouble0& m_statNodesr;  // Nodes visited

    // METHODS
    void addIndex(const AstNode* nodep, std::vector<const AstVar*>& addedps) {
        const AstVar* const varp = VN_CAST(nodep, Var);
        if (varp && m_idxVarps.insert(varp).second) addedps.push_back(varp);
    }
    bool isOtherRef(const AstNode* nodep) const {
        const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef);
        return VN_IS(nodep, NodeFTaskRef) || (refp && !m_idxVarps.count(refp->varp()));
    }
    void classify(const AstNodeExpr* indexp) {
        if (VN_IS(indexp, Const)) return;
        // A foreach index offset by a constant, as of an array not ranged from 0
        if (const AstSub* const subp = VN_CAST(indexp, Sub)) {
            if (VN_IS(subp->rhsp(), Const)) indexp = subp->lhsp();
        } else if (const AstAdd* const addp = VN_CAST(indexp, Add)) {
            if (VN_IS(addp->rhsp(), Const)) indexp = addp->lhsp();
            if (VN_IS(addp->lhsp(), Const)) indexp = addp->rhsp();
        }
        const AstNodeVarRef* const refp = VN_CAST(indexp, NodeVarRef);
        if (refp && m_idxVarps.count(refp->varp())) return;
        if (indexp->exists([this](const AstNode* nodep) { return isOtherRef(nodep); })) {
            m_other = true;
        } else {
            ++m_exprs;
        }
    }

    // VISITORS
    void visit(AstConstraintForeach* nodep) override {
        ++m_statNodesr;
        std::vector<const AstVar*> addedps;
        for (const AstNode* elemp = nodep->headerp()->elementsp(); elemp; elemp = elemp->nextp())
            addIndex(elemp, addedps);
        iterateChildrenConst(nodep);
        for (const AstVar* const varp : addedps) m_idxVarps.erase(varp);
    }
    void visit(AstMemberRef* nodep) override {
        ++m_statNodesr;
        if (VN_IS(nodep->fromp(), ArraySel) || VN_IS(nodep->fromp(), DynArraySel)
            || VN_IS(nodep->fromp(), QueueSel)) {
            classify(VN_AS(nodep->fromp(), NodeSel)->bitp());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        ++m_statNodesr;
        iterateChildrenConst(nodep);
    }

public:
    // CONSTRUCTORS
    ElementIndexVisitor(const AstConstraint* constrp, VDouble0& statNodesr)
        : m_statNodesr{statNodesr} {
        iterateConst(const_cast<AstConstraint*>(constrp));
    }
    ~ElementIndexVisitor() override = default;
    bool unsupported() const { return m_other || m_exprs > 1; }
};

// What an access path starts from, through members and selects
static const AstNode* pathRootp(const AstNode* nodep) {
    while (true) {
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
            nodep = refp->fromp();
        } else if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            nodep = selp->fromp();
        } else {
            return nodep;
        }
    }
}

class RandomizeMarkVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on Netlist
    //  AstClass::user1()       -> bool.  Set true to indicate needs randomize processing
    //  AstNodeModule::user1()  -> bool.  Set true to indicate needs std::randomize processing
    //  AstNodeExpr::user1()    -> bool.  Set true to indicate constraint expression depending on a
    //                                    randomized variable
    //  AstVar::user1()         -> bool.  Set true to indicate needs rand_mode
    //  AstVar::user2p()        -> AstNodeModule*. Pointer to containing module
    //  AstNodeFTask::user2p()  -> AstNodeModule*. Pointer to containing module
    //  AstMemberRef::user2p()  -> AstNodeModule*. Pointer to containing module, nullptr if
    //                                    in a cloned constraint
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;

    using BaseToDerivedMap = std::unordered_map<const AstClass*, std::vector<AstClass*>>;

    BaseToDerivedMap m_baseToDerivedMap;  // Mapping from base classes to classes that extend them
    BaseToDerivedMap m_allDerivedMap;  // As m_baseToDerivedMap, but complete before traversal
    // Classes whose derived classes have modes for their rand variables, see markDerivedRands.
    std::unordered_set<const AstClass*> m_derivedRandsMarked;
    // Classes whose objects' constraints, or whose own constraints, whole-object constraint_mode()
    // marked, see markObjectConstraintModes.
    std::unordered_set<const AstClass*> m_objectModesMarked;
    std::unordered_set<const AstClass*> m_derivedModesMarked;
    // Interface classes to the classes implementing them other than as their first base, only
    // for marking: the walk naming shadowed members follows the first bases alone
    BaseToDerivedMap m_ifaceToImplMap;
    // Whether a class's constraints select element members unsupported in clones, as computed
    std::unordered_map<const AstClass*, bool> m_byIndexClasses;
    VDouble0 m_statElementIndexNodes;  // Statistic tracking
    std::unordered_map<const AstClass*, ActiveSet>
        m_classesReaching;  // Classes reaching a class's statics through rand handles
    std::unordered_map<const AstClass*, std::vector<const AstClass*>>
        m_handleHolders;  // Classes holding a rand class handle of each class
    bool m_handleHoldersBuilt = false;  // m_handleHolders is complete
    std::vector<AstClass*> m_classps;  // All classes, in tree order
    // The classes randomize() is called on, as declared: their objects, and those of the classes
    // derived from them, solve their own constraints (see solvesOwnClasses)
    std::unordered_set<const AstClass*> m_randomizedClassps;
    // The inline constraints of the randomize() calls of each class
    std::unordered_map<const AstClass*, std::vector<const AstWith*>> m_inlineWithps;
    std::unordered_map<const AstClass*, bool> m_readsRandStatics;  // See readsRandStatic
    // How a constraint uses a static rand member of another class
    enum class StaticUse : uint8_t { RANDOM, STATE, UNSUPPORTED };
    // By class of the constraint and class declaring the member
    std::unordered_map<const AstClass*, std::unordered_map<const AstClass*, StaticUse>>
        m_staticUses;
    // A step of the walk from the objects of the class of a constraint to the objects its
    // randomization has, see stepReach()
    enum Step : uint8_t {
        HANDLE,  // An object of the declared class of a rand class handle
        HANDLE_MEMBERS,  // The rand class handles of such an object a class declares or inherits
        DERIVED,  // An object of a class derived from the class of a handle, or held by one
        DERIVED_OWN,  // Such an object of a class extending one so reached, by its own members
        DERIVED_MEMBERS,  // The rand class handles of such an object a class declares or inherits
        STEPS
    };
    // How objects reach those having the static rand members of a class, as bits
    static constexpr uint8_t REACH_DECLARED = 1;  // Through rand class handles
    static constexpr uint8_t REACH_DERIVED = 2;  // Also through a class derived from a handle's
    // State of a step in the walk, for finding the strongly connected components (Tarjan)
    struct StepState final {
        int index = -1;  // Order of visit, -1 if not visited
        int lowlink = 0;  // Least order of visit reached
        size_t stackIndex = 0;  // Position on the stack
        bool onStack = false;  // On the stack of the components being found
        uint8_t reach = 0;  // REACH_* bits
    };
    // The walk of the steps for the objects having the static rand members of a class
    struct StaticOwner final {
        const AstClass* ownerp = nullptr;  // The class
        std::unordered_map<const AstClass*, std::array<StepState, STEPS>> states;
        std::vector<std::pair<const AstClass*, Step>> stack;  // Of the components being found
        int index = 0;  // Next order of visit
        std::unordered_map<const AstClass*, bool>
            extendsOwner;  // Per class, if it is or extends it
        // Per class, and whether with the members it inherits, how its rand class handles
        // reach the objects having the members, as StepState::reach
        std::array<std::unordered_map<const AstClass*, uint8_t>, 2> memberReaches;
        // As memberReaches, also with the classes derived from the class
        std::array<std::unordered_map<const AstClass*, uint8_t>, 2> constraintReaches;
    };
    std::unordered_map<const AstClass*, StaticOwner> m_staticOwners;  // By declaring class
    // The class declaring each static member of a class
    std::unordered_map<const AstVar*, const AstClass*> m_staticDeclClassps;
    size_t m_staticReachSteps = 0;  // Statistic tracking
    RandDispatch& m_dispatch;  // Rand class handles whose objects' constraints dispatch
    ClassDeclModMap m_classDeclModps;  // Non-class module declaring each class
    AstClass* m_classp = nullptr;  // Current class
    AstNode* m_constraintExprGenp = nullptr;  // Current constraint or constraint if expression
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeStmt* m_stmtp = nullptr;  // Current statement
    AstNodeFTaskRef* m_stdRandCallp = nullptr;  // Current std::randomize() call
    bool m_inStdWith = false;  // True when inside a 'with {}' clause
    std::set<AstNodeVarRef*> m_staticRefs;  // References to static variables under `with` clauses
    AstWith* m_withp = nullptr;  // Current 'with' constraint node
    const AstClass* m_constraintClassp = nullptr;  // Class of the current class constraint
    // For each 'item' name, whether the innermost enclosing array-method 'with' declaring it
    // iterates a rand array
    std::unordered_map<std::string, bool> m_withItems;
    // References to the 'item' of an enclosing 'with' over a rand array, found in their scope
    std::unordered_set<const AstLambdaArgRef*> m_randItemRefps;
    ClonedConstraints& m_cloneObjps;  // Constraints made by cloning
    // A clone of the constraints of the objects of a rand handle array, see cloneElementClones
    struct ElemClone final {
        AstNodeExpr* arrRefp;  // The array, owned
        std::string prefix;  // Name prefix of the clones
        AstClass* targetClassp;  // The class the clones are of
    };
    std::vector<ElemClone> m_elemClones;
    // Member paths that constraints and 'with' clauses select through
    // The member paths constraints select through, each by its id: a path's id is interned from
    // the id of the path before its last member and that member, so a path costs a constant for
    // each member, not for each prefix (see addSelectedPaths)
    struct PathIdKeyHash final {
        size_t operator()(const std::pair<uint64_t, const AstVar*>& key) const {
            return std::hash<uint64_t>{}(key.first) * 31 + std::hash<const AstVar*>{}(key.second);
        }
    };
    std::unordered_map<std::pair<uint64_t, const AstVar*>, uint64_t, PathIdKeyHash> m_pathIds;
    std::unordered_set<uint64_t> m_selectedPaths;
    // Ids of the paths of the member selects found by addSelectedPaths, by select
    std::unordered_map<const AstNodeExpr*, uint64_t> m_selectIds;
    // Of each class, the declared classes of the non-rand class handles its constraints read
    // rand members through, see stateReadClasses()
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> m_stateReadClasses;
    // Rand class handle arrays whose objects' constraints read, through a non-rand class
    // handle, objects their holder holds, see coupleStateReads()
    std::unordered_set<const AstVar*> m_coupledArrayps;
    // The paths, from the class declaring their first, of the rand class handles, or of an
    // array of them, to the objects coupleStateReads() solves with an object that may hold
    // what their constraints read, which are then compared with all those that may (see
    // ClonedConstraint::allHolders); for membership only
    std::set<RandomizeUtil::HolderPath> m_comparedReaderPaths;
    size_t m_statCoupledHandles = 0;  // Rand class handles coupled, see coupleStateReads()
    size_t m_statCycleReadHandles = 0;  // Rand class handles of cycles, see markCycleReads()
    size_t m_statCoupledLimit = 0;  // Couplings over RAND_COUPLED_OBJECTS, not made
    size_t m_statMergedClasses = 0;  // Classes merged at runtime, see mergeReconvergent()
    size_t m_statMergedReaders = 0;  // Merged reading objects coupled, see coupleMergedReader()
    // The paths per distinct handle, and the clones, past which a class is merged at runtime,
    // see mergeReconvergent()
    static constexpr size_t RAND_MERGE_PATHS = 4;
    static constexpr size_t RAND_MERGE_CLONES = 256;
    // The most objects coupled handles add to those a randomize() solves together, and the
    // most of those counted before
    static constexpr size_t RAND_COUPLED_OBJECTS = 16;
    static constexpr size_t RAND_UNCOUPLED_OBJECTS = 65536;
    // Of each randomized class, the objects a randomize() of it solves together before any
    // coupling, see coupleHolders()
    std::unordered_map<const AstClass*, size_t> m_uncoupledObjects;
    std::unordered_map<const AstClass*, size_t> m_constraintCounts;  // See constraintCount()
    // Of each class, of each class read through, see holdersComplete()
    std::unordered_map<const AstClass*, std::unordered_map<const AstClass*, bool>>
        m_holdersComplete;
    std::unordered_set<AstVar*>& m_elemModeArrays;  // Arrays with per-element rand_mode()
    AstClass* m_withClassp = nullptr;  // Class of obj in the current obj.randomize() with
    AstClass* m_thisWithClassp = nullptr;  // Class of the current this.randomize() with
    // Variables the argument list of the current randomize() with names
    std::unordered_set<const AstVar*> m_withArgVarps;
    using ConstraintNames = std::unordered_map<const AstClass*, std::unordered_set<std::string>>;
    // Names of the constraints of each class, not its base classes, found when first needed and
    // updated as constraints are cloned into it, see cloneObjectConstraint, which is the only
    // place this visitor adds a constraint to a class. Only looked up.
    ConstraintNames m_constraintNames;
    VDouble0 m_statConstraintNameSteps;  // Constraints and classes searched for a name
    SolvedStructHandles& m_solvedStructHandles;  // See cloneStructHandleConstraints
    VDouble0 m_statStructHandleClones;  // Constraints cloned by cloneStructHandleConstraints

    // METHODS
    // Mark the rand variables, except handles, of the class of a globally constrained member
    void markGlobalConstrainedVars(const AstClass* classp) {
        for (const AstClass* cp = classp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (AstNode* const memberp : cp->memberspList()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->rand().isRandomizable()) continue;
                // A handle is globally constrained only if a constraint selects through it
                if (!VN_IS(varp->dtypep()->skipRefp(), ClassRefDType))
                    varp->globalConstrained(true);
            }
        }
    }
    // Whether an index depends on a variable being randomized, by its marks, or on the 'item'
    // of an enclosing 'with' over a rand array
    bool isMarkedRandItemIndex(const AstNodeExpr* const indexp) const {
        return isMarkedRandIndex(indexp)
               || indexp->exists([this](const AstLambdaArgRef* const refp) {
                      return m_randItemRefps.count(refp);
                  });
    }
    // Whether an array index depends on a variable being randomized, by its marks
    static bool isMarkedRandIndex(const AstNodeExpr* indexp) {
        // Not isRandIndex: std::randomize() arguments get their own variables only later
        return indexp->exists([](const AstNode* const nodep) {
            return (VN_IS(nodep, NodeVarRef) || VN_IS(nodep, MemberRef)) && nodep->user1();
        });
    }
    // Whether the constraints of the class select members of array elements in a way a
    // constraint cloned for an object of the class does not support (see ElementIndexVisitor)
    bool selectsElementMembersByIndex(const AstClass* classp) {
        // Such an object keeps its own randomize(). Otherwise its constraints are solved with
        // the containing object's, e.g. as that may constrain the size of the array.
        const auto pair = m_byIndexClasses.emplace(classp, false);
        if (!pair.second) return pair.first->second;
        pair.first->second
            = classp->existsMember([this](const AstClass*, const AstConstraint* constrp) {
                  return ElementIndexVisitor{constrp, m_statElementIndexNodes}.unsupported();
              });
        return pair.first->second;
    }
    // Class of a rand class handle, or of a rand array of class handles, else nullptr
    static AstClass* randHandleClassp(const AstVar* varp) {
        return varp->rand().isRandomizable() ? handleClassp(varp) : nullptr;
    }
    // Classes whose rand class handles reach the static members of declClassp (as
    // reachesThroughRandHandle), propagated backwards from the holders of declClassp handles;
    // cached per declClassp. Cost: classes and handles times the inheritance depth, as
    // foreachMember and isClassExtendedFrom walk the base classes, the same bound as one
    // reachesThroughRandHandle search
    const ActiveSet& classesReaching(const AstClass* declClassp) {
        const auto pair = m_classesReaching.emplace(declClassp, ActiveSet{});
        ActiveSet& reachingps = pair.first->second;
        if (!pair.second) return reachingps;
        if (!m_handleHoldersBuilt) {
            // From the whole netlist: during the traversal m_classps is still partial
            m_handleHoldersBuilt = true;
            v3Global.rootp()->foreach([&](AstClass* const classp) {
                classp->foreachMember([&](AstClass* const, AstVar* const varp) {
                    if (const AstClass* const memberClassp = randHandleClassp(varp)) {
                        m_handleHolders[memberClassp].push_back(classp);
                    }
                });
            });
        }
        std::vector<const AstClass*> workps;
        const auto addHoldersOf = [&](const std::vector<const AstClass*>& holderps) {
            for (const AstClass* const holderp : holderps) {
                if (reachingps.emplace(holderp).second) workps.push_back(holderp);
            }
        };
        for (const auto& it : m_handleHolders) {
            if (AstClass::isClassExtendedFrom(it.first, declClassp)) addHoldersOf(it.second);
        }
        while (!workps.empty()) {
            const AstClass* const classp = workps.back();
            workps.pop_back();
            const auto it = m_handleHolders.find(classp);
            if (it != m_handleHolders.end()) addHoldersOf(it->second);
        }
        return reachingps;
    }
    // Mark the rand class handles through which classp reaches the static members of
    // declClassp, and those of the objects they hold
    void markHandlesReaching(AstClass* classp, const AstClass* declClassp, ActiveSet& visited) {
        const ActiveSet& reachingps = classesReaching(declClassp);
        classp->foreachMember([&](AstClass* const, AstVar* const varp) {
            AstClass* const memberClassp = randHandleClassp(varp);
            if (!memberClassp) return;
            if (!AstClass::isClassExtendedFrom(memberClassp, declClassp)
                && !reachingps.count(memberClassp)) {
                return;
            }
            varp->globalConstrained(true);
            if (visited.emplace(memberClassp).second) {
                markHandlesReaching(memberClassp, declClassp, visited);
            }
        });
    }
    // Give a mode to the rand variables of each class derived from classp, maybe indirectly,
    // which rand_mode() of an object of classp sets if the object is of that class (IEEE
    // 1800-2023 18.8)
    void markDerivedRands(AstClass* const classp) {
        if (!m_derivedRandsMarked.emplace(classp).second) return;
        const auto it = m_allDerivedMap.find(classp);
        if (it == m_allDerivedMap.end()) return;
        for (AstClass* const derivedp : it->second) {
            for (AstNode* memberp = derivedp->membersp(); memberp; memberp = memberp->nextp()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->isRand()) continue;
                RandomizeMode randMode = {};
                randMode.usesMode = true;
                varp->user1(randMode.asUQuad);
            }
            markDerivedRands(derivedp);
        }
    }
    // As markHandlesReaching, for classp and every class derived from it, as an object of a
    // derived class is randomized with the constraints it inherits
    void markHierarchyHandlesReaching(AstClass* classp, const AstClass* declClassp,
                                      ActiveSet& visited) {
        markHandlesReaching(classp, declClassp, visited);
        const auto it = m_allDerivedMap.find(classp);
        if (it == m_allDerivedMap.end()) return;
        for (AstClass* const derivedp : it->second) {
            markHierarchyHandlesReaching(derivedp, declClassp, visited);
        }
    }
    // Mark the rand handles that the member selects of a constraint select through
    void markSelectedHandles(AstNode* nodep, AstClass* classp) {
        // Such a member is solved with the class of the constraint, so the constraint and the
        // member's own constraints are solved together (IEEE 1800-2023 18.5.8). Other members
        // are randomized by their own randomize().
        nodep->foreach([](const AstMemberRef* selp) {
            AstVar* varp = nullptr;
            if (const AstNodeVarRef* const refp = VN_CAST(selp->fromp(), NodeVarRef)) {
                varp = refp->varp();
            } else if (const AstMemberRef* const fromSelp = VN_CAST(selp->fromp(), MemberRef)) {
                varp = fromSelp->varp();
            }
            if (varp && varp->rand().isRandomizable()) varp->globalConstrained(true);
        });
        // So is the object of a rand handle a function is called with: as a random argument,
        // its members are solved before the call (IEEE 1800-2023 18.5.11)
        nodep->foreach([](const AstNodeFTaskRef* callp) {
            for (const AstArg* const argp : callp->argspList()) {
                if (AstVar* const varp = RandomizeUtil::randHandleVarp(argp->exprp())) {
                    varp->globalConstrained(true);
                }
            }
        });
        // V3Width made a static member selected through rand class handles a VarRef of its
        // class, so the handles it is reached through are found by the class
        UASSERT_OBJ(classp, nodep, "No class for the constraint");
        nodep->foreach([&](const AstNodeVarRef* refp) {
            if (!refp->varp()->rand().isRandomizable()) return;
            const AstClass* const declClassp = foreignStaticClassp(classp, refp->varp());
            if (!declClassp) return;
            ActiveSet visited;
            markHierarchyHandlesReaching(classp, declClassp, visited);
        });
    }
    // Add the member paths selected in nodep, each from a member of the class of the constraint,
    // or of the object objp a 'with' clause randomizes, then the handle members after it, with
    // every prefix
    void addSelectedPaths(const AstNode* nodep, const AstNodeExpr* objp) {
        nodep->foreach([&](const AstMemberRef* refp) {
            if (objp) {
                addSelectedPathFrom(refp, objp);
                return;
            }
            // The path to the object selected from, and so each prefix, the prefix of a select
            // of its own when it is one
            if (VN_IS(refp->fromp(), MemberRef) || VN_IS(refp->fromp(), VarRef)) {
                m_selectedPaths.emplace(selectPathId(refp->fromp()));
            }
        });
        m_selectIds.clear();
    }
    // The id of the path exprp, a member select or a variable, interned: from the variable, or
    // from the first member selected after another expression; each select of a constraint is
    // found once, as its outer selects find it again
    uint64_t selectPathId(const AstNodeExpr* exprp) {
        const auto it = m_selectIds.find(exprp);
        if (it != m_selectIds.end()) return it->second;
        uint64_t id;
        if (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
            const AstNodeExpr* const fromp = selp->fromp();
            const uint64_t fromId
                = VN_IS(fromp, MemberRef) || VN_IS(fromp, VarRef) ? selectPathId(fromp) : 0;
            id = internPathId(fromId, selp->varp());
        } else {
            id = internPathId(0, VN_AS(exprp, VarRef)->varp());
        }
        m_selectIds.emplace(exprp, id);
        return id;
    }
    uint64_t internPathId(uint64_t fromId, const AstVar* varp) {
        return m_pathIds.emplace(std::make_pair(fromId, varp), m_pathIds.size() + 1).first->second;
    }
    // Add the path of the select refp from objp, the object of a 'with' clause, and its
    // prefixes; the members after objp, without objp itself
    void addSelectedPathFrom(const AstMemberRef* refp, const AstNodeExpr* objp) {
        std::vector<const AstVar*> path;
        const AstNodeExpr* fromp = refp->fromp();
        while (const AstMemberRef* const fromRefp = VN_CAST(fromp, MemberRef)) {
            if (fromp->sameTree(objp)) break;
            path.push_back(fromRefp->varp());
            fromp = fromRefp->fromp();
        }
        const AstVarRef* const rootp = VN_CAST(fromp, VarRef);
        if (rootp && !rootp->sameTree(objp)) path.push_back(rootp->varp());
        std::reverse(path.begin(), path.end());
        uint64_t id = 0;
        for (const AstVar* const varp : path) {
            id = internPathId(id, varp);
            m_selectedPaths.emplace(id);
        }
    }
    // Whether a constraint selects through the member path from rootVarRefp
    bool isSelectedPath(const AstVarRef* rootVarRefp, const std::vector<AstVar*>& path) const {
        uint64_t id = 0;
        const auto findId = [&](const AstVar* varp) {
            const auto it = m_pathIds.find(std::make_pair(id, varp));
            id = it == m_pathIds.end() ? 0 : it->second;
            return id != 0;
        };
        if (!findId(rootVarRefp->varp())) return false;
        for (const AstVar* const varp : path) {
            if (!findId(varp)) return false;
        }
        return m_selectedPaths.count(id);
    }
    // Check if an expression in a 'with' clause is a std::randomize() argument
    bool isStdRandomizeArg(const AstNodeExpr* exprp) const {
        if (!m_inStdWith || !m_stdRandCallp) return false;
        // Only the arguments are random (IEEE 1800-2023 18.12); for arr[0], not arr[1]
        for (AstArg* const argp : m_stdRandCallp->argspList()) {
            if (sameSelection(exprp, argp->exprp())) return true;
        }
        return false;
    }
    // True if classp, or a class derived from it, reaches declClassp through rand handles
    bool hierarchyReaches(const AstClass* classp, const AstClass* declClassp,
                          ActiveSet& visited) const {
        if (reachesThroughRandHandle(classp, declClassp, visited)) return true;
        const auto it = m_allDerivedMap.find(classp);
        if (it == m_allDerivedMap.end()) return false;
        for (const AstClass* const derivedp : it->second) {
            if (hierarchyReaches(derivedp, declClassp, visited)) return true;
        }
        return false;
    }
    // Whether class classp is, or extends, the class of owner; once per class
    bool extendsOwner(StaticOwner& owner, const AstClass* classp) {
        const auto pair = owner.extendsOwner.emplace(classp, classp == owner.ownerp);
        bool& extends = pair.first->second;
        if (!pair.second) return extends;
        ++m_staticReachSteps;
        V3Global::opCountInc();
        const AstClassExtends* const extp = classp->extendsp();
        if (!extends && extp && !extp->isImplements()) {
            extends = extendsOwner(owner, extp->classp());
        }
        return extends;
    }
    // The classes of the rand class handles a class declares
    static std::vector<const AstClass*> handleClasses(const AstClass* classp) {
        std::vector<const AstClass*> classps;
        for (const AstNode* const memberp : classp->memberspList()) {
            const AstVar* const varp = VN_CAST(memberp, Var);
            const AstClass* const memberClassp = varp ? handleClassp(varp) : nullptr;
            if (memberClassp && varp->rand().isRandomizable()) classps.push_back(memberClassp);
        }
        return classps;
    }
    // How the objects reached by step from class classp reach those having the static rand
    // members of the class of owner: an object has the objects its rand class handles hold, of
    // the handles' classes or of classes extending or implementing them (IEEE 1800-2023
    // 18.5.9), and the steps from an object having the members are not followed. REACH_DERIVED
    // is set when they are reached through a class derived from the class of a handle, whose
    // constraints are known only at run time. Each step is walked once per owner, finding the
    // strongly connected components of the steps (Tarjan), so in time linear in the classes
    // and their members. The steps from a step of a class not having the members:
    //   HANDLE           HANDLE_MEMBERS of the class, and the derived classes (*)
    //   HANDLE_MEMBERS   HANDLE of the rand class handles the class declares, and
    //                    HANDLE_MEMBERS of the class it extends
    //   DERIVED          DERIVED_MEMBERS of the class, and the derived classes (*)
    //   DERIVED_OWN      DERIVED of the rand class handles the class declares, and the derived
    //                    classes (*)
    //   DERIVED_MEMBERS  DERIVED of the rand class handles the class declares, and
    //                    DERIVED_MEMBERS of the class it extends
    //   (*) DERIVED_OWN of each class extending it, DERIVED of each implementing it
    uint8_t stepReach(StaticOwner& owner, const AstClass* classp, Step step) {
        StepState& state = owner.states[classp][step];
        if (state.index >= 0) return state.reach;
        ++m_staticReachSteps;
        V3Global::opCountInc();
        state.index = state.lowlink = owner.index++;
        state.stackIndex = owner.stack.size();
        state.onStack = true;
        owner.stack.emplace_back(classp, step);
        const auto visitNext = [&](const AstClass* nextClassp, Step nextStep) {
            const StepState& next = owner.states[nextClassp][nextStep];
            const bool visited = next.index >= 0;
            state.reach |= stepReach(owner, nextClassp, nextStep);
            if (!visited || next.onStack) {
                state.lowlink = std::min(state.lowlink, visited ? next.index : next.lowlink);
            }
        };
        const bool members = step == HANDLE_MEMBERS || step == DERIVED_MEMBERS;
        const bool has = !members && extendsOwner(owner, classp);
        state.reach |= has ? (step == HANDLE ? REACH_DECLARED : REACH_DERIVED) : 0;
        if (!has) {
            // The members it declares, and those it inherits
            const Step memberStep = step == HANDLE || step == HANDLE_MEMBERS ? HANDLE : DERIVED;
            const bool ownMembers = members || step == DERIVED_OWN;
            if (ownMembers) {
                for (const AstClass* const cp : handleClasses(classp)) visitNext(cp, memberStep);
            }
            const AstClassExtends* const extp = classp->extendsp();
            if (members && extp && !extp->isImplements()) visitNext(extp->classp(), step);
            if (step == HANDLE) visitNext(classp, HANDLE_MEMBERS);
            if (step == DERIVED) visitNext(classp, DERIVED_MEMBERS);
            // The classes extending it, by the members they declare, or implementing it
            const auto it = members ? m_allDerivedMap.end() : m_allDerivedMap.find(classp);
            if (it != m_allDerivedMap.end()) {
                for (const AstClass* const cp : it->second) {
                    // Only an interface class extends several classes, but has no members, so
                    // which of its steps does not matter
                    const AstClassExtends* const cpExtp = cp->extendsp();
                    const bool extends = !cpExtp->isImplements() && cpExtp->classp() == classp;
                    visitNext(cp, extends ? DERIVED_OWN : DERIVED);
                }
            }
        }
        // The root of a component: its steps reach what any reaches
        if (state.lowlink == state.index) {
            uint8_t reach = 0;
            for (size_t i = state.stackIndex; i < owner.stack.size(); ++i) {
                reach |= owner.states[owner.stack[i].first][owner.stack[i].second].reach;
            }
            for (size_t i = state.stackIndex; i < owner.stack.size(); ++i) {
                StepState& memberState = owner.states[owner.stack[i].first][owner.stack[i].second];
                memberState.reach = reach;
                memberState.onStack = false;
            }
            owner.stack.resize(state.stackIndex);
        }
        return state.reach;
    }
    // How the rand class handles of class classp, with or without those it inherits, reach
    // the objects having the static rand members of the class of owner; see
    // StaticOwner::memberReaches. Each class's own members are scanned once per owner.
    uint8_t memberReach(StaticOwner& owner, const AstClass* classp, bool inherited) {
        const auto pair = owner.memberReaches[inherited].emplace(classp, 0);
        uint8_t& reach = pair.first->second;
        if (!pair.second) return reach;
        if (inherited) {
            reach = memberReach(owner, classp, false);
            const AstClassExtends* const extp = classp->extendsp();
            if (extp && !extp->isImplements()) reach |= memberReach(owner, extp->classp(), true);
            return reach;
        }
        for (const AstNode* const memberp : classp->memberspList()) {
            ++m_staticReachSteps;
            V3Global::opCountInc();
            const AstVar* const varp = VN_CAST(memberp, Var);
            const AstClass* const memberClassp = varp ? handleClassp(varp) : nullptr;
            const bool handle = memberClassp && varp->rand().isRandomizable();
            reach |= handle ? stepReach(owner, memberClassp, HANDLE) : 0;
        }
        return reach;
    }
    // How the objects of class classp, or of classes derived from it, reach those having the
    // static rand members of the class of owner, with or without the members it inherits;
    // see StaticOwner::constraintReaches
    uint8_t constraintReach(StaticOwner& owner, const AstClass* classp, bool inherited) {
        const auto pair = owner.constraintReaches[inherited].emplace(classp, 0);
        uint8_t& reach = pair.first->second;
        if (!pair.second) return reach;
        reach = memberReach(owner, classp, inherited);
        const auto it = m_allDerivedMap.find(classp);
        if (it != m_allDerivedMap.end()) {
            for (const AstClass* const cp : it->second) reach |= constraintReach(owner, cp, false);
        }
        return reach;
    }
    // How the constraints of class constraintClassp use a static rand member of declClassp:
    // random if the objects of the constraint's class, or of a class derived from it, reach
    // those having the member through rand class handles of declared classes only, as their
    // constraints are then solved with the constraint's; unsupported if also through a
    // derived class; else a state variable (IEEE 1800-2023 18.4)
    StaticUse staticUse(const AstClass* constraintClassp, const AstClass* declClassp) {
        StaticOwner& owner = m_staticOwners[declClassp];
        owner.ownerp = declClassp;
        const uint8_t reach = constraintReach(owner, constraintClassp, true);
        return (reach & REACH_DERIVED) ? StaticUse::UNSUPPORTED
               : reach                 ? StaticUse::RANDOM
                                       : StaticUse::STATE;
    }
    // True for a static rand member of another class that is a state variable of the current
    // constraint, as decided once per pair of classes by staticUse(), which also takes one
    // whose use is unsupported, after reporting it
    bool isStateStatic(const AstNodeVarRef* nodep) {
        if (!m_constraintClassp) return false;
        const auto declIt = m_staticDeclClassps.find(nodep->varp());
        if (declIt == m_staticDeclClassps.end()) return false;
        const AstClass* const declClassp = declIt->second;
        const auto pair = m_staticUses[m_constraintClassp].emplace(declClassp, StaticUse::RANDOM);
        StaticUse& use = pair.first->second;
        // A static member of a base or derived class is the object's own
        if (pair.second && !AstClass::isClassRelated(m_constraintClassp, declClassp)) {
            use = staticUse(m_constraintClassp, declClassp);
        }
        if (use == StaticUse::UNSUPPORTED) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: Constraint on static rand member "
                                             << nodep->varp()->prettyNameQ()
                                             << " of a class whose objects the randomization"
                                                " reaches through a class derived from the class"
                                                " of a rand class handle");
        }
        return use != StaticUse::RANDOM;
    }
    // Mark the classes of the rand class handles in the rand members of unpacked structs that
    // dtypep holds, also in arrays and nested structs, inStruct if dtypep is in one. Their
    // objects are randomized by their own randomize() (newRandStmtsp), as when randomized
    // alone, so their randomize() is generated.
    void markStructHandleClasses(const AstNodeDType* dtypep, const bool inStruct) {
        dtypep = dtypep->skipRefp();
        if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            AstClass* const classp = classRefp->classp();
            if (inStruct && classp->user1() == NONE) {
                classp->user1(IS_RANDOMIZED);
                markMembers(classp);
                markDerived(classp);
            }
        } else if (const AstStructDType* const structp = VN_CAST(dtypep, StructDType)) {
            if (structp->packed()) return;
            for (const AstMemberDType* const memberp : structp->memberspList()) {
                // IEEE 1800-2023 18.4: a member is random by its own declaration
                if (memberp->rand().isRandomizable()) {
                    markStructHandleClasses(memberp->subDTypep(), true);
                }
            }
        } else if (VN_IS(dtypep, NodeArrayDType) || VN_IS(dtypep, DynArrayDType)
                   || VN_IS(dtypep, QueueDType) || VN_IS(dtypep, AssocArrayDType)
                   || VN_IS(dtypep, WildcardArrayDType)) {
            markStructHandleClasses(dtypep->subDTypep(), inStruct);
        }
    }
    void markMembers(const AstClass* nodep) {
        for (const AstClass* classp = nodep; classp;
             classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
            for (AstNode* const memberp : classp->memberspList()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp) continue;
                // If member is randomizable and of class type, mark its class
                if (varp->rand().isRandomizable()) {
                    // Also the elements of arrays of any dimension
                    const AstClassRefDType* const classRefp = VN_CAST(
                        RandomizeUtil::arrayElementDTypep(varp->dtypep()), ClassRefDType);
                    // Of handles in rand unpacked structs, which their randomize() randomizes
                    if (!classRefp) markStructHandleClasses(varp->dtypep(), false);
                    if (classRefp) {
                        AstClass* const rclassp = classRefp->classp();
                        if (!rclassp->user1()) {
                            rclassp->user1(IS_RANDOMIZED_GLOBAL);
                            markMembers(rclassp);
                            markDerived(rclassp);
                        }
                    }
                    // If the class is randomized inline, all members use rand mode
                    if (nodep->user1() == IS_RANDOMIZED_INLINE) {
                        RandomizeMode randMode = {};
                        randMode.usesMode = true;
                        varp->user1(randMode.asUQuad);
                    }
                }
            }
        }
    }
    void markDerived(const AstClass* nodep) {
        for (const BaseToDerivedMap* const mapp : {&m_baseToDerivedMap, &m_ifaceToImplMap}) {
            const auto it = mapp->find(nodep);
            if (it == mapp->end()) continue;
            for (AstClass* const classp : it->second) {
                if (classp->user1() < nodep->user1()) {
                    classp->user1(nodep->user1());
                    markMembers(classp);
                    markDerived(classp);
                }
            }
        }
    }
    // Mark that constraint_mode() switches each constraint an object of classp holds: of classp
    // and of the classes it extends, and of each class derived from classp, which the object
    // can be (IEEE 1800-2023 18.5.2, 18.9). Not a clone of a constraint of a member object,
    // which is of that object.
    void markObjectConstraintModes(AstClass* const classp, const RandomizeMode constraintMode) {
        if (!m_objectModesMarked.emplace(classp).second) return;
        classp->foreachMember([=](AstClass*, AstConstraint* const constrp) {
            if (!m_cloneObjps.count(constrp)) constrp->user1(constraintMode.asUQuad);
        });
        markDerivedConstraintModes(classp, constraintMode);
    }
    // Those that the classes derived from classp declare, once for each class.
    void markDerivedConstraintModes(const AstClass* const classp,
                                    const RandomizeMode constraintMode) {
        const auto it = m_allDerivedMap.find(classp);
        if (it == m_allDerivedMap.end()) return;
        for (AstClass* const derivedp : it->second) {
            if (!m_derivedModesMarked.emplace(derivedp).second) continue;
            for (AstNode* memberp = derivedp->membersp(); memberp; memberp = memberp->nextp()) {
                AstConstraint* const constrp = VN_CAST(memberp, Constraint);
                if (constrp && !m_cloneObjps.count(constrp))
                    constrp->user1(constraintMode.asUQuad);
            }
            markDerivedConstraintModes(derivedp, constraintMode);
        }
    }
    void markAllDerived() {
        // In tree order, so the marking does not depend on the memory layout
        for (const AstClass* const classp : m_classps) {
            if (classp->user1()) markDerived(classp);
        }
    }
    // Add the handles through which the constraints of classp, and the inline constraints of its
    // randomize() calls (IEEE 1800-2023 18.7), select value members, or members of elements of
    // arrays of class handles, and those through which they select array sizes
    void addSelectedHandles(const AstClass* classp,
                            std::unordered_set<const AstVar*>& elemHandlesr,
                            std::unordered_set<const AstVar*>& sizeHandlesr) const {
        const auto addp = [&](const AstNode* nodep) {
            nodep->foreach([&](const AstMemberRef* refp) {
                if (isHandleElemMember(refp) || isValueMember(refp)) {
                    addSelectHandles(refp->fromp(), elemHandlesr);
                }
            });
            nodep->foreach([&](const AstCMethodHard* methodp) {
                if (isMemberArraySize(methodp)) addSelectHandles(methodp->fromp(), sizeHandlesr);
            });
        };
        for (AstNode* const memberp : classp->memberspList()) {
            if (const AstConstraint* const constrp = VN_CAST(memberp, Constraint)) addp(constrp);
        }
        const auto withIt = m_inlineWithps.find(classp);
        if (withIt == m_inlineWithps.end()) return;
        for (const AstWith* const withp : withIt->second) addp(withp);
    }
    // Whether methodp is the size of an array selected as a member of an object
    static bool isMemberArraySize(const AstCMethodHard* methodp) {
        return isSizeMethod(methodp) && VN_IS(methodp->fromp(), MemberRef);
    }
    static bool isSizeMethod(const AstCMethodHard* methodp) {
        return methodp->method() == VCMethod::DYN_SIZE
               || methodp->method() == VCMethod::ASSOC_SIZE;
    }
    // Whether a constraint item of the class constrains members of array elements by an array
    // size, so the elements are solved for that size
    static bool constrainsElemsBySize(const AstClass* classp) {
        return classp->existsMember([](const AstClass*, const AstConstraint* constrp) {
            for (const AstNode* itemp = constrp->itemsp(); itemp; itemp = itemp->nextp()) {
                if (constrainsElemsBySize(itemp)) return true;
            }
            return false;
        });
    }
    static bool constrainsElemsBySize(const AstNode* itemp) {
        std::unordered_set<const AstVar*> sizedps;  // Arrays whose sizes the item reads
        itemp->foreach([&](const AstCMethodHard* methodp) {
            if (isSizeMethod(methodp)) sizedps.insert(selectedVarp(methodp->fromp()));
        });
        sizedps.erase(nullptr);
        return itemp->exists([&](const AstMemberRef* refp) {
            return isHandleElemMember(refp) && sizedps.count(selectedVarp(elemArrayp(refp)));
        });
    }
    // The array an element member select selects an element of
    static const AstNodeExpr* elemArrayp(const AstMemberRef* refp) {
        return VN_AS(refp->fromp(), NodeSel)->fromp();
    }
    // The variable a variable reference, as of the class's own array, selects, else nullptr
    static const AstVar* selectedVarp(const AstNodeExpr* exprp) {
        const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef);
        return refp ? refp->varp() : nullptr;
    }
    // Whether refp selects a rand value member of an object, not an array or a handle
    static bool isValueMember(const AstMemberRef* refp) {
        const AstNodeDType* const dtypep = refp->varp()->dtypep()->skipRefp();
        return refp->varp()->rand().isRandomizable() && !VN_IS(dtypep, ClassRefDType)
               && !VN_IS(dtypep, NodeArrayDType) && !VN_IS(dtypep, DynArrayDType)
               && !VN_IS(dtypep, QueueDType) && !VN_IS(dtypep, AssocArrayDType);
    }
    // Whether refp selects a member of an element of an array of class handles
    static bool isHandleElemMember(const AstMemberRef* refp) {
        const AstNodeExpr* arrp = nullptr;
        if (VN_IS(refp->fromp(), ArraySel) || VN_IS(refp->fromp(), DynArraySel)
            || VN_IS(refp->fromp(), QueueSel)) {
            arrp = VN_AS(refp->fromp(), NodeSel)->fromp();
        }
        return arrp && VN_IS(RandomizeUtil::arrayElementDTypep(arrp->dtypep()), ClassRefDType);
    }
    // Add the class handles a chain of member and element selects selects through
    static void addSelectHandles(const AstNodeExpr* exprp,
                                 std::unordered_set<const AstVar*>& handlesr) {
        for (; exprp; exprp = selectFromp(exprp)) {
            const AstNodeVarRef* const varRefp = VN_CAST(exprp, NodeVarRef);
            const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef);
            const AstVar* const varp = varRefp      ? varRefp->varp()
                                       : memberRefp ? memberRefp->varp()
                                                    : nullptr;
            if (varp && VN_IS(varp->dtypep()->skipRefp(), ClassRefDType)) handlesr.insert(varp);
        }
    }
    // What a member or element select selects from, else nullptr
    static const AstNodeExpr* selectFromp(const AstNodeExpr* exprp) {
        if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) return refp->fromp();
        if (VN_IS(exprp, ArraySel) || VN_IS(exprp, DynArraySel) || VN_IS(exprp, QueueSel)) {
            return VN_AS(exprp, NodeSel)->fromp();
        }
        if (const AstCMethodHard* const methodp = VN_CAST(exprp, CMethodHard)) {
            return methodp->fromp();
        }
        return nullptr;
    }
    // The declared classes of the non-rand class handles through which the constraints of
    // classp, also inherited ones, read rand members, each once, in the order first read
    const std::vector<const AstClass*>& stateReadClasses(AstClass* classp) {
        const auto pair = m_stateReadClasses.emplace(classp, std::vector<const AstClass*>{});
        std::vector<const AstClass*>& classps = pair.first->second;
        if (!pair.second) return classps;
        std::unordered_set<const AstClass*> seen;
        classp->foreachMember([&](AstClass* const, AstConstraint* const constrp) {
            constrp->foreach([&](const AstMemberRef* refp) {
                if (!refp->varp()->rand().isRandomizable()) return;
                const AstClass* const handleClassp
                    = RandomizeUtil::nonRandHandleClassp(refp->fromp());
                if (handleClassp && seen.emplace(handleClassp).second) {
                    classps.push_back(handleClassp);
                }
            });
        });
        return classps;
    }
    // The objects whose constraints a randomize() of classp clones, through globally
    // constrained rand class handles not through a class twice (see
    // cloneNestedConstraintsRecurse), counted up to most + 1; or, if clones, the constraints
    // it so clones
    size_t coupledObjects(AstClass* classp, size_t most, bool clones = false) {
        size_t count = 0;
        std::vector<const AstClass*> onPath{classp};
        coupledObjectsRecurse(classp, onPath, most, clones, count);
        return count;
    }
    // The constraints of an object of classp, see constraints()
    size_t constraintCount(AstClass* classp) {
        const auto pair = m_constraintCounts.emplace(classp, 0);
        if (pair.second) pair.first->second = constraints(classp).size();
        return pair.first->second;
    }
    void coupledObjectsRecurse(AstClass* classp, std::vector<const AstClass*>& onPath, size_t most,
                               bool clones, size_t& countr) {
        classp->foreachMember([&](AstClass* const, AstVar* const varp) {
            if (countr > most || !varp->rand().isRandomizable() || !varp->globalConstrained()) {
                return;
            }
            const AstClassRefDType* const classRefp
                = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
            if (!classRefp
                || std::find(onPath.begin(), onPath.end(), classRefp->classp()) != onPath.end()) {
                return;
            }
            // The objects of a merged handle are merged by their own class, not cloned
            if (m_dispatch.mergesHandle(classp, classRefp->classp())) return;
            countr += clones ? constraintCount(classRefp->classp()) : 1;
            onPath.push_back(classRefp->classp());
            coupledObjectsRecurse(classRefp->classp(), onPath, most, clones, countr);
            onPath.pop_back();
        });
    }
    // Whether toClassp is readClassp, a class extending it, or one it extends
    static bool mayHold(const AstClass* toClassp, const AstClass* readClassp) {
        return AstClass::isClassRelated(toClassp, readClassp);
    }
    // Whether a randomize() of an object of classp randomizes, through rand class handles, or
    // arrays of them, of it or of the objects it so holds, an object that may be of readClassp
    bool reachesClass(const AstClass* classp, const AstClass* readClassp,
                      std::unordered_set<const AstClass*>& visited) {
        if (!visited.emplace(classp).second) return false;
        return classp->existsMember([&](const AstClass*, const AstVar* varp) {
            if (!varp->rand().isRandomizable()) return false;
            const AstClassRefDType* const classRefp = VN_CAST(
                RandomizeUtil::arrayElementDTypep(const_cast<AstNodeDType*>(varp->dtypep())),
                ClassRefDType);
            return classRefp
                   && (mayHold(classRefp->classp(), readClassp)
                       || reachesClass(classRefp->classp(), readClassp, visited));
        });
    }
    // The walk of holdersComplete()
    struct HoldersWalk final {
        const AstClass* const readClassp;  // Class read through
        std::vector<const AstClass*> onPath;  // Classes on the path walked
        size_t candidates = 0;  // Objects found
        size_t visits = 0;  // Handles visited beyond the class's own
        bool complete = true;  // Whether none is missed
    };
    // Whether the objects RandomizeUtil::holderPaths() returns for classp and readClassp are
    // all those of readClassp, or of a class extending it, a randomize() of classp randomizes;
    // not where one may be reached through an array of handles, a class twice, more handles,
    // or a handle of a class readClassp extends, or past RAND_HOLDERS_MAX of them, or past the
    // handles holderPaths() visits
    bool holdersComplete(AstClass* classp, const AstClass* readClassp) {
        const auto pair = m_holdersComplete[classp].emplace(readClassp, false);
        if (!pair.second) return pair.first->second;
        HoldersWalk walk{readClassp, {classp}};
        if (AstClass::isClassExtendedFrom(classp, readClassp)) ++walk.candidates;
        holdersCompleteRecurse(classp, walk);
        pair.first->second = walk.complete && walk.candidates <= RandomizeUtil::RAND_HOLDERS_MAX;
        return pair.first->second;
    }
    void holdersCompleteRecurse(AstClass* fromClassp, HoldersWalk& walk) {
        fromClassp->foreachMember([&](AstClass* const, AstVar* const varp) {
            if (!walk.complete || !varp->rand().isRandomizable()) return;
            const AstClassRefDType* const classRefp
                = VN_CAST(RandomizeUtil::arrayElementDTypep(varp->dtypep()), ClassRefDType);
            if (!classRefp) return;
            AstClass* const toClassp = classRefp->classp();
            if (RandomizeUtil::isClassHandleArray(varp)) {
                std::unordered_set<const AstClass*> visited;
                if (mayHold(toClassp, walk.readClassp)
                    || reachesClass(toClassp, walk.readClassp, visited)) {
                    walk.complete = false;
                }
                return;
            }
            // Beyond classp's own, as holderPaths() counts them
            if (walk.onPath.size() > 1 && ++walk.visits > RandomizeUtil::RAND_HOLDER_VISITS) {
                walk.complete = false;
                return;
            }
            if (AstClass::isClassExtendedFrom(toClassp, walk.readClassp)) {
                ++walk.candidates;
            } else if (mayHold(toClassp, walk.readClassp)) {
                walk.complete = false;
                return;
            }
            // Where holderPaths() stops
            if (std::find(walk.onPath.begin(), walk.onPath.end(), toClassp) != walk.onPath.end()
                || walk.onPath.size() == RandomizeUtil::RAND_HOLDER_DEPTH) {
                std::unordered_set<const AstClass*> visited;
                if (reachesClass(toClassp, walk.readClassp, visited)) walk.complete = false;
                return;
            }
            walk.onPath.push_back(toClassp);
            holdersCompleteRecurse(toClassp, walk);
            walk.onPath.pop_back();
        });
    }
    // Globally constrain the handles of pathps, unless, beyond rand class handles of classp,
    // that would add more than RAND_COUPLED_OBJECTS to the objects whose constraints a
    // randomize() of a class clones (see cloneNestedConstraintsRecurse), as on a class graph of
    // many paths to the same classes; then the reads stay state. Each such coupling counts the
    // objects of every randomized class, at most the RAND_UNCOUPLED_OBJECTS counted before plus
    // RAND_COUPLED_OBJECTS each: O(couplings * classes), couplings bounded by the reads.
    bool coupleHolders(const std::vector<const RandomizeUtil::HolderPath*>& pathps) {
        bool own = true;  // Only rand class handles of the class, not bounded
        for (const RandomizeUtil::HolderPath* const pathp : pathps) {
            if (pathp->size() > 1) own = false;
        }
        if (!own && m_uncoupledObjects.empty()) {
            for (AstClass* const randClassp : m_classps) {
                if (randClassp->user1()) {
                    m_uncoupledObjects.emplace(randClassp,
                                               coupledObjects(randClassp, RAND_UNCOUPLED_OBJECTS));
                }
            }
        }
        std::vector<AstVar*> newps;
        for (const RandomizeUtil::HolderPath* const pathp : pathps) {
            for (AstVar* const varp : *pathp) {
                if (varp->globalConstrained()) continue;
                varp->globalConstrained(true);
                newps.push_back(varp);
            }
        }
        if (newps.empty()) return true;
        for (AstClass* const randClassp : m_classps) {
            if (own || !randClassp->user1()) continue;
            const size_t most = m_uncoupledObjects[randClassp] + RAND_COUPLED_OBJECTS;
            if (coupledObjects(randClassp, most) <= most) continue;
            // A class over the bound before, by couplings not bounded, is over it by this
            // coupling only if this adds objects to it
            const size_t after = coupledObjects(randClassp, RAND_UNCOUPLED_OBJECTS);
            for (AstVar* const varp : newps) varp->globalConstrained(false);
            const size_t before = coupledObjects(randClassp, RAND_UNCOUPLED_OBJECTS);
            if (before > most && after <= before) {
                for (AstVar* const varp : newps) varp->globalConstrained(true);
                continue;
            }
            ++m_statCoupledLimit;
            return false;
        }
        m_statCoupledHandles += newps.size();
        return true;
    }
    // Whether a handle of path from classp, or of an array of them, holds an object its own
    // class merges into the solve, its constraints then not cloned into classp's
    bool mergesPath(const AstClass* classp, const RandomizeUtil::HolderPath& path) const {
        const AstClass* holderClassp = classp;
        for (const AstVar* const varp : path) {
            const AstClass* const toClassp = VN_AS(RandomizeUtil::arrayElementDTypep(
                                                       const_cast<AstNodeDType*>(varp->dtypep())),
                                                   ClassRefDType)
                                                 ->classp();
            if (m_dispatch.mergesHandle(holderClassp, toClassp)) return true;
            holderClassp = toClassp;
        }
        return false;
    }
    // Couple readerPath, to an object merged into the solve, with the holders of the objects of
    // each class its constraints read through non-rand class handles
    template <typename T_HoldersOf>
    void coupleMergedReader(const RandomizeUtil::HolderPath& readerPath,
                            const T_HoldersOf& holdersOf) {
        const AstClassRefDType* const classRefp
            = VN_AS(RandomizeUtil::arrayElementDTypep(readerPath.back()->dtypep())->skipRefp(),
                    ClassRefDType);
        std::vector<const RandomizeUtil::HolderPath*> pathps;
        for (const AstClass* const readClassp : stateReadClasses(classRefp->classp())) {
            for (const RandomizeUtil::HolderPath& path : holdersOf(readClassp)) {
                if (path == readerPath) continue;
                // Objects both held through the same handle are solved together by
                // randomize() of that handle's object
                if (!path.empty() && path.front() == readerPath.front()) continue;
                pathps.push_back(&path);
            }
        }
        if (pathps.empty()) return;
        AstVar* const readerp = readerPath.back();
        const bool array = RandomizeUtil::isClassHandleArray(readerp);
        if (!array) pathps.push_back(&readerPath);
        if (!coupleHolders(pathps)) return;
        ++m_statMergedReaders;
        // The elements of an array are solved with the holder too (see m_coupledArrayps)
        if (array) m_coupledArrayps.emplace(readerp);
    }
    // A constraint reads a rand member through a non-rand class handle as a state variable,
    // unless the solve also randomizes the object, through rand class handles or as the object
    // randomized, when it reads that random variable (IEEE 1800-2023 18.4), see V3SolverSmt. So
    // that both are solved together (18.5.8), the rand class handles holding the objects the
    // handle may hold (RandomizeUtil::holderPaths) are globally constrained, for a read by
    // classp's constraints, or by those of an object classp holds through rand class handles,
    // which are then also, or through one of its rand class handle arrays, whose objects'
    // constraints classp then applies to each element (see cloneElementConstraints). The
    // objects of a handle whose objects classp's randomizer merges are merged into its solve,
    // so only as a holder of classp's own: a reading object so merged sets up its constraints
    // itself, so is compared with no holder of classp, and is solved after classp otherwise.
    void coupleStateReads(AstClass* classp) {
        // The class of handle varp, or of the elements of an array of handles
        const auto elemClassp = [](const AstVar* varp) -> AstClass* {
            const AstClassRefDType* const classRefp = VN_CAST(
                RandomizeUtil::arrayElementDTypep(varp->dtypep())->skipRefp(), ClassRefDType);
            return classRefp ? classRefp->classp() : nullptr;
        };
        // Of each class read through, the paths to the objects that reads are compared with
        std::unordered_map<const AstClass*, std::vector<RandomizeUtil::HolderPath>> holderps;
        const auto holdersOf
            = [&](const AstClass* readClassp) -> const std::vector<RandomizeUtil::HolderPath>& {
            const auto pair
                = holderps.emplace(readClassp, std::vector<RandomizeUtil::HolderPath>{});
            if (pair.second) {
                size_t candidates = 0;
                pair.first->second
                    = RandomizeUtil::holderPaths(classp, readClassp, false, candidates);
            }
            return pair.first->second;
        };
        // The holders of the objects classp's constraints read
        for (const AstClass* const readClassp : stateReadClasses(classp)) {
            for (const RandomizeUtil::HolderPath& path : holdersOf(readClassp)) {
                // Unless classp's objects are merged, reading what the solve has by storage
                if (path.size() > 1 && mergesPath(classp, path) && !m_dispatch.isMerged(classp)) {
                    continue;
                }
                coupleHolders({&path});
            }
        }
        // The objects reading: those classp holds through rand class handles, as holderPaths()
        // follows them, and those of its rand class handle arrays. One solved with classp is no
        // longer solved after the objects it reads, so it is, beyond pairs of rand class
        // handles of classp, only where all those are compared with (holdersComplete).
        std::vector<RandomizeUtil::HolderPath> readerps;
        size_t candidates = 0;
        for (const RandomizeUtil::HolderPath& path :
             RandomizeUtil::holderPaths(classp, nullptr, false, candidates)) {
            readerps.push_back(path);
        }
        classp->foreachMember([&](AstClass* const, AstVar* const varp) {
            if (varp->rand().isRandomizable() && RandomizeUtil::isClassHandleArray(varp)
                && elemClassp(varp)) {
                readerps.push_back({varp});
            }
        });
        for (const RandomizeUtil::HolderPath& readerPath : readerps) {
            // A reading object merged into the solve reads by storage what the solve has (see
            // VlRandomizer::candidate), so is solved with all the objects it may read
            if (mergesPath(classp, readerPath)) {
                coupleMergedReader(readerPath, holdersOf);
                continue;
            }
            AstVar* const readerp = readerPath.back();
            const bool array = RandomizeUtil::isClassHandleArray(readerp);
            bool complete = true;
            std::vector<const RandomizeUtil::HolderPath*> ownps;  // Pairs of classp's handles
            std::vector<const RandomizeUtil::HolderPath*> newps;  // The others
            for (const AstClass* const readClassp : stateReadClasses(elemClassp(readerp))) {
                if (!holdersComplete(classp, readClassp)) complete = false;
                for (const RandomizeUtil::HolderPath& path : holdersOf(readClassp)) {
                    if (path == readerPath) continue;
                    // Objects both held through the same handle of classp are solved together
                    // by randomize() of that handle's object, as its class couples them
                    if (!path.empty() && path.front() == readerPath.front()) continue;
                    if (!array && readerPath.size() == 1 && path.size() == 1) {
                        ownps.push_back(&path);
                    } else if (path.size() > 1 && mergesPath(classp, path)) {
                        complete = false;
                    } else {
                        newps.push_back(&path);
                    }
                }
            }
            // A reader so coupled is then compared with all of classp's holders too
            for (const RandomizeUtil::HolderPath* const pathp : ownps) {
                if (coupleHolders({&readerPath, pathp})) m_comparedReaderPaths.emplace(readerPath);
            }
            if (newps.empty() || !complete) continue;
            if (!array) newps.push_back(&readerPath);
            if (!coupleHolders(newps)) continue;
            m_comparedReaderPaths.emplace(readerPath);
            if (array) m_coupledArrayps.emplace(readerp);
        }
    }
    // Make the classes a randomize() would clone the constraints of along many more paths than
    // the distinct rand class handles on them, as on a class graph of many paths to the same
    // classes, or a tree of objects of the same classes, and the classes on the paths to them,
    // merged by their own class at runtime (see RandDispatch), one object at a time, rather
    // than cloned along every path: those reached by more than RAND_MERGE_PATHS paths per
    // distinct handle on them, from a class cloning more than RAND_MERGE_CLONES constraints.
    // Each path is walked once, up to RAND_UNCOUPLED_OBJECTS of them for each randomized class.
    void mergeReconvergent() {
        std::vector<const AstClass*> mergeps;  // In the order found
        std::unordered_set<const AstClass*> foundps;
        for (AstClass* const rootp : m_classps) {
            if (!rootp->user1()) continue;
            if (coupledObjects(rootp, RAND_MERGE_CLONES, true) <= RAND_MERGE_CLONES) continue;
            ReachWalk walk;
            walk.onPath.push_back(rootp);
            reachRecurse(rootp, walk);
            std::unordered_set<const AstClass*> rootMergeps;
            for (const AstClass* const classp : walk.orderps) {
                const Reach& reach = walk.reaches.at(classp);
                if (reach.paths > RAND_MERGE_PATHS * reach.handleps.size()) {
                    rootMergeps.insert(classp);
                }
            }
            if (rootMergeps.empty()) continue;
            // And the classes on the paths to those, so the root merges its own objects only,
            // rather than one object for each path to them
            for (const AstClass* const classp : walk.orderps) {
                if (rootMergeps.count(classp) || walk.reaches.at(classp).leadsTo(rootMergeps)) {
                    if (foundps.insert(classp).second) mergeps.push_back(classp);
                }
            }
        }
        if (!mergeps.empty()) m_statMergedClasses += m_dispatch.addDispatch(mergeps).size();
    }
    // Of a class reached by the walk of mergeReconvergent(), the paths to it, the distinct
    // handles on them, and the classes reached through it
    struct Reach final {
        size_t paths = 0;
        std::unordered_set<const AstVar*> handleps;
        std::unordered_set<const AstClass*> belowps;
        bool leadsTo(const std::unordered_set<const AstClass*>& classps) const {
            return std::any_of(belowps.begin(), belowps.end(),
                               [&](const AstClass* classp) { return classps.count(classp); });
        }
    };
    struct ReachWalk final {
        std::unordered_map<const AstClass*, Reach> reaches;
        std::vector<const AstClass*> orderps;  // Classes in the order first reached
        std::vector<const AstClass*> onPath;  // Classes on the path walked
        std::vector<const AstVar*> handlePath;  // Handles on the path walked
        size_t visits = 0;  // Handles visited
    };
    void reachRecurse(AstClass* classp, ReachWalk& walk) {
        classp->foreachMember([&](AstClass* const, AstVar* const varp) {
            if (walk.visits >= RAND_UNCOUPLED_OBJECTS || !varp->rand().isRandomizable()
                || !varp->globalConstrained()) {
                return;
            }
            const AstClassRefDType* const classRefp
                = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
            if (!classRefp) return;
            AstClass* const toClassp = classRefp->classp();
            if (std::find(walk.onPath.begin(), walk.onPath.end(), toClassp) != walk.onPath.end()) {
                return;
            }
            ++walk.visits;
            walk.handlePath.push_back(varp);
            const auto pair = walk.reaches.emplace(toClassp, Reach{});
            if (pair.second) walk.orderps.push_back(toClassp);
            Reach& reach = pair.first->second;
            ++reach.paths;
            reach.handleps.insert(walk.handlePath.begin(), walk.handlePath.end());
            for (size_t i = 1; i < walk.onPath.size(); ++i) {
                walk.reaches.at(walk.onPath[i]).belowps.insert(toClassp);
            }
            walk.onPath.push_back(toClassp);
            reachRecurse(toClassp, walk);
            walk.onPath.pop_back();
            walk.handlePath.pop_back();
        });
    }
    // Where the constraints of a class of a cycle of rand class handles read through a handle
    // of the cycle, so its solve solves objects of the cycle, globally constrain all the
    // handles between the classes of the cycle, so the solve of an object of it solves all the
    // objects it reaches around it, with all their constraints (IEEE 1800-2023 18.5.8): rather
    // than an object reached both ways being solved by each solve with its own constraints
    // alone, the latter setting again what the former set, against the former's constraints,
    // as when a solve that set an object's members by the constraints of its holder is followed
    // by that of an object the object holds, whose constraints read the object back. Linear in
    // the handles.
    void markCycleReads() {
        // Of each cycle, its handles, and whether a constraint reads through one
        std::unordered_map<uint32_t, std::pair<std::vector<AstVar*>, bool>> cycleps;
        for (AstClass* const classp : m_classps) {
            const uint32_t cycle = m_dispatch.cycleOf(classp);
            if (!cycle) continue;
            for (AstNode* const memberp : classp->memberspList()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                AstClass* const toClassp = varp ? RandDispatch::randHandleClassp(varp) : nullptr;
                if (!toClassp || m_dispatch.cycleOf(toClassp) != cycle) continue;
                std::pair<std::vector<AstVar*>, bool>& handlesr = cycleps[cycle];
                handlesr.first.push_back(varp);
                handlesr.second |= varp->globalConstrained();
            }
        }
        for (const auto& pair : cycleps) {
            if (!pair.second.second) continue;
            for (AstVar* const varp : pair.second.first) {
                if (varp->globalConstrained()) continue;
                varp->globalConstrained(true);
                ++m_statCycleReadHandles;
            }
        }
    }
    // Mark the globally constrained members, and clone the constraints of their objects
    void cloneMemberConstraints() {
        // __VBasicRand does not randomize the solver variables of such an object, so every
        // class having the member solves them. They are cloned into the declaring class of the
        // member, which all such classes inherit. As the marks depend only on the constraints,
        // they do not depend on the order of the classes or randomize() calls.
        for (AstClass* const classp : m_classps) {
            for (AstNode* const memberp : classp->memberspList()) {
                if (VN_IS(memberp, Constraint)) {
                    markSelectedHandles(memberp, classp);
                    addSelectedPaths(memberp, nullptr);
                }
                // And the handles to objects whose constraints read a rand static member
                AstVar* const varp = VN_CAST(memberp, Var);
                const AstClassRefDType* const classRefp
                    = varp ? VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType) : nullptr;
                if (classRefp && varp->rand().isRandomizable()
                    && readsRandStatic(classRefp->classp())) {
                    varp->globalConstrained(true);
                }
            }
        }
        markCycleReads();
        for (AstClass* const classp : m_classps) {
            if (classp->user1()) coupleStateReads(classp);
        }
        mergeReconvergent();
        std::vector<std::pair<AstClass*, AstVar*>> handles;  // Owner class and handle
        // Handles through which a constraint selects members, or array sizes
        std::unordered_set<const AstVar*> elemHandleps;
        std::unordered_set<const AstVar*> sizeHandleps;
        for (const AstClass* const classp : m_classps)
            addSelectedHandles(classp, elemHandleps, sizeHandleps);
        for (AstClass* const classp : m_classps) {
            for (AstNode* const memberp : classp->memberspList()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->globalConstrained()) continue;
                const AstClassRefDType* const classRefp
                    = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
                if (!classRefp) continue;
                // Unless another class's constraint selects its value members, the members of
                // its arrays' objects, or the sizes its elements are solved for, which must be
                // solved with it: then the clone reports the select unsupported
                const bool joint
                    = elemHandleps.count(varp)
                      || (sizeHandleps.count(varp) && constrainsElemsBySize(classRefp->classp()));
                if (selectsElementMembersByIndex(classRefp->classp()) && !joint) {
                    varp->globalConstrained(false);
                    continue;
                }
                markGlobalConstrainedVars(classRefp->classp());
                // Its object's own class solves it (see V3SolverSmt), not the handle's class
                if (m_dispatch.mergesHandle(classp, classRefp->classp())) continue;
                handles.emplace_back(classp, varp);
            }
        }
        // Only into a class whose objects can solve themselves: the objects of a class only ever
        // randomized through globally constrained handles are solved by the classes holding
        // those handles, with the clones those have. So a chain of such handles has the
        // constraints at its end cloned into the class randomizing it, not into each class on it
        // with a path of its own.
        const std::unordered_set<const AstClass*> ownSolveps = solvesOwnClasses();
        std::unordered_map<const AstClass*, bool> familySolves;
        handles.erase(std::remove_if(handles.begin(), handles.end(),
                                     [&](const std::pair<AstClass*, AstVar*>& classVar) {
                                         return !familySolvesOwn(classVar.first, ownSolveps,
                                                                 familySolves);
                                     }),
                      handles.end());
        for (const std::pair<AstClass*, AstVar*>& classVar : handles) {
            AstClass* const classp = classVar.first;
            AstVar* const varp = classVar.second;
            AstClass* const memberClassp
                = VN_AS(varp->dtypep()->skipRefp(), ClassRefDType)->classp();
            AstVarRef* const rootVarRefp
                = new AstVarRef{varp->fileline(), classp, varp, VAccess::READ};
            const std::vector<AstVar*> emptyPath;
            for (AstConstraint* const constrp : constraints(memberClassp)) {
                processNestedConstraint(constrp, rootVarRefp, emptyPath, classp);
            }
            // The owning class is seeded so a cycle back to it is not cloned again
            ActiveSet activeClasses{classp, memberClassp};
            cloneNestedConstraintsRecurse(rootVarRefp, memberClassp, emptyPath, classp,
                                          activeClasses);
            VL_DO_DANGLING(rootVarRefp->deleteTree(), rootVarRefp);
        }
        for (AstClass* const classp : m_classps) {
            if (classp->user1()) cloneStructHandleConstraints(classp);
        }
        // Into each randomized class, as only the class's constraints decide whether needed
        for (AstClass* const classp : m_classps) {
            if (!classp->user1()) continue;
            classp->foreachMember([&](AstClass* const ownerClassp, AstVar* const memberVarp) {
                if (!memberVarp->rand().isRandomizable() || !isHandleArray(memberVarp)) return;
                m_elemClones.push_back(
                    {new AstVarRef{memberVarp->fileline(), ownerClassp, memberVarp, VAccess::READ},
                     memberVarp->name(), classp});
            });
        }
        cloneElementClones();
    }
    // Clone the constraints of the objects of the class handles in rand unpacked structs whose
    // members the constraints of classp, or the inline constraints of its randomize() calls,
    // read, as 's.o.v', into the class declaring the struct: its randomize() solves them with
    // each of its objects, as of a rand member object (IEEE 1800-2023 18.4, 18.5.8)
    void cloneStructHandleConstraints(AstClass* classp) {
        // Each handle not solved yet, before any clone is added to a class. A walk of its own, as
        // only once the traversal is done are the randomized classes and their calls known.
        std::vector<StructHandlePath> paths;
        const auto addHandles = [&](const AstNode* nodep) {
            nodep->foreach([&](const AstMemberRef* refp) {
                const AstStructSel* const handlep
                    = RandomizeUtil::solvedStructHandlep(refp->fromp(), m_dispatch);
                if (!handlep) return;
                StructHandlePath path = structHandlePath(handlep);
                if (m_solvedStructHandles.insert(path).second) paths.push_back(std::move(path));
            });
        };
        classp->foreachMember(
            [&](const AstClass*, const AstConstraint* constrp) { addHandles(constrp); });
        const auto withIt = m_inlineWithps.find(classp);
        if (withIt != m_inlineWithps.end()) {
            for (const AstWith* const withp : withIt->second) addHandles(withp);
        }
        for (const StructHandlePath& path : paths) {
            AstVar* const structVarp = VN_AS(path.front(), Var);
            AstClass* const ownerp = VN_AS(structVarp->user2p(), Class);
            FileLine* const fl = structVarp->fileline();
            AstNodeExpr* objp = new AstVarRef{fl, ownerp, structVarp, VAccess::READ};
            std::string prefix = structVarp->name();
            for (size_t i = 1; i < path.size(); ++i) {
                AstMemberDType* const memberp = VN_AS(path[i], MemberDType);
                objp = new AstStructSel{fl, objp, memberp};
                prefix += GLOBAL_CONSTRAINT_SEPARATOR + memberp->name();
            }
            AstClass* const objClassp = VN_AS(objp->dtypep()->skipRefp(), ClassRefDType)->classp();
            for (AstConstraint* const constrp : constraints(objClassp)) {
                if (AstConstraint* const cloneConstrp
                    = cloneObjectConstraint(constrp, objp, prefix, ownerp)) {
                    addClonedConstraint(ownerp, cloneConstrp, constrp, objp);
                    ++m_statStructHandleClones;
                }
            }
            VL_DO_DANGLING(objp->deleteTree(), objp);
        }
    }
    // Make the clones of m_elemClones. The constraints of the objects' class include those it
    // has cloned from its own rand objects and arrays, so they are made once every class has
    // cloned those of its rand objects (above), and those cloned into a class, or into one of
    // its bases, before those of the arrays of its objects. Each pass over the clones left
    // makes those whose objects' class has its own made, or all left, in order, where the
    // classes form a cycle, so the passes are at most the classes holding arrays nested in one
    // another.
    void cloneElementClones() {
        // The clones still to make into each class
        std::unordered_map<const AstClass*, size_t> pendingps;
        for (const ElemClone& clone : m_elemClones) ++pendingps[clone.targetClassp];
        const auto elemClassp = [](const ElemClone& clone) {
            const AstMemberRef* const selp = VN_CAST(clone.arrRefp, MemberRef);
            const AstVar* const arrVarp
                = selp ? selp->varp() : VN_AS(clone.arrRefp, VarRef)->varp();
            return VN_AS(RandomizeUtil::arrayElementDTypep(arrVarp->dtypep()), ClassRefDType)
                ->classp();
        };
        const auto ready = [&](const ElemClone& clone) {
            for (const AstClass* classp = elemClassp(clone); classp;
                 classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
                const auto it = pendingps.find(classp);
                if (it != pendingps.end() && it->second) return false;
            }
            return true;
        };
        std::vector<ElemClone> pending = std::move(m_elemClones);
        m_elemClones.clear();
        while (!pending.empty()) {
            std::vector<ElemClone> later;
            for (ElemClone& clone : pending) {
                if (ready(clone)) {
                    cloneElementConstraints(clone.arrRefp, clone.prefix, clone.targetClassp);
                    VL_DO_DANGLING(clone.arrRefp->deleteTree(), clone.arrRefp);
                    --pendingps[clone.targetClassp];
                } else {
                    later.push_back(std::move(clone));
                }
            }
            if (later.size() == pending.size()) {  // A cycle
                for (ElemClone& clone : later) {
                    cloneElementConstraints(clone.arrRefp, clone.prefix, clone.targetClassp);
                    VL_DO_DANGLING(clone.arrRefp->deleteTree(), clone.arrRefp);
                }
                later.clear();
            }
            pending = std::move(later);
        }
    }
    // The classes whose objects can solve their own constraints, so whose constraints and the
    // clones of their members' must be set up by their own randomize(): those randomize() is
    // called on, as declared, through a handle of a class they extend or implement too; those
    // of rand handles, of elements of rand arrays, and of handles in rand structs, that are
    // randomized by their own randomize(), not as globally constrained members; and those
    // whose objects the objects holding them merge by their own class (RandDispatch)
    std::unordered_set<const AstClass*> solvesOwnClasses() const {
        std::unordered_set<const AstClass*> ownps;
        for (const AstClass* const classp : m_randomizedClassps) addFamily(classp, ownps);
        for (AstClass* const classp : m_classps) {
            if (m_dispatch.isMerged(classp)) addFamily(classp, ownps);
            for (AstNode* const memberp : classp->memberspList()) {
                const AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->rand().isRandomizable()) continue;
                const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
                if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
                    if (!varp->globalConstrained()) addFamily(classRefp->classp(), ownps);
                    continue;
                }
                addHeldClasses(dtypep, ownps);
            }
        }
        return ownps;
    }
    // Add the classes of the handles that dtypep, not a handle, holds in arrays and structs
    void addHeldClasses(const AstNodeDType* dtypep,
                        std::unordered_set<const AstClass*>& ownps) const {
        dtypep = dtypep->skipRefp();
        if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            addFamily(classRefp->classp(), ownps);
        } else if (const AstNodeUOrStructDType* const structp
                   = VN_CAST(dtypep, NodeUOrStructDType)) {
            for (const AstMemberDType* memberp = structp->membersp(); memberp;
                 memberp = VN_AS(memberp->nextp(), MemberDType)) {
                addHeldClasses(memberp->subDTypep(), ownps);
            }
        } else if (dtypep->isNonPackedArray()) {
            addHeldClasses(dtypep->subDTypep(), ownps);
        }
    }
    // Add classp, and the classes deriving from it or implementing it, directly or not
    void addFamily(const AstClass* classp, std::unordered_set<const AstClass*>& ownps) const {
        if (!ownps.insert(classp).second) return;
        for (const BaseToDerivedMap* const mapp : {&m_allDerivedMap, &m_ifaceToImplMap}) {
            const auto it = mapp->find(classp);
            if (it == mapp->end()) continue;
            for (const AstClass* const derivedp : it->second) addFamily(derivedp, ownps);
        }
    }
    // Whether classp or a class deriving from it, which inherits its clones, solves itself
    bool familySolvesOwn(const AstClass* classp, const std::unordered_set<const AstClass*>& ownps,
                         std::unordered_map<const AstClass*, bool>& familiesr) const {
        const auto pair = familiesr.emplace(classp, false);
        if (!pair.second) return pair.first->second;
        bool solves = ownps.count(classp) != 0;
        const auto it = m_allDerivedMap.find(classp);
        if (!solves && it != m_allDerivedMap.end()) {
            for (const AstClass* const derivedp : it->second) {
                if (familySolvesOwn(derivedp, ownps, familiesr)) {
                    solves = true;
                    break;
                }
            }
        }
        familiesr[classp] = solves;
        return solves;
    }
    void setPackageRefs() {
        for (AstNodeVarRef* staticRefp : m_staticRefs) {
            UINFO(9, "Updated classOrPackage ref for " << staticRefp->name());
            staticRefp->classOrPackagep(VN_AS(staticRefp->varp()->user2p(), NodeModule));
        }
    }
    void markNestedGlobalConstrainedRecurse(AstNode* nodep) {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            AstVar* const varp = refp->varp();
            if (varp->globalConstrained()) return;
            varp->globalConstrained(true);
        } else if (const AstMemberRef* const memberRefp = VN_CAST(nodep, MemberRef)) {
            if (memberRefp->varp()) {
                AstVar* const varp = memberRefp->varp();
                if (varp->globalConstrained()) return;
                varp->globalConstrained(true);
            }
            markNestedGlobalConstrainedRecurse(memberRefp->fromp());
        }
    }

    // Build MemberRef chain from variable path
    AstNodeExpr* buildMemberRefChain(AstVarRef* rootVarRefp, const std::vector<AstVar*>& path) {
        AstNodeExpr* exprp = rootVarRefp->cloneTree(false);
        for (AstVar* memberVarp : path) {
            AstMemberRef* memberRefp
                = new AstMemberRef{rootVarRefp->fileline(), exprp, memberVarp};
            memberRefp->user2p(m_classp);
            exprp = memberRefp;
        }
        return exprp;
    }

    // Find the names of the constraints of the class, not of its base classes
    ConstraintNames::iterator addConstraintNames(const AstClass* classp) {
        std::unordered_set<std::string> names;
        for (const AstNode* const itemp : classp->memberspList()) {
            ++m_statConstraintNameSteps;
            if (VN_IS(itemp, Constraint)) names.insert(itemp->name());
        }
        return m_constraintNames.emplace(classp, std::move(names)).first;
    }
    // Whether the class or a base class has a constraint of the name
    bool hasConstraintNamed(const AstClass* classp, const std::string& name) {
        ++m_statConstraintNameSteps;
        auto it = m_constraintNames.find(classp);
        if (it == m_constraintNames.end()) it = addConstraintNames(classp);
        const AstClassExtends* const extendsp = classp->extendsp();
        return it->second.count(name)
               || (extendsp && hasConstraintNamed(extendsp->classp(), name));
    }

    // Clone constraint constrp of the object objp, nullptr if targetClassp already has the clone
    AstConstraint* cloneObjectConstraint(AstConstraint* const constrp, AstNodeExpr* objp,
                                         const std::string& pathPrefix, AstClass* targetClassp) {
        const std::string newName = pathPrefix + GLOBAL_CONSTRAINT_SEPARATOR + constrp->name();

        // Check if this constraint already exists in the target class, as when multiple paths
        // lead to the same constraint - unsupported pattern. Looked up by name, as searching
        // the class for each constraint cloned into it would be quadratic.
        if (hasConstraintNamed(targetClassp, newName)) return nullptr;

        AstConstraint* const cloneConstrp = constrp->cloneTree(false);
        cloneConstrp->name(newName);

        // FuncRefs are converted after the traversal. Converting moves the args under the new
        // MethodCall, where foreach would not visit VarRefs or nested calls such as add(lim()).
        std::vector<AstFuncRef*> funcRefps;
        cloneConstrp->foreach([&](AstNodeExpr* exprp) {
            if (AstVarRef* const varRefp = VN_CAST(exprp, VarRef)) {
                if (!varRefp->varp()->isClassMember() || varRefp->varp()->lifetime().isStatic())
                    return;
                AstMemberRef* const finalRefp = new AstMemberRef{
                    varRefp->fileline(), objp->cloneTree(false), varRefp->varp()};
                finalRefp->user2p(m_classp);
                varRefp->replaceWith(finalRefp);
                VL_DO_DANGLING(pushDeletep(varRefp), varRefp);
            } else if (AstFuncRef* const funcRefp = VN_CAST(exprp, FuncRef)) {
                // Static and non-member calls are correctly qualified already
                if (funcRefp->taskp()->classMethod() && !funcRefp->taskp()->isStatic()) {
                    funcRefps.push_back(funcRefp);
                }
            }
        });
        for (AstFuncRef* funcRefp : funcRefps) {
            AstArg* const argsp
                = funcRefp->argsp() ? funcRefp->argsp()->unlinkFrBackWithNext() : nullptr;
            AstMethodCall* const callp = new AstMethodCall{
                funcRefp->fileline(), objp->cloneTree(false), funcRefp->name(), argsp};
            callp->taskp(funcRefp->taskp());
            callp->classOrPackagep(funcRefp->classOrPackagep());
            callp->dtypep(funcRefp->dtypep());
            callp->superReference(funcRefp->superReference());
            funcRefp->replaceWith(callp);
            VL_DO_DANGLING(pushDeletep(funcRefp), funcRefp);
        }
        return cloneConstrp;
    }
    // Add a constraint cloned from origp for the object (or object array) objp to targetClassp
    void addClonedConstraint(AstClass* targetClassp, AstConstraint* cloneConstrp,
                             AstConstraint* origp, AstNodeExpr* objp) {
        // The handles, or handle array, through which targetClassp holds the object
        RandomizeUtil::HolderPath path;
        const AstNodeExpr* exprp = objp;
        while (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            path.push_back(memberRefp->varp());
            exprp = memberRefp->fromp();
        }
        if (const AstNodeVarRef* const varRefp = VN_CAST(exprp, NodeVarRef)) {
            path.push_back(varRefp->varp());
        }
        std::reverse(path.begin(), path.end());
        m_cloneObjps.emplace(cloneConstrp,
                             ClonedConstraint{objp->cloneTree(false), origp,
                                              m_comparedReaderPaths.count(path) != 0});
        targetClassp->addMembersp(cloneConstrp);
        // Its names were found by hasConstraintNamed
        const bool inserted
            = m_constraintNames.at(targetClassp).insert(cloneConstrp->name()).second;
        UASSERT_OBJ(inserted, cloneConstrp, "Constraint name already in class");
        // Immediately iterate to set user1 marks, as a constraint of the target class
        VL_RESTORER(m_classp);
        m_classp = targetClassp;
        iterateConst(cloneConstrp);
    }

    // Name prefix of the constraints cloned from the object at path
    static std::string clonePathPrefix(const AstVarRef* rootVarRefp,
                                       const std::vector<AstVar*>& path) {
        std::string pathPrefix = rootVarRefp->name();
        for (const AstVar* const pathMemberVarp : path) {
            pathPrefix += GLOBAL_CONSTRAINT_SEPARATOR + pathMemberVarp->name();
        }
        return pathPrefix;
    }

    // Process a single constraint during nested constraint cloning
    void processNestedConstraint(AstConstraint* const constrp, AstVarRef* rootVarRefp,
                                 const std::vector<AstVar*>& newPath, AstClass* targetClassp) {
        // A clone the object's class made from its own rand objects is cloned again directly
        // from them, with the path to them for its rand_mode() gate
        if (m_cloneObjps.count(constrp)) return;
        AstNodeExpr* const objp = buildMemberRefChain(rootVarRefp, newPath);
        if (AstConstraint* const cloneConstrp = cloneObjectConstraint(
                constrp, objp, clonePathPrefix(rootVarRefp, newPath), targetClassp)) {
            addClonedConstraint(targetClassp, cloneConstrp, constrp, objp);
        }
        VL_DO_DANGLING(objp->deleteTree(), objp);
    }

    // Whether dtypep is a fixed-size or dynamic array, or a queue
    static bool isIndexedArray(const AstNodeDType* dtypep) {
        return VN_IS(dtypep, UnpackArrayDType) || VN_IS(dtypep, DynArrayDType)
               || VN_IS(dtypep, QueueDType);
    }
    // Whether varp is a fixed-size or dynamic array, or queue, of class handles, or of
    // fixed-size arrays of them, or an associative array of class handles
    static bool isHandleArray(const AstVar* varp) {
        // Elements of inner dynamic arrays or queues are nested accesses, not supported
        const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
        if (VN_IS(dtypep, AssocArrayDType)) {
            return VN_IS(dtypep->subDTypep()->skipRefp(), ClassRefDType);
        }
        if (!isIndexedArray(dtypep)) return false;
        dtypep = dtypep->subDTypep()->skipRefp();
        while (VN_IS(dtypep, UnpackArrayDType)) dtypep = dtypep->subDTypep()->skipRefp();
        return VN_IS(dtypep, ClassRefDType);
    }
    // Whether refp is a reference to the same member as pathp, through the same objects. In
    // inline constraints, a member of the object randomized is selected from its lambda
    // argument, as pathp's root member variable is referenced directly.
    static bool samePath(const AstNodeExpr* refp, const AstNodeExpr* pathp) {
        while (true) {
            const AstMemberRef* const selp = VN_CAST(refp, MemberRef);
            const AstMemberRef* const pathSelp = VN_CAST(pathp, MemberRef);
            if (selp && !pathSelp && VN_IS(selp->fromp(), LambdaArgRef)) {
                const AstVarRef* const pathRefp = VN_CAST(pathp, VarRef);
                return pathRefp && pathRefp->varp() == selp->varp();
            }
            if (!selp || !pathSelp) break;
            if (selp->varp() != pathSelp->varp()) return false;
            refp = selp->fromp();
            pathp = pathSelp->fromp();
        }
        const AstVarRef* const varRefp = VN_CAST(refp, VarRef);
        const AstVarRef* const pathRefp = VN_CAST(pathp, VarRef);
        return varRefp && pathRefp && varRefp->varp() == pathRefp->varp();
    }

    // Whether the constraints of classp, with its base classes', read a rand static member,
    // one variable for all the objects of its class, which the randomize() of each object
    // would solve again
    bool readsRandStatic(const AstClass* classp) {
        if (!m_readsRandStatics.count(classp)) {
            m_readsRandStatics.emplace(
                classp, classp->existsMember([](const AstClass*, const AstConstraint* constrp) {
                    return constrp->exists([](const AstNodeVarRef* refp) {
                        return refp->varp()->lifetime().isStatic()
                               && refp->varp()->rand().isRandomizable();
                    });
                }));
        }
        return m_readsRandStatics.at(classp);
    }
    // Clone the constraints of the objects in rand handle array arrRefp into targetClassp
    void cloneElementConstraints(AstNodeExpr* arrRefp, const std::string& prefix,
                                 AstClass* targetClassp) {
        // An array referenced by targetClassp's constraints is solved by targetClassp, not by
        // randomize() of each object, so the objects' constraints are solved there too
        // (IEEE 1800-2023 18.5.8), applied to each element by a foreach.
        // arrRefp is a reference to the array (isHandleArray) of this or of a member
        // object.
        const AstMemberRef* const arrSelp = VN_CAST(arrRefp, MemberRef);
        AstVar* const arrVarp = arrSelp ? arrSelp->varp() : VN_AS(arrRefp, VarRef)->varp();
        const AstClassRefDType* const elemDtp
            = VN_AS(RandomizeUtil::arrayElementDTypep(arrVarp->dtypep()), ClassRefDType);
        // Not counting the size, which is a separate solver variable
        const auto referencesp = [&](const AstNode* nodep) {
            return nodep->exists([&](const AstNodeExpr* refp) {
                const AstCMethodHard* const methodp = VN_CAST(refp->backp(), CMethodHard);
                return samePath(refp, arrRefp)
                       && !(methodp && methodp->method() == VCMethod::DYN_SIZE);
            });
        };
        // Also by the inline constraints of a randomize() call of the class, which solves
        // the elements' variables with the class's constraints (IEEE 1800-2023 18.7)
        const auto withIt = m_inlineWithps.find(targetClassp);
        const bool referenced
            = targetClassp->existsMember([&](const AstClass*, const AstConstraint* constrp) {
                  return referencesp(constrp);
              })
              || (withIt != m_inlineWithps.end()
                  && std::any_of(withIt->second.begin(), withIt->second.end(), referencesp));
        // Also those reading a rand static member, or objects the class holds
        if (!referenced && !readsRandStatic(elemDtp->classp())
            && !m_coupledArrayps.count(arrVarp)) {
            return;
        }
        // An object of a derived class declaring constraints has those of its own class
        // (IEEE 1800-2023 18.5.2): the solve merges each object by its class (see
        // RandDispatch), for an array of this class of one dimension, not an associative one;
        // and so the objects of the objects' rand class handles that dispatch, whose
        // constraints the clones leave out (see cloneNestedConstraintsRecurse)
        // An array of a member object is merged so too, through the path of rand class handles
        // to it from a member of targetClassp
        std::vector<AstVar*> pathps;
        for (const AstNodeExpr* exprp = arrSelp ? arrRefp : nullptr; exprp;) {
            if (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
                pathps.push_back(selp->varp());
                exprp = selp->fromp();
            } else {
                const AstVarRef* const refp = VN_CAST(exprp, VarRef);
                if (refp) {
                    pathps.push_back(refp->varp());
                } else {
                    pathps.clear();
                }
                break;
            }
        }
        std::reverse(pathps.begin(), pathps.end());
        const AstNodeDType* const arrDtp = arrVarp->dtypep()->skipRefp();
        const bool mergeable = (!arrSelp || !pathps.empty())
                               && VN_IS(arrDtp->subDTypep()->skipRefp(), ClassRefDType)
                               && !VN_IS(arrDtp, AssocArrayDType)
                               && !VN_IS(arrDtp, WildcardArrayDType);
        const auto mergeElements = [&]() {
            if (arrSelp) {
                m_dispatch.mergePathElements(targetClassp, pathps);
            } else {
                m_dispatch.mergeElements(targetClassp, arrVarp);
            }
        };
        if (mergeable && m_dispatch.dispatches(elemDtp->classp())) {
            mergeElements();
            return;
        }
        if (mergeable && !m_dispatch.mergedPaths(elemDtp->classp()).empty()) mergeElements();
        // The paths of the scalar fields through member objects of the elements that
        // targetClassp's constraints read
        std::set<std::string> solvedPaths;
        // For an array of more dimensions, the solve does not apply the rand_mode() of a member
        // object's field, or of a handle it is reached through: randomize() fails with an
        // unknown constant, or, for one element of a member's array, changes it. So the path of
        // such a field is not solved, and the items reading it stay ignored, with the warning.
        const bool multiDim
            = arrVarp->dtypep()->skipRefp()->subDTypep()->skipRefp()->isNonPackedArray();
        const auto usesMode = [&](AstVar* varp) {
            const RandomizeMode randMode = {.asUQuad = varp->user1()};
            return randMode.usesMode || m_elemModeArrays.count(varp);
        };
        // Nor any member object's field while a field of the element class uses rand_mode(),
        // or while member objects are solved by their own class, as the array, of more
        // dimensions, is not merged: their constraints would be lost. Their paths are those
        // through handles the solve merges, also of each handle of a dispatching class.
        const bool elemLimited
            = multiDim
              && (!m_dispatch.mergedPaths(elemDtp->classp()).empty()
                  || elemDtp->classp()->existsMember([&](const AstClass*, const AstVar* varp) {
                         return varp->rand().isRandomizable()
                                && !VN_IS(varp->dtypep()->skipRefp(), ClassRefDType)
                                && usesMode(const_cast<AstVar*>(varp));
                     }));
        std::set<std::string> limitedPaths;  // The paths not solved for rand_mode()
        const auto addPathsp = [&](const AstNode* nodep) {
            nodep->foreach([&](const AstNodeExpr* refp) {
                if (!samePath(refp, arrRefp)) return;
                // The element, selected in each dimension
                const AstNodeExpr* selp = refp;
                do {
                    const AstNodeSel* const upp = VN_CAST(selp->backp(), NodeSel);
                    if (!upp || upp->fromp() != selp) return;
                    selp = upp;
                } while (!VN_IS(selp->dtypep()->skipRefp(), ClassRefDType));
                std::string path;
                bool limited = false;
                for (const AstNodeExpr* exprp = selp;;) {
                    const AstMemberRef* const memberp = VN_CAST(exprp->backp(), MemberRef);
                    if (!memberp || memberp->fromp() != exprp) break;
                    if (multiDim && usesMode(memberp->varp())) limited = true;
                    path += (path.empty() ? "" : ".") + memberp->name();
                    exprp = memberp;
                }
                if (path.empty()) return;
                if (limited) {
                    limitedPaths.emplace(path);
                } else {
                    solvedPaths.emplace(path);
                }
            });
        };
        targetClassp->foreachMember(
            [&](const AstClass*, const AstConstraint* constrp) { addPathsp(constrp); });
        if (withIt != m_inlineWithps.end()) {
            for (const AstNode* const withp : withIt->second) addPathsp(withp);
        }
        const std::vector<AstConstraint*> constrps = constraints(elemDtp->classp());
        FileLine* const fl = arrVarp->fileline();
        for (AstConstraint* const constrp : constrps) {
            if (!constrp->itemsp()) continue;
            // An index for each dimension, of an associative array its key
            std::vector<AstVar*> idxVarps;
            AstNode* idxVarsp = nullptr;
            const AstAssocArrayDType* const assocDtp
                = VN_CAST(arrVarp->dtypep()->skipRefp(), AssocArrayDType);
            if (assocDtp) {
                idxVarps.push_back(
                    new AstVar{fl, VVarType::BLOCKTEMP, "__Vi", assocDtp->keyDTypep()});
                idxVarsp = idxVarps.back();
            }
            for (const AstNodeDType* dtypep = arrVarp->dtypep()->skipRefp();
                 isIndexedArray(dtypep); dtypep = dtypep->subDTypep()->skipRefp()) {
                idxVarps.push_back(
                    new AstVar{fl, VVarType::BLOCKTEMP,
                               "__Vi" + (idxVarps.empty() ? "" : cvtToStr(idxVarps.size())),
                               arrVarp->findIntDType()});
                idxVarsp = AstNode::addNext(idxVarsp, idxVarps.back());
            }
            AstNodeExpr* const elemp
                = RandomizeUtil::newElemSelp(fl, arrRefp->cloneTree(false), idxVarps);
            AstConstraint* const cloneConstrp
                = cloneObjectConstraint(constrp, elemp, prefix, targetClassp);
            VL_DO_DANGLING(elemp->deleteTree(), elemp);
            if (!cloneConstrp) {
                VL_DO_DANGLING(idxVarsp->deleteTree(), idxVarsp);
                continue;
            }
            // The cloned items are in the order of the original ones. The scalar fields of member
            // objects that targetClassp's constraints or the clone read, which the clone registers
            // (see registerPathArray), are solver variables of the elements.
            addPathsp(cloneConstrp);
            // A constraint the class of the objects has cloned from one of its rand objects is
            // otherwise solved by that object's own randomize(), so its dropped items are not
            // reported, but for the limits above
            const auto cloneIt = m_cloneObjps.find(constrp);
            const bool fromMember
                = cloneIt != m_cloneObjps.end()
                  && VN_IS(cloneIt->second.objp->dtypep()->skipRefp(), ClassRefDType);
            dropIgnoredConstraintItems(constrp->itemsp(), cloneConstrp->itemsp(),
                                       elemLimited ? nullptr : &solvedPaths,
                                       !fromMember || elemLimited, &limitedPaths);
            // A member object's own constraints, which the element class cloned, apply while
            // it is not null; the element class's own read of a null member object's field
            // fails the solve, as any constraint's (IEEE 1800-2023 18.5.12)
            if (fromMember) {
                for (AstNode *itemp = cloneConstrp->itemsp(), *nextp; itemp; itemp = nextp) {
                    nextp = itemp->nextp();
                    guardMemberObjects(VN_AS(itemp, NodeConstraintItem));
                }
            }
            if (!cloneConstrp->itemsp()) {
                VL_DO_DANGLING(cloneConstrp->deleteTree(), cloneConstrp);
                VL_DO_DANGLING(idxVarsp->deleteTree(), idxVarsp);
                continue;
            }
            AstNodeConstraintItem* const itemsp = cloneConstrp->itemsp()->unlinkFrBackWithNext();
            cloneConstrp->addItemsp(new AstConstraintForeach{
                fl, new AstForeachHeader{fl, arrRefp->cloneTree(false), idxVarsp}, itemsp});
            addClonedConstraint(targetClassp, cloneConstrp, constrp, arrRefp);
        }
    }

    // Rand fields that are arrays or objects are not solver variables of the elements of a rand
    // handle array (see createWriteVarForClassFields), so the items of the elements' constraints
    // on them are ignored. This includes the constraints the element class has cloned from its
    // own rand objects, which those objects' randomize() solves, but for the scalar fields in
    // solvedPathsp, and the fixed-size arrays of values (see V3Randomize::isSolverElemArray), read
    // by their elements.
    static bool readsIgnoredField(const AstNode* const nodep,
                                  const std::set<std::string>* solvedPathsp) {
        return nodep->exists([&](const AstVarRef* const refp) {
            const AstVar* const varp = refp->varp();
            const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
            // A static member is one variable for all the objects, not a field of each. An
            // object's scalar field, through member objects, is a variable of the solver,
            // by its path.
            if (!varp->isClassMember() || varp->lifetime().isStatic()
                || !varp->rand().isRandomizable()) {
                return false;
            }
            if (VN_IS(dtypep, ClassRefDType)) {
                return !(solvedPathsp
                         && (isScalarMemberChain(refp, *solvedPathsp) || isNullCheck(refp)));
            }
            if (!dtypep->isNonPackedArray()) return false;
            // Not as a whole or by a row, as unique or the array's methods read it, but by an
            // element, selected in each dimension
            const AstNode* elemp = refp;
            uint32_t selects = 0;
            while (const AstArraySel* const selp = VN_CAST(elemp->backp(), ArraySel)) {
                if (selp->fromp() != elemp) break;
                elemp = selp;
                ++selects;
            }
            return !(selects && selects == dtypep->dimensions(false).second
                     && V3Randomize::isSolverElemArray(dtypep));
        });
    }
    // Make itemp, a clone of an item of an element's constraint, apply only where the member
    // objects of the element whose fields it reads are not null, as only then are their
    // constraints, cloned with the element's, constraints of the element
    static void guardMemberObjects(AstNodeConstraintItem* itemp) {
        // The handles, by their depth below the element
        std::vector<std::pair<int, AstMemberRef*>> handles;
        int maxDepth = 0;
        itemp->foreach([&](AstMemberRef* selp) {
            const AstVar* const varp = selp->varp();
            const AstMemberRef* const fieldp = VN_CAST(selp->backp(), MemberRef);
            if (!fieldp || fieldp->fromp() != selp || varp->lifetime().isStatic()
                || !varp->rand().isRandomizable()
                || !VN_IS(varp->dtypep()->skipRefp(), ClassRefDType)) {
                return;
            }
            for (const auto& handle : handles)
                if (handle.second->sameTree(selp)) return;
            handles.emplace_back(memberDepth(selp), selp);
            maxDepth = std::max(maxDepth, handles.back().first);
        });
        // Outermost first, each handle once
        std::vector<AstNodeExpr*> condps;
        for (int depth = 1; depth <= maxDepth; ++depth)
            for (const auto& handle : handles)
                if (handle.first == depth) condps.push_back(newNonNullp(handle.second));
        if (condps.empty()) return;
        VNRelinker relinker;
        itemp->unlinkFrBack(&relinker);
        AstNodeConstraintItem* guardedp = itemp;
        for (auto it = condps.rbegin(); it != condps.rend(); ++it)
            guardedp = new AstConstraintIf{(*it)->fileline(), *it, guardedp, nullptr};
        relinker.relink(guardedp);
    }
    // The number of member selects of exprp
    static int memberDepth(const AstNodeExpr* exprp) {
        int depth = 0;
        while (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
            exprp = selp->fromp();
            ++depth;
        }
        return depth;
    }
    // Whether exprp, of a class handle, is not null
    static AstNodeExpr* newNonNullp(AstNodeExpr* exprp) {
        return new AstNeq{exprp->fileline(), exprp->cloneTreePure(false),
                          new AstConst{exprp->fileline(), AstConst::Null{}}};
    }
    // Whether refp, of a member object, is only compared with null, a state of the solve
    static bool isNullCheck(const AstVarRef* const refp) {
        const AstNodeBiop* const cmpp = VN_CAST(refp->backp(), NodeBiop);
        if (!VN_IS(cmpp, Eq) && !VN_IS(cmpp, Neq)) return false;
        const AstConst* const constp
            = VN_CAST(cmpp->lhsp() == refp ? cmpp->rhsp() : cmpp->lhsp(), Const);
        return constp && constp->num().isNull();
    }
    // Whether refp, of a member object, is read as the start of a select chain of members of
    // objects only, ending at a scalar field whose path is one of solvedPaths, or at such a
    // fixed-size array of values read by its elements
    static bool isScalarMemberChain(const AstVarRef* const refp,
                                    const std::set<std::string>& solvedPaths) {
        const AstNode* nodep = refp;
        std::string path = refp->name();
        while (const AstMemberRef* const selp = VN_CAST(nodep->backp(), MemberRef)) {
            if (selp->fromp() != nodep) break;
            path += "." + selp->name();
            nodep = selp;
        }
        if (nodep == refp || !solvedPaths.count(path)) return false;
        const AstNodeDType* const dtypep = VN_AS(nodep, NodeExpr)->dtypep()->skipRefp();
        if (dtypep->isIntegralOrPacked()) return true;
        // Or a fixed-size array of values, of one or more dimensions, read by its elements:
        // one selected, each by a foreach over it, or all by a reduction method, as its
        // elements are variables of the solve too
        const AstNodeDType* elemDtp = dtypep;
        while (const AstUnpackArrayDType* const arrp = VN_CAST(elemDtp, UnpackArrayDType)) {
            elemDtp = arrp->subDTypep()->skipRefp();
        }
        if (elemDtp == dtypep || !elemDtp->isIntegralOrPacked()) return false;
        if (const AstArraySel* const selp = VN_CAST(nodep->backp(), ArraySel)) {
            return selp->fromp() == nodep;
        }
        if (const AstCMethodHard* const callp = VN_CAST(nodep->backp(), CMethodHard)) {
            const VCMethod method = callp->method();
            return callp->fromp() == nodep
                   && (method == VCMethod::ARRAY_R_SUM || method == VCMethod::ARRAY_R_PRODUCT
                       || method == VCMethod::ARRAY_R_AND || method == VCMethod::ARRAY_R_OR
                       || method == VCMethod::ARRAY_R_XOR);
        }
        const AstForeachHeader* const headerp = VN_CAST(nodep->backp(), ForeachHeader);
        return headerp && headerp->fromp() == nodep;
    }
    // Whether clonep, the clone of constraint item origp, is dropped as it reads such a field,
    // setting droppedr if it or an item in it is. Of an if or a foreach that does not in its
    // condition or header, or of a foreach over a fixed-size such array, which reads only its
    // dimensions, only the items that do are dropped, and their other items are solved.
    static bool isIgnoredItem(const AstNode* const origp, AstNode* const clonep, bool& droppedr,
                              const std::set<std::string>* solvedPathsp) {
        if (const AstConstraintIf* const ifp = VN_CAST(origp, ConstraintIf)) {
            if (!readsIgnoredField(ifp->condp(), solvedPathsp)) {
                AstConstraintIf* const cloneIfp = VN_AS(clonep, ConstraintIf);
                dropIgnoredItems(ifp->thensp(), cloneIfp->thensp(), droppedr, solvedPathsp);
                dropIgnoredItems(ifp->elsesp(), cloneIfp->elsesp(), droppedr, solvedPathsp);
                return !cloneIfp->thensp() && !cloneIfp->elsesp();
            }
        } else if (const AstConstraintForeach* const foreachp
                   = VN_CAST(origp, ConstraintForeach)) {
            const AstNodeExpr* const fromp = foreachp->headerp()->fromp();
            const bool fixedFrom
                = VN_IS(fromp, VarRef) && VN_IS(fromp->dtypep()->skipRefp(), UnpackArrayDType);
            if (fixedFrom || !readsIgnoredField(foreachp->headerp(), solvedPathsp)) {
                AstConstraintForeach* const cloneForeachp = VN_AS(clonep, ConstraintForeach);
                dropIgnoredItems(foreachp->bodyp(), cloneForeachp->bodyp(), droppedr,
                                 solvedPathsp);
                return !cloneForeachp->bodyp();
            }
        } else if (!readsIgnoredField(origp, solvedPathsp)) {
            return false;
        }
        droppedr = true;
        return true;
    }
    // Drop such items of the clones clonesp of the items origsp, in the same order, setting
    // droppedr if any is
    static void dropIgnoredItems(const AstNode* origp, AstNode* clonep, bool& droppedr,
                                 const std::set<std::string>* solvedPathsp) {
        for (AstNode* nextp; clonep; clonep = nextp, origp = origp->nextp()) {
            nextp = clonep->nextp();
            if (isIgnoredItem(origp, clonep, droppedr, solvedPathsp)) {
                VL_DO_DANGLING(clonep->unlinkFrBack()->deleteTree(), clonep);
            }
        }
    }
    // Drop the items of clonep, cloned from origp, that read a field not in solvedPathsp;
    // reported at the original item, as a waiver of the item applies, if report, or if the item
    // reads a field of limitedPathsp
    static void dropIgnoredConstraintItems(const AstNode* origp, AstNode* clonep,
                                           const std::set<std::string>* solvedPathsp, bool report,
                                           const std::set<std::string>* limitedPathsp = nullptr) {
        for (AstNode* nextp; clonep; clonep = nextp, origp = origp->nextp()) {
            nextp = clonep->nextp();
            bool dropped = false;
            const bool limited
                = limitedPathsp && !limitedPathsp->empty()
                  && origp->exists([&](const AstVarRef* const refp) {
                         return VN_IS(refp->varp()->dtypep()->skipRefp(), ClassRefDType)
                                && isScalarMemberChain(refp, *limitedPathsp);
                     });
            if (isIgnoredItem(origp, clonep, dropped, solvedPathsp)) {
                VL_DO_DANGLING(clonep->unlinkFrBack()->deleteTree(), clonep);
            }
            // Reported once for each location, also when cloned for several arrays
            if (dropped && (report || limited)) {
                origp->v3warn(CONSTRAINTIGN,
                              "Unsupported: Constraint item on an array or object member of an"
                              " element of a rand class handle array, which the containing"
                              " class solves; ignored.");
            }
        }
    }

    // The constraints of classp, declared or inherited, before any is cloned into the class
    // or one of its bases, as for a rand member of a derived class or of its own class. A
    // constraint of a derived class replaces the one of the same name of a base class (IEEE
    // 1800-2023 18.5.2), and keeps its own place in declaration order, the priority of soft
    // constraints (IEEE 1800-2023 18.5.13.1).
    static std::vector<AstConstraint*> constraints(AstClass* classp) {
        std::vector<AstConstraint*> allps;
        std::unordered_map<std::string, AstConstraint*> effective;  // Most-derived of each name
        // Base classes are visited first
        classp->foreachMember([&](AstClass* const, AstConstraint* const constrp) {
            allps.push_back(constrp);
            effective[constrp->name()] = constrp;
        });
        std::vector<AstConstraint*> constrps;
        for (AstConstraint* const constrp : allps) {
            if (effective.at(constrp->name()) == constrp) constrps.push_back(constrp);
        }
        return constrps;
    }
    // Clone constraints from nested rand class members.
    void cloneNestedConstraintsRecurse(AstVarRef* rootVarRefp, AstClass* classp,
                                       const std::vector<AstVar*>& pathToClass,
                                       AstClass* targetClassp, ActiveSet& activeClasses) {
        // Including inherited members
        classp->foreachMember([&](AstClass* const, AstVar* const memberVarp) {
            if (!memberVarp->rand().isRandomizable()) return;
            const AstClassRefDType* const memberClassRefp
                = VN_CAST(memberVarp->dtypep()->skipRefp(), ClassRefDType);
            // Others are randomized by their own randomize()
            if (memberClassRefp && !memberVarp->globalConstrained()) return;
            std::vector<AstVar*> newPath = pathToClass;
            newPath.push_back(memberVarp);
            if (!memberClassRefp) {
                if (!isHandleArray(memberVarp)) return;
                m_elemClones.push_back({buildMemberRefChain(rootVarRefp, newPath),
                                        clonePathPrefix(rootVarRefp, newPath), targetClassp});
                return;
            }

            AstClass* nestedClassp = memberClassRefp->classp();
            // Its object's own class solves it (see V3SolverSmt), not the handle's class
            if (m_dispatch.mergesHandle(classp, nestedClassp)) return;
            // A class already on the path is cloned again only for an object a constraint
            // selects through it, as its own constraints apply to it; that bounds the clones
            const bool firstOnPath = activeClasses.insert(nestedClassp).second;
            if (!firstOnPath && !isSelectedPath(rootVarRefp, newPath)) return;

            // Replace all variable references inside the cloned constraint with proper
            // member selections
            for (AstConstraint* const constrp : constraints(nestedClassp)) {
                processNestedConstraint(constrp, rootVarRefp, newPath, targetClassp);
            }
            cloneNestedConstraintsRecurse(rootVarRefp, nestedClassp, newPath, targetClassp,
                                          activeClasses);
            if (firstOnPath) activeClasses.erase(nestedClassp);
        });
    }

    // Get randomized variables from (std::)randomize() arguments
    // and mark AstNodeModule nodes in which they are defined
    void handleRandomizeArgument(AstNodeExpr* exprp, const AstNodeExpr* const fromp,
                                 const bool stdRandomize) {
        // IEEE 1800-2023 18.11: "Arguments are limited to the names of properties
        // of the calling object; expressions are not allowed."
        // However, for compatibility with other simulators, we support complex
        // expressions like obj.member[idx].field in inline randomize().
        // Stop at the target object, 'fromp' if a method call.
        while (exprp && !(fromp && V3Randomize::isRandomizeTarget(exprp, fromp))) {
            AstVar* randVarp = nullptr;
            if (AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
                randVarp = memberRefp->varp();
                memberRefp->access(VAccess::READWRITE);
                exprp = memberRefp->fromp();
            } else if (AstArraySel* const arraySelp = VN_CAST(exprp, ArraySel)) {
                exprp = arraySelp->fromp();
                continue;  // Skip ArraySel, continue traversing
            } else if (AstDynArraySel* const selp = VN_CAST(exprp, DynArraySel)) {
                exprp = selp->fromp();
                continue;
            } else if (AstQueueSel* const selp = VN_CAST(exprp, QueueSel)) {
                selp->v3warn(E_UNSUPPORTED,
                             "Unsupported: Queue element in 'std::randomize()' argument");
                exprp = selp->fromp();
                continue;
            } else if (AstStructSel* const structSelp = VN_CAST(exprp, StructSel)) {
                exprp = structSelp->fromp();
                continue;  // Skip StructSel, continue traversing
            } else if (AstCMethodHard* const methodp = VN_CAST(exprp, CMethodHard)) {
                exprp = methodp->fromp();
                continue;
            } else if (AstVarRef* const varrefp = VN_CAST(exprp, VarRef)) {
                randVarp = varrefp->varp();
                varrefp->user1(true);
                varrefp->access(VAccess::READWRITE);
                exprp = nullptr;
            } else {
                // All invalid and unsupported expressions should be caught in V3Width
                exprp->v3fatalSrc("Unexpected expression type in randomize() argument");
            }
            UASSERT_OBJ(randVarp, exprp, "No rand variable found");
            AstNode* backp = randVarp;
            while (backp && !VN_IS(backp, NodeModule)) backp = backp->backp();
            if (stdRandomize) {
                UASSERT_OBJ(backp, randVarp, "No class or module found for rand variable");
                backp->user1(IS_STD_RANDOMIZED);
            } else {
                // Inline randomized then
                UASSERT_OBJ(VN_IS(backp, Class), randVarp,
                            "No class found for inline randomized variable");
                RandomizeMode randMode = {};
                randMode.usesMode = true;
                randVarp->user1(randMode.asUQuad);
                // Its other members are state, so use rand mode too, also if a member of an
                // object of another class (IEEE 1800-2023 18.11)
                if (backp->user1() != IS_RANDOMIZED_INLINE) {
                    backp->user1(IS_RANDOMIZED_INLINE);
                    markMembers(VN_AS(backp, Class));
                }
            }
        }
    }

    // VISITORS
    void visit(AstClass* nodep) override {
        VL_RESTORER(m_classp);
        VL_RESTORER(m_modp);
        m_classDeclModps.emplace(nodep, m_classp ? m_classDeclModps.at(m_classp) : m_modp);
        m_modp = m_classp = nodep;
        m_classps.push_back(nodep);
        iterateChildrenConst(nodep);
        if (nodep->extendsp()) {
            // Record derived class for inheritance hierarchy tracking
            const AstClass* const basep = nodep->extendsp()->classp();
            m_baseToDerivedMap[basep].push_back(nodep);
            // And under each further interface class it implements, which a rand class handle
            // may be declared of
            for (const AstClassExtends* extendsp = VN_AS(nodep->extendsp()->nextp(), ClassExtends);
                 extendsp; extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
                m_ifaceToImplMap[extendsp->classp()].push_back(nodep);
            }
        }
    }
    void visit(AstConstraint* nodep) override {
        VL_RESTORER(m_constraintClassp);
        m_constraintClassp = m_classp;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        iterateChildren(nodep);
        if (!nodep->backp()) VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    // Drop the statement of a mode call not kept, as one whose value is not used, but still
    // evaluate objp, what it is called on, if that has side effects, as a function giving the
    // object or an index of an element
    void dropModeCallStmt(AstNodeExpr* const objp) {
        if (!m_stmtp->backp()) return;  // Dropped for a mode call in objp
        if (!objp || objp->isPure()) {
            m_stmtp->unlinkFrBack();
            return;
        }
        FileLine* const flp = new FileLine{objp->fileline()};
        flp->warnOff(V3ErrorCode::IGNOREDRETURN, true);
        m_stmtp->replaceWith(new AstStmtExpr{flp, objp->cloneTree(false)});
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (nodep->classOrPackagep() && nodep->classOrPackagep()->name() == "std")
            m_stdRandCallp = nodep;
        iterateChildrenConst(nodep);
        if (nodep->name() == "rand_mode") {
            AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            AstNodeExpr* const fromp = methodCallp ? methodCallp->fromp() : nullptr;
            bool valid = true;
            AstVar* const elemArrVarp = randModeElemArrayp(fromp);
            const bool elemMode = elemArrVarp && elemArrVarp->isRand()
                                  && !elemArrVarp->lifetime().isStatic() && !VN_IS(fromp, AssocSel)
                                  && !VN_IS(fromp, WildcardSel);
            if (elemMode) {
                m_elemModeArrays.insert(elemArrVarp);
            } else if (elemArrVarp && !elemArrVarp->isRand()
                       && !VN_IS(fromp->dtypep()->skipRefp(), ClassRefDType)) {
                nodep->v3error("Cannot call 'rand_mode()' on element of non-random array "
                               << elemArrVarp->prettyNameQ() << " (IEEE 1800-2023 18.8)");
                valid = false;
            } else if (randModeObjectClassp(fromp)) {
                // Object receivers retain their selection (IEEE 1800-2023 18.8).
            } else if (VN_IS(fromp, ArraySel)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: 'rand_mode()' on unpacked array element");
                valid = false;
            } else if (VN_IS(fromp, AssocSel) || VN_IS(fromp, WildcardSel)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: 'rand_mode()' on associative array element");
                valid = false;
            } else if (VN_IS(fromp, StructSel)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: 'rand_mode()' on unpacked struct element");
                valid = false;
            } else if (VN_IS(fromp, Sel)) {
                nodep->v3error("Cannot call 'rand_mode()' on packed array element");
                valid = false;
            } else if (VN_IS(fromp, DynArraySel)) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: 'rand_mode()' on dynamic array element");
                valid = false;
            } else if (const AstQueueSel* const selp = VN_CAST(fromp, QueueSel)) {
                // Other queue elements of a rand array have their own modes (elemMode)
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'rand_mode()' on queue element"
                                                 << (selp->fromBack() ? " indexed from '$'" : ""));
                valid = false;
            } else if (fromp && !VN_IS(fromp, VarRef) && !VN_IS(fromp, MemberRef)) {
                nodep->v3error("Cannot call 'rand_mode()' on an expression that is neither a "
                               "random variable nor an object handle (IEEE 1800-2023 18.8)");
                valid = false;
            }
            if (!nodep->argsp() && VN_IS(nodep->backp(), StmtExpr)
                && !nodep->backp()->fileline()->warnIsOff(V3ErrorCode::IGNOREDRETURN)) {
                nodep->v3warn(
                    IGNOREDRETURN,
                    "Ignoring return value of non-void function (IEEE 1800-2023 13.4.1)");
                valid = false;
            }
            if (valid) {
                const RandModeTarget randModeTarget = RandModeTarget::get(fromp, m_classp);
                if ((!randModeTarget.receiverp || !randModeTarget.receiverp->isRand())
                    && !nodep->argsp()) {
                    nodep->v3error(
                        "Cannot call 'rand_mode()' as a function on non-random variable");
                    valid = false;
                } else if (!randModeTarget.classp) {
                    nodep->v3error("Cannot call 'rand_mode()' on non-random, non-class variable");
                    valid = false;
                } else if (randModeTarget.classp->isInterfaceClass()) {
                    nodep->v3error("Cannot call 'rand_mode()' on an interface class handle "
                                   "(IEEE 1800-2023 8.26.9)");
                    valid = false;
                } else if (nodep->argsp() && !VN_IS(nodep->backp(), StmtExpr)) {
                    nodep->v3error("'rand_mode()' with arguments cannot be called as a function");
                    valid = false;
                } else if (elemMode) {
                    // Element modes are kept per array, not in the variable's mode slot
                } else if (randModeTarget.receiverp && randModeTarget.receiverp->isRand()) {
                    // Called on a rand member variable
                    RandomizeMode randMode = {};
                    randMode.usesMode = true;
                    randModeTarget.receiverp->user1(randMode.asUQuad);
                } else {
                    // Called on 'this' or a non-rand class instance
                    randModeTarget.classp->foreachMember([&](AstClass*, AstVar* varp) {
                        if (!varp->isRand()) return;
                        RandomizeMode randMode = {};
                        randMode.usesMode = true;
                        varp->user1(randMode.asUQuad);
                    });
                    markDerivedRands(randModeTarget.classp);
                }
            }
            if (!valid) {
                if (!nodep->argsp() && !VN_IS(nodep->backp(), StmtExpr)) {
                    nodep->replaceWith(new AstConst{nodep->fileline(), 0});
                    VL_DO_DANGLING(nodep->deleteTree(), nodep);
                } else {
                    dropModeCallStmt(fromp);
                }
            }
            return;
        }

        if (nodep->name() == "constraint_mode") {
            bool valid = true;
            if (nodep->argsp() && !VN_IS(nodep->backp(), StmtExpr)) {
                nodep->v3error(
                    "'constraint_mode()' with arguments cannot be called as a function");
                valid = false;
            } else if (!nodep->argsp() && VN_IS(nodep->backp(), StmtExpr)
                       && !nodep->backp()->fileline()->warnIsOff(V3ErrorCode::IGNOREDRETURN)) {
                nodep->v3warn(
                    IGNOREDRETURN,
                    "Ignoring return value of non-void function (IEEE 1800-2023 13.4.1)");
                valid = false;
            }
            AstConstraint* constrp = nullptr;
            AstClass* classp = m_classp;
            if (const AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall)) {
                if (const AstConstraintRef* const constrRefp
                    = VN_CAST(methodCallp->fromp(), ConstraintRef)) {
                    constrp = constrRefp->constrp();
                    if (constrRefp->fromp()) classp = VN_AS(constrRefp->classOrPackagep(), Class);
                } else if (AstClassRefDType* classRefDtp
                           = VN_CAST(methodCallp->fromp()->dtypep()->skipRefp(), ClassRefDType)) {
                    classp = classRefDtp->classp();
                    if (classp->isInterfaceClass()) {
                        nodep->v3error("Cannot call 'constraint_mode()' on an interface class "
                                       "handle (IEEE 1800-2023 8.26.9)");
                        valid = false;
                    }
                } else {
                    nodep->v3error("Cannot call 'constraint_mode()' on a non-class variable");
                    valid = false;
                }
            }
            if (!nodep->argsp() && !constrp) {
                nodep->v3error("Cannot call 'constraint_mode()' as a function on a variable");
                valid = false;
            }
            if (valid) {
                RandomizeMode constraintMode = {};
                constraintMode.usesMode = true;
                if (constrp) {
                    constrp->user1(constraintMode.asUQuad);
                } else {
                    markObjectConstraintModes(classp, constraintMode);
                }
            } else {
                if (!nodep->argsp() && !VN_IS(nodep->backp(), StmtExpr)) {
                    nodep->replaceWith(new AstConst{nodep->fileline(), 0});
                    VL_DO_DANGLING(nodep->deleteTree(), nodep);
                } else {
                    const AstMethodCall* const callp = VN_CAST(nodep, MethodCall);
                    const AstConstraintRef* const constrRefp
                        = callp ? VN_CAST(callp->fromp(), ConstraintRef) : nullptr;
                    dropModeCallStmt(constrRefp ? constrRefp->fromp() : nullptr);
                }
            }
            return;
        }

        if (nodep->name() != "randomize") {
            // Propagate user1 from children (same pattern as visit(AstNodeExpr*))
            if (m_constraintExprGenp || m_inStdWith) {
                for (AstNode* const declp : nodep->taskp()->declspList()) {
                    const AstVar* const portp = VN_CAST(declp, Var);
                    // The return variable is among the declarations, but is not an argument
                    if (portp && !portp->isFuncReturn() && portp->isWritable()) {
                        nodep->v3error("Function " << nodep->prettyNameQ()
                                                   << " called in constraint has output or ref"
                                                      " argument "
                                                   << portp->prettyNameQ()
                                                   << " (IEEE 1800-2023 18.5.11)");
                        break;
                    }
                }
                // Only the arguments decide whether a call depends on rand variables. The object
                // it's called on doesn't count, so a.f() isn't marked just because 'a' is rand
                for (AstNode* const argp : nodep->argspList()) {
                    if (argp->user1()) {
                        nodep->user1(true);
                        break;
                    }
                }
            }
            return;
        }
        AstClass* classp = m_classp;
        if (const AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall)) {
            if (const AstClassRefDType* const classRefp
                = VN_CAST(methodCallp->fromp()->dtypep()->skipRefp(), ClassRefDType)) {
                classp = classRefp->classp();
            }
        }
        if (classp) {
            if (!classp->user1()) classp->user1(IS_RANDOMIZED);
            markMembers(classp);
            if (nodep->classOrPackagep()->name() != "std") m_randomizedClassps.emplace(classp);
        }
        if (nodep->classOrPackagep()->name() == "std") {
            m_stdRandCallp = nullptr;
            for (AstArg* const argp : nodep->argspList()) {
                handleRandomizeArgument(argp->exprp(), nullptr, true);
                // An argument is random (IEEE 1800-2023 18.12): a handle has its object
                // randomized, as a rand handle's
                markStructHandleClasses(argp->exprp()->dtypep(), true);
            }
            return;
        }
        if (nodep->withp()) {
            markSelectedHandles(nodep->withp(), classp);
            const AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            addSelectedPaths(nodep->withp(), methodCallp ? methodCallp->fromp() : nullptr);
        }
        for (AstArg* const argp : nodep->argspList()) {
            // randomize(null): handle before IS_RANDOMIZED_INLINE so the
            // check-only path does not allocate unused __Vrandmode slots.
            if (const AstConst* const constp = VN_CAST(argp->exprp(), Const)) {
                UASSERT_OBJ(constp->num().isNull(), constp,
                            "Non-null AstConst arg to randomize() should have been "
                            "rejected by V3Width");
                continue;
            }
            classp->user1(IS_RANDOMIZED_INLINE);
            const AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            handleRandomizeArgument(argp->exprp(), methodCallp ? methodCallp->fromp() : nullptr,
                                    false);
        }
        // Re-mark members after the class became inline-randomized above.
        if (classp && classp->user1() == IS_RANDOMIZED_INLINE) markMembers(classp);
    }
    void visit(AstConstraintUnique* nodep) override {
        VL_RESTORER(m_constraintExprGenp);
        m_constraintExprGenp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstConstraintExpr* nodep) override {
        VL_RESTORER(m_constraintExprGenp);
        m_constraintExprGenp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraintIf* nodep) override {
        {
            VL_RESTORER(m_constraintExprGenp);
            m_constraintExprGenp = nodep;
            iterateConst(nodep->condp());
        }
        iterateAndNextConstNull(nodep->thensp());
        iterateAndNextConstNull(nodep->elsesp());
    }
    void visit(AstNodeVarRef* nodep) override {
        if (!m_constraintExprGenp) return;

        if (nodep->varp()->lifetime().isStatic()) m_staticRefs.emplace(nodep);

        // In obj.randomize() with, linking made obj's members MemberRefs of the LambdaArgRef,
        // and V3Width turned the static ones, also those of objects obj reaches through rand
        // class handles, into VarRefs of their class. Any other reference names a variable in
        // the caller's scope (IEEE 1800-2023 18.7), which is a state value even if declared rand.
        bool callerVar = m_withClassp != nullptr;
        // Also another class's static in this.randomize() with, unless an argument names it
        const AstClass* const withClassp = m_withClassp ? m_withClassp : m_thisWithClassp;
        if (withClassp && nodep->varp()->lifetime().isStatic()) {
            const AstClass* const varClassp = VN_CAST(nodep->classOrPackagep(), Class);
            ActiveSet visited;
            callerVar = !m_withArgVarps.count(nodep->varp())
                        && !AstClass::isClassExtendedFrom(withClassp, varClassp)
                        && !(varClassp && hierarchyReaches(withClassp, varClassp, visited));
        }
        // Mark as randomizable if: rand-declared, or listed in std::randomize() args
        if (nodep->varp()->rand().isRandomizable() && !(m_inStdWith && m_stdRandCallp)
            && !isStateStatic(nodep) && !callerVar) {
            nodep->user1(true);
        } else if (isStdRandomizeArg(nodep)) {
            nodep->user1(true);
        }
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        if (!m_constraintExprGenp) return;
        const bool randObject = nodep->fromp()->user1() || VN_IS(nodep->fromp(), LambdaArgRef);
        const bool randMember = nodep->varp()->rand().isRandomizable();
        const bool inStdWith = m_inStdWith && m_stdRandCallp;
        if (randObject && randMember && !inStdWith) {
            nodep->user1(true);
        } else if (isStdRandomizeArg(nodep)) {
            nodep->user1(true);
            // Mark parent object for constraint expression visitor
            if (VN_IS(nodep->fromp(), VarRef)) nodep->fromp()->user1(true);
        } else if (RandomizeUtil::randIndexSelp(nodep->fromp(), isMarkedRandIndex)) {
            // A member of an element of a non-random array selected by a random index
            nodep->user1(true);
        } else if (!inStdWith
                   && RandomizeUtil::randArrayIndexSelp(nodep->fromp(),
                                                        [this](const AstNodeExpr* const indexp) {
                                                            return isMarkedRandItemIndex(indexp);
                                                        })) {
            // A state member of an element selected by a random index, which is solved, or
            // of an object or struct reached from such a member
            nodep->user1(true);
        }

        if (m_withp) {
            AstNode* backp = m_withp;
            while (backp->backp()) {
                if (const AstMethodCall* const callp = VN_CAST(backp, MethodCall)) {
                    AstClassRefDType* classdtypep
                        = VN_AS(callp->fromp()->dtypep()->skipRefp(), ClassRefDType);
                    nodep->user2p(classdtypep->classp());
                    break;
                }
                backp = backp->backp();
            }
        } else {
            nodep->user2p(m_modp);
        }
    }
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        nodep->user2p(m_modp);
        iterateChildrenConst(nodep);
    }
    void visit(AstVar* nodep) override {
        nodep->user2p(m_modp);
        if (nodep->rand().isRandomizable()) {
            checkRandTypeEligibility(nodep, nodep->dtypep(), nodep->rand().isRandC());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstWith* nodep) override {
        VL_RESTORER(m_withp);
        VL_RESTORER(m_withClassp);
        VL_RESTORER(m_thisWithClassp);
        VL_RESTORER_CLEAR(m_withArgVarps);
        m_withp = nodep;
        if (const AstNodeFTaskRef* const callp = VN_CAST(nodep->backp(), NodeFTaskRef)) {
            for (const AstArg* const argp : callp->argspList()) {
                if (const AstMemberRef* const selp = VN_CAST(argp->exprp(), MemberRef)) {
                    m_withArgVarps.emplace(selp->varp());
                } else if (const AstNodeVarRef* const refp = VN_CAST(argp->exprp(), NodeVarRef)) {
                    m_withArgVarps.emplace(refp->varp());
                }
            }
        }
        // Only this 'with' item's entry is saved, as a copy of the map at every nesting level
        // would be quadratic in the nesting depth
        const AstCMethodHard* const methodp = VN_CAST(nodep->backp(), CMethodHard);
        std::string itemName;
        bool hadOuter = false;
        bool outerRand = false;
        if (methodp) {
            itemName = nodep->valueArgRefp()->name();
            const bool randItem = methodp->fromp()->user1() != 0;
            const auto itemIt = m_withItems.emplace(itemName, randItem);
            hadOuter = !itemIt.second;
            if (hadOuter) {
                outerRand = itemIt.first->second;
                itemIt.first->second = randItem;
            }
        }
        if (const AstMethodCall* const callp = VN_CAST(nodep->backp(), MethodCall)) {
            m_withClassp = VN_AS(callp->fromp()->dtypep()->skipRefp(), ClassRefDType)->classp();
            m_inlineWithps[m_withClassp].push_back(nodep);
        } else if (m_classp && VN_IS(nodep->backp(), FuncRef) && !m_stdRandCallp) {
            m_thisWithClassp = m_classp;
            m_inlineWithps[m_classp].push_back(nodep);  // this.randomize() with
        }
        // Still in the std::randomize() 'with' after the 'with' of an array method in it
        VL_RESTORER(m_inStdWith);
        if (m_stdRandCallp && nodep == m_stdRandCallp->withp()) m_inStdWith = true;
        iterateChildrenConst(nodep);
        // So a method of a state array is random if its 'with' is, as in 'sum() with (item * r)'
        if (m_constraintExprGenp) nodep->user1(nodep->exprp()->user1());
        if (methodp) {
            if (hadOuter) {
                m_withItems[itemName] = outerRand;
            } else {
                m_withItems.erase(itemName);
            }
        }
    }

    void visit(AstLambdaArgRef* nodep) override {
        if (!nodep->index()) {
            const auto it = m_withItems.find(nodep->name());
            if (it != m_withItems.end() && it->second) m_randItemRefps.emplace(nodep);
        }
        visit(static_cast<AstNodeExpr*>(nodep));
    }
    void visit(AstNodeExpr* nodep) override {
        iterateChildrenConst(nodep);
        if (!m_constraintExprGenp && !m_inStdWith) return;
        nodep->user1(isStdRandomizeArg(nodep) || anyOpRandDependent(nodep));
    }
    void visit(AstArg* nodep) override {
        iterateChildrenConst(nodep);
        if (!m_constraintExprGenp && !m_inStdWith) return;
        // So does a call with a rand class handle of a random object, as the rand members of
        // its object are solved before the call, see markSelectedHandles
        const AstNodeExpr* const exprp = nodep->exprp();
        nodep->user1(dependsOnRandValue(exprp)
                     || (RandomizeUtil::randHandleVarp(exprp) && exprp->user1()));
    }
    void visit(AstDistItem* nodep) override {
        iterateChildrenConst(nodep);
        if (!m_constraintExprGenp && !m_inStdWith) return;
        nodep->user1(dependsOnRandValue(nodep->rangep()) || dependsOnRandValue(nodep->weightp()));
    }

    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // Give shadowing rand members distinct names before any solver paths are built.
    // Names on the current inheritance path are pushed and popped, so sibling classes
    // do not affect each other and each declaration is visited only once.
    void nameShadowedRandMembersRecurse(AstClass* const classp,
                                        std::unordered_set<std::string>& names,
                                        V3UniqueNames& uniqueNames,
                                        std::unordered_set<AstVar*>& renamedVars) {
        std::vector<std::string> addedNames;
        for (AstNode* const memberp : classp->memberspList()) {
            AstVar* const varp = VN_CAST(memberp, Var);
            if (!varp) continue;
            const std::string name = varp->name();
            if (names.emplace(name).second) {
                addedNames.push_back(name);
            } else if (varp->rand().isRandomizable()) {
                // IEEE 1800-2023 8.14: the hidden base member is a different variable.
                varp->name(uniqueNames.get(name));
                renamedVars.insert(varp);
            }
        }
        const auto it = m_baseToDerivedMap.find(classp);
        if (it != m_baseToDerivedMap.end()) {
            for (AstClass* const derivedp : it->second) {
                nameShadowedRandMembersRecurse(derivedp, names, uniqueNames, renamedVars);
            }
        }
        for (const std::string& name : addedNames) names.erase(name);
    }
    void nameShadowedRandMembers(AstNode* const nodep) {
        std::unordered_set<std::string> names;
        std::unordered_set<AstVar*> renamedVars;
        V3UniqueNames uniqueNames{"__VrandShadow"};
        for (AstClass* const classp : m_classps) {
            if (!classp->extendsp()) {
                nameShadowedRandMembersRecurse(classp, names, uniqueNames, renamedVars);
            }
        }
        // VarRef names follow varp(), but MemberRef keeps a separate name.
        // Refresh only renamed references while all class members are still resolved.
        nodep->foreach([&](AstMemberRef* const refp) {
            if (renamedVars.count(refp->varp())) refp->name(refp->varp()->name());
        });
    }

public:
    // CONSTRUCTORS
    RandomizeMarkVisitor(AstNode* nodep, ClonedConstraints& cloneObjps,
                         std::unordered_set<AstVar*>& elemModeArrays, RandDispatch& dispatch,
                         SolvedStructHandles& solvedStructHandles)
        : m_dispatch{dispatch}
        , m_cloneObjps{cloneObjps}
        , m_elemModeArrays{elemModeArrays}
        , m_solvedStructHandles{solvedStructHandles} {
        // Derived classes and the classes of static members are needed while marking
        // constraints, so record them first
        nodep->foreach([&](AstClass* classp) {
            for (const AstClassExtends* extendsp = classp->extendsp(); extendsp;
                 extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
                m_allDerivedMap[extendsp->classp()].push_back(classp);
            }
            for (const AstNode* const memberp : classp->memberspList()) {
                const AstVar* const varp = VN_CAST(memberp, Var);
                if (varp && varp->lifetime().isStatic()) m_staticDeclClassps.emplace(varp, classp);
            }
        });
        iterateConst(nodep);
        markAllDerived();
        nameShadowedRandMembers(nodep);
        cloneMemberConstraints();
        setPackageRefs();
    }
    ~RandomizeMarkVisitor() override {
        V3Stats::addStat("Randomize, Member object constraints cloned", m_cloneObjps.size());
        V3Stats::addStat("Randomize, Struct handle constraints cloned", m_statStructHandleClones);
        V3Stats::addStat("Randomize, Rand class handles coupled by state reads",
                         m_statCoupledHandles);
        V3Stats::addStat("Randomize, State read couplings over object limit", m_statCoupledLimit);
        V3Stats::addStat("Randomize, Rand class handles of cycles read back",
                         m_statCycleReadHandles);
        V3Stats::addStat("Randomize, Classes merged at runtime for their paths",
                         m_statMergedClasses);
        V3Stats::addStat("Randomize, Merged reading objects coupled", m_statMergedReaders);
        V3Stats::addStat("Randomize, static rand member reachability steps", m_staticReachSteps);
        V3Stats::addStatSum("Randomize, Element index nodes visited", m_statElementIndexNodes);
        V3Stats::addStat("Randomize, Constraint name search steps", m_statConstraintNameSteps);
    }
    const ClassDeclModMap& classDeclModps() const { return m_classDeclModps; }
};

enum class CaptureMode : uint8_t {
    CAP_NO = 0x0,
    CAP_VALUE = 0x01,
    CAP_THIS = 0x02,
    CAP_F_SET_CLASSORPACKAGEP = 0x4,
    CAP_F_XREF = 0x8
};
CaptureMode operator|(CaptureMode a, CaptureMode b) {
    return static_cast<CaptureMode>(static_cast<uint8_t>(a) | static_cast<uint8_t>(b));
}
CaptureMode operator&(CaptureMode a, CaptureMode b) {
    return static_cast<CaptureMode>(static_cast<uint8_t>(a) & static_cast<uint8_t>(b));
}
CaptureMode mode(CaptureMode a) { return a & static_cast<CaptureMode>(0x3); }
bool hasFlags(CaptureMode a, CaptureMode flags) {
    return ((static_cast<uint8_t>(a) & 0xc & static_cast<uint8_t>(flags))
            == static_cast<uint8_t>(flags));
}

class CaptureVisitor final : public VNVisitor {
    AstArg* m_argsp = nullptr;  // Original references turned into arguments
    AstNodeModule* m_callerp;  // Module of the outer context (for capturing `this`)
    AstClass* m_targetp;  // Module of inner context (for symbol lookup)
    std::map<const AstVar*, AstVar*> m_varCloneMap;  // Map original var nodes to their clones
    std::unordered_map<const AstArg*, AstVar*> m_callVars;  // Holders of calls evaluated by caller
    std::set<AstNode*> m_ignore;  // Nodes to ignore for capturing
    std::unordered_set<const AstVar*> m_constraintIterators;  // Enclosing foreach loop variables
    std::unordered_set<const AstVar*> m_ownedDecls;  // Declarations owned by the expression
    AstVar* m_thisp = nullptr;  // Variable for outer context's object, if necessary
    const bool m_randomizesThis;  // True for randomize() in class method
    // Static members a randomize() argument list makes random, if any
    const std::unordered_set<const AstVar*>* const m_randomArgps;
    // Static class members some reference in the expression marks random, see
    // getVarRefCaptureMode
    std::unordered_set<const AstVar*> m_randomStatics;
    const AstNodeModule* const m_targetDeclModp;  // Non-class module declaring the target class

    // METHODS

    bool captureVariable(FileLine* const fileline, AstNodeVarRef* varrefp, AstVar*& varp) {
        auto it = m_varCloneMap.find(varrefp->varp());
        if (it == m_varCloneMap.end()) {
            AstVar* const newVarp = varrefp->varp()->cloneTree(false);
            newVarp->fileline(fileline);
            newVarp->varType(VVarType::BLOCKTEMP);
            newVarp->funcLocal(true);
            newVarp->funcReturn(false);
            newVarp->direction(VDirection::INPUT);
            newVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            // A captured value is state, so it has no rand_mode, nor a size the solve makes
            newVarp->user1(0);
            newVarp->rand(VRandAttr{});
            m_varCloneMap.emplace(varrefp->varp(), newVarp);
            varp = newVarp;
            return true;
        }
        varp = it->second;
        return false;
    }

    template <typename T_Node>
    void fixupClassOrPackage(AstNode* memberp, T_Node refp) {
        AstNodeModule* const declClassp = VN_AS(memberp->user2p(), NodeModule);
        if (declClassp != m_targetp) refp->classOrPackagep(declClassp);
    }

    template <typename T_Node>
    bool isReferenceToInnerMember(T_Node nodep) {
        const AstLambdaArgRef* const refp = VN_CAST(nodep->fromp(), LambdaArgRef);
        return refp && refp->randomizeTarget();
    }

    AstVar* importThisp(FileLine* fl) {
        if (!m_thisp) {
            AstClassRefDType* const refDTypep
                = new AstClassRefDType{fl, VN_AS(m_callerp, Class), nullptr};
            v3Global.rootp()->typeTablep()->addTypesp(refDTypep);
            m_thisp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vthis", refDTypep};
            m_thisp->funcLocal(true);
            m_thisp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            m_thisp->direction(VDirection::INPUT);
            m_argsp = AstNode::addNext(m_argsp, new AstArg{fl, "", new AstThisRef{fl, refDTypep}});
        }
        return m_thisp;
    }

    AstVar* getVar(AstVar* const varp) const {
        const auto it = m_varCloneMap.find(varp);
        if (it == m_varCloneMap.end()) return nullptr;
        if (it->second->isStdRandomizeArg()) return nullptr;
        return it->second;
    }

    CaptureMode getVarRefCaptureMode(AstNodeVarRef* varRefp) {
        if (VN_IS(varRefp, VarXRef)) return CaptureMode::CAP_VALUE | CaptureMode::CAP_F_XREF;
        if (m_ownedDecls.count(varRefp->varp())) {
            // The declaration moves with the expression, not with its caller's scope.
            varRefp->classOrPackagep(nullptr);
            return CaptureMode::CAP_NO;
        }
        AstNodeModule* const varModp = VN_AS(varRefp->varp()->user2p(), NodeModule);
        AstClass* const varClassp = VN_CAST(varModp, Class);
        AstClass* const callerClassp = VN_CAST(m_callerp, Class);

        const bool callerIsClass = callerClassp;
        const bool varIsFuncLocal = varRefp->varp()->isFuncLocal();
        const bool varHasAutomaticLifetime = varRefp->varp()->lifetime().isAutomatic();
        const bool varIsFieldOfCaller = AstClass::isClassExtendedFrom(callerClassp, varClassp);
        const bool varIsParam = varRefp->varp()->isParam();
        const bool varIsConstraintIterator = m_constraintIterators.count(varRefp->varp());
        if (varIsConstraintIterator) return CaptureMode::CAP_NO;
        if (varIsFuncLocal && varHasAutomaticLifetime) return CaptureMode::CAP_VALUE;
        if (varIsParam) return CaptureMode::CAP_VALUE;
        // Static var in function (will not be inlined, because it's in class)
        if (callerIsClass && varIsFuncLocal) return CaptureMode::CAP_VALUE;
        if (varClassp && varRefp->varp()->lifetime().isStatic()) {
            // A static member is not reached through 'this'. One of the class the randomize
            // function is created in, or of a base, is referenced directly, which keeps the
            // object's static rand members random (IEEE 1800-2023 18.4), as is any other that
            // is random, so the solution is written to it. Any other is captured by value.
            const AstClass* const funcClassp = m_targetp ? m_targetp : callerClassp;
            if (AstClass::isClassExtendedFrom(funcClassp, varClassp)) return CaptureMode::CAP_NO;
            // Also an unmarked reference to such a one, as a foreach header, so it reads the
            // solved size
            if (varRefp->user1() || m_randomStatics.count(varRefp->varp())) {
                return CaptureMode::CAP_NO;
            }
            // Also one an argument list makes random (IEEE 1800-2023 18.11)
            if (m_randomArgps && m_randomArgps->count(varRefp->varp())) return CaptureMode::CAP_NO;
            return CaptureMode::CAP_VALUE;
        }
        if (callerIsClass && varIsFieldOfCaller) return CaptureMode::CAP_THIS;
        // A variable of a package or module is read as from a caller that is not a class
        UASSERT_OBJ(!callerIsClass || !varClassp, varRefp, "Invalid reference?");
        return CaptureMode::CAP_VALUE;
    }

    void captureRefByValue(AstNodeVarRef* nodep, CaptureMode capModeFlags) {
        AstVar* newVarp;
        const bool newCapture = captureVariable(nodep->fileline(), nodep, newVarp /*ref*/);
        AstNodeVarRef* const newVarRefp = newCapture ? nodep->cloneTree(false) : nullptr;
        if (!hasFlags(capModeFlags, CaptureMode::CAP_F_SET_CLASSORPACKAGEP)) {
            // Keeping classOrPackagep will cause a broken link after inlining
            nodep->classOrPackagep(nullptr);  // AstScope will figure this out
        }
        // A static member of another class is then a variable of the caller, so a state value
        if (VN_IS(nodep->varp()->user2p(), Class) && nodep->varp()->lifetime().isStatic()) {
            nodep->user1(false);
        }
        nodep->varp(newVarp);
        if (!newCapture) return;
        if (hasFlags(capModeFlags, CaptureMode::CAP_F_XREF)) {
            AstVarRef* const notXVarRefp
                = new AstVarRef{nodep->fileline(), newVarp, VAccess::READ};
            notXVarRefp->classOrPackagep(nodep->classOrPackagep());
            nodep->replaceWith(notXVarRefp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            nodep = notXVarRefp;
        }
        m_ignore.emplace(nodep);
        m_argsp = AstNode::addNext(m_argsp, new AstArg{nodep->fileline(), "", newVarRefp});
    }

    void captureCallByValue(AstNodeFTaskRef* nodep) {
        if (nodep->exists([&](const AstNode* np) {
                const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef);
                return VN_IS(np, LambdaArgRef)
                       || (refp && m_constraintIterators.count(refp->varp()));
            })) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Module function call in 'randomize() with' with arguments "
                          "from the randomized object or constraint");
            return;
        }
        FileLine* const fl = nodep->fileline();
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, "__Vcall" + std::to_string(m_callVars.size()),
                         nodep->dtypep()};
        varp->funcLocal(true);
        varp->direction(VDirection::INPUT);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        AstVarRef* const refp = new AstVarRef{fl, varp, VAccess::READ};
        m_ignore.emplace(refp);
        nodep->replaceWith(refp);
        AstArg* const argp = new AstArg{fl, "", nodep};
        m_callVars.emplace(argp, varp);
        m_argsp = AstNode::addNext(m_argsp, argp);
    }

    void captureRefByThis(AstNodeVarRef* nodep, CaptureMode /*capModeFlags*/) {
        AstVar* const thisp = importThisp(nodep->fileline());
        AstVarRef* const thisRefp = new AstVarRef{nodep->fileline(), thisp, nodep->access()};
        // A caller variable is not the object's, even when the classes match
        thisRefp->user1(nodep->user1());
        m_ignore.emplace(thisRefp);
        AstMemberRef* const memberRefp
            = new AstMemberRef{nodep->fileline(), thisRefp, nodep->varp()};
        // Propagate random-dependence marking only for randomize() in class method
        if (nodep->user1() && m_randomizesThis) memberRefp->user1(true);
        // Only then is a member of the caller also a member of the randomized object
        if (m_randomizesThis) memberRefp->user2p(m_targetp);
        nodep->replaceWith(memberRefp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        m_ignore.emplace(memberRefp);
    }

    // VISITORS

    void visit(AstVar* const nodep) override {
        // Register before its initializer and the block's later references.
        m_ownedDecls.emplace(nodep);
        iterateChildren(nodep);
    }
    void visit(AstConstraintForeach* const nodep) override {
        // Loop variables are local to the foreach constraint, so are never captured
        VL_RESTORER_COPY(m_constraintIterators);
        for (AstNode* const elemp : nodep->headerp()->elementspList()) {
            if (const AstVar* const varp = VN_CAST(elemp, Var))
                m_constraintIterators.emplace(varp);
        }
        iterateChildren(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (m_ignore.count(nodep)) return;
        m_ignore.emplace(nodep);
        UASSERT_OBJ(nodep->varp(), nodep, "Variable unlinked");
        if (nodep->varp()->isStdRandomizeArg()) return;
        const CaptureMode capMode = getVarRefCaptureMode(nodep);
        if (mode(capMode) == CaptureMode::CAP_NO) return;
        if (mode(capMode) == CaptureMode::CAP_VALUE) captureRefByValue(nodep, capMode);
        if (mode(capMode) == CaptureMode::CAP_THIS) captureRefByThis(nodep, capMode);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (m_ignore.count(nodep)) {
            iterateChildren(nodep);
            return;
        }
        m_ignore.emplace(nodep);
        UASSERT_OBJ(nodep->taskp(), nodep, "Task unlinked");
        // We assume that constraint targets are not referenced this way.
        if (VN_IS(nodep, MethodCall) || VN_IS(nodep, New)) {
            m_ignore.emplace(nodep);
            iterateChildren(nodep);
            return;
        }
        AstNodeModule* const taskModp = VN_AS(nodep->taskp()->user2p(), NodeModule);
        // A class declared outside the function's module cannot call it, so the caller does
        if (m_targetDeclModp && VN_IS(taskModp, Module) && m_targetDeclModp != taskModp) {
            captureCallByValue(nodep);
            return;
        }
        iterateChildren(nodep);
        AstClass* const classp = VN_CAST(taskModp, Class);
        if ((classp == m_callerp) && VN_IS(m_callerp, Class)) {
            AstArg* const argsp = nodep->argsp();
            if (argsp) argsp->unlinkFrBackWithNext();
            AstVar* const thisp = importThisp(nodep->fileline());
            AstVarRef* const thisRefp = new AstVarRef{
                nodep->fileline(), thisp, nodep->isPure() ? VAccess::READ : VAccess::READWRITE};
            m_ignore.emplace(thisRefp);
            AstMethodCall* const methodCallp
                = new AstMethodCall{nodep->fileline(), thisRefp, thisp->name(), argsp};
            methodCallp->taskp(nodep->taskp());
            methodCallp->dtypep(nodep->dtypep());
            methodCallp->user1(nodep->user1());
            nodep->replaceWith(methodCallp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            // Arguments are captured when the replacement is iterated
            m_ignore.emplace(methodCallp);
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (!isReferenceToInnerMember(nodep)) {
            iterateChildren(nodep);
            // Selecting from an object that is no longer random-dependent after capture. The
            // 'item' of a 'with' over the randomized object's array is not captured.
            if (!nodep->fromp()->user1() && !VN_IS(nodep->fromp(), LambdaArgRef)) {
                nodep->user1(false);
            }
            return;
        }
        AstVarRef* const varRefp
            = new AstVarRef{nodep->fileline(), nodep->varp(), nodep->access()};
        fixupClassOrPackage(nodep->varp(), varRefp);
        varRefp->user1(nodep->user1());
        nodep->replaceWith(varRefp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        m_ignore.emplace(varRefp);
    }
    void visit(AstMethodCall* nodep) override {
        if (!isReferenceToInnerMember(nodep) || m_ignore.count(nodep)) {
            iterateChildren(nodep);
            return;
        }
        AstArg* const argsp = nodep->argsp();
        if (argsp) argsp->unlinkFrBackWithNext();
        AstNodeFTaskRef* taskRefp = nullptr;
        if (AstTask* const taskp = VN_CAST(nodep->taskp(), Task)) {
            taskRefp = new AstTaskRef{nodep->fileline(), taskp, argsp};
        } else if (AstFunc* const taskp = VN_CAST(nodep->taskp(), Func)) {
            taskRefp = new AstFuncRef{nodep->fileline(), taskp, argsp};
        } else {
            nodep->v3fatalSrc("Node needs to point to regular method");
        }
        fixupClassOrPackage(nodep->taskp(), taskRefp);
        taskRefp->user1(nodep->user1());
        nodep->replaceWith(taskRefp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        m_ignore.emplace(taskRefp);
    }
    void visit(AstNodeExpr* nodep) override {
        iterateChildren(nodep);
        // Recompute random-dependence, as capturing may have changed the children's marking
        nodep->user1(anyOpRandDependent(nodep));
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    explicit CaptureVisitor(AstNode* const nodep, AstNodeModule* callerp, AstClass* const targetp,
                            bool randomizesThis = false,
                            const std::unordered_set<const AstVar*>* randomArgps = nullptr,
                            const AstNodeModule* targetDeclModp = nullptr)
        : m_callerp{callerp}
        , m_targetp{targetp}
        , m_randomizesThis{randomizesThis}
        , m_randomArgps{randomArgps}
        , m_targetDeclModp{targetDeclModp} {
        // Collected first, so an unmarked reference to one is not captured by value
        nodep->foreachAndNext([&](const AstVarRef* refp) {
            if (refp->user1() && refp->varp()->lifetime().isStatic()
                && VN_IS(refp->varp()->user2p(), Class)) {
                m_randomStatics.emplace(refp->varp());
            }
        });
        iterateAndNextNull(nodep);
    }

    // PUBLIC METHODS

    AstArg* getArgs() const { return m_argsp; }
    AstVar* getThisp() const { return m_thisp; }

    void addFunctionArguments(AstNodeFTask* funcp) const {
        for (AstArg* const argp : VNList<AstArg>{getArgs()}) {
            if (AstNodeVarRef* varrefp = VN_CAST(argp->exprp(), NodeVarRef)) {
                if ((varrefp->classOrPackagep() == m_callerp) || VN_IS(varrefp, VarXRef)) {
                    // Keeping classOrPackagep will cause a broken link after inlining
                    varrefp->classOrPackagep(nullptr);
                }
                funcp->addDeclsp(getVar(varrefp->varp()));
            } else if (VN_IS(argp->exprp(), ThisRef)) {
                funcp->addDeclsp(m_thisp);
            } else {
                const auto it = m_callVars.find(argp);
                UASSERT_OBJ(it != m_callVars.end(), argp->exprp(), "Wrong arg expression");
                funcp->addDeclsp(it->second);
            }
        }
    }
};

//######################################################################
// A class standing for the classes related to it by extends or implements, in the graph of such
// classes whose objects may hold each other through rand class handles
// (RandomizeVisitor::findHandleCycleClasses)

class RandHoldVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(RandHoldVertex, V3GraphVertex)
public:
    const AstClass* const m_classp;  // The class this vertex stands for

    RandHoldVertex(V3Graph* const graphp, const AstClass* const classp)
        : V3GraphVertex{graphp}
        , m_classp{classp} {}
};

//######################################################################
// Visitor that defines a randomize method where needed

class RandomizeVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on Netlist
    //  AstClass::user1()       -> bool.  Set true to indicate needs randomize processing
    //  AstVar::user2p()        -> AstNodeModule*. Pointer to containing module
    //  AstNodeFTask::user2p()  -> AstNodeModule*. Pointer to containing module
    //  AstEnumDType::user2()   -> AstVarRef*. Reference to table with enum values, to clone
    //  AstClass::user2p()      -> AstVar*.  Rand mode state variable
    //  AstClass::user4p()      -> AstVar*.  Constraint mode state variable
    //  AstNodeFTaskRef::user4() -> bool.  Processed
    //  Other user3/user4 fields are used by the solver back-end, see V3SolverSmt.cpp
    //  AstMemberRef::user2p()  -> AstNodeModule*. Pointer to containing module
    // VNUser1InUse    m_inuser1;      (Allocated for use in RandomizeMarkVisitor)
    // VNUser2InUse    m_inuser2;      (Allocated for use in RandomizeMarkVisitor)
    const VNUser3InUse m_inuser3;
    const VNUser4InUse m_inuser4;

    // STATE
    V3UniqueNames m_inlineUniqueNames;  // For generating unique function names
    V3UniqueNames m_randArrayUniqueNames{"__Vrandarr"};  // Random array loop indices
    V3UniqueNames m_modeUniqueNames{"__Vmode"};  // For generating unique rand/constraint
                                                 // mode state var names
    V3UniqueNames m_inlineUniqueStdName{"__VStdrand"};
    V3UniqueNames m_uniqueNames;  // Unique names of temporaries, and of blocks holding them
    VMemberMap m_memberMap;  // Member names cached for fast lookup
    AstNodeModule* m_modp = nullptr;  // Current module
    std::unordered_map<AstNodeModule*, AstVar*> m_stdMap;  // Map from module/class to AST Var
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    AstNodeStmt* m_stmtp = nullptr;  // Current statement
    AstDynArrayDType* m_dynarrayDtp = nullptr;  // Dynamic array type (for rand mode)
    int m_randCaseNum = 0;  // Randcase number within a module for var naming
    std::map<std::string, AstCDType*> m_randcDtypes;  // RandC data type deduplication
    // The cycles of the randc members of unpacked structs, see newStructRandcStmtsp: of each
    // member, in each variable randomized, with the counter of the positions of its instances
    // in the current randomization of the variable. Only looked up, never iterated.
    std::map<std::pair<const AstVar*, const AstMemberDType*>, AstVar*> m_structRandcVars;
    const AstVar* m_structRandcRootp = nullptr;  // Variable whose members are randomized
    std::vector<std::pair<AstVar*, AstVar*>>* m_structRandcPosps = nullptr;  // Cycles, counter
    // The class-static cycle state of each static randc variable
    std::unordered_map<const AstVar*, AstVar*> m_staticRandcVars;
    bool m_hasStaticRandc = false;  // The design has a static randc variable
    AstConstraint* m_constraintp = nullptr;  // Current constraint
    // Class declaring each constraint, recorded once before traversal
    std::unordered_map<const AstConstraint*, AstClass*> m_constraintClasses;
    std::unordered_set<const AstClass*> m_visitedClasses;  // Classes visited so far
    bool m_handlesOnly = false;  // newRandStmtsp randomizes only the objects of class handles
    ActiveSet m_activeClasses;  // Classes currently building randomize()
    // Whether the basic randomization of the class is split, see basicRandSplit
    std::unordered_map<const AstClass*, bool> m_basicRandSplit;
    // Whether the class's hierarchy has a rand struct holding a handle, see restoresOnFailure
    std::unordered_map<const AstClass*, bool> m_structHandleClasses;
    // Methods implementing randomize(null), see addRandomizeNullBody
    enum class NullPhase : uint8_t { NONE, ENTRY, PRE, CHECK, POST };
    std::vector<std::tuple<AstClass*, NullPhase, AstFunc*>>
        m_randomizeNullFuncs;  // randomize(null) methods, body added after lowering
    NullPhase m_nullPhase = NullPhase::NONE;  // Building a randomize(null) method
    // A method of an object reaching it once per outermost randomize() call, see applyOnceGuard
    // The phase whose stamp a once guard keeps
    enum class OncePhase : uint8_t { NONE, PRE, RAND, POST };
    static const char* oncePhaseName(OncePhase phase) {
        switch (phase) {
        case OncePhase::PRE: return "pre";
        case OncePhase::RAND: return "rand";
        case OncePhase::POST: return "post";
        default: return nullptr;
        }
    }
    struct OnceGuard final {
        AstNodeFTask* m_ftaskp;  // The method
        AstClass* m_classp;  // Its class
        OncePhase m_phase;  // The phase whose stamp it keeps, or NONE for none
        bool m_take;  // An object holding the object may call it, see VlRandomizeCall
        bool m_setStamp;  // Sets the stamp, else only reads it
        bool m_restore;  // Restores the stamp if the call fails
        bool m_enter;  // Begins and ends a randomize() call
        AstVar* m_takenVarp;  // Whether an object holding the object called it, if made earlier
    };
    std::vector<OnceGuard> m_onceGuards;
    // The task walking the objects of each class's rand class handles, see getCreateReachTask
    std::unordered_map<const AstClass*, AstTask*> m_reachTasks;
    // The task of each class stamping the objects of its rand handles, see newSolvedStampsp
    std::unordered_map<const AstClass*, AstTask*> m_solvedStampTasks;
    // The function walking them to solve them, see getCreateJointObjsFunc
    std::unordered_map<const AstClass*, AstFunc*> m_jointObjsFuncs;
    // The function randomizing them from an object, see getCreateJointRandFunc
    std::unordered_map<const AstClass*, AstFunc*> m_jointRandFuncs;
    bool m_jointTasksMade = false;  // See makeJointTasks
    // Parts of the basic randomization of a class run once per randomize() call not made by an
    // object holding the object, whichever object or route calls them, see applyOncePerCall
    struct OncePerCall final {
        AstFunc* m_funcp;  // The part
        AstClass* m_classp;  // Its class
        const char* m_what;  // Its stamp, see getCreateStampVar
    };
    std::vector<OncePerCall> m_oncePerCallFuncps;
    // Stamp owners (stampOwnerp) of the classes of objects of rand handles
    std::unordered_set<const AstClass*> m_randTargets;
    bool m_stdHandleCalls = false;  // The std::randomize() call randomizes objects of handles
    // Part of randomize() called on the objects of an array of handles not in a cycle
    enum class ElemPart : uint8_t { WHOLE, PRE, NOCB, POST };
    ElemPart m_elemPart = ElemPart::WHOLE;  // Part called on the objects, see populatePhaseTask
    bool m_inRandStruct = false;  // Randomizing the members of a rand unpacked struct
    // Rand class handles the second pass of a pre-randomize phase passes, see populatePhaseTask
    VDouble0 m_statPreSecondPass;
    // Classes, the statements of their randomize() run if it succeeded, and its local holding
    // the origin of the call, see deferNestedPost
    std::vector<std::tuple<AstClass*, AstIf*, AstVar*>> m_classPostIfs;
    // By rand class handle of a cycle, or array of them, the member of the object holding it
    // that the walk of a call sets to the objects it randomizes through the handle, so the
    // post-randomize phase of the call reaches those objects, see getCreateWalkedVarp
    std::unordered_map<const AstVar*, AstVar*> m_walkedVarps;
    // By such a member for an array, the static empty array that drops the objects it holds
    std::unordered_map<const AstVar*, AstVar*> m_walkedNoneVarps;
    // Building a post-randomize phase reaching the elements of an array the walk randomized,
    // as their randomize() notes, whatever their modes are now
    bool m_postParticipants = false;
    std::unordered_set<const AstClass*> m_globalOwnerClassps;  // Classes solving sub-objects
    // Of those, the ones randomizing other member objects before their solve, see
    // constraintsReadMemberObjs
    std::unordered_set<const AstClass*> m_readsMemberObjsClassps;
    RandModeVars m_modeVars;  // Static rand_mode/constraint_mode state vars per class
    // Per hierarchy root: 1 for each __Vrandmode slot of a rand/randc member, 0 for a
    // non-rand member named in randomize() arguments, which rand_mode() must not enable
    std::unordered_map<const AstClass*, AstVar*> m_randModeMaskVars;
    ElemRandModes m_elemModes;  // Per-element rand_mode() state
    std::map<AstClass*, std::vector<AstClass*>> m_derivedClasses;  // Directly derived classes
    std::vector<AstClass*> m_derivedClassps;  // The classes extending a class
    // Whether a class implements an interface class, by interface class, see implementsIface
    std::unordered_map<const AstClass*, std::unordered_map<const AstClass*, bool>>
        m_implementsIface;
    // Statistic tracking: extends entries looked at by implementsIface and isHandleClass
    VDouble0 m_statIfaceSteps;
    VDouble0 m_statSolvedStamps;  // Statistic tracking: stamps of solved objects made
    // Statistic tracking: declared rand class handles eligible to be merged into the solve of the
    // object holding them as of a class whose merges are keyed but which does not reach itself
    // by its handles' own classes (a static count of declarations, see mergedReachingHandle)
    VDouble0 m_statDerivedMerged;
    // The classes that may be on a cycle of rand handles, see findHandleCycleClasses
    std::unordered_set<const AstClass*> m_handleCycleClassps;
    bool m_handleCycleClassesFound = false;  // m_handleCycleClassps is complete
    VDouble0 m_statInlineFuncs;  // Functions made for 'randomize() with' calls
    // Whether classes extending a class constrain arrays, see classesConstrainArrays
    std::unordered_map<const AstClass*, bool> m_classesConstrainArrays;
    // Classes declaring constraints on arrays, found before the constraints are lowered
    std::unordered_set<const AstClass*> m_arrayConstrainers;
    // Of each randomized class, the variables its solve sets, which its __VBasicRand leaves out
    std::unordered_map<const AstClass*, std::unordered_set<const AstVar*>> m_solvedps;
    // Classes 'randomize() with' calls through a handle of which lowerInlineDelegated lowered
    std::vector<AstClass*> m_inlineSetupClassps;
    std::unordered_set<const AstClass*> m_inlineSetupClassSet;  // As m_inlineSetupClassps
    const RandDispatch& m_dispatch;  // Rand class handles whose objects' constraints dispatch
    const ClonedConstraints& m_cloneObjps;  // Constraints made by cloning
    // Number of modes of each static constraint_mode array, and of each static rand_mode array
    std::unordered_map<const AstVar*, uint32_t> m_staticModeCounts;
    size_t m_statModeInits = 0;  // Tasks sizing per-instance mode arrays, see makeModeInits
    // Per hierarchy root, its tasks sizing its per-instance mode arrays, see makeModeInits
    std::unordered_map<const AstClass*, std::vector<AstTask*>> m_rootModeInitTaskps;
    // Whether a class or a class it extends declares modes of getCreateObjectModesTask.
    std::unordered_map<const AstClass*, bool> m_chainDeclaresObjectModes;
    // Whether a class or a class derived from it, maybe indirectly, declares such modes.
    std::unordered_map<const AstClass*, bool> m_belowDeclaresObjectModes;
    // Classes whose derived classes have their getCreateObjectModesTask, see
    // createObjectModesTasksBelow.
    std::unordered_set<const AstClass*> m_objectModesTasksBelow;
    // Ids of the replaceable constraint names of each class hierarchy, see replaceableNameIds.
    std::unordered_map<const AstClass*, std::unordered_map<std::string, uint32_t>>
        m_replaceableNameIds;
    // Whether a class or a class it extends declares a static constraint with a mode.
    std::unordered_map<const AstClass*, bool> m_chainHasModedStatic;
    std::unordered_map<const AstClass*, AstClass*> m_baseMostClasses;  // See baseMostClassOf.
    // Classes implementing an interface class other than by their first extends entry
    std::map<const AstClass*, std::vector<AstClass*>> m_implementers;
    // Interface classes whose handles read the being-randomized flag of their object
    std::vector<AstClass*> m_randomizingIfaces;
    const std::unique_ptr<V3SolverLowering> m_solverp;  // Constraint solver lowering
    // The functions solving an object of the class with its randomizer's registrations, see
    // addRandSetupGuards: randomize() (__VrandNoCb), those of 'with', and randomize(null)'s check
    std::vector<std::pair<AstClass*, AstNodeFTask*>> m_randEntryps;
    // Per hierarchy root, its flag of an object's registrations made, see addRandSetupGuards
    std::unordered_map<const AstClass*, AstVar*> m_randSetupDoneVarps;
    // Per function, its call of pre_randomize(), see addPrePostCall
    std::unordered_map<const AstNodeFTask*, AstNodeStmt*> m_preRandomizeCallps;
    const ClassDeclModMap& m_classDeclModps;  // Non-class module declaring each class
    const SolvedStructHandles& m_solvedStructHandles;  // See RandomizeMarkVisitor

    // METHODS
    AstVar* createStdRandomGenerator(AstNodeModule* const modp) {
        auto it = m_stdMap.find(modp);
        if (it == m_stdMap.end()) {
            AstVar* const stdgenp
                = new AstVar{modp->fileline(), VVarType::MEMBER, "stdrand",
                             modp->findBasicDType(VBasicDTypeKwd::RANDOM_STDGENERATOR)};
            stdgenp->fileline()->warnOff(V3ErrorCode::IMPURE, true);
            modp->addStmtsp(stdgenp);
            m_stdMap.emplace(modp, stdgenp);
            return stdgenp;
        }
        return it->second;
    }
    AstVar* getCreateRandModeVar(AstClass* const classp) {
        if (classp->user2p()) return VN_AS(classp->user2p(), Var);
        if (AstClass* const basep = classp->baseClassp()) return getCreateRandModeVar(basep);
        AstVar* const randModeVarp = createModeVar(classp, "__Vrandmode");
        classp->user2p(randModeVarp);
        return randModeVarp;
    }
    AstVar* getCreateConstraintModeVar(AstClass* const classp) {
        if (classp->user4p()) return VN_AS(classp->user4p(), Var);
        if (AstClass* const basep = classp->baseClassp()) return getCreateConstraintModeVar(basep);
        AstVar* const constraintModeVarp = createModeVar(classp, "__Vconstraintmode");
        classp->user4p(constraintModeVarp);
        return constraintModeVarp;
    }
    static AstVar* getConstraintModeVar(AstClass* const classp) {
        return RandModeVars::constraintModeVarp(classp);
    }
    AstVar* getStaticConstraintModeVar(const AstConstraint* const constrp) {
        return m_modeVars.staticConstraintModeVarp(constrp);
    }
    AstVar* getCreateStaticRandModeVar(AstClass* const classp) {
        if (AstVar* const staticModeVarp = m_modeVars.staticRandModeVarp(classp)) {
            return staticModeVarp;
        }
        if (AstClass* const basep = classp->baseClassp()) return getCreateStaticRandModeVar(basep);
        AstVar* const staticModeVarp = createStaticModeVar(classp, "__Vstaticrandmode");
        m_modeVars.addStaticRandModeVar(classp, staticModeVarp);
        return staticModeVarp;
    }
    AstVar* getStaticRandModeVar(AstClass* const classp) {
        return m_modeVars.staticRandModeVarp(classp);
    }
    AstVar* getRandModeMaskVar(AstClass* const classp) {
        const auto it = m_randModeMaskVars.find(baseMostClassOf(classp));
        return it != m_randModeMaskVars.end() ? it->second : nullptr;
    }
    // Whether a per-instance rand mode slot belongs to a member that is not rand/randc
    static bool isNonRandModeSlot(const AstVar* varp) {
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        return randMode.usesMode && !varp->rand().isRand() && !varp->lifetime().isStatic();
    }
    // Get or create the per-element rand_mode state of an array, nullptr if it has none
    AstVar* elemModeVarp(AstVar* const arrVarp) { return m_elemModes.modeVarp(arrVarp); }
    AstVar* createModeVar(AstClass* const classp, const char* const name) {
        FileLine* const fl = classp->fileline();
        if (!m_dynarrayDtp) {
            m_dynarrayDtp = new AstDynArrayDType{
                fl, v3Global.rootp()->typeTablep()->findBitDType()->dtypep()};
            m_dynarrayDtp->dtypep(m_dynarrayDtp);
            v3Global.rootp()->typeTablep()->addTypesp(m_dynarrayDtp);
        }
        // MEMBER, not MODULETEMP, so V3Localize does not localize it into new().
        AstVar* const modeVarp = new AstVar{fl, VVarType::MEMBER, name, m_dynarrayDtp};
        modeVarp->user2p(classp);
        classp->addMembersp(modeVarp);
        return modeVarp;
    }
    AstVar* createStaticModeVar(AstClass* const classp, const char* const name) {
        // Create a static variable that will be shared across all instances.
        // By setting lifetime to STATIC_EXPLICIT, V3Class will move this to the class package.
        FileLine* const fl = classp->fileline();
        if (!m_dynarrayDtp) {
            m_dynarrayDtp = new AstDynArrayDType{
                fl, v3Global.rootp()->typeTablep()->findBitDType()->dtypep()};
            m_dynarrayDtp->dtypep(m_dynarrayDtp);
            v3Global.rootp()->typeTablep()->addTypesp(m_dynarrayDtp);
        }
        AstVar* const modeVarp = new AstVar{fl, VVarType::MODULETEMP, name, m_dynarrayDtp};
        modeVarp->lifetime(VLifetime::STATIC_EXPLICIT);
        // Note: user2p is set to classp here. V3Scope will later update varScopep
        // to point to the package scope when the variable is moved by V3Class.
        modeVarp->user2p(classp);
        classp->addMembersp(modeVarp);
        // Register so findStaticRandModeVar sees it through the already
        // scanned member cache
        m_memberMap.insert(classp, modeVarp);
        return modeVarp;
    }
    void createRandomizeClassVars(AstNetlist* const netlistp) {
        // A static rand variable has one mode, shared by the objects of its class and of the
        // classes derived from it (IEEE 1800-2023 18.8), so each has its own index in the static
        // array of the root of its hierarchy, in the order first found, also apart from the
        // variables of the classes beside its class. Its order does not matter: each root's
        // count only sizes the array in the constructor of that root.
        std::map<AstClass*, uint32_t> rootStaticRandModeCount;
        std::unordered_set<const AstVar*> staticRandIndexed;
        // A static constraint's mode is of the class declaring it (IEEE 1800-2023 18.5.10), not
        // of a class deriving from it or a sibling of it, so each such class has its own static
        // array, indexed by its own static constraints, in the order first found
        std::vector<AstClass*> staticModeClassps;
        std::unordered_map<const AstClass*, std::vector<AstConstraint*>> staticConstraints;
        std::unordered_set<const AstConstraint*> staticIndexed;
        // Number of per-instance rand_mode, and constraint_mode, modes of an object of each class
        std::vector<std::pair<AstClass*, uint32_t>> randModeCounts;
        std::vector<std::pair<AstClass*, uint32_t>> constraintModeCounts;
        VInsertionSet<AstConstraint*> staticClones;  // Clones of static constraints
        netlistp->foreach([&](AstClass* const classp) {
            bool hasConstraints = false;
            uint32_t randModeCount = 0;
            uint32_t constraintModeCount = 0;
            // Mode index of each name of a constraint that is not static in classp's hierarchy
            std::unordered_map<std::string, uint32_t> constraintModeIndexes;
            classp->foreachMember([&](AstClass* const ownerClassp, AstNode* memberp) {
                // SystemVerilog only allows single inheritance, so we don't need to worry about
                // index overlap. If the index > 0, it's already been set.
                if (AstConstraint* const constrp = VN_CAST(memberp, Constraint)) {
                    m_constraintClasses.emplace(constrp, ownerClassp);
                    hasConstraints = true;
                    RandomizeMode constraintMode = {.asUQuad = memberp->user1()};
                    if (constrp->isStatic() && m_cloneObjps.count(constrp)) {
                        // Reads the mode of the constraint it is cloned from, see below
                        staticClones.insert(constrp);
                        return;
                    }
                    // A constraint replaces one of the same name in a base class (IEEE 1800-2023
                    // 18.5.2), so it has its mode: constraint_mode() through a handle of the base
                    // class addresses the constraint of the object (18.9). A static constraint
                    // has the mode of its class (18.5.10).
                    const auto it = constrp->isStatic()
                                        ? constraintModeIndexes.end()
                                        : constraintModeIndexes.find(constrp->name());
                    if (it != constraintModeIndexes.end()) {
                        constraintMode.usesMode = true;
                        constraintMode.index = it->second;
                        memberp->user1(constraintMode.asUQuad);
                        return;
                    }
                    if (!constraintMode.usesMode) return;
                    if (constrp->isStatic()) {
                        if (!staticIndexed.insert(constrp).second) return;
                        std::vector<AstConstraint*>& ownps = staticConstraints[ownerClassp];
                        if (ownps.empty()) staticModeClassps.push_back(ownerClassp);
                        constraintMode.index = ownps.size();
                        memberp->user1(constraintMode.asUQuad);
                        ownps.push_back(constrp);
                        return;
                    }
                    if (constraintMode.index == 0) {
                        constraintMode.index = constraintModeCount++;
                        memberp->user1(constraintMode.asUQuad);
                    } else {
                        constraintModeCount = constraintMode.index + 1;
                    }
                    constraintModeIndexes.emplace(constrp->name(),
                                                  static_cast<uint32_t>(constraintMode.index));
                } else if (AstVar* const varp = VN_CAST(memberp, Var)) {
                    RandomizeMode randMode = {.asUQuad = memberp->user1()};
                    if (!randMode.usesMode) return;
                    if (varp->lifetime().isStatic()) {
                        if (!staticRandIndexed.emplace(varp).second) return;
                        AstClass* const rootp = baseMostClassOf(ownerClassp);
                        getCreateStaticRandModeVar(rootp);
                        randMode.index = rootStaticRandModeCount[rootp]++;
                        memberp->user1(randMode.asUQuad);
                        return;
                    }
                    if (randMode.index == 0) {
                        randMode.index = randModeCount++;
                        memberp->user1(randMode.asUQuad);
                    } else {
                        randModeCount = randMode.index + 1;
                    }
                }
            });
            // Also account for rand_mode indices from globalConstrained sub-objects.
            // When constraints from sub-objects are flattened into this class's constraint
            // setup functions, the generated code references this->__Vrandmode.at(index).
            // We must ensure this class's __Vrandmode is initialized to cover those indices.
            {
                std::function<void(AstClass*)> findSubObjRandModes = [&](AstClass* subClassp) {
                    subClassp->foreachMember([&](AstClass*, AstNode* subMemberp) {
                        if (AstVar* const subVarp = VN_CAST(subMemberp, Var)) {
                            const RandomizeMode rm = {.asUQuad = subVarp->user1()};
                            if (!rm.usesMode) return;
                            // Static rand vars index into their own class's static
                            // rand mode array, not into the outer __Vrandmode.
                            if (subVarp->lifetime().isStatic()) return;
                            const uint32_t needed = rm.index + 1;
                            if (needed > randModeCount) randModeCount = needed;
                        }
                    });
                };
                classp->foreachMember([&](AstClass*, AstVar* memberVarp) {
                    if (!memberVarp->globalConstrained()) return;
                    const AstNodeDType* const dtypep = memberVarp->dtypep()->skipRefp();
                    const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
                    if (!classRefp) return;
                    findSubObjRandModes(classRefp->classp());
                });
            }
            // A randomizer also solves the objects of the rand handles of merged classes
            if (!hasConstraints && classp->user1()) {
                hasConstraints = !m_dispatch.mergedPaths(classp).empty();
            }
            if (hasConstraints) m_solverp->prepareClass(classp);
            if (randModeCount > 0) {
                getCreateRandModeVar(classp);
                randModeCounts.emplace_back(classp, randModeCount);
            }
            if (constraintModeCount > 0) {
                getCreateConstraintModeVar(classp);
                constraintModeCounts.emplace_back(classp, constraintModeCount);
            }
        });
        makeModeInits(randModeCounts, "__Vrand_mode_count", "__Vrand_mode_init",
                      [](AstClass* const classp) { return RandModeVars::randModeVarp(classp); });
        makeModeInits(constraintModeCounts, "__Vconstraint_mode_count", "__Vconstraint_mode_init",
                      [](AstClass* const classp) { return getConstraintModeVar(classp); });
        makeRandModeMaskInits(netlistp);
        addDerivedModeInitCalls();
        for (const auto& kv : rootStaticRandModeCount) emitRootStaticModeInit(kv.first, kv.second);
        for (AstClass* const classp : staticModeClassps) {
            const std::vector<AstConstraint*>& constrps = staticConstraints.at(classp);
            AstVar* const modeVarp = createStaticModeVar(classp, "__Vstaticconstraintmode");
            const uint32_t count = constrps.size();
            m_staticModeCounts.emplace(modeVarp, count);
            for (const AstConstraint* const constrp : constrps) {
                m_modeVars.addStaticConstraintMode(constrp, modeVarp);
            }
        }
        // A clone of a static constraint is in force as that constraint is
        for (AstConstraint* const clonep : staticClones) {
            const AstConstraint* const origp = m_cloneObjps.at(clonep).origp;
            if (AstVar* const modeVarp = getStaticConstraintModeVar(origp)) {
                clonep->user1(origp->user1());
                m_modeVars.addStaticConstraintMode(clonep, modeVarp);
            }
        }
    }
    void emitRootStaticModeInit(AstClass* const rootp, const uint32_t count) {
        AstVar* const staticRandModeVarp = m_modeVars.staticRandModeVarp(rootp);
        UASSERT_OBJ(staticRandModeVarp, rootp, "Root must have a static rand-mode var");
        m_staticModeCounts.emplace(staticRandModeVarp, count);
        makeStaticModeInit(staticRandModeVarp, rootp, count);
    }
    // Hierarchies whose rand mode array has slots for non-rand members (named in randomize()
    // arguments) get a mask, so object-wide rand_mode() does not turn those slots on. Such a
    // member is random only in randomize() naming it (IEEE 1800-2023 18.11), so its mode and
    // mask slots are off from the start: the mask is sized all on with the modes, then a virtual
    // task of the object's class, which decides which slots are of such members, clears them.
    void makeRandModeMaskInits(AstNetlist* const netlistp) {
        std::vector<AstClass*> rootps;
        std::unordered_map<const AstClass*, AstTask*> clearTaskps;
        const char* const clearName = "__Vrand_mode_nonrand_clear";
        const auto newClearTaskp = [&](AstClass* const classp) {
            AstTask* const taskp = new AstTask{classp->fileline(), clearName};
            taskp->classMethod(true);
            taskp->isVirtual(true);
            classp->addMembersp(taskp);
            m_memberMap.insert(classp, taskp);
            clearTaskps.emplace(classp, taskp);
            return taskp;
        };
        netlistp->foreach([&](AstClass* const classp) {
            AstClass* const rootp = baseMostClassOf(classp);
            classp->foreachMember([&](AstClass*, AstVar* varp) {
                if (!isNonRandModeSlot(varp)) return;
                if (!m_randModeMaskVars.count(rootp)) {
                    UASSERT_OBJ(RandModeVars::randModeVarp(rootp), rootp,
                                "Non-rand mode slot without a rand mode array");
                    m_randModeMaskVars.emplace(rootp, createModeVar(rootp, "__Vrandmodemask"));
                    rootps.push_back(rootp);
                }
                const auto it = clearTaskps.find(classp);
                AstTask* const taskp
                    = it != clearTaskps.end() ? it->second : newClearTaskp(classp);
                FileLine* const fl = varp->fileline();
                const RandomizeMode randMode = {.asUQuad = varp->user1()};
                for (AstVar* const modeVarp :
                     {RandModeVars::randModeVarp(rootp), m_randModeMaskVars.at(rootp)}) {
                    AstDynArraySel* const selp = new AstDynArraySel{
                        fl, new AstVarRef{fl, rootp, modeVarp, VAccess::WRITE},
                        new AstConst{fl, randMode.index}};
                    selp->dtypeSetUInt32();
                    taskp->addStmtsp(new AstAssign{fl, selp, new AstConst{fl, 0}});
                }
            });
        });
        for (AstClass* const rootp : rootps) {
            if (!clearTaskps.count(rootp)) newClearTaskp(rootp);
            AstFunc* const countFuncp
                = VN_AS(m_memberMap.findMember(rootp, "__Vrand_mode_count"), Func);
            AstTask* const modeInitTaskp
                = VN_AS(m_memberMap.findMember(rootp, "__Vrand_mode_init"), Task);
            UASSERT_OBJ(countFuncp && modeInitTaskp, rootp, "Rand mode array without its init");
            AstTask* const initTaskp = newModeInitTaskp(rootp, m_randModeMaskVars.at(rootp),
                                                        "__Vrand_mode_mask_init", countFuncp);
            // The modes are sized first, then the slots of the non-rand members cleared
            AstIf* const ifp = VN_AS(initTaskp->stmtsp(), If);
            FileLine* const fl = initTaskp->fileline();
            ifp->thensp()->addHereThisAsNext((new AstTaskRef{fl, modeInitTaskp})->makeStmt());
            ifp->addThensp((new AstTaskRef{fl, clearTaskps.at(rootp)})->makeStmt());
            addRootModeInitCall(rootp, initTaskp);
        }
    }
    // Virtual function of classp returning count, its number of modes of a kind
    AstFunc* newModeCountFuncp(AstClass* const classp, const char* const name,
                               const uint32_t count) {
        FileLine* const fl = classp->fileline();
        AstFunc* const funcp = new AstFunc{fl, name, classp->findUInt32DType()};
        funcp->classMethod(true);
        funcp->isVirtual(true);
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                       new AstConst{fl, count}});
        classp->addMembersp(funcp);
        m_memberMap.insert(classp, funcp);
        return funcp;
    }
    // Task of rootp sizing its per-instance mode array modeVarp, all on, while it is empty
    AstTask* newModeInitTaskp(AstClass* const rootp, AstVar* const modeVarp,
                              const char* const name, AstFunc* const countFuncp) {
        FileLine* const fl = modeVarp->fileline();
        AstTask* const taskp = new AstTask{fl, name};
        taskp->classMethod(true);
        rootp->addMembersp(taskp);
        m_memberMap.insert(rootp, taskp);
        AstCMethodHard* const sizep = new AstCMethodHard{
            fl, new AstVarRef{fl, rootp, modeVarp, VAccess::READ}, VCMethod::DYN_SIZE, nullptr};
        sizep->dtypeSetUInt32();
        AstCMethodHard* const resizep
            = new AstCMethodHard{fl, new AstVarRef{fl, rootp, modeVarp, VAccess::WRITE},
                                 VCMethod::DYN_RESIZE, new AstFuncRef{fl, countFuncp}};
        resizep->dtypeSetVoid();
        AstNodeStmt* const thensp = resizep->makeStmt();
        thensp->addNext(makeModeSetLoop(fl, new AstVarRef{fl, rootp, modeVarp, VAccess::WRITE},
                                        new AstConst{fl, 1}, true));
        taskp->addStmtsp(new AstIf{fl, new AstEq{fl, sizep, new AstConst{fl, 0}}, thensp});
        return taskp;
    }
    // Run initTaskp first in new() of rootp, as its first initializer (V3Task puts a class's
    // initializers first in new() when it has no super.new()), see addDerivedModeInitCalls
    void addRootModeInitCall(AstClass* const rootp, AstTask* const initTaskp) {
        FileLine* const fl = initTaskp->fileline();
        // Made before any other initializer this pass makes
        AstInitialAutomatic* const initp
            = new AstInitialAutomatic{fl, (new AstTaskRef{fl, initTaskp})->makeStmt()};
        if (AstNode* const firstp = rootp->membersp()) {
            firstp->addHereThisAsNext(initp);
        } else {
            rootp->addMembersp(initp);
        }
        m_rootModeInitTaskps[rootp].push_back(initTaskp);
    }
    // Run the tasks of each root first in new() of each class extending it, before super.new()
    void addDerivedModeInitCalls() {
        for (AstClass* const classp : m_derivedClassps) {
            const auto it = m_rootModeInitTaskps.find(baseMostClassOf(classp));
            if (it == m_rootModeInitTaskps.end()) continue;
            AstNodeFTask* newp = nullptr;
            for (AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                AstNodeFTask* const ftaskp = VN_CAST(itemp, NodeFTask);
                if (ftaskp && ftaskp->isConstructor()) {
                    newp = ftaskp;
                    break;
                }
            }
            UASSERT_OBJ(newp, classp, "Class without new()");
            for (AstTask* const initTaskp : it->second) {
                AstNodeStmt* const callp
                    = (new AstTaskRef{initTaskp->fileline(), initTaskp})->makeStmt();
                if (AstNode* const firstp = newp->stmtsp()) {
                    firstp->addHereThisAsNext(callp);
                } else {
                    newp->addStmtsp(callp);
                }
            }
        }
    }
    // Size the per-instance mode arrays of an object, all on (IEEE 1800-2023 18.8), once, for
    // the object's class, before any of its code can set or read a mode or call randomize(),
    // as an argument of super.new() or a property initializer can (8.7); the size is the
    // object's class's number of modes, by a virtual function of each class.
    void makeModeInits(const std::vector<std::pair<AstClass*, uint32_t>>& counts,
                       const char* const countName, const char* const initName,
                       const std::function<AstVar*(AstClass*)>& modeVarOf) {
        std::vector<AstClass*> rootps;
        std::unordered_set<const AstClass*> rootSet;
        std::unordered_map<const AstClass*, AstFunc*> countFuncps;
        for (const auto& pair : counts) {
            countFuncps.emplace(pair.first, newModeCountFuncp(pair.first, countName, pair.second));
            AstClass* const rootp = baseMostClassOf(pair.first);
            if (rootSet.insert(rootp).second) rootps.push_back(rootp);
        }
        for (AstClass* const rootp : rootps) {
            if (!countFuncps.count(rootp)) {
                countFuncps.emplace(rootp, newModeCountFuncp(rootp, countName, 0));
            }
            AstVar* const modeVarp = modeVarOf(rootp);
            UASSERT_OBJ(modeVarp && modeVarp->user2p() == rootp, rootp,
                        "Mode array not in the root class");
            AstTask* const initTaskp
                = newModeInitTaskp(rootp, modeVarp, initName, countFuncps.at(rootp));
            ++m_statModeInits;
            addRootModeInitCall(rootp, initTaskp);
        }
    }
    void makeStaticModeInit(AstVar* modeVarp, AstClass* classp, uint32_t modeCount) {
        // In new() of the root class, before its statements, so that a randomize() there, or in
        // the constructor of a derived class, reads the modes as on
        AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(classp, "new"), NodeFTask);
        UASSERT_OBJ(newp, classp, "No new() in class");
        AstIf* const initp = newStaticModeInitp(modeVarp, modeCount, true);
        if (AstNode* const firstp = newp->stmtsp()) {
            firstp->addHereThisAsNext(initp);
        } else {
            newp->addStmtsp(initp);
        }
    }
    // Whether constrp is a static constraint whose mode constraint_mode() switches, not a clone of
    // a constraint of a member object
    bool isModedStaticConstraint(const AstConstraint* const constrp) const {
        const RandomizeMode rmode = {.asUQuad = constrp->user1()};
        return constrp->isStatic() && rmode.usesMode && !m_cloneObjps.count(constrp);
    }
    static AstClass* baseClassOf(const AstClass* const cp) { return cp->baseClassp(); }
    // The class at the root of the hierarchy of classp.
    AstClass* baseMostClassOf(AstClass* const classp) {
        const auto it = m_baseMostClasses.find(classp);
        if (it != m_baseMostClasses.end()) return it->second;
        AstClass* const basep = baseClassOf(classp);
        AstClass* const rootp = basep ? baseMostClassOf(basep) : classp;
        m_baseMostClasses.emplace(classp, rootp);
        return rootp;
    }
    // Whether cp or a class it extends declares a static constraint with a mode.
    bool chainHasModedStatic(const AstClass* const cp) {
        if (!cp) return false;
        const auto it = m_chainHasModedStatic.find(cp);
        if (it != m_chainHasModedStatic.end()) return it->second;
        bool has = false;
        for (AstNode* memberp = cp->membersp(); memberp && !has; memberp = memberp->nextp()) {
            const AstConstraint* const constrp = VN_CAST(memberp, Constraint);
            has = constrp && isModedStaticConstraint(constrp);
        }
        has = has || chainHasModedStatic(baseClassOf(cp));
        m_chainHasModedStatic.emplace(cp, has);
        return has;
    }
    // Ids of the names of the constraints of the classes of the hierarchy of rootp that more than
    // one of them declares, one as a static constraint with a mode: those that a constraint of a
    // derived class can replace, see getCreateStaticModesTask. In the order first found.
    const std::unordered_map<std::string, uint32_t>& replaceableNameIds(AstClass* const rootp) {
        const auto it = m_replaceableNameIds.find(rootp);
        if (it != m_replaceableNameIds.end()) return it->second;
        // Number of classes declaring each name, and whether one as a static one with a mode
        std::unordered_map<std::string, std::pair<uint32_t, bool>> declarations;
        std::vector<std::string> names;
        std::vector<AstClass*> stack{rootp};
        while (!stack.empty()) {
            AstClass* const cp = stack.back();
            stack.pop_back();
            for (AstNode* memberp = cp->membersp(); memberp; memberp = memberp->nextp()) {
                const AstConstraint* const constrp = VN_CAST(memberp, Constraint);
                if (!constrp || m_cloneObjps.count(constrp)) continue;
                std::pair<uint32_t, bool>& declp = declarations[constrp->name()];
                if (!declp.first++) names.push_back(constrp->name());
                if (isModedStaticConstraint(constrp)) declp.second = true;
            }
            const std::vector<AstClass*>& derivedps = m_derivedClasses[cp];
            stack.insert(stack.end(), derivedps.rbegin(), derivedps.rend());
        }
        std::unordered_map<std::string, uint32_t>& ids = m_replaceableNameIds[rootp];
        for (const std::string& name : names) {
            const std::pair<uint32_t, bool>& decl = declarations.at(name);
            if (decl.first > 1 && decl.second) ids.emplace(name, ids.size());
        }
        return ids;
    }
    static AstVar* newTaskArgp(FileLine* const fl, const std::string& name,
                               AstNodeDType* const dtypep, const VDirection direction) {
        AstVar* const varp = new AstVar{fl, VVarType::MEMBER, name, dtypep};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        varp->funcLocal(true);
        varp->direction(direction);
        return varp;
    }
    // The virtual task setting the modes of the static constraints of an object of classp to its
    // argument 'on', those that the object holds: of classp and of the classes it extends, but not
    // those that a constraint of the same name of a class derived from theirs replaces (IEEE
    // 1800-2023 18.5.2, 18.9). Made with that of each class derived from classp, which an object
    // of classp can be. Each sets the modes of its class and calls that of its base class, so its
    // size is that of its class. If a constraint of the hierarchy can replace another, the
    // argument 'seen' has a bit for each such name, set by the classes it is called from that
    // declare that name, so a replaced constraint is not set.
    AstTask* getCreateStaticModesTask(AstClass* const classp) {
        if (AstTask* const taskp
            = VN_CAST(m_memberMap.findMember(classp, STATIC_MODES_TASK_NAME), Task)) {
            return taskp;
        }
        const std::unordered_map<std::string, uint32_t>& ids
            = replaceableNameIds(baseMostClassOf(classp));
        const int width = ids.size();
        FileLine* const fl = classp->fileline();
        AstTask* const taskp = new AstTask{fl, STATIC_MODES_TASK_NAME};
        AstVar* const onVarp = newTaskArgp(fl, "on", classp->findBitDType(), VDirection::INPUT);
        taskp->addDeclsp(onVarp);
        AstVar* seenVarp = nullptr;
        if (width) {
            seenVarp
                = newTaskArgp(fl, "seen", classp->findBitDType(width, width, VSigning::UNSIGNED),
                              VDirection::REF);
            taskp->addDeclsp(seenVarp);
        }
        taskp->classMethod(true);
        taskp->isVirtual(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        bool inited = false;  // Whether the static array of classp is initialized
        AstNodeStmt* seenSetsp = nullptr;  // Setting the bits of the names classp declares
        for (AstNode* memberp = classp->membersp(); memberp; memberp = memberp->nextp()) {
            const AstConstraint* const constrp = VN_CAST(memberp, Constraint);
            if (!constrp || m_cloneObjps.count(constrp)) continue;
            const auto idIt = ids.find(constrp->name());
            const int id = idIt == ids.end() ? -1 : static_cast<int>(idIt->second);
            if (id >= 0) {
                seenSetsp = AstNode::addNext(
                    seenSetsp,
                    new AstAssign{
                        fl, new AstSel{fl, new AstVarRef{fl, seenVarp, VAccess::WRITE}, id, 1},
                        new AstConst{fl, AstConst::BitTrue{}}});
            }
            if (!isModedStaticConstraint(constrp)) continue;
            const RandomizeMode rmode = {.asUQuad = constrp->user1()};
            AstVar* const modeVarp = getStaticConstraintModeVar(constrp);
            if (!inited) {
                inited = true;
                taskp->addStmtsp(
                    newStaticModeInitp(modeVarp, m_staticModeCounts.at(modeVarp), true));
            }
            AstDynArraySel* const setp = new AstDynArraySel{
                fl,
                new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp, VAccess::WRITE},
                new AstConst{fl, rmode.index}};
            setp->dtypeSetUInt32();
            AstNodeStmt* stmtp = new AstAssign{fl, setp, new AstVarRef{fl, onVarp, VAccess::READ}};
            if (id >= 0) {
                // Unless a class derived from classp replaces it
                stmtp = new AstIf{
                    fl,
                    new AstNot{fl,
                               new AstSel{fl, new AstVarRef{fl, seenVarp, VAccess::READ}, id, 1}},
                    stmtp};
            }
            taskp->addStmtsp(stmtp);
        }
        AstClass* const basep = baseClassOf(classp);
        if (chainHasModedStatic(basep)) {
            if (seenSetsp) taskp->addStmtsp(seenSetsp);
            AstArg* const argsp = new AstArg{fl, "", new AstVarRef{fl, onVarp, VAccess::READ}};
            if (seenVarp) {
                argsp->addNext(
                    new AstArg{fl, "", new AstVarRef{fl, seenVarp, VAccess::READWRITE}});
            }
            AstTaskRef* const superp = new AstTaskRef{fl, getCreateStaticModesTask(basep), argsp};
            superp->classOrPackagep(basep);
            superp->superReference(true);
            taskp->addStmtsp(superp->makeStmt());
        } else if (seenSetsp) {
            VL_DO_DANGLING(seenSetsp->deleteTree(), seenSetsp);
        }
        for (AstClass* const derivedp : m_derivedClasses[classp]) {
            getCreateStaticModesTask(derivedp);
        }
        return taskp;
    }
    // Whether memberp is a static rand variable whose mode rand_mode() switches
    static bool isModedStaticRand(const AstNode* const memberp) {
        const AstVar* const varp = VN_CAST(memberp, Var);
        if (!varp || !varp->lifetime().isStatic()) return false;
        const RandomizeMode rmode = {.asUQuad = varp->user1()};
        return rmode.usesMode;
    }
    // Whether cp declares modes that rand_mode() of an object of cp sets apart from its
    // per-instance array: of a static rand variable, or of the elements of an array
    bool declaresObjectModes(AstClass* const cp) {
        for (AstNode* memberp = cp->membersp(); memberp; memberp = memberp->nextp()) {
            if (isModedStaticRand(memberp)) return true;
            AstVar* const varp = VN_CAST(memberp, Var);
            if (varp && m_elemModes.hasModes(varp)) return true;
        }
        return false;
    }
    // Whether cp or a class it extends does.
    bool chainDeclaresObjectModes(AstClass* const cp) {
        if (!cp) return false;
        const auto it = m_chainDeclaresObjectModes.find(cp);
        if (it != m_chainDeclaresObjectModes.end()) return it->second;
        const bool has = declaresObjectModes(cp) || chainDeclaresObjectModes(baseClassOf(cp));
        m_chainDeclaresObjectModes.emplace(cp, has);
        return has;
    }
    // Whether cp or a class derived from it, maybe indirectly, does.
    bool belowDeclaresObjectModes(AstClass* const cp) {
        const auto it = m_belowDeclaresObjectModes.find(cp);
        if (it != m_belowDeclaresObjectModes.end()) return it->second;
        bool has = declaresObjectModes(cp);
        const auto dit = m_derivedClasses.find(cp);
        if (dit != m_derivedClasses.end()) {
            for (AstClass* const derivedp : dit->second) {
                if (belowDeclaresObjectModes(derivedp)) has = true;
            }
        }
        m_belowDeclaresObjectModes.emplace(cp, has);
        return has;
    }
    // The virtual task setting the modes that an object of classp holds apart from its
    // per-instance rand_mode array to its argument 'on' (IEEE 1800-2023 18.8): those of the
    // static rand variables, and, dropping their own, of the elements of the arrays, of classp
    // and of the classes it extends. Each sets those its class declares and calls that of its
    // base class.
    AstTask* getCreateObjectModesTask(AstClass* const classp) {
        if (AstTask* const taskp
            = VN_CAST(m_memberMap.findMember(classp, OBJECT_MODES_TASK_NAME), Task)) {
            return taskp;
        }
        FileLine* const fl = classp->fileline();
        AstTask* const taskp = new AstTask{fl, OBJECT_MODES_TASK_NAME};
        AstVar* const onVarp = newTaskArgp(fl, "on", classp->findBitDType(), VDirection::INPUT);
        taskp->addDeclsp(onVarp);
        taskp->classMethod(true);
        taskp->isVirtual(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        AstVar* const modeVarp = getStaticRandModeVar(baseMostClassOf(classp));
        bool inited = false;  // Whether the static array is initialized
        for (AstNode* memberp = classp->membersp(); memberp; memberp = memberp->nextp()) {
            AstVar* const varp = VN_CAST(memberp, Var);
            if (varp && m_elemModes.hasModes(varp)) {
                taskp->addStmtsp(newElemModeClearp(fl, nullptr, varp));
            }
            if (!isModedStaticRand(memberp)) continue;
            if (!inited) {
                inited = true;
                taskp->addStmtsp(
                    newStaticModeInitp(modeVarp, m_staticModeCounts.at(modeVarp), true));
            }
            const RandomizeMode rmode = {.asUQuad = memberp->user1()};
            AstDynArraySel* const setp = new AstDynArraySel{
                fl,
                new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp, VAccess::WRITE},
                new AstConst{fl, rmode.index}};
            setp->dtypeSetUInt32();
            taskp->addStmtsp(new AstAssign{fl, setp, new AstVarRef{fl, onVarp, VAccess::READ}});
        }
        AstClass* const basep = baseClassOf(classp);
        if (chainDeclaresObjectModes(basep)) {
            AstTaskRef* const superp
                = new AstTaskRef{fl, getCreateObjectModesTask(basep),
                                 new AstArg{fl, "", new AstVarRef{fl, onVarp, VAccess::READ}}};
            superp->classOrPackagep(basep);
            superp->superReference(true);
            taskp->addStmtsp(superp->makeStmt());
        }
        return taskp;
    }
    // Make the task of each class derived from classp, maybe indirectly, that declares such
    // modes, as an object of classp can be of that class
    void createObjectModesTasksBelow(AstClass* const classp) {
        if (!m_objectModesTasksBelow.emplace(classp).second) return;
        const auto it = m_derivedClasses.find(classp);
        if (it == m_derivedClasses.end()) return;
        for (AstClass* const derivedp : it->second) {
            if (declaresObjectModes(derivedp)) getCreateObjectModesTask(derivedp);
            createObjectModesTasksBelow(derivedp);
        }
    }
    static void prependStmt(AstNodeFTask* const ftaskp, AstNodeStmt* const stmtp) {
        if (AstNode* const firstp = ftaskp->stmtsp()) {
            firstp->addHereThisAsNext(stmtp);
        } else {
            ftaskp->addStmtsp(stmtp);
        }
    }
    // The registrations of an object's variables with its randomizer are in tasks (see
    // RandSetupTasks), which a virtual task of each class with one runs after those of the
    // classes it extends, once per object, from the first of its randomize() calls, after
    // its pre_randomize(), or of the methods another object calls to read its registrations, so
    // also from a randomize() before the end of new(), as from new() itself, from a method it
    // calls or from an initializer of a property (IEEE 1800-2023 18.6 makes randomize() available
    // to any object, and 8.20 dispatches it to the object's class during new()). An object
    // randomized before the end of new() of a class registers the variables the class declares
    // again there, so with what new() put in its arrays, as randomize() registers an array with
    // the elements it has then: a registration of a variable a solve already knows replaces it.
    void addRandSetupGuards() {
        if (m_solverp->randSetups().all().empty()) return;
        FileLine* const fl = v3Global.rootp()->fileline();
        // The class whose task is the nearest of classp's, or nullptr
        std::unordered_map<const AstClass*, AstClass*> nearestOwnerps;
        const std::function<AstClass*(AstClass*)> nearestOwnerp
            = [&](AstClass* const cp) -> AstClass* {
            if (!cp) return nullptr;
            const auto it = nearestOwnerps.find(cp);
            if (it != nearestOwnerps.end()) return it->second;
            AstClass* const ownerp
                = m_solverp->randSetupTaskp(cp) ? cp : nearestOwnerp(baseClassOf(cp));
            nearestOwnerps.emplace(cp, ownerp);
            return ownerp;
        };
        // Each class with a task, and each root, has a virtual task running the tasks of the class
        // and of the classes it extends, from the root down
        std::unordered_map<const AstClass*, AstTask*> chainTaskps;
        const auto getCreateChainTaskp = [&](AstClass* const classp) {
            AstTask*& taskpr = chainTaskps[classp];
            if (!taskpr) {
                taskpr = new AstTask{classp->fileline(), "__Vrand_setup_chain"};
                taskpr->classMethod(true);
                taskpr->isVirtual(true);
                classp->addMembersp(taskpr);
                m_memberMap.insert(classp, taskpr);
            }
            return taskpr;
        };
        for (const auto& pair : m_solverp->randSetups().all()) {
            AstTask* const chainp = getCreateChainTaskp(pair.first);
            if (AstClass* const basep = nearestOwnerp(baseClassOf(pair.first))) {
                AstTaskRef* const superp = new AstTaskRef{fl, getCreateChainTaskp(basep)};
                superp->classOrPackagep(basep);
                superp->superReference(true);
                chainp->addStmtsp(superp->makeStmt());
            }
            chainp->addStmtsp((new AstTaskRef{fl, pair.second})->makeStmt());
        }
        // Each hierarchy's root holds whether the object ran its tasks, and the task running them
        // once, through its chain task, so from the class of the object
        std::unordered_map<const AstClass*, AstTask*> onceTaskps;
        std::vector<AstClass*> rootps;
        for (const auto& pair : m_solverp->randSetups().all()) {
            AstClass* const rootp = baseMostClassOf(pair.first);
            if (onceTaskps.emplace(rootp, nullptr).second) rootps.push_back(rootp);
        }
        size_t statements = 0;
        for (const auto& pair : m_solverp->randSetups().all()) {
            for (AstNode* stmtp = pair.second->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                ++statements;
            }
        }
        for (AstClass* const rootp : rootps) {
            AstTask* const setupp = getCreateChainTaskp(rootp);
            // Whether the object ran its tasks registering its variables with its randomizer
            AstVar* const doneVarp = new AstVar{rootp->fileline(), VVarType::MEMBER,
                                                "__Vrand_setup_done", rootp->findBitDType()};
            rootp->addMembersp(doneVarp);
            AstTask* const oncep = new AstTask{rootp->fileline(), "__Vrand_setup_once"};
            oncep->classMethod(true);
            rootp->addMembersp(oncep);
            m_memberMap.insert(rootp, oncep);
            AstNodeStmt* const thensp
                = new AstAssign{fl, new AstVarRef{fl, rootp, doneVarp, VAccess::WRITE},
                                new AstConst{fl, AstConst::BitTrue{}}};
            thensp->addNext((new AstTaskRef{fl, setupp})->makeStmt());
            oncep->addStmtsp(new AstIf{
                fl, new AstLogNot{fl, new AstVarRef{fl, rootp, doneVarp, VAccess::READ}}, thensp});
            onceTaskps[rootp] = oncep;
            m_randSetupDoneVarps.emplace(rootp, doneVarp);
        }
        size_t guards = 0;
        const auto guard = [&](AstClass* const classp, AstNodeFTask* const ftaskp) {
            const auto it = onceTaskps.find(baseMostClassOf(classp));
            if (it == onceTaskps.end()) return;
            AstNodeStmt* const callp = (new AstTaskRef{fl, it->second})->makeStmt();
            const auto preIt = m_preRandomizeCallps.find(ftaskp);
            if (preIt != m_preRandomizeCallps.end()) {
                preIt->second->addNextHere(callp);
            } else {
                prependStmt(ftaskp, callp);
            }
            ++guards;
        };
        for (const auto& pair : m_randEntryps) guard(pair.first, pair.second);
        for (const auto& pair : m_solverp->registrationReaders()) guard(pair.first, pair.second);
        // At the end of new() of each class with a task, its own again, if the object ran them
        size_t again = 0;
        for (const auto& pair : m_solverp->randSetups().all()) {
            AstClass* const rootp = baseMostClassOf(pair.first);
            AstNodeFTask* const newp
                = VN_CAST(m_memberMap.findMember(pair.first, "new"), NodeFTask);
            if (!newp) continue;
            newp->addStmtsp(new AstIf{
                fl, new AstVarRef{fl, rootp, m_randSetupDoneVarps.at(rootp), VAccess::READ},
                (new AstTaskRef{fl, pair.second})->makeStmt()});
            ++again;
        }
        // A copy registers its variables instead only if the original ran its tasks, which copying
        // the object copied the result of; else it runs them itself, for its own variables
        for (const auto& pair : m_solverp->updateRandVarsFuncs()) {
            AstClass* const rootp = baseMostClassOf(pair.first);
            const auto it = m_randSetupDoneVarps.find(rootp);
            AstFunc* const funcp = pair.second;
            if (it == m_randSetupDoneVarps.end() || !funcp->stmtsp()) continue;
            AstNode* const bodyp = funcp->stmtsp()->unlinkFrBackWithNext();
            UASSERT_OBJ(!bodyp->exists([](const AstVar*) { return true; }), funcp,
                        "Declaration in __VupdateRandVars");
            funcp->addStmtsp(new AstIf{fl, new AstVarRef{fl, rootp, it->second, VAccess::READ},
                                       VN_AS(bodyp, NodeStmt)});
        }
        V3Stats::addStat("Randomize, Variable registration tasks",
                         m_solverp->randSetups().all().size());
        V3Stats::addStat("Randomize, Variable registration statements", statements);
        V3Stats::addStat("Randomize, Variable registration guards", guards);
        V3Stats::addStat("Randomize, Variable registrations again by new()", again);
    }
    // Size the static rand_mode array of classp with all modes on, if a randomize() of an object
    // of classp, funcp, runs before the constructor of its root class did, as from an
    // initializer of a property: one check of its size per call (IEEE 1800-2023 18.8)
    void addStaticModeInit(AstFunc* const funcp, AstClass* const classp) {
        if (!chainDeclaresObjectModes(classp)) return;
        AstVar* const modeVarp = getStaticRandModeVar(baseMostClassOf(classp));
        if (!modeVarp) return;
        AstIf* const initp = newStaticModeInitp(modeVarp, m_staticModeCounts.at(modeVarp), true);
        if (AstNode* const firstp = funcp->stmtsp()) {
            firstp->addHereThisAsNext(initp);
        } else {
            funcp->addStmtsp(initp);
        }
    }
    // Size the static mode array modeVarp with all modes on while unsized, as
    // addStaticModeInit does, before a call saves and sets its modes; nullptr if per-instance
    AstNode* newStaticModeSizingp(AstVar* const modeVarp) {
        if (!modeVarp->lifetime().isStatic()) return nullptr;
        return newStaticModeInitp(modeVarp, m_staticModeCounts.at(modeVarp), m_ftaskp != nullptr);
    }
    // Call setting the modes an object fromp, or this if nullptr, of classp holds apart from its
    // per-instance array to onp, see getCreateObjectModesTask
    AstNodeStmt* newObjectModesSetp(FileLine* const fl, AstClass* const classp,
                                    AstNodeExpr* const fromp, AstNodeExpr* const onp) {
        AstTask* const taskp = getCreateObjectModesTask(classp);
        createObjectModesTasksBelow(classp);
        AstNodeExpr* objp;
        if (fromp) {
            objp = fromp->cloneTree(false);
        } else {
            AstClassRefDType* const refDTypep = new AstClassRefDType{fl, classp, nullptr};
            v3Global.rootp()->typeTablep()->addTypesp(refDTypep);
            objp = new AstThisRef{fl, refDTypep};
        }
        AstMethodCall* const callp = new AstMethodCall{fl, objp, taskp->name(),
                                                       new AstArg{fl, "", onp->cloneTree(false)}};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    AstIf* newStaticModeInitp(AstVar* modeVarp, uint32_t modeCount, bool inTask) {
        // A static mode array is shared by the objects of its class, so it is initialized
        // where first needed. Generate: if (size() == 0) { resize(N); set all to 1; }
        AstNodeModule* const modeVarModp = VN_AS(modeVarp->user2p(), NodeModule);
        FileLine* const fl = modeVarp->fileline();

        // Build the condition: size() == 0
        AstCMethodHard* const sizep
            = new AstCMethodHard{fl, new AstVarRef{fl, modeVarModp, modeVarp, VAccess::READ},
                                 VCMethod::DYN_SIZE, nullptr};
        sizep->dtypeSetUInt32();
        AstEq* const condp = new AstEq{fl, sizep, new AstConst{fl, 0}};

        // Build the then-block: resize and set all to 1
        AstCMethodHard* const dynarrayNewp
            = new AstCMethodHard{fl, new AstVarRef{fl, modeVarModp, modeVarp, VAccess::WRITE},
                                 VCMethod::DYN_RESIZE, new AstConst{fl, modeCount}};
        dynarrayNewp->dtypeSetVoid();
        AstNodeStmt* const thenStmtsp = dynarrayNewp->makeStmt();
        thenStmtsp->addNext(
            makeModeSetLoop(fl, new AstVarRef{fl, modeVarModp, modeVarp, VAccess::WRITE},
                            new AstConst{fl, 1}, inTask));

        // Build the if statement
        return new AstIf{fl, condp, thenStmtsp};
    }
    AstBegin* makeModeSetLoop(FileLine* const fl, AstNodeExpr* const lhsp, AstNodeExpr* const rhsp,
                              bool inTask, AstNodeExpr* const startp = nullptr,
                              AstNodeExpr* const maskp = nullptr) {
        AstVar* const iterVarp = new AstVar{fl, VVarType::BLOCKTEMP, "i", lhsp->findUInt32DType()};
        iterVarp->funcLocal(inTask);
        iterVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        AstCMethodHard* const sizep = new AstCMethodHard{fl, lhsp, VCMethod::DYN_SIZE, nullptr};
        sizep->dtypeSetUInt32();
        AstDynArraySel* const setp = new AstDynArraySel{
            fl, lhsp->cloneTree(false), new AstVarRef{fl, iterVarp, VAccess::READ}};
        setp->dtypeSetUInt32();
        AstNodeStmt* const stmtsp = new AstAssign{fl, new AstVarRef{fl, iterVarp, VAccess::WRITE},
                                                  startp ? startp : new AstConst{fl, 0}};

        AstLoop* const loopp = new AstLoop{fl};
        stmtsp->addNext(loopp);
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp, new AstLt{fl, new AstVarRef{fl, iterVarp, VAccess::READ}, sizep}});
        if (maskp) {
            // Turn on only the slots the mask has on; turn off any. The mode is pure here.
            AstDynArraySel* const maskSelp
                = new AstDynArraySel{fl, maskp, new AstVarRef{fl, iterVarp, VAccess::READ}};
            maskSelp->dtypeSetUInt32();
            AstNodeExpr* const offp = rhsp->cloneTreePure(false);
            AstNodeExpr* const condp = new AstLogOr{
                fl, new AstNeq{fl, maskSelp, new AstConst{fl, 0}},
                new AstEq{fl, offp, new AstConst{fl, AstConst::WidthedValue{}, offp->width(), 0}}};
            loopp->addStmtsp(new AstIf{fl, condp, new AstAssign{fl, setp, rhsp}});
        } else {
            loopp->addStmtsp(new AstAssign{fl, setp, rhsp});
        }
        loopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, iterVarp, VAccess::WRITE},
            new AstAdd{fl, new AstConst{fl, 1}, new AstVarRef{fl, iterVarp, VAccess::READ}}});
        AstBegin* const beginp = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), stmtsp, true};
        beginp->addDeclsp(iterVarp);
        return beginp;
    }
    void addTempVarsp(AstVar* varsp) {
        for (AstVar* const varp : VNList<AstVar>{varsp}) {
            if (m_ftaskp) {
                varp->funcLocal(true);
            } else {
                varp->varType(VVarType::MODULETEMP);
                varp->lifetime(VLifetime::STATIC_EXPLICIT);
            }
        }
        if (!m_ftaskp) {
            m_modp->addStmtsp(varsp);
        } else {
            m_ftaskp->prependDeclsp(varsp);
        }
    }
    // The variable exprp writes, as of the member of a struct it selects
    static AstVar* writtenVarp(AstNodeExpr* const exprp) {
        AstVar* varp = nullptr;
        exprp->exists([&](const AstVarRef* varrefp) {
            if (varrefp->access().isWriteOrRW()) varp = varrefp->varp();
            return varp != nullptr;
        });
        return varp;
    }
    AstNodeStmt* wrapIfRandMode(AstClass* classp, AstVar* const varp, AstNodeStmt* stmtp) {
        const RandomizeMode rmode = {.asUQuad = varp->user1()};
        AstVar* const modeVarp = varp->lifetime().isStatic() ? getStaticRandModeVar(classp)
                                                             : RandModeVars::randModeVarp(classp);
        return RandModeVars::wrapIfMode(rmode, modeVarp, stmtp);
    }
    AstVarRef* enumValueTabRefp(AstEnumDType* nodep) {
        // Return a reference to a constant table of the values of the given enum. The reference
        // is cached, so the table is built only once.
        if (nodep->user2p()) return VN_AS(nodep->user2p(), VarRef)->cloneTree(false);
        UINFO(9, "Construct enum value table " << nodep);
        AstNodeArrayDType* const vardtypep = new AstUnpackArrayDType{
            nodep->fileline(), nodep->dtypep(),
            new AstRange{nodep->fileline(), static_cast<int>(nodep->itemCount()) - 1, 0}};
        v3Global.rootp()->typeTablep()->addTypesp(vardtypep);
        AstConsArray* const consp = new AstConsArray{nodep->fileline(), vardtypep};
        UASSERT_OBJ(nodep->itemsp(), nodep, "Enum without items");
        uint64_t index = 0;
        for (AstEnumItem* const itemp : nodep->itemspList()) {
            AstConst* const vconstp = VN_AS(itemp->valuep(), Const);
            UASSERT_OBJ(vconstp, nodep, "Enum item without constified value");
            consp->valuep(index++, vconstp->cloneTree(false));
        }
        // Share identical tables via the constant pool
        AstVarRef* const refp = V3ConstPool::find(consp);
        VL_DO_DANGLING(consp->deleteTree(), consp);  // V3ConstPool::find clones it
        pushDeletep(refp);  // Deleted with the visitor - always cloned
        nodep->user2p(refp);
        return refp->cloneTree(false);
    }

    // The randc state of a variable of items values; of each element of an array if array, by
    // element keys of C++ type keyType, or by position if keyType is empty
    AstCDType* findVlRandCDType(FileLine* const fl, uint64_t items, bool array = false,
                                const std::string& keyType = "") {
        // For 8 items we need to have a 9 item LFSR so items is max count
        // width(items) = log2(items) + 1
        const std::string type = AstCDType::typeToHold(V3Number::log2bQuad(items) + 1);
        const std::string name = (array ? "VlRandCArray<" : "VlRandC<") + type + ", "
                                 + cvtToStr(items) + "ULL"
                                 + (keyType.empty() ? "" : ", " + keyType) + ">";
        // Create or reuse (to avoid duplicates) randomization object dtype
        const auto pair = m_randcDtypes.emplace(name, nullptr);
        if (pair.second) {
            AstCDType* const newp = new AstCDType{fl, name};
            v3Global.rootp()->typeTablep()->addTypesp(newp);
            pair.first->second = newp;
        }
        return pair.first->second;
    }

    // Whether memberp, of an unpacked struct, is randc and cycles: as for a randc variable, the
    // implemented cycles have at most 32 bits (see newRandcVarsp); a wider one is rand
    static bool isCyclingMember(AstMemberDType* const memberp) {
        if (!memberp->rand().isRandC()) return false;
        AstNodeDType* const dtypep = RandomizeUtil::arrayElementDTypep(memberp->subDTypep());
        return VN_IS(dtypep->skipRefToEnump(true), EnumDType)
               || dtypep->skipRefp()->width() <= VL_IDATASIZE;
    }
    // The number of values of a randc variable or element of type dtypep, an enum or integral
    static uint64_t randcValues(AstNodeDType* const dtypep) {
        if (const AstEnumDType* const enumDtp = VN_CAST(dtypep->skipRefToEnump(true), EnumDType)) {
            return static_cast<uint64_t>(enumDtp->itemCount());
        }
        return 1ULL << dtypep->skipRefp()->width();
    }
    // Statements randomizing exprp, randc member memberp of an unpacked struct, or each element
    // of it if an array, by a cycle for each instance of the member (IEEE 1800-2023 18.4): of
    // the variable randomized, m_structRandcRootp, whose instances are numbered in the order they
    // are randomized, by a counter starting at 0 in each randomization of the variable. With
    // stdrandp, of a std::randomize() call, m_structRandcRootp its result, whose cycles are
    // static: the arguments may be automatic, and IEEE 1800-2023 18.12 has no other state.
    AstNodeStmt* newStructRandcStmtsp(FileLine* const fl, AstNodeExpr* const exprp,
                                      AstMemberDType* const memberp, AstVar* const outputVarp,
                                      AstVar* const stdrandp = nullptr) {
        // Only class handles are randomized in this pass (see newRandStmtsp)
        if (m_handlesOnly) return nullptr;
        AstNodeDType* const elemDtp = RandomizeUtil::arrayElementDTypep(memberp->subDTypep());
        const auto pair
            = m_structRandcVars.emplace(std::make_pair(m_structRandcRootp, memberp), nullptr);
        if (pair.second) {
            AstVar* const cyclesp = new AstVar{
                fl, stdrandp ? VVarType::MODULETEMP : VVarType::MEMBER,
                m_uniqueNames.get(m_structRandcRootp->name() + "__Vrandc_" + memberp->name()),
                findVlRandCDType(fl, randcValues(elemDtp), true)};
            cyclesp->isInternal(true);
            if (AstClass* const classp = VN_CAST(m_modp, Class)) {
                if (stdrandp) {
                    // V3Class moves it to the class package
                    cyclesp->lifetime(VLifetime::STATIC_EXPLICIT);
                    cyclesp->user2p(classp);
                }
                classp->addMembersp(cyclesp);
            } else {
                m_modp->addStmtsp(cyclesp);
            }
            pair.first->second = cyclesp;
        }
        AstVar* const cyclesp = pair.first->second;
        AstVar* posp = nullptr;
        for (const auto& itr : *m_structRandcPosps) {
            if (itr.first == cyclesp) posp = itr.second;
        }
        if (!posp) {
            posp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VrandcPos"),
                              elemDtp->findBasicDType(VBasicDTypeKwd::UINT64)};
            posp->funcLocal(true);
            posp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            m_structRandcPosps->emplace_back(cyclesp, posp);
        }
        const auto newDrawp = [&](AstNodeExpr* const elemp) {
            AstNodeStmt* const stmtsp
                = stdrandp
                      ? newStdRandcStmtsp(fl, elemp, elemDtp, cyclesp, posp, stdrandp, outputVarp)
                      : newRandStmtsp(fl, elemp, cyclesp, outputVarp, 0, nullptr, true,
                                      new AstVarRef{fl, posp, VAccess::READ});
            stmtsp->addNext(new AstAssign{fl, new AstVarRef{fl, posp, VAccess::WRITE},
                                          new AstAdd{fl, new AstVarRef{fl, posp, VAccess::READ},
                                                     new AstConst{fl, AstConst::Unsized64{}, 1}}});
            return stmtsp;
        };
        AstNodeDType* const dtypep = memberp->subDTypep()->skipRefp();
        if (!dtypep->isNonPackedArray()) return newDrawp(exprp);
        return createArrayForeachLoop(fl, dtypep, exprp, newDrawp);
    }
    // The generator keeping the solver randc cycles of std::randomize() call nodep, static as
    // the cycles of its basic randomization (see newStructRandcStmtsp)
    AstVar* newStdRandcHistoryp(FileLine* const fl, const AstNodeFTaskRef* const nodep) {
        AstVar* const varp
            = new AstVar{fl, VVarType::MODULETEMP, m_uniqueNames.get("__Vrandc_history_std"),
                         nodep->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        varp->isInternal(true);
        if (AstClass* const classp = VN_CAST(m_modp, Class)) {
            // V3Class moves it to the class package
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            varp->user2p(classp);
            classp->addMembersp(varp);
        } else {
            m_modp->addStmtsp(varp);
        }
        return varp;
    }
    // Statement continuing the randc cycles of generator fromGenp in generator toGenp
    static AstNodeStmt* newRandcHistoryFromp(FileLine* const fl, AstVar* const toGenp,
                                             AstVar* const fromGenp) {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl,
            new AstVarRef{fl, VN_CAST(toGenp->user2p(), NodeModule), toGenp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_RANDC_HISTORY_FROM,
            new AstVarRef{fl, VN_CAST(fromGenp->user2p(), NodeModule), fromGenp, VAccess::READ}};
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Statement setting exprp, of type dtypep, from its cycle at the position in posp in cyclesp,
    // by the std::randomize() generator stdrandp; an enum gets the value at that index
    AstNodeStmt* newStdRandcStmtsp(FileLine* const fl, AstNodeExpr* const exprp,
                                   AstNodeDType* const dtypep, AstVar* const cyclesp,
                                   AstVar* const posp, AstVar* const stdrandp,
                                   AstVar* const fvarp) {
        AstEnumDType* const enumDtp = VN_CAST(dtypep->skipRefToEnump(true), EnumDType);
        AstVar* idxVarp = nullptr;
        if (enumDtp) {
            idxVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VenumIdx"),
                                 exprp->findUInt32DType()};
            idxVarp->funcLocal(true);
            idxVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        }
        AstCMethodHard* const callp
            = new AstCMethodHard{fl, new AstVarRef{fl, stdrandp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_BASIC_STD_RANDC,
                                 enumDtp ? new AstVarRef{fl, idxVarp, VAccess::READWRITE} : exprp};
        callp->addPinsp(new AstVarRef{fl, VN_CAST(cyclesp->user2p(), NodeModule), cyclesp,
                                      VAccess::READWRITE});
        callp->addPinsp(new AstVarRef{fl, posp, VAccess::READ});
        callp->dtypeSetBit();
        AstNodeStmt* const stmtsp
            = new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                            new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, callp}};
        if (!enumDtp) return stmtsp;
        stmtsp->addNext(new AstAssign{fl, exprp,
                                      new AstArraySel{fl, enumValueTabRefp(enumDtp),
                                                      new AstVarRef{fl, idxVarp, VAccess::READ}}});
        AstBegin* const beginp = new AstBegin{fl, "", stmtsp, false};
        beginp->addDeclsp(idxVarp);
        return beginp;
    }
    AstVar* newRandcVarsp(AstVar* const varp, AstClass* const classp, AstClass* const varClassp) {
        // Might be called multiple times on same var, if var is referenced in class extends,
        // If so, each is randomized separately, so the select lands in the extending class

        // If a randc, make a VlRandC object, or a VlRandCArray for an array, to hold the state
        if (!varp->isRandC()) return nullptr;
        // The cycle of a static randc variable is static too, one in the class declaring it,
        // whichever object randomizes it (IEEE 1800-2023 18.4.2)
        const bool isStatic = varp->lifetime().isStatic();
        if (isStatic && m_staticRandcVars.count(varp)) return m_staticRandcVars.at(varp);

        // Each element of a randc array is randc (IEEE 1800-2023 18.4)
        AstNodeDType* const arrayDtp = varp->dtypep()->skipRefp();
        AstNodeDType* elemDtp = varp->dtypep();
        while (elemDtp->skipRefp()->isNonPackedArray()) elemDtp = elemDtp->skipRefp()->subDTypep();
        uint64_t items = 0;
        if (VN_IS(elemDtp->skipRefToEnump(true), EnumDType)) {
            items = randcValues(elemDtp);
        } else if (AstBasicDType* const basicp = elemDtp->skipRefp()->basicp()) {
            if (basicp->width() > 32) {
                // Real/chandle/string/event are rejected by type upstream already;
                // an over-width integral type isn't, so still needs its own message.
                if (!V3Error::errorCount()) {
                    varp->v3error("Maximum implemented width for randc is 32 bits, "
                                  << varp->prettyNameQ() << " is " << basicp->width() << " bits");
                }
                varp->rand(VRandAttr::RAND);
                return nullptr;
            }
            items = randcValues(elemDtp);
        } else if (AstStructDType* const dtp = VN_CAST(elemDtp->skipRefp(), StructDType)) {
            UASSERT_OBJ(!dtp->packed(), dtp, "skipRef should have hidden packed before got here");
            dtp->v3error("Unpacked structs shall not be declared as randc"
                         " (IEEE 1800-2023 18.4)");
            return nullptr;
        } else {
            // Only remaining possibility: an object handle, virtual interface,
            // or unpacked union declared randc -- checkRandTypeEligibility()
            // already rejected each of those with its own error, earlier in
            // this same pass, before newRandcVarsp() ever runs on this var.
            UASSERT_OBJ(V3Error::errorCount(), varp, "Unexpected randc variable dtype");
            return nullptr;
        }
        // The elements of an associative array of values cycle by their keys, of other arrays by
        // their positions
        std::string keyType;
        if (const AstAssocArrayDType* const assocDtp = VN_CAST(arrayDtp, AssocArrayDType)) {
            if (!assocDtp->subDTypep()->skipRefp()->isNonPackedArray()) {
                keyType = assocDtp->keyDTypep()->cType("", false, false);
            }
        } else if (const AstWildcardArrayDType* const wildDtp
                   = VN_CAST(arrayDtp, WildcardArrayDType)) {
            if (!wildDtp->subDTypep()->skipRefp()->isNonPackedArray()) keyType = "std::string";
        }
        AstCDType* const newdtp
            = findVlRandCDType(varp->fileline(), items, arrayDtp->isNonPackedArray(), keyType);
        AstVar* const newp
            = new AstVar{varp->fileline(), isStatic ? VVarType::MODULETEMP : VVarType::MEMBER,
                         varp->name() + "__Vrandc", newdtp};
        newp->isInternal(true);
        if (isStatic) {
            // V3Class moves it to the class package
            newp->lifetime(VLifetime::STATIC_EXPLICIT);
            newp->user2p(varClassp);
            m_staticRandcVars.emplace(varp, newp);
        }
        (isStatic ? varClassp : classp)->addMembersp(newp);
        // A failed randomize() leaves the cycle too, so no value is skipped (IEEE 1800-2023
        // 18.4.2, 18.6.3)
        m_solverp->addSavedState(newp);
        UINFO(9, "created " << varp);
        return newp;
    }
    // Return statements giving the std::randomize() argument exprp, an enum or a packed array
    // of enums, random values of its enums, drawn from the generator stdrandp as an index into
    // the values
    AstNodeStmt* newStdEnumStmtsp(FileLine* const fl, AstVar* const stdrandp, AstVar* const fvarp,
                                  AstNodeExpr* const exprp) {
        AstNodeDType* const dtypep = exprp->dtypep()->skipRefToEnump(true);
        AstVar* const idxVarp = new AstVar{
            fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VenumIdx"), exprp->findUInt32DType()};
        idxVarp->funcLocal(true);
        idxVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        AstNodeStmt* stmtsp;
        if (AstEnumDType* const enumDtp = VN_CAST(dtypep, EnumDType)) {
            AstCMethodHard* const callp
                = new AstCMethodHard{fl, new AstVarRef{fl, stdrandp, VAccess::READWRITE},
                                     VCMethod::RANDOMIZER_BASIC_STD_RANDOMIZATION,
                                     new AstVarRef{fl, idxVarp, VAccess::READWRITE}};
            callp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 32});
            callp->dtypeSetBit();
            stmtsp = new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                   new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, callp}};
            AstNodeExpr* const moddivp
                = new AstModDiv{fl, new AstVarRef{fl, idxVarp, VAccess::READ},
                                new AstConst{fl, static_cast<uint32_t>(enumDtp->itemCount())}};
            stmtsp->addNext(
                new AstAssign{fl, exprp, new AstArraySel{fl, enumValueTabRefp(enumDtp), moddivp}});
        } else {
            // A packed array of enums, each element in turn
            const AstPackArrayDType* const arrayDtp = VN_AS(dtypep, PackArrayDType);
            AstNodeDType* const elemDtp = arrayDtp->subDTypep();
            AstSel* const elemp
                = new AstSel{fl, exprp,
                             new AstMul{fl, new AstVarRef{fl, idxVarp, VAccess::READ},
                                        new AstConst{fl, static_cast<uint32_t>(elemDtp->width())}},
                             elemDtp->width()};
            elemp->dtypep(elemDtp);
            AstLoop* const loopp = new AstLoop{fl};
            loopp->addStmtsp(new AstLoopTest{
                fl, loopp,
                new AstLt{fl, new AstVarRef{fl, idxVarp, VAccess::READ},
                          new AstConst{fl, static_cast<uint32_t>(arrayDtp->elementsConst())}}});
            loopp->addStmtsp(newStdEnumStmtsp(fl, stdrandp, fvarp, elemp));
            loopp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, idxVarp, VAccess::WRITE},
                new AstAdd{fl, new AstConst{fl, 1}, new AstVarRef{fl, idxVarp, VAccess::READ}}});
            stmtsp = new AstAssign{fl, new AstVarRef{fl, idxVarp, VAccess::WRITE},
                                   new AstConst{fl, 0}};
            stmtsp->addNext(loopp);
        }
        AstBegin* const beginp = new AstBegin{fl, "", stmtsp, false};
        beginp->addDeclsp(idxVarp);
        return beginp;
    }
    // Return statements randomizing an std::randomize() argument without constraints
    AstNodeStmt* newBasicStdRandStmtsp(FileLine* const fl, AstVar* const stdrandp,
                                       AstVar* const fvarp, AstNodeExpr* const exprp) {
        AstNodeDType* const dtypep = exprp->dtypep()->skipRefp();
        const AstStructDType* const structp
            = VN_CAST(RandomizeUtil::arrayElementDTypep(dtypep), StructDType);
        if (structp && !structp->packed()) {
            // The runtime randomizes integral values and arrays of them, so recurse into
            // arrays of unpacked structs and into the members
            if (dtypep->isNonPackedArray()) {
                return createArrayForeachLoop(fl, dtypep, exprp, [&](AstNodeExpr* elemp) {
                    return newBasicStdRandStmtsp(fl, stdrandp, fvarp, elemp->cloneTree(false));
                });
            }
            // As for class members (newRandStmtsp), IEEE 1800-2023 18.4: an unpacked struct
            // member is only randomized if its own declaration carries rand/randc. Members
            // the 'with' constraints refer to are randomized by the solver.
            AstNodeStmt* stmtsp = nullptr;
            for (AstMemberDType* const memberp : structp->memberspList()) {
                if (!memberp->rand().isRandomizable()) continue;
                AstStructSel* const selp = new AstStructSel{fl, exprp->cloneTree(false), memberp};
                selp->dtypep(memberp->subDTypep());
                stmtsp = AstNode::addNextNull(
                    stmtsp, isCyclingMember(memberp) && m_structRandcPosps
                                ? newStructRandcStmtsp(fl, selp, memberp, fvarp, stdrandp)
                                : newBasicStdRandStmtsp(fl, stdrandp, fvarp, selp));
            }
            VL_DO_DANGLING(exprp->deleteTree(), exprp);
            return stmtsp;
        }
        // A rand class handle, of an unpacked struct, has its object randomized by its own
        // randomize(), as on the class path (IEEE 1800-2023 18.4); each element of an array of
        // them too
        if (AstClassRefDType* const classRefDtp
            = VN_CAST(RandomizeUtil::arrayElementDTypep(dtypep), ClassRefDType)) {
            if (dtypep->isNonPackedArray()) {
                return createArrayForeachLoop(fl, dtypep, exprp, [&](AstNodeExpr* elemp) {
                    return newBasicStdRandStmtsp(fl, stdrandp, fvarp, elemp->cloneTree(false));
                });
            }
            AstFunc* const funcp
                = V3Randomize::newRandomizeFunc(m_memberMap, classRefDtp->classp());
            AstMethodCall* const callp = new AstMethodCall{fl, exprp, funcp->name()};
            callp->taskp(funcp);
            callp->dtypeFrom(funcp);
            // An object of several handles is randomized once in the call, as on the class path
            // (IEEE 1800-2023 18.6.2): the call is an outermost call, see m_stdHandleCalls
            m_stdHandleCalls = true;
            return new AstIf{
                fl, new AstNeq{fl, exprp->cloneTree(false), new AstConst{fl, AstConst::Null{}}},
                AstNode::addNext(
                    newMemberCallp(fl),
                    new AstAssign{
                        fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                        new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, callp}})};
        }
        // An enum gets one of its values, as on the class path (IEEE 1800-2023 18.12, 6.19),
        // so each element of an array of enums too
        if (packedHasEnum(RandomizeUtil::arrayElementDTypep(exprp->dtypep()))) {
            if (!dtypep->isNonPackedArray()) return newStdEnumStmtsp(fl, stdrandp, fvarp, exprp);
            return createArrayForeachLoop(fl, dtypep, exprp, [&](AstNodeExpr* elemp) {
                return newStdEnumStmtsp(fl, stdrandp, fvarp, elemp->cloneTree(false));
            });
        }
        AstCMethodHard* const callp
            = new AstCMethodHard{fl, new AstVarRef{fl, stdrandp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_BASIC_STD_RANDOMIZATION, exprp};
        // The runtime masks each element to this width; queue, dynamic and associative array
        // types have no width of their own
        const uint64_t width = RandomizeUtil::arrayElementDTypep(dtypep)->width();
        callp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, width});
        callp->dtypeSetBit();
        return new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                             new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, callp}};
    }
    // Return a foreach loop over an array, with newElementStmtsp(element) as the body, counting
    // the elements in positionVarp if given
    AstNodeStmt*
    createArrayForeachLoop(FileLine* const fl, AstNodeDType* const dtypep, AstNodeExpr* exprp,
                           const std::function<AstNodeStmt*(AstNodeExpr*)>& newElementStmtsp,
                           AstVar* const elemModeVarp = nullptr,
                           AstVar* const positionVarp = nullptr) {
        AstNodeDType* tempDTypep = dtypep;
        AstVar* randLoopIndxp = nullptr;
        auto createLoopIndex = [&](AstNodeDType* tempDTypep) {
            if (VN_IS(tempDTypep, AssocArrayDType)) {
                return new AstVar{fl, VVarType::VAR, m_randArrayUniqueNames.get(""),
                                  VN_AS(tempDTypep, AssocArrayDType)->keyDTypep()};
            }
            if (VN_IS(tempDTypep, WildcardArrayDType)) {
                return new AstVar{fl, VVarType::VAR, m_randArrayUniqueNames.get(""),
                                  dtypep->findStringDType()};
            }
            return new AstVar{fl, VVarType::VAR, m_randArrayUniqueNames.get(""),
                              dtypep->findBasicDType(VBasicDTypeKwd::UINT32)};
        };
        AstNodeExpr* tempElementp = nullptr;
        AstNodeExpr* firstIndexp = nullptr;  // Element offset in the outermost dimension
        while (tempDTypep->isNonPackedArray()) {
            AstVar* const newRandLoopIndxp = createLoopIndex(tempDTypep);
            randLoopIndxp = AstNode::addNext(randLoopIndxp, newRandLoopIndxp);
            AstNodeExpr* const tempExprp = tempElementp ? tempElementp : exprp;
            AstVarRef* const tempRefp = new AstVarRef{fl, newRandLoopIndxp, VAccess::READ};
            if (VN_IS(tempDTypep, DynArrayDType)) {
                tempElementp = new AstDynArraySel{fl, tempExprp, tempRefp};
            } else if (VN_IS(tempDTypep, UnpackArrayDType)) {
                AstNodeArrayDType* const aryDTypep = VN_CAST(tempDTypep, NodeArrayDType);
                // Adjust the bitp to ensure it covers all possible indices
                tempElementp = new AstArraySel{
                    fl, tempExprp,
                    new AstSel{
                        fl,
                        new AstSub{fl, tempRefp,
                                   new AstConst{fl, static_cast<uint32_t>(aryDTypep->lo())}},
                        new AstConst{fl, 0}, V3Number::log2b(aryDTypep->elementsConst() - 1) + 1}};
            } else if (VN_IS(tempDTypep, AssocArrayDType)) {
                tempElementp = new AstAssocSel{fl, tempExprp, tempRefp};
            } else if (VN_IS(tempDTypep, WildcardArrayDType)) {
                tempElementp = new AstWildcardSel{fl, tempExprp, tempRefp};
            } else if (VN_IS(tempDTypep, QueueDType)) {
                tempElementp = new AstQueueSel{fl, tempExprp, tempRefp};
            }
            if (!firstIndexp) {
                firstIndexp = VN_IS(tempElementp, ArraySel) ? VN_AS(tempElementp, ArraySel)->bitp()
                                                            : tempRefp;
            }
            tempDTypep = tempDTypep->virtRefDTypep();
        }

        // Iterating only reads the array, the elements are written through tempElementp
        AstNodeExpr* const arrayp = exprp->cloneTree(false);
        arrayp->foreach([](AstVarRef* refp) { refp->access(VAccess::READ); });
        AstForeachHeader* const headerp = new AstForeachHeader{fl, arrayp, randLoopIndxp};
        AstNodeStmt* randStmtsp = newElementStmtsp(tempElementp);
        if (!randStmtsp) {
            if (!tempElementp->backp()) VL_DO_DANGLING(pushDeletep(tempElementp), tempElementp);
            VL_DO_DANGLING(pushDeletep(headerp), headerp);
            return nullptr;
        }
        if (elemModeVarp) {
            randStmtsp = new AstIf{
                fl,
                new AstLogNot{
                    fl, RandomizeUtil::newElemModeOffp(
                            RandomizeUtil::newMemberRefp(fl, nullptr, elemModeVarp), firstIndexp)},
                randStmtsp};
        }
        if (positionVarp) {
            AstAdd* const nextp = new AstAdd{fl, new AstVarRef{fl, positionVarp, VAccess::READ},
                                             new AstConst{fl, AstConst::Unsized64{}, 1}};
            nextp->dtypeFrom(positionVarp);
            randStmtsp = AstNode::addNext(
                randStmtsp,
                new AstAssign{fl, new AstVarRef{fl, positionVarp, VAccess::WRITE}, nextp});
        }
        // TODO: we should just not clone in 'newRandStmtsp' if not necessary
        if (!tempElementp->backp()) VL_DO_DANGLING(pushDeletep(tempElementp), tempElementp);
        return new AstForeach{fl, headerp, randStmtsp};
    }
    // Randomize the elements of randc array exprp, each by its own cycle in randcVarp: by its
    // key in an associative array of values (see newRandcVarsp), else by its position
    AstNodeStmt* newRandcArrayStmtsp(FileLine* const fl, AstNodeDType* const dtypep,
                                     AstNodeExpr* const exprp, AstVar* const randcVarp,
                                     AstVar* const outputVarp, AstVar* const elemModeVarp) {
        const bool byKey = (VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, WildcardArrayDType))
                           && !dtypep->subDTypep()->skipRefp()->isNonPackedArray();
        AstVar* positionVarp = nullptr;
        if (!byKey) {
            positionVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vpos"),
                                      dtypep->findBasicDType(VBasicDTypeKwd::UINT64)};
            positionVarp->funcLocal(true);
            positionVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        }
        AstNodeStmt* const loopp = createArrayForeachLoop(
            fl, dtypep, exprp,
            [&](AstNodeExpr* elemp) {
                AstNodeExpr* keyp;
                if (positionVarp) {
                    keyp = new AstVarRef{fl, positionVarp, VAccess::READ};
                } else if (AstAssocSel* const selp = VN_CAST(elemp, AssocSel)) {
                    keyp = selp->bitp()->cloneTree(false);
                } else {
                    keyp = VN_AS(elemp, WildcardSel)->bitp()->cloneTree(false);
                }
                return newRandStmtsp(fl, elemp, randcVarp, outputVarp, 0, nullptr, true, keyp);
            },
            elemModeVarp, positionVarp);
        if (!positionVarp) return loopp;
        AstBegin* const beginp
            = new AstBegin{fl, "",
                           new AstAssign{fl, new AstVarRef{fl, positionVarp, VAccess::WRITE},
                                         new AstConst{fl, AstConst::Unsized64{}, 0}},
                           false};
        beginp->addDeclsp(positionVarp);
        beginp->addStmtsp(loopp);
        return beginp;
    }
    // Randomize member memberVarp through refp, element by element if its elements have a
    // rand_mode each
    AstNodeStmt* newMemberRandStmtsp(FileLine* fl, AstVar* memberVarp, AstVarRef* refp,
                                     AstVar* randcVarp, AstVar* const outputVarp) {
        AstVar* const modeVarp = elemModeVarp(memberVarp);
        VL_RESTORER(m_structRandcRootp);
        VL_RESTORER(m_structRandcPosps);
        std::vector<std::pair<AstVar*, AstVar*>> structRandcPosps;
        m_structRandcRootp = memberVarp;
        // A static variable is shared by the objects of its class, whose cycles are not kept
        m_structRandcPosps = memberVarp->lifetime().isStatic() ? nullptr : &structRandcPosps;
        AstNodeStmt* stmtp;
        if (modeVarp && randcVarp) {
            stmtp = newRandcArrayStmtsp(fl, memberVarp->dtypep()->skipRefp(), refp, randcVarp,
                                        outputVarp, modeVarp);
        } else if (modeVarp) {
            stmtp = createArrayForeachLoop(
                fl, memberVarp->dtypep()->skipRefp(), refp,
                [&](AstNodeExpr* elemp) { return newRandStmtsp(fl, elemp, nullptr, outputVarp); },
                modeVarp);
        } else {
            stmtp = newRandStmtsp(fl, refp, randcVarp, outputVarp);
        }
        if (!refp->backp()) VL_DO_DANGLING(refp->deleteTree(), refp);
        // The counters newStructRandcStmtsp added through m_structRandcPosps
        if (!m_structRandcPosps || m_structRandcPosps->empty()) return stmtp;
        // The counters of the instances of randc struct members start at 0 in each call
        AstBegin* const beginp = new AstBegin{fl, "", nullptr, false};
        for (const auto& itr : *m_structRandcPosps) {
            beginp->addDeclsp(itr.second);
            beginp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, itr.second, VAccess::WRITE},
                                            new AstConst{fl, AstConst::Unsized64{}, 0}});
        }
        beginp->addStmtsp(stmtp);
        return beginp;
    }
    // randcKeyp: the key of the cycle in randcVarp of an element of a randc array, consumed
    AstNodeStmt* newRandStmtsp(FileLine* fl, AstNodeExpr* exprp, AstVar* randcVarp,
                               AstVar* const outputVarp, int lsb = 0,
                               AstNodeDType* fieldDtp = nullptr, bool enumValues = true,
                               AstNodeExpr* randcKeyp = nullptr) {
        // With fieldDtp, randomize only the packed field of that type at bit lsb of exprp.
        // An enum gets one of its values, unless in a packed struct or union (enumValues false,
        // IEEE 1800-2023 18.4)
        if (!fieldDtp) fieldDtp = exprp->dtypep();
        AstNodeDType* const memberDtp = fieldDtp->skipRefp();
        const AstPackArrayDType* const packArrayDtp = VN_CAST(memberDtp, PackArrayDType);
        if (const auto* const structDtp = VN_CAST(memberDtp, StructDType)) {
            if (structDtp->packed() && m_handlesOnly) return nullptr;
            VL_RESTORER(m_inRandStruct);
            m_inRandStruct = !structDtp->packed();
            AstNodeStmt* stmtsp = nullptr;
            for (AstMemberDType* const smemberp : structDtp->memberspList()) {
                AstNodeStmt* randp = nullptr;
                if (structDtp->packed()) {
                    randp = newRandStmtsp(fl, stmtsp ? exprp->cloneTree(false) : exprp, nullptr,
                                          outputVarp, lsb + smemberp->lsb(), smemberp->subDTypep(),
                                          false);
                } else if (smemberp->rand().isRandomizable()) {
                    // IEEE 1800-2023 18.4: an unpacked struct member is only
                    // randomized if its own declaration carries rand/randc.
                    AstStructSel* structSelp
                        = new AstStructSel{fl, exprp->cloneTree(false), smemberp};
                    randp = isCyclingMember(smemberp) && m_structRandcPosps
                                ? newStructRandcStmtsp(fl, structSelp, smemberp, outputVarp)
                                : newRandStmtsp(fl, structSelp, nullptr, outputVarp);
                    // A nested struct's members select their own copies
                    if (!structSelp->backp()) VL_DO_DANGLING(pushDeletep(structSelp), structSelp);
                }
                stmtsp = AstNode::addNextNull(stmtsp, randp);
            }
            return stmtsp;
        } else if (const auto* const unionDtp = VN_CAST(memberDtp, UnionDType)) {
            // Illegal for rand/randc, rejected by type upstream for every such
            // case; nothing valid to build a randomize statement for here.
            if (!unionDtp->packed()) return nullptr;
            return newRandStmtsp(fl, exprp, nullptr, outputVarp, lsb,
                                 unionDtp->membersp()->subDTypep(), false);
        } else if (const AstClassRefDType* const classRefDtp = VN_CAST(memberDtp, ClassRefDType)) {
            if (m_elemPart == ElemPart::PRE || m_elemPart == ElemPart::POST) {
                AstTask* const phasep = getCreatePhaseTask(
                    classRefDtp->classp(), m_elemPart == ElemPart::PRE ? PRE_RANDOMIZE_TASK_NAME
                                                                       : POST_RANDOMIZE_TASK_NAME);
                AstMethodCall* const callp = new AstMethodCall{fl, exprp, phasep->name()};
                callp->taskp(phasep);
                callp->dtypeSetVoid();
                AstNodeExpr* condp
                    = new AstNeq{fl, exprp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
                if (m_postParticipants) {
                    AstVar* const stampVarp = getCreateStampVar(classRefDtp->classp(), "rand");
                    condp = new AstLogAnd{
                        fl, condp,
                        new AstEq{fl, new AstMemberRef{fl, exprp->cloneTree(false), stampVarp},
                                  newCallStampp(fl)}};
                }
                AstNodeStmt* stmtsp = callp->makeStmt();
                if (takesMemberCall(phasep)) stmtsp = AstNode::addNext(newMemberCallp(fl), stmtsp);
                return new AstIf{fl, condp, stmtsp};
            }
            // The object of a class handle in a rand unpacked struct solved with the object
            // holding the struct has its other members randomized, as a rand member object, its
            // phases called by the holder's (see newStructHandlePhasesp)
            const bool solved = isSolvedStructHandle(exprp);
            AstFunc* const memberFuncp
                = m_nullPhase != NullPhase::NONE
                      ? getCreateRandomizeNullFunc(classRefDtp->classp(), m_nullPhase)
                  : solved ? V3Randomize::newRandomizeFunc(m_memberMap, classRefDtp->classp(),
                                                           BASIC_RANDOMIZE_FUNC_NAME)
                  : m_elemPart == ElemPart::NOCB
                      ? V3Randomize::newRandomizeFunc(m_memberMap, classRefDtp->classp(),
                                                      NOCB_RANDOMIZE_FUNC_NAME)
                      : V3Randomize::newRandomizeFunc(m_memberMap, classRefDtp->classp());
            AstMethodCall* const callp = new AstMethodCall{fl, exprp, memberFuncp->name()};
            callp->taskp(memberFuncp);
            callp->dtypeFrom(memberFuncp);
            AstAssign* const assignp = new AstAssign{
                fl, new AstVarRef{fl, outputVarp, VAccess::WRITE},
                new AstAnd{fl, new AstVarRef{fl, outputVarp, VAccess::READ}, callp}};
            AstNodeExpr* condp
                = new AstNeq{fl, exprp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
            if (solved && isRandTarget(classRefDtp->classp())) {
                condp = new AstLogAnd{fl, condp,
                                      newSolvedOnceCondp(fl, classRefDtp->classp(), [&]() {
                                          return exprp->cloneTree(false);
                                      })};
            }
            // Guard the selected object during ordinary randomize and each null phase.
            if (AstVar* const flagVarp = getRandomizingVarIfCycle(classRefDtp->classp())) {
                condp = new AstLogAnd{
                    fl, condp,
                    new AstNot{fl, new AstMemberRef{fl, exprp->cloneTree(false), flagVarp}}};
            }
            AstNodeStmt* thenp = assignp;
            if (!solved && takesMemberCall(memberFuncp)) {
                AstNodeStmt* const markp = newMemberCallp(fl);
                // The phases of an element of an array of handles reach it, unlike those of the
                // object of a handle in a struct
                if (m_nullPhase == NullPhase::NONE && m_elemPart != ElemPart::NOCB
                    && !m_inRandStruct && isRandTarget(classRefDtp->classp())) {
                    m_solverp->noteWalkCall(classRefDtp->classp(), markp);
                }
                thenp = AstNode::addNext(markp, thenp);
            }
            AstIf* const ifp = new AstIf{fl, condp, thenp};
            // The object of a handle in a rand struct is randomized only while the struct's
            // rand_mode() is on, as its other members are (IEEE 1800-2023 18.8)
            if (!m_inRandStruct) return ifp;
            return wrapIfRandMode(VN_AS(m_modp, Class), writtenVarp(exprp), ifp);
        } else if (memberDtp->isNonPackedArray()) {
            if (randcVarp) {
                return newRandcArrayStmtsp(fl, memberDtp, exprp, randcVarp, outputVarp, nullptr);
            }
            return createArrayForeachLoop(fl, memberDtp, exprp, [&](AstNodeExpr* elemp) {
                return newRandStmtsp(fl, elemp, nullptr, outputVarp);
            });
        } else if (m_handlesOnly) {
            return nullptr;
        } else if (packArrayDtp && enumValues && packedHasEnum(packArrayDtp)) {
            // A loop over the elements, so each enum gets one of its values
            AstNodeDType* const elemDtp = packArrayDtp->subDTypep();
            AstVar* const idxVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VpackIdx"),
                             exprp->findUInt32DType()};
            idxVarp->funcLocal(true);
            idxVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            AstSel* const elemp = new AstSel{
                fl, exprp,
                new AstAdd{fl, new AstConst{fl, static_cast<uint32_t>(lsb)},
                           new AstMul{fl, new AstVarRef{fl, idxVarp, VAccess::READ},
                                      new AstConst{fl, static_cast<uint32_t>(elemDtp->width())}}},
                elemDtp->width()};
            elemp->dtypep(elemDtp);
            AstLoop* const loopp = new AstLoop{fl};
            loopp->addStmtsp(new AstLoopTest{
                fl, loopp,
                new AstLt{
                    fl, new AstVarRef{fl, idxVarp, VAccess::READ},
                    new AstConst{fl, static_cast<uint32_t>(packArrayDtp->elementsConst())}}});
            loopp->addStmtsp(newRandStmtsp(fl, elemp, nullptr, outputVarp));
            loopp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, idxVarp, VAccess::WRITE},
                new AstAdd{fl, new AstConst{fl, 1}, new AstVarRef{fl, idxVarp, VAccess::READ}}});
            AstNodeStmt* const stmtsp = new AstAssign{
                fl, new AstVarRef{fl, idxVarp, VAccess::WRITE}, new AstConst{fl, 0}};
            stmtsp->addNext(loopp);
            AstBegin* const beginp = new AstBegin{fl, "", stmtsp, false};
            beginp->addDeclsp(idxVarp);
            return beginp;
        } else {
            AstNodeExpr* valp;
            AstVar* randVarp = nullptr;  // Random value of an enum
            AstNodeStmt* randStmtsp = nullptr;  // Draws the random value, before the assignment
            AstEnumDType* const enumDtp
                = enumValues ? VN_CAST(fieldDtp->skipRefToEnump(true), EnumDType) : nullptr;
            if (enumDtp) {
                // Random value in a variable: a wide value is copied word by word, each word
                // evaluating the table index again
                randVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VenumRand"),
                                      exprp->findUInt32DType()};
                randVarp->funcLocal(true);
                randVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                randStmtsp
                    = new AstAssign{fl, new AstVarRef{fl, randVarp, VAccess::WRITE},
                                    newRandValue(fl, randcVarp, randVarp->dtypep(), randcKeyp)};
                AstNodeExpr* const moddivp
                    = new AstModDiv{fl, new AstVarRef{fl, randVarp, VAccess::READ},
                                    new AstConst{fl, static_cast<uint32_t>(enumDtp->itemCount())}};
                valp = new AstArraySel{fl, enumValueTabRefp(enumDtp), moddivp};
            } else {
                valp = newRandValue(fl, randcVarp, fieldDtp, randcKeyp);
            }
            AstAssign* assignp
                = new AstAssign{fl, new AstSel{fl, exprp, lsb, fieldDtp->width()}, valp};
            AstVar* const varp = writtenVarp(exprp);
            if (!randStmtsp) return wrapIfRandMode(VN_AS(m_modp, Class), varp, assignp);
            AstBegin* const beginp
                = new AstBegin{fl, "", AstNode::addNext(randStmtsp, assignp), false};
            beginp->addDeclsp(randVarp);
            return wrapIfRandMode(VN_AS(m_modp, Class), varp, beginp);
        }
    }
    // randcKeyp: the key of the cycle in randcVarp of an element of a randc array, consumed
    AstNodeExpr* newRandValue(FileLine* const fl, AstVar* const randcVarp,
                              AstNodeDType* const dtypep, AstNodeExpr* const randcKeyp = nullptr) {
        if (randcVarp) {
            AstCExpr* const cexprp = new AstCExpr{fl};
            cexprp->add(new AstVarRef{fl, VN_CAST(randcVarp->user2p(), NodeModule), randcVarp,
                                      VAccess::READWRITE});
            if (randcKeyp) {
                // An element of a static randc array takes one value in a call, as a static
                // randc variable does, below
                const bool isStatic = randcVarp->lifetime().isStatic();
                cexprp->add(isStatic ? ".randomizeOnce(__Vm_rng, " : ".randomize(__Vm_rng, ");
                cexprp->add(randcKeyp);
                cexprp->add(isStatic ? ", vlRandcCalls())" : ")");
            } else {
                // A static randc variable takes one value in a call, however many objects of its
                // class the call randomizes
                cexprp->add(randcVarp->lifetime().isStatic()
                                ? ".randomizeOnce(__Vm_rng, vlRandcCalls())"
                                : ".randomize(__Vm_rng)");
            }
            cexprp->dtypep(dtypep);
            return cexprp;
        }

        return new AstRandRNG{
            fl, dtypep->skipRefp()->isFourstate()
                    ? dtypep->findBitDType(dtypep->width(), dtypep->widthMin(), dtypep->numeric())
                    : dtypep};
    }
    // Find pre_randomize/post_randomize task in class hierarchy (walks extendsp chain)
    AstTask* findPrePostTask(AstClass* classp, const string& name) {
        for (AstClass* cp = classp; cp; cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            if (AstTask* const taskp = VN_CAST(m_memberMap.findMember(cp, name), Task)) {
                return taskp;
            }
        }
        return nullptr;
    }
    AstNodeStmt* newPrePostCall(AstClass* const classp, const string& name) {
        if (AstTask* const userFuncp = findPrePostTask(classp, name)) {
            AstTaskRef* const callp = new AstTaskRef{userFuncp->fileline(), userFuncp};
            return callp->makeStmt();
        }
        return nullptr;
    }
    void addPrePostCall(AstClass* const classp, AstNodeFTask* const funcp, const string& name) {
        AstNodeStmt* const callp = newPrePostCall(classp, name);
        // The registrations of the object follow it, see addRandSetupGuards
        if (callp && name == "pre_randomize") m_preRandomizeCallps[funcp] = callp;
        funcp->addStmtsp(callp);
    }
    // Add post_randomize statements, run only when randomize() succeeded
    // Add stmtsp, run if randomizeFuncp succeeded, returning the statement holding them
    AstIf* addPostRandomizeStmts(AstFunc* const randomizeFuncp, AstNodeStmt* const stmtsp) {
        if (!stmtsp) return nullptr;
        FileLine* const fl = stmtsp->fileline();
        AstIf* const ifp
            = new AstIf{fl, new AstVarRef{fl, randomizeFuncp->fvarp(), VAccess::READ}, stmtsp};
        randomizeFuncp->addStmtsp(ifp);
        return ifp;
    }
    // Call of classp's taskp on this object, so that of its class runs
    AstNodeStmt* newThisTaskCall(AstClass* const classp, AstTask* const taskp) {
        FileLine* const fl = classp->fileline();
        AstClassRefDType* const refDTypep = new AstClassRefDType{fl, classp, nullptr};
        v3Global.rootp()->typeTablep()->addTypesp(refDTypep);
        AstMethodCall* const callp
            = new AstMethodCall{fl, new AstThisRef{fl, refDTypep}, taskp->name(), nullptr};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // True if this class owns a global constraint: a member-select chain rooted
    // at a rand class-typed handle reaching into a sub-object, also in a struct, or a random
    // static member of another class (V3Width turns a member select of a static into a VarRef).
    bool classOwnsGlobalConstraint(const AstClass* classp) const {
        return classp->existsMember([&](const AstClass*, const AstConstraint* constrp) {
            bool owns = false;
            constrp->foreach([&](const AstNodeExpr* exprp) {
                if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                    if (refp->user1() && foreignStaticClassp(classp, refp->varp())) owns = true;
                } else if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
                    const AstNode* const rootp
                        = const_cast<AstMemberRef*>(memberRefp)->baseFromp(true);
                    // Owns a sub-object constraint if the root is a class handle, or
                    // an array/assoc/queue/unpacked array of class handles.
                    const AstVarRef* const refp = VN_CAST(rootp, VarRef);
                    if (refp && handleClassp(refp->varp())) owns = true;
                    // Or a class handle in a rand unpacked struct
                    if (RandomizeUtil::solvedStructHandlep(memberRefp->fromp(), m_dispatch))
                        owns = true;
                }
            });
            // Or a rand handle passed to a function, see markSelectedHandles
            constrp->foreach([&](const AstNodeFTaskRef* callp) {
                for (const AstArg* const argp : callp->argspList()) {
                    const AstVar* const varp = RandomizeUtil::randHandleVarp(argp->exprp());
                    if (varp && varp->globalConstrained()) owns = true;
                }
            });
            return owns;
        });
    }
    // Get or create the pre- or post-randomize phase task, see populatePhaseTask
    AstTask* getCreatePhaseTask(AstClass* classp, const string& name) {
        AstTask* taskp = VN_CAST(m_memberMap.findMember(classp, name), Task);
        if (taskp) return taskp;
        taskp = new AstTask{classp->fileline(), name};
        taskp->classMethod(true);
        taskp->isVirtual(classp->isExtended());
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        // Called once per outermost call by the objects holding the object
        addOnceGuard(taskp, classp,
                     name == PRE_RANDOMIZE_TASK_NAME ? OncePhase::PRE : OncePhase::POST, true,
                     true, false, false);
        return taskp;
    }
    // Populate a pre- or post-randomize phase task: classp's callback, before (pre) or after
    // (post) the phases of its rand class members
    void populatePhaseTask(AstTask* const phaseTaskp, AstClass* const classp,
                           const string& cbName) {
        const bool pre = cbName == "pre_randomize";
        if (pre) addPrePostCall(classp, phaseTaskp, cbName);
        FileLine* const fl = classp->fileline();
        // The post-randomize phase takes the objects of m_walkedVarps into locals first, so a
        // call a post_randomize() makes, which may set or drop them, does not change those this
        // phase reaches
        AstNodeStmt* takesp = nullptr;
        const auto takeWalkedp = [&](AstClass* ownerClassp, AstVar* walkedVarp) {
            AstVar* const localp = newOnceLocalp(
                fl, phaseTaskp,
                "__Vtaken_" + walkedVarp->name().substr(std::strlen(WALKED_PREFIX)),
                walkedVarp->dtypep());
            takesp = AstNode::addNextNull<AstNodeStmt, AstNodeStmt>(
                takesp, new AstAssign{fl, new AstVarRef{fl, localp, VAccess::WRITE},
                                      new AstVarRef{fl, ownerClassp, walkedVarp, VAccess::READ}});
            takesp->addNext(newWalkedClearp(fl, ownerClassp, walkedVarp));
            return localp;
        };
        bool secondPass = false;
        const auto addMemberPhase = [&](AstClass* ownerClassp, AstVar* memberVarp) {
            if (!memberVarp->rand().isRandomizable()) return;
            // The objects of an array of handles too
            if (RandomizeUtil::isClassHandleArray(memberVarp)) {
                if (secondPass) ++m_statPreSecondPass;
                VL_RESTORER(m_elemPart);
                m_elemPart = pre ? ElemPart::PRE : ElemPart::POST;
                // Of a cycle, of the objects the walk randomized, see m_walkedVarps, whatever
                // the modes are now, which the walk of each object holding the array records,
                // or where this object's constraints solve the array, its objects being
                // randomized without their callbacks
                const auto it = pre ? m_walkedVarps.end() : m_walkedVarps.find(memberVarp);
                AstVar* const walkedVarp = it == m_walkedVarps.end() ? nullptr : it->second;
                UASSERT_OBJ(pre || walkedVarp || isSolved(classp, memberVarp)
                                || !classInRandHandleCycle(handleArrayClassp(memberVarp)),
                            memberVarp, "Array of a cycle with no record of its walk");
                AstNodeStmt* stmtp;
                if (walkedVarp) {
                    // Each element the walk randomized, whatever its mode is now
                    VL_RESTORER(m_postParticipants);
                    m_postParticipants = true;
                    AstVarRef* const refp
                        = new AstVarRef{fl, takeWalkedp(ownerClassp, walkedVarp), VAccess::READ};
                    stmtp = newRandStmtsp(fl, refp, nullptr, nullptr);
                    if (!refp->backp()) VL_DO_DANGLING(refp->deleteTree(), refp);
                } else {
                    stmtp = newMemberRandStmtsp(
                        fl, memberVarp, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ},
                        nullptr, nullptr);
                }
                AstNodeStmt* const blockp
                    = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), stmtp, false};
                if (!walkedVarp) {
                    phaseTaskp->addStmtsp(wrapIfRandMode(classp, memberVarp, blockp));
                    return;
                }
                phaseTaskp->addStmtsp(blockp);
                return;
            }
            const AstNodeDType* const dtypep = memberVarp->dtypep()->skipRefp();
            const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
            if (!classRefp) {
                if (AstNodeStmt* const stmtsp = newStructHandlePhasesp(
                        new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}, pre)) {
                    phaseTaskp->addStmtsp(wrapIfRandMode(classp, memberVarp, stmtsp));
                }
                return;
            }
            AstClass* const memberClassp = classRefp->classp();
            const auto walkedIt = pre ? m_walkedVarps.end() : m_walkedVarps.find(memberVarp);
            AstVar* const walkedVarp
                = walkedIt == m_walkedVarps.end() ? nullptr : walkedIt->second;
            // The object of a handle merged into the solve (see RandDispatch), also of a cycle,
            // has its phase called here, once per call
            if (!mergedReachingHandle(memberVarp, classp)) {
                if (memberClassp == classp) return;  // Avoid self-reference
                // A cycle's objects are randomized by member.randomize(); their pre_randomize()
                // runs in this phase, before any solve, as for the other objects (IEEE 1800-2023
                // 18.6.1), and their post_randomize() in this one, once the whole call succeeded
                // (18.6.3), as their randomize() leaves it to this call (see deferNestedPost),
                // the once-per-call guard of the phases stopping at the cycle. The
                // post-randomize phase runs on the object the walk randomized, see
                // m_walkedVarps, whatever the mode is now; an object a post_randomize() put in
                // its place is not randomized, as the call computed and assigned all values
                // before (18.6.2).
                if (!pre && !walkedVarp && inRandHandleCycle(memberVarp, classp)) return;
            }
            if (secondPass) ++m_statPreSecondPass;

            // Force-visit member class if not yet processed
            if (memberClassp->user1()) {
                iterate(memberClassp);
                m_solverp->startClass(classp);
            }

            // Also one randomized by its own __VrandNoCb, which runs no callback, so its
            // post_randomize() is called only once the whole call succeeded (IEEE 1800-2023
            // 18.6.3)
            // Called on the object, so the phase of its dynamic type runs
            AstTask* const memberPhasep = getCreatePhaseTask(
                memberClassp, pre ? PRE_RANDOMIZE_TASK_NAME : POST_RANDOMIZE_TASK_NAME);
            AstVar* const takenVarp = walkedVarp ? takeWalkedp(ownerClassp, walkedVarp) : nullptr;
            const auto newObjRefp = [&](VAccess access) -> AstVarRef* {
                if (takenVarp) return new AstVarRef{fl, takenVarp, access};
                return new AstVarRef{fl, ownerClassp, memberVarp, access};
            };
            AstMethodCall* const callp
                = new AstMethodCall{fl, newObjRefp(VAccess::WRITE), memberPhasep->name()};
            callp->taskp(memberPhasep);
            callp->dtypeSetVoid();
            AstNodeExpr* condp
                = new AstNeq{fl, newObjRefp(VAccess::READ), new AstConst{fl, AstConst::Null{}}};
            // Not of the object being randomized, reached again through a cycle
            if (!takenVarp && mergedReachingHandle(memberVarp, classp)
                && getRandomizingVarIfCycle(memberClassp)) {
                condp
                    = new AstLogAnd{fl, condp,
                                    new AstNot{fl, newRandomizingSelp(fl, ownerClassp, memberVarp,
                                                                      VAccess::READ)}};
            }
            AstNodeStmt* callStmtsp = callp->makeStmt();
            if (takesMemberCall(memberPhasep)) {
                callStmtsp = AstNode::addNext(newMemberCallp(fl), callStmtsp);
            }
            AstIf* const nullCheckp = new AstIf{fl, condp, callStmtsp};
            if (takenVarp) {
                phaseTaskp->addStmtsp(nullCheckp);
                return;
            }
            // Wrap in rand_mode check
            phaseTaskp->addStmtsp(wrapIfRandMode(classp, memberVarp, nullCheckp));
        };
        classp->foreachMember(addMemberPhase);
        // The pre-randomize phase passes the handles again: an object a pre_randomize() put in
        // place of one the phase already passed has its pre_randomize() called then, before the
        // call copies any value or solves, and an object already called skips it, as its phase
        // runs once per call
        if (pre) {
            secondPass = true;
            classp->foreachMember(addMemberPhase);
        }
        // Before the statements reading them, which each member taking one added
        if (takesp) {
            UASSERT_OBJ(phaseTaskp->stmtsp(), phaseTaskp, "Objects taken for no statement");
            phaseTaskp->stmtsp()->addHereThisAsNext(takesp);
        }
        if (!pre) addPrePostCall(classp, phaseTaskp, cbName);
    }
    // Whether exprp is a class handle in a rand unpacked struct whose object is solved with the
    // object holding the struct, see RandomizeMarkVisitor::cloneStructHandleConstraints
    bool isSolvedStructHandle(const AstNodeExpr* exprp) const {
        const AstStructSel* const handlep = RandomizeUtil::solvedStructHandlep(exprp, m_dispatch);
        return handlep == exprp && m_solvedStructHandles.count(structHandlePath(handlep));
    }
    // Calls of the pre- or post-randomize phase (if pre) of the objects of the class handles in
    // the unpacked struct structp, also in its member structs, solved with the object holding
    // it, whose __VBasicRand runs no callback (IEEE 1800-2023 18.6.2). Consumes structp.
    AstNodeStmt* newStructHandlePhasesp(AstNodeExpr* structp, bool pre) {
        FileLine* const fl = structp->fileline();
        AstNodeStmt* stmtsp = nullptr;
        const AstStructDType* const structDtp
            = VN_CAST(structp->dtypep()->skipRefp(), StructDType);
        if (structDtp && !structDtp->packed()) {
            for (AstMemberDType* const memberp : structDtp->memberspList()) {
                if (!memberp->rand().isRandomizable()) continue;
                AstStructSel* const selp
                    = new AstStructSel{fl, structp->cloneTree(false), memberp};
                if (VN_IS(selp->dtypep()->skipRefp(), StructDType)) {
                    stmtsp = AstNode::addNextNull(stmtsp, newStructHandlePhasesp(selp, pre));
                } else if (isSolvedStructHandle(selp)) {
                    VL_RESTORER(m_elemPart);
                    m_elemPart = pre ? ElemPart::PRE : ElemPart::POST;
                    stmtsp
                        = AstNode::addNextNull(stmtsp, newRandStmtsp(fl, selp, nullptr, nullptr));
                } else {
                    VL_DO_DANGLING(selp->deleteTree(), selp);
                }
            }
        }
        VL_DO_DANGLING(structp->deleteTree(), structp);
        return stmtsp;
    }
    AstVar* getVarFromRef(AstNodeExpr* const exprp) {
        if (AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            return memberRefp->varp();
        } else if (AstVarRef* const varrefp = VN_CAST(exprp, VarRef)) {
            return varrefp->varp();
        }
        exprp->v3fatalSrc("Not a MemberRef nor VarRef");
        return nullptr;  // LCOV_EXCL_LINE
    }
    // Build a reference to a rand_mode/constraint_mode dyn-array.
    // Static-mode vars live on the class package; V3Scope resolves the VarRef later.
    AstNodeExpr* makeModeVarRef(AstNodeExpr* const exprp, AstVar* const modeVarp,
                                const VAccess access) {
        if (modeVarp->lifetime().isStatic()) {
            return new AstVarRef{exprp->fileline(), VN_AS(modeVarp->user2p(), NodeModule),
                                 modeVarp, access};
        }
        if (AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            AstMemberRef* const newMemberRefp = new AstMemberRef{
                exprp->fileline(), memberRefp->fromp()->cloneTree(false), modeVarp};
            newMemberRefp->access(access);
            // The handle leading to the mode array is only read
            newMemberRefp->foreach([](AstVarRef* varrefp) { varrefp->access(VAccess::READ); });
            return newMemberRefp;
        }
        UASSERT_OBJ(VN_IS(exprp, VarRef), exprp, "Should be a VarRef");
        return new AstVarRef{exprp->fileline(), VN_AS(modeVarp->user2p(), Class), modeVarp,
                             access};
    }
    AstNodeExpr* getFromp(AstNodeExpr* const exprp) {
        if (AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            return memberRefp->fromp();
        } else if (AstMethodCall* const methodCallp = VN_CAST(exprp, MethodCall)) {
            return methodCallp->fromp();
        } else if (AstArraySel* const arraySelp = VN_CAST(exprp, ArraySel)) {
            return arraySelp->fromp();
        }
        return nullptr;
    }
    AstVar* makeTmpRandModeVar(AstNodeExpr* siblingExprp, AstVar* randModeVarp,
                               AstNode*& storeStmtspr, AstNodeStmt*& restoreStmtspr,
                               AstNode* const initp) {
        FileLine* const fl = randModeVarp->fileline();
        AstVar* const randModeTmpVarp = new AstVar{
            fl, VVarType::BLOCKTEMP, m_modeUniqueNames.get(randModeVarp), randModeVarp->dtypep()};
        randModeTmpVarp->funcLocal(m_ftaskp);
        randModeTmpVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        // Sized first, so that the modes it clears are all the class's, see addStaticModeInit
        storeStmtspr = AstNode::addNextNull(storeStmtspr, initp);
        storeStmtspr = AstNode::addNext(
            storeStmtspr,
            new AstAssign{fl, new AstVarRef{fl, randModeTmpVarp, VAccess::WRITE},
                          makeModeVarRef(siblingExprp, randModeVarp, VAccess::READ)});
        storeStmtspr = AstNode::addNext(
            storeStmtspr,
            makeModeSetLoop(fl, makeModeVarRef(siblingExprp, randModeVarp, VAccess::WRITE),
                            new AstConst{fl, 0}, m_ftaskp));
        // Restored in reverse order, so of an object two paths reach, the copy saved first,
        // before it was cleared, is the one restored last
        AstNodeStmt* const restorep
            = new AstAssign{fl, makeModeVarRef(siblingExprp, randModeVarp, VAccess::WRITE),
                            new AstVarRef{fl, randModeTmpVarp, VAccess::READ}};
        if (restoreStmtspr) restorep->addNext(restoreStmtspr);
        restoreStmtspr = restorep;
        return randModeTmpVarp;
    }
    // Returns the common prefix of two hierarchical accesses, or nullptr if there is none
    // e.g. a.b.c and a.b.d -> a.b
    AstNodeExpr* sliceToCommonPrefix(AstNodeExpr* thisp, AstNodeExpr* otherp) {
        static std::vector<AstNodeExpr*> thisHier, otherHier;  // Keep around
                                                               // to avoid reallocations
        thisHier.clear();
        otherHier.clear();
        while (thisp) {
            thisHier.push_back(thisp);
            thisp = getFromp(thisp);
        }
        while (otherp) {
            otherHier.push_back(otherp);
            otherp = getFromp(otherp);
        }
        AstNodeExpr* commonp = nullptr;
        for (auto thisIt = thisHier.rbegin(), otherIt = otherHier.rbegin();
             thisIt != thisHier.rend() && otherIt != otherHier.rend(); ++thisIt, ++otherIt) {
            if ((*thisIt)->type() != (*otherIt)->type()) break;
            if (AstMemberRef* const memberRefp = VN_CAST(*thisIt, MemberRef)) {
                AstMemberRef* const otherMemberRefp = VN_AS(*otherIt, MemberRef);
                if (memberRefp->varp() == otherMemberRefp->varp()) {
                    commonp = memberRefp;
                    continue;
                }
            } else if (AstMethodCall* const thisMethodCallp = VN_CAST(*thisIt, MethodCall)) {
                AstMethodCall* const otherMethodCallp = VN_AS(*otherIt, MethodCall);
                if (thisMethodCallp->taskp() == otherMethodCallp->taskp()) {
                    commonp = thisMethodCallp;
                    continue;
                }
            } else if (AstVarRef* const firstVarRefp = VN_CAST(*thisIt, VarRef)) {
                AstVarRef* const secondVarRefp = VN_AS(*otherIt, VarRef);
                if (firstVarRefp->varp() == secondVarRefp->varp()) {
                    commonp = firstVarRefp;
                    continue;
                }
            } else if (AstArraySel* const thisSelp = VN_CAST(*thisIt, ArraySel)) {
                // Only the copies of the target that V3LinkDot made hold an ArraySel
                UASSERT_OBJ(thisSelp->bitp()->sameTree(VN_AS(*otherIt, ArraySel)->bitp()),
                            thisSelp, "Copies of the randomize() target should match");
                commonp = thisSelp;
                continue;
            }
            break;
        }
        return commonp;
    }
    // Add to funcp the randomize() of the objects of the class handles in solver variable
    // memberVarp of classp, if of unpacked structs, which the solver does not hold
    // (IEEE 1800-2023 18.4)
    void addSolvedHandleRandStmts(AstFunc* funcp, AstClass* classp, AstVar* memberVarp) {
        const AstNodeDType* dtypep = memberVarp->dtypep()->skipRefp();
        while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
        if (!VN_IS(dtypep, StructDType)) return;
        FileLine* const fl = memberVarp->fileline();
        VL_RESTORER(m_handlesOnly);
        m_handlesOnly = true;
        AstNodeStmt* const stmtp = newMemberRandStmtsp(
            fl, memberVarp, new AstVarRef{fl, classp, memberVarp, VAccess::WRITE}, nullptr,
            funcp->fvarp());
        if (stmtp) {
            funcp->addStmtsp(new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), stmtp, false});
        }
    }

    // Whether an object of classp may reach one of targetp through rand handles
    bool reachesByRandHandle(AstClass* classp, AstClass* targetp,
                             std::set<const AstClass*>& visited) {
        // A handle holds an object of its class or of a class derived from it, so it may
        // hold an object of targetp only if one of the classes derives from the other;
        // classes that just share a base class (e.g. all UVM classes) do not. Visits each
        // once; called per class handle member of a randomized class, which is quadratic
        // only in the number of such classes.
        if (derivesFrom(classp, targetp) || derivesFrom(targetp, classp)) return true;
        if (!visited.insert(classp).second) return false;
        for (AstClass* const derivedp : m_derivedClasses[classp]) {
            if (reachesByRandHandle(derivedp, targetp, visited)) return true;
        }
        for (AstClass* const implp : m_implementers[classp]) {
            if (reachesByRandHandle(implp, targetp, visited)) return true;
        }
        return classp->existsMember([&](const AstClass*, const AstVar* varp) {
            return varp->rand().isRandomizable()
                   && dtypeReachesByRandHandle(varp->dtypep(), targetp, visited);
        });
    }
    // Whether a rand value of dtypep may reach an object of targetp through rand handles: a
    // handle, or array of handles, or the rand members of an unpacked struct, also in arrays
    bool dtypeReachesByRandHandle(AstNodeDType* dtypep, AstClass* targetp,
                                  std::set<const AstClass*>& visited) {
        dtypep = RandomizeUtil::arrayElementDTypep(dtypep);
        if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            return reachesByRandHandle(classRefp->classp(), targetp, visited);
        }
        if (const AstStructDType* const structp = VN_CAST(dtypep, StructDType)) {
            if (structp->packed()) return false;
            for (AstMemberDType* memberp = structp->membersp(); memberp;
                 memberp = VN_AS(memberp->nextp(), MemberDType)) {
                if (memberp->rand().isRandomizable()
                    && dtypeReachesByRandHandle(memberp->subDTypep(), targetp, visited)) {
                    return true;
                }
            }
        }
        return false;
    }

    // Whether classp is of handleClassps, or extends or implements one, directly or not: once for
    // each class through its extends (handledpsr), not for each pair of a class and a class of
    // handleClassps, so also once for each class of a diamond of interface classes
    bool isHandleClass(const AstClass* classp,
                       const std::unordered_set<const AstClass*>& handleClassps,
                       std::unordered_map<const AstClass*, bool>& handledpsr) {
        const auto it = handledpsr.find(classp);
        if (it != handledpsr.end()) return it->second;
        bool handled = handleClassps.count(classp);
        for (const AstClassExtends* extp = classp->extendsp(); extp && !handled;
             extp = VN_AS(extp->nextp(), ClassExtends)) {
            ++m_statIfaceSteps;
            handled = isHandleClass(extp->classp(), handleClassps, handledpsr);
        }
        handledpsr.emplace(classp, handled);
        return handled;
    }
    // Whether classp is basep, or extends or implements it, directly or not
    bool derivesFrom(const AstClass* classp, const AstClass* basep) {
        return classp == basep || implementsIface(classp, basep);
    }
    // Add to heldpsr the classes of the rand class handles dtypep holds, as
    // dtypeReachesByRandHandle reaches them
    static void addHeldClasses(AstNodeDType* dtypep, std::vector<const AstClass*>& heldpsr) {
        dtypep = RandomizeUtil::arrayElementDTypep(dtypep);
        if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            heldpsr.push_back(classRefp->classp());
        } else if (const AstStructDType* const structp = VN_CAST(dtypep, StructDType)) {
            if (structp->packed()) return;
            for (AstMemberDType* memberp = structp->membersp(); memberp;
                 memberp = VN_AS(memberp->nextp(), MemberDType)) {
                if (memberp->rand().isRandomizable())
                    addHeldClasses(memberp->subDTypep(), heldpsr);
            }
        }
    }
    // Find the classes that may be on a cycle of rand handles (m_handleCycleClassps), once for
    // all classes. Its objects reach only classes related by extends or implements to the
    // classes of its rand handles, or to classes they reach, see reachesByRandHandle; so a class
    // on a cycle is of a set of related classes on a cycle of the graph of such sets, by the
    // classes of the rand handles of their members: linear in the classes and their members,
    // the strongly connected components of that graph. Only those classes are searched.
    void findHandleCycleClasses() {
        if (m_handleCycleClassesFound) return;
        m_handleCycleClassesFound = true;
        // The sets of related classes, each by the class first found of it
        std::vector<const AstClass*> classps;
        std::unordered_map<const AstClass*, std::vector<const AstClass*>> relatedps;
        v3Global.rootp()->foreach([&](const AstClass* classp) {
            classps.push_back(classp);
            relatedps[classp];
            for (const AstClassExtends* extendsp = classp->extendsp(); extendsp;
                 extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
                if (!extendsp->classp()) continue;
                relatedps[classp].push_back(extendsp->classp());
                relatedps[extendsp->classp()].push_back(classp);
            }
        });
        std::unordered_map<const AstClass*, RandHoldVertex*> setVxps;
        V3Graph graph;
        for (const AstClass* const classp : classps) {
            if (setVxps.count(classp)) continue;
            RandHoldVertex* const vxp = new RandHoldVertex{&graph, classp};
            setVxps.emplace(classp, vxp);
            std::vector<const AstClass*> pendingps{classp};
            while (!pendingps.empty()) {
                const AstClass* const relatedp = pendingps.back();
                pendingps.pop_back();
                for (const AstClass* const nextp : relatedps[relatedp]) {
                    if (setVxps.emplace(nextp, vxp).second) pendingps.push_back(nextp);
                }
            }
        }
        std::vector<const AstClass*> heldps;
        for (const AstClass* const classp : classps) {
            heldps.clear();
            for (AstNode* const memberp : classp->memberspList()) {
                AstVar* const varp = VN_CAST(memberp, Var);
                if (varp && varp->rand().isRandomizable()) addHeldClasses(varp->dtypep(), heldps);
            }
            for (const AstClass* const heldp : heldps) {
                const auto it = setVxps.find(heldp);
                if (it != setVxps.end())
                    new V3GraphEdge{&graph, setVxps.at(classp), it->second, 1};
            }
        }
        // A vertex keeps a color only on a cycle, also of one vertex
        graph.stronglyConnected(&V3GraphEdge::followAlwaysTrue);
        for (const AstClass* const classp : classps) {
            if (setVxps.at(classp)->color()) m_handleCycleClassps.emplace(classp);
        }
    }
    // Whether rand handle varp of classp, or rand array of handles, is part of a cycle of rand
    // handles
    bool inRandHandleCycle(const AstVar* varp, AstClass* classp) {
        if (!varp->rand().isRandomizable()) return false;
        findHandleCycleClasses();
        if (!m_handleCycleClassps.count(classp)) return false;
        std::set<const AstClass*> visited;
        return dtypeReachesByRandHandle(varp->dtypep(), classp, visited);
    }
    // Whether the object of rand class handle varp of holderp, of a class whose objects reach
    // objects of it through rand class handles, is merged into holderp's solve by its own class
    // (see RandDispatch), so solved there, also through a cycle of handles
    bool mergedReachingHandle(const AstVar* varp, const AstClass* holderp) const {
        const AstClassRefDType* const classRefp
            = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
        return classRefp && varp->rand().isRandomizable()
               && m_dispatch.mergesHandle(holderp, classRefp->classp())
               && (m_dispatch.reachesItself(classRefp->classp())
                   || m_dispatch.keysMerges(classRefp->classp()));
    }
    // The being-randomized flag of the objects of classp if on a cycle of rand handles
    bool classInRandHandleCycle(AstClass* classp) {
        return classp->existsMember(
            [&](const AstClass*, const AstVar* varp) { return inRandHandleCycle(varp, classp); });
    }
    AstVar* getRandomizingVarIfCycle(AstClass* classp) {
        return classInRandHandleCycle(classp) ? getCreateRandomizingVar(classp) : nullptr;
    }
    // The class of the objects of array of handles varp
    static AstClass* handleArrayClassp(const AstVar* const varp) {
        return VN_AS(RandomizeUtil::arrayElementDTypep(varp->dtypep()), ClassRefDType)->classp();
    }
    // Get or create the flag of an object of classp being randomized
    AstVar* getCreateRandomizingVar(AstClass* classp) {
        // In the base-most class, so the same flag for every class of the object
        classp = classp->baseMostClassp();
        static constexpr const char* const name = "__Vrandomizing";
        if (AstVar* const varp = VN_CAST(m_memberMap.findMember(classp, name), Var)) return varp;
        AstVar* const varp
            = new AstVar{classp->fileline(), VVarType::MEMBER, name, classp->findBitDType()};
        varp->user2p(classp);
        classp->addMembersp(varp);
        m_memberMap.insert(classp, varp);
        return varp;
    }
    // The class holding the stamps of the objects of classp: its base-most class by extension,
    // not an interface class, which has no data members (IEEE 1800-2023 8.26)
    static AstClass* stampOwnerp(AstClass* classp) {
        while (true) {
            AstClass* basep = nullptr;
            for (const AstClassExtends* extp = classp->extendsp(); extp;
                 extp = VN_AS(extp->nextp(), ClassExtends)) {
                if (!extp->classp()->isInterfaceClass()) basep = extp->classp();
            }
            if (!basep) return classp;
            classp = basep;
        }
    }
    // Get or create the stamp `what` ("pre", "rand", "post") of the outermost randomize() call
    // that called that phase of an object of classp
    AstVar* getCreateStampVar(AstClass* classp, const string& what) {
        classp = stampOwnerp(classp);
        const string name = "__V" + what + "Stamp";
        if (AstVar* const varp = VN_CAST(m_memberMap.findMember(classp, name), Var)) return varp;
        AstVar* const varp
            = new AstVar{classp->fileline(), VVarType::MEMBER, name, classp->findUInt64DType()};
        varp->user2p(classp);
        classp->addMembersp(varp);
        m_memberMap.insert(classp, varp);
        return varp;
    }
    // Add to the call textp of a VlRandomizeCall method the arguments, stamp stampRefp of the
    // object objp, or of the object the method runs on if null, then text endp. Each guard is
    // one such call, as every class randomized has them
    template <typename T_Text>
    static void addStampArgs(T_Text* textp, AstNodeExpr* stampRefp, AstNodeExpr* objp,
                             const char* endp) {
        textp->add(stampRefp);
        if (objp) {
            textp->add(", ");
            textp->add(objp);
            textp->add(endp);
        } else {
            textp->add(std::string{", this"} + endp);
        }
    }
    // Set a once-per-call stamp of an object (see addStampArgs) to that of the call, keeping
    // the stamp of a call it is in (VlRandomizeCall::setStamp)
    static AstNodeStmt* newSetStampp(FileLine* fl, AstNodeExpr* stampRefp, AstNodeExpr* objp) {
        AstCStmt* const stmtp = new AstCStmt{fl, "VlRandomizeCall::setStamp("};
        addStampArgs(stmtp, stampRefp, objp, ");");
        return stmtp;
    }
    // Whether a once-per-call stamp of an object (see addStampArgs) is not that of the call,
    // then set as by newSetStampp (VlRandomizeCall::takeStamp)
    static AstNodeExpr* newTakeStampp(FileLine* fl, AstNodeExpr* stampRefp, AstNodeExpr* objp) {
        AstCExpr* const exprp = new AstCExpr{fl, "VlRandomizeCall::takeStamp(", 1};
        addStampArgs(exprp, stampRefp, objp, ")");
        exprp->dtypeSetBit();
        return exprp;
    }
    // Whether the unsplit basic randomization of the object of a solved handle, by newObjp, of
    // class classp, runs: one also reached through another rand handle runs it once in the call,
    // through whichever handle reaches it first.
    AstNodeExpr* newSolvedOnceCondp(FileLine* fl, AstClass* classp,
                                    const std::function<AstNodeExpr*()>& newObjp) {
        AstMemberRef* const stampRefp
            = new AstMemberRef{fl, newObjp(), getCreateStampVar(classp, "rand")};
        stampRefp->access(VAccess::READWRITE);
        return newTakeStampp(fl, stampRefp, newObjp());
    }
    static AstCExpr* newCallStampp(FileLine* fl) {
        AstCExpr* const callStampp = new AstCExpr{fl, "VlRandomizeCall::stamp()", 64};
        callStampp->dtypeSetUInt64();
        return callStampp;
    }
    // Statement telling the method it precedes that an object holding the object calls it
    static AstNodeStmt* newMemberCallp(FileLine* fl) {
        return new AstCStmt{fl, "VlRandomizeCall::memberCall();"};
    }
    // Width of a VlRandomizeCall::Origin
    static constexpr int ORIGIN_WIDTH = 8;
    // Prefix of the name of a member of m_walkedVarps
    static constexpr const char* WALKED_PREFIX = "__Vwalked_";
    // The member of m_walkedVarps for rand class handle memberVarp, or array of them, declared
    // by ownerClassp, which a failed call assigns back, as other state of the randomization
    AstVar* getCreateWalkedVarp(AstClass* const ownerClassp, AstVar* const memberVarp) {
        const auto pair = m_walkedVarps.emplace(memberVarp, nullptr);
        if (pair.second) {
            FileLine* const fl = memberVarp->fileline();
            const string name = WALKED_PREFIX + memberVarp->name();
            AstVar* const varp = new AstVar{fl, VVarType::MEMBER, name, memberVarp->dtypep()};
            varp->isInternal(true);
            ownerClassp->addMembersp(varp);
            pair.first->second = varp;
            if (RandomizeUtil::isClassHandleArray(memberVarp)) {
                AstVar* const nonep
                    = new AstVar{fl, VVarType::MODULETEMP, name + "__Vnone", memberVarp->dtypep()};
                nonep->isInternal(true);
                nonep->lifetime(VLifetime::STATIC_EXPLICIT);
                nonep->user2p(ownerClassp);  // V3Class moves it to the class package
                ownerClassp->addMembersp(nonep);
                m_walkedNoneVarps.emplace(varp, nonep);
            }
            m_solverp->addSavedState(varp);
        }
        return pair.first->second;
    }
    // Assignment dropping the objects walkedVarp, a member of m_walkedVarps declared by
    // ownerClassp, holds, so it keeps none alive
    AstNodeStmt* newWalkedClearp(FileLine* const fl, AstClass* const ownerClassp,
                                 AstVar* const walkedVarp) {
        const auto it = m_walkedNoneVarps.find(walkedVarp);
        UASSERT_OBJ(it != m_walkedNoneVarps.end()
                        || !RandomizeUtil::isClassHandleArray(walkedVarp),
                    walkedVarp, "Array of walked objects without its empty array");
        AstNodeExpr* const nonep
            = it == m_walkedNoneVarps.end()
                  ? static_cast<AstNodeExpr*>(new AstConst{fl, AstConst::Null{}})
                  : new AstVarRef{fl, ownerClassp, it->second, VAccess::READ};
        return new AstAssign{fl, new AstVarRef{fl, ownerClassp, walkedVarp, VAccess::WRITE},
                             nonep};
    }
    // Local of ftaskp holding the VlRandomizeCall::Origin of the call, which takes it
    AstVar* newCallOriginLocalp(FileLine* fl, AstNodeFTask* ftaskp) {
        return newOnceLocalp(fl, ftaskp, "__VcallOrigin",
                             ftaskp->findBitDType(ORIGIN_WIDTH, ORIGIN_WIDTH, VSigning::UNSIGNED));
    }
    // Whether the call of the local originVarp of newCallOriginLocalp is by an object holding
    // the object, not by user code
    static AstNodeExpr* newMemberCalledp(FileLine* fl, AstVar* originVarp) {
        return new AstNeq{fl, new AstVarRef{fl, originVarp, VAccess::READ},
                          new AstConst{fl, AstConst::WidthedValue{}, ORIGIN_WIDTH, 0}};
    }
    // Local of ftaskp of type dtypep
    AstVar* newOnceLocalp(FileLine* fl, AstNodeFTask* ftaskp, const string& name,
                          AstNodeDType* dtypep) {
        AstVar* const varp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get(name), dtypep};
        varp->funcLocal(true);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        ftaskp->addDeclsp(varp);
        return varp;
    }
    // Whether funcp is a method whose callee guard takes a member call flag, see OnceGuard
    static bool takesMemberCall(const AstNodeFTask* ftaskp) {
        const string& name = ftaskp->name();
        return name == "randomize" || name == NOCB_RANDOMIZE_FUNC_NAME
               || name == PRE_RANDOMIZE_TASK_NAME || name == POST_RANDOMIZE_TASK_NAME
               || name == "__Vrandomize_null_pre" || name == "__Vrandomize_null_post";
    }
    // Whether the objects of classp may be objects of rand handles, so keep stamps
    bool isRandTarget(AstClass* classp) const {
        return !classp->isInterfaceClass() && m_randTargets.count(stampOwnerp(classp));
    }
    // Whether classp has rand class handles, or rand arrays of them
    static bool holdsRandHandles(const AstClass* classp) {
        return classp->existsMember([&](const AstClass*, const AstVar* varp) {
            if (!varp->rand().isRandomizable()) return false;
            const AstNodeDType* const elemDtp = RandomizeUtil::arrayElementDTypep(varp->dtypep());
            if (VN_IS(elemDtp, ClassRefDType)) return true;
            // Or in a rand struct, whose objects are randomized as members of an object of
            // classp, so in its call
            if (!VN_IS(elemDtp->skipRefp(), NodeUOrStructDType)) return false;
            std::vector<AstClass*> classps;
            addStructHandles(elemDtp, classps);
            return !classps.empty();
        });
    }
    // Whether a class of the hierarchy of classp has rand class handles, so a call through a
    // handle of classp may reach objects of rand handles
    bool familyHoldsRandHandles(AstClass* classp) {
        return classFamilyExists(stampOwnerp(classp), [](const AstClass* familyp) {
            return holdsRandHandles(familyp);
        });
    }
    template <typename T_Pred>
    bool classFamilyExists(AstClass* classp, const T_Pred& pred) {
        if (pred(classp)) return true;
        return std::any_of(m_derivedClasses[classp].begin(), m_derivedClasses[classp].end(),
                           [&](AstClass* derivedp) { return classFamilyExists(derivedp, pred); });
    }
    // Register a guard of a method of the objects of rand handles; of another class, of a
    // randomize() call (enter) through which such objects may be reached only
    void addOnceGuard(AstNodeFTask* ftaskp, AstClass* classp, OncePhase phase, bool take,
                      bool setStamp, bool restore, bool enter, AstVar* takenVarp = nullptr) {
        if (classp->isInterfaceClass()) return;
        if (!isRandTarget(classp)) {
            // No stamps, and no object holding the object calls it, so the member call flag is
            // not taken. Such a randomize() begins and ends a randomize() call only if objects of
            // its family hold rand handles, as before, so calls of user code in its callbacks
            // stay calls of their own
            if (enter && !familyHoldsRandHandles(classp)) enter = false;
            if (!enter) return;
            take = false;
            phase = OncePhase::NONE;
        }
        m_onceGuards.push_back({ftaskp, classp, phase, take, setStamp, restore, enter, takenVarp});
    }
    // Wrap the body of a method so that, called by an object holding the object (a flag
    // VlRandomizeCall::memberCall() sets before the call, which the method takes), it runs
    // only if its phase did not run yet in the outermost randomize() call, whose stamp it
    // takes; a call by user code always runs. A failed call restores the stamp it had, so an
    // object holding it randomizes it again in the call, and fails too (18.6.3).
    void applyOnceGuard(const OnceGuard& guard) {
        AstNodeFTask* const ftaskp = guard.m_ftaskp;
        FileLine* const fl = ftaskp->fileline();
        AstVar* const fvarp = ftaskp->fvarp();
        AstNodeStmt* const bodyp
            = ftaskp->stmtsp() ? ftaskp->stmtsp()->unlinkFrBackWithNext() : nullptr;
        AstVar* takenVarp = guard.m_takenVarp;
        if (guard.m_take && !takenVarp) takenVarp = newCallOriginLocalp(fl, ftaskp);
        if (takenVarp) {
            AstCExpr* const takep = new AstCExpr{
                fl, "static_cast<uint8_t>(VlRandomizeCall::takeOrigin())", ORIGIN_WIDTH};
            ftaskp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, takenVarp, VAccess::WRITE}, takep});
        }
        if (guard.m_enter && takenVarp) {
            // A call by an object holding the object keeps the call's stamps, so the objects
            // it reaches are randomized once in the call, see applyOncePerCall; whether it is
            // one is the flag the method took, not anything kept between methods
            ftaskp->addStmtsp(new AstIf{fl, newMemberCalledp(fl, takenVarp),
                                        new AstCStmt{fl, "VlRandomizeCall::enterMember();"},
                                        new AstCStmt{fl, "VlRandomizeCall::enter();"}});
        } else if (guard.m_enter) {
            ftaskp->addStmtsp(new AstCStmt{fl, "VlRandomizeCall::enter();"});
        }
        AstVar* const stampVarp
            = guard.m_phase != OncePhase::NONE
                  ? getCreateStampVar(guard.m_classp, oncePhaseName(guard.m_phase))
                  : nullptr;
        const auto stampRefp = [&](const VAccess& access) {
            return new AstVarRef{fl, VN_AS(stampVarp->user2p(), NodeModule), stampVarp, access};
        };
        AstNodeStmt* thenp = nullptr;
        AstVar* prevVarp = nullptr;
        if (stampVarp && guard.m_restore) {
            prevVarp = newOnceLocalp(fl, ftaskp, "__VprevStamp", ftaskp->findUInt64DType());
            thenp = new AstAssign{fl, new AstVarRef{fl, prevVarp, VAccess::WRITE},
                                  stampRefp(VAccess::READ)};
        }
        if (stampVarp && guard.m_setStamp) {
            // A call by user code keeps the stamp of a call it is in (VlRandomizeCall::keep)
            thenp = AstNode::addNextNull(thenp,
                                         newSetStampp(fl, stampRefp(VAccess::READWRITE), nullptr));
        }
        if (bodyp) thenp = AstNode::addNextNull(thenp, bodyp);
        if (prevVarp) {
            thenp = AstNode::addNextNull(
                thenp, new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, fvarp, VAccess::READ}},
                                 new AstAssign{fl, stampRefp(VAccess::WRITE),
                                               new AstVarRef{fl, prevVarp, VAccess::READ}}});
        }
        const auto newSuccessp = [&]() -> AstNodeStmt* {
            return fvarp ? new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                         new AstConst{fl, AstConst::WidthedValue{}, 32, 1}}
                         : nullptr;
        };
        AstNodeStmt* guardedp = thenp;
        if (takenVarp && stampVarp) {
            // Run unless called by an object holding the object (newMemberCalledp) whose stamp is
            // of this call. Also, an object whose randomization is in progress in a call
            // this call is in, from its pre-randomize phase to its post-randomize phase, as one
            // whose pre_randomize() calls randomize() of an object reaching it, is joined by this
            // call's walk: the guards succeed without randomizing it or calling its callbacks,
            // which the call in progress does (implementation-defined, IEEE 1800-2023 18.6 does
            // not define it). The mark is the stamp of the call, so a mark of a call no longer
            // in progress never joins (see VlRandomizeCall::joins). Only a call by an object
            // holding the object joins; a call by user code, as one of the object's own
            // callbacks, randomizes it as any call by user code. The pre-randomize phase marks
            // the object with this call unless a call this call is in still marks it: a call by
            // user code of the object's own callbacks then keeps the mark of the call in
            // progress, which its post guard does not clear
            AstVar* const inCallVarp = getCreateStampVar(guard.m_classp, "InCall");
            const auto inCallRefp = [&](const VAccess& access) {
                return new AstVarRef{fl, VN_AS(inCallVarp->user2p(), NodeModule), inCallVarp,
                                     access};
            };
            const bool pre = guard.m_phase == OncePhase::PRE;
            AstCExpr* const condp = new AstCExpr{
                fl, pre ? "VlRandomizeCall::runsPre(" : "VlRandomizeCall::runs(", 1};
            condp->add(newMemberCalledp(fl, takenVarp));
            condp->add(", ");
            condp->add(stampRefp(VAccess::READ));
            condp->add(", ");
            condp->add(inCallRefp(pre ? VAccess::READWRITE : VAccess::READ));
            condp->add(")");
            condp->dtypeSetBit();
            guardedp = new AstIf{fl, condp, thenp, newSuccessp()};
            if (guard.m_phase == OncePhase::POST) {
                AstCStmt* const unmarkp = new AstCStmt{fl, "VlRandomizeCall::unmarkInCall("};
                unmarkp->add(inCallRefp(VAccess::READWRITE));
                unmarkp->add(");");
                guardedp = AstNode::addNext(guardedp, static_cast<AstNodeStmt*>(unmarkp));
            }
        }
        if (guardedp) ftaskp->addStmtsp(guardedp);
        if (guard.m_enter) ftaskp->addStmtsp(new AstCStmt{fl, "VlRandomizeCall::exit();"});
    }
    // Wrap the body of a part of the basic randomization of classp so that it runs once per
    // randomize() call not made by an object holding the object, stamped by the first run; a
    // later run returns success
    void applyOncePerCall(const OncePerCall& once) {
        AstFunc* const funcp = once.m_funcp;
        FileLine* const fl = funcp->fileline();
        AstNodeStmt* const bodyp
            = funcp->stmtsp() ? funcp->stmtsp()->unlinkFrBackWithNext() : nullptr;
        AstVar* const stampVarp = getCreateStampVar(once.m_classp, once.m_what);
        const auto stampRefp = [&](const VAccess& access) {
            return new AstVarRef{fl, VN_AS(stampVarp->user2p(), NodeModule), stampVarp, access};
        };
        AstNodeStmt* const elsep
            = new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                            new AstConst{fl, AstConst::WidthedValue{}, 32, 1}};
        // A call by user code keeps the stamp of a call it is in (VlRandomizeCall::keep)
        funcp->addStmtsp(new AstIf{fl, newTakeStampp(fl, stampRefp(VAccess::READWRITE), nullptr),
                                   bodyp, elsep});
    }
    // After a successful solve of classp: its objects stamped, then the others randomized
    AstNodeStmt* newSolvedObjsp(FileLine* fl, AstClass* classp, AstVar* fvarp) {
        return AstNode::addNextNull(
            newSolvedStampsp(fl, classp),
            newBasicPartCallp(fl, classp, BASIC_RANDOMIZE_OBJS_FUNC_NAME, fvarp));
    }
    // The class of the objects of rand handle varp that newSolvedStampsp stamps, or nullptr
    AstClass* solvedStampClassp(const AstVar* varp) {
        const AstClassRefDType* const refDtp = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
        if (!refDtp || !varp->rand().isRandomizable() || !varp->globalConstrained())
            return nullptr;
        AstClass* const memberClassp = refDtp->classp();
        if (memberClassp->isInterfaceClass() || !isRandTarget(memberClassp)) return nullptr;
        return memberClassp;
    }
    // The task of classp stamping the objects of its rand handles as newSolvedStampsp does, and
    // theirs, each once: an object already stamped in the call had them stamped, by this walk or
    // by its own solve, so the code grows with the classes, not with the paths of handles, and a
    // cycle of objects ends
    AstTask* getCreateSolvedStampTask(AstClass* classp) {
        AstTask*& taskpr = m_solvedStampTasks[classp];
        if (taskpr) return taskpr;
        FileLine* const fl = classp->fileline();
        AstTask* const taskp = new AstTask{fl, "__VsolvedStamps"};
        taskpr = taskp;
        taskp->classMethod(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        classp->foreachMember([&](AstClass* const ownerp, AstVar* const varp) {
            AstClass* const memberClassp = solvedStampClassp(varp);
            if (!memberClassp) return;
            const RandomizeMode rmode = {.asUQuad = varp->user1()};
            if (rmode.usesMode) return;  // Then randomized through other handles too
            const auto newRefp = [&]() { return new AstVarRef{fl, ownerp, varp, VAccess::READ}; };
            AstVar* const stampVarp = getCreateStampVar(memberClassp, "rand");
            AstMemberRef* const stampRefp = new AstMemberRef{fl, newRefp(), stampVarp};
            stampRefp->access(VAccess::READWRITE);
            // A call by user code keeps the stamp of a call it is in (VlRandomizeCall::keep)
            AstNodeExpr* const condp
                = new AstLogAnd{fl, new AstNeq{fl, newRefp(), new AstConst{fl, AstConst::Null{}}},
                                newTakeStampp(fl, stampRefp, newRefp())};
            ++m_statSolvedStamps;
            taskp->addStmtsp(
                new AstIf{fl, condp, newSolvedStampCallp(fl, memberClassp, newRefp())});
        });
        return taskp;
    }
    // Statement calling the task of memberClassp stamping the objects of object objp
    AstNodeStmt* newSolvedStampCallp(FileLine* fl, AstClass* memberClassp, AstNodeExpr* objp) {
        AstTask* const taskp = getCreateSolvedStampTask(memberClassp);
        AstMethodCall* const callp = new AstMethodCall{fl, objp, taskp->name()};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Stamp the objects of the rand handles of classp, and theirs (getCreateSolvedStampTask),
    // that a successful solve of classp randomized, as their handles are selected through by
    // constraints, so a member call reaching one through another handle skips it
    AstNodeStmt* newSolvedStampsp(FileLine* fl, AstClass* classp) {
        AstNodeStmt* stmtsp = nullptr;
        classp->foreachMember([&](AstClass* ownerp, AstVar* const varp) {
            AstClass* const memberClassp = solvedStampClassp(varp);
            if (!memberClassp) return;
            const auto newRefp = [&]() { return new AstVarRef{fl, ownerp, varp, VAccess::READ}; };
            AstVar* const stampVarp = getCreateStampVar(memberClassp, "rand");
            AstMemberRef* const stampRefp = new AstMemberRef{fl, newRefp(), stampVarp};
            stampRefp->access(VAccess::READWRITE);
            // A call by user code keeps the stamp of a call it is in (VlRandomizeCall::keep)
            AstNodeStmt* thensp = newSetStampp(fl, stampRefp, newRefp());
            ++m_statSolvedStamps;
            AstNodeExpr* const objp = newRefp();
            thensp = AstNode::addNextNull(
                thensp, newSolvedStampCallp(fl, memberClassp, objp->cloneTree(false)));
            AstNodeStmt* const stmtp
                = new AstIf{fl, new AstNeq{fl, objp, new AstConst{fl, AstConst::Null{}}}, thensp};
            stmtsp = AstNode::addNext(stmtsp, wrapIfRandMode(classp, varp, stmtp));
        });
        return stmtsp;
    }
    // Add the classes of the class handles in the struct dtypep, its member structs and arrays
    static void addStructHandles(const AstNodeDType* dtypep, std::vector<AstClass*>& classps) {
        dtypep = dtypep->skipRefp();
        if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            classps.push_back(classRefp->classp());
        } else if (const AstNodeUOrStructDType* const structp
                   = VN_CAST(dtypep, NodeUOrStructDType)) {
            for (const AstMemberDType* memberp = structp->membersp(); memberp;
                 memberp = VN_AS(memberp->nextp(), MemberDType)) {
                addStructHandles(memberp->subDTypep(), classps);
            }
        } else if (dtypep->isNonPackedArray()) {
            addStructHandles(dtypep->subDTypep(), classps);
        }
    }
    // Whether classp extends or implements class ifacep, directly or not. Found once per class
    // and ifacep, as interface classes extending several can form diamonds, which have
    // exponentially many paths
    bool implementsIface(const AstClass* classp, const AstClass* ifacep) {
        const auto pair = m_implementsIface[ifacep].emplace(classp, false);
        if (!pair.second) return pair.first->second;
        bool implements = false;
        for (const AstClassExtends* extp = classp->extendsp(); extp && !implements;
             extp = VN_AS(extp->nextp(), ClassExtends)) {
            ++m_statIfaceSteps;
            implements = extp->classp() == ifacep || implementsIface(extp->classp(), ifacep);
        }
        // Not through pair: the recursion may have rehashed the map
        m_implementsIface[ifacep][classp] = implements;
        return implements;
    }
    // Get or create the method reading the being-randomized flag of an object of classp, pure
    // virtual in an interface class, which has no data members (IEEE 1800-2023 8.26)
    AstFunc* getCreateRandomizingGetter(AstClass* classp) {
        static constexpr const char* const name = "__VisRandomizing";
        if (AstFunc* const funcp = VN_CAST(m_memberMap.findMember(classp, name), Func)) {
            return funcp;
        }
        FileLine* const fl = classp->fileline();
        AstFunc* const funcp = new AstFunc{fl, name, classp->findBitDType()};
        funcp->classMethod(true);
        funcp->isVirtual(true);
        if (classp->isInterfaceClass()) {
            funcp->pureVirtual(true);
            m_randomizingIfaces.push_back(classp);
        } else {
            AstVar* const flagVarp = getCreateRandomizingVar(classp);
            funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                           new AstVarRef{fl, VN_AS(flagVarp->user2p(), NodeModule),
                                                         flagVarp, VAccess::READ}});
        }
        classp->addMembersp(funcp);
        m_memberMap.insert(classp, funcp);
        return funcp;
    }
    // Reference to the being-randomized flag of the object of rand handle varp
    AstNodeExpr* newRandomizingSelp(FileLine* fl, AstClass* ownerClassp, AstVar* varp,
                                    const VAccess& access) {
        AstClass* const memberClassp = VN_AS(varp->dtypep()->skipRefp(), ClassRefDType)->classp();
        if (memberClassp->baseMostClassp()->isInterfaceClass()) {
            AstFunc* const getterp = getCreateRandomizingGetter(memberClassp->baseMostClassp());
            AstMethodCall* const callp = new AstMethodCall{
                fl, new AstVarRef{fl, ownerClassp, varp, VAccess::READ}, getterp->name(), nullptr};
            callp->taskp(getterp);
            callp->dtypeFrom(getterp);
            return callp;
        }
        AstVar* const flagVarp = getCreateRandomizingVar(memberClassp);
        AstMemberRef* const selp
            = new AstMemberRef{fl, new AstVarRef{fl, ownerClassp, varp, VAccess::READ}, flagVarp};
        selp->access(access);
        return selp;
    }
    // Statement 'fvarp = fvarp & callp' of a basic randomization function
    static AstAssign* newBasicAndAssignp(FileLine* const fl, AstVar* const fvarp,
                                         AstNodeExpr* const callp) {
        return new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                             new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, callp}};
    }
    // Add to basic randomization function funcp of nodep 'fvar &= member.name()' of member
    // object memberVarp of ownerClassp, name being a randomize method
    void addBasicMemberCall(AstFunc* const funcp, AstClass* const nodep,
                            AstClass* const ownerClassp, AstVar* const memberVarp,
                            const bool inCycle, const std::string& name) {
        funcp->addStmtsp(
            newBasicMemberCallp(funcp, nodep, ownerClassp, memberVarp, inCycle, name));
    }
    // Add to basic randomization function funcp of nodep the pre-randomize phase of the object
    // of memberVarp of ownerClassp, solved in nodep's solve through a cycle of rand handles: an
    // object a pre_randomize() of the call put there after the phase passed the handle has its
    // own pre_randomize() called before it is randomized (IEEE 1800-2023 18.6.1), once per
    // call, by the guard of the phase
    void addCyclePreCall(AstFunc* const funcp, AstClass* const nodep, AstClass* const ownerClassp,
                         AstVar* const memberVarp) {
        FileLine* const fl = nodep->fileline();
        AstClass* const memberClassp
            = VN_AS(memberVarp->dtypep()->skipRefp(), ClassRefDType)->classp();
        AstTask* const prep = getCreatePhaseTask(memberClassp, PRE_RANDOMIZE_TASK_NAME);
        AstMethodCall* const callp = new AstMethodCall{
            fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::WRITE}, prep->name()};
        callp->taskp(prep);
        callp->dtypeSetVoid();
        AstNodeStmt* stmtsp = callp->makeStmt();
        if (takesMemberCall(prep)) stmtsp = AstNode::addNext(newMemberCallp(fl), stmtsp);
        AstNodeExpr* const condp = new AstLogAnd{
            fl,
            new AstNeq{fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ},
                       new AstConst{fl, AstConst::Null{}}},
            new AstNot{fl, newRandomizingSelp(fl, ownerClassp, memberVarp, VAccess::READ)}};
        funcp->addStmtsp(wrapIfRandMode(nodep, memberVarp, new AstIf{fl, condp, stmtsp}));
    }
    // The call of addBasicMemberCall, not added
    AstNodeStmt* newBasicMemberCallp(AstFunc* const funcp, AstClass* const nodep,
                                     AstClass* const ownerClassp, AstVar* const memberVarp,
                                     const bool inCycle, const std::string& name) {
        FileLine* const fl = nodep->fileline();
        AstClass* const memberClassp
            = VN_AS(memberVarp->dtypep()->skipRefp(), ClassRefDType)->classp();
        AstFunc* const memberFuncp
            = V3Randomize::newRandomizeFunc(m_memberMap, memberClassp, name);
        // A cycle of rand class handles makes the randomize functions recursive
        if (m_activeClasses.count(memberClassp)) memberFuncp->recursive(true);
        AstMethodCall* const callp = new AstMethodCall{
            fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::WRITE}, name};
        callp->taskp(memberFuncp);
        callp->dtypeFrom(memberFuncp);
        AstNodeExpr* condp
            = new AstNeq{fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ},
                         new AstConst{fl, AstConst::Null{}}};
        // Each object of a cycle is randomized once per call
        if (inCycle) {
            condp = new AstLogAnd{
                fl, condp,
                new AstNot{fl, newRandomizingSelp(fl, ownerClassp, memberVarp, VAccess::READ)}};
        }
        // Not of an interface class, which keeps no stamp
        if (name == BASIC_RANDOMIZE_FUNC_NAME && isRandTarget(memberClassp)) {
            condp = new AstLogAnd{fl, condp, newSolvedOnceCondp(fl, memberClassp, [&]() {
                                      return new AstVarRef{fl, ownerClassp, memberVarp,
                                                           VAccess::READ};
                                  })};
        }
        AstNodeStmt* stmtsp = newBasicAndAssignp(fl, funcp->fvarp(), callp);
        AstVar* walkedVarp = nullptr;
        if (takesMemberCall(memberFuncp)) {
            AstNodeStmt* const markp = newMemberCallp(fl);
            // The phases of the object reach it through this handle; only an object whose
            // randomize() takes the origin may have its post phase left
            if (name == "randomize" && isRandTarget(memberClassp)) {
                m_solverp->noteWalkCall(memberClassp, markp);
                if (inCycle) walkedVarp = getCreateWalkedVarp(ownerClassp, memberVarp);
            }
            stmtsp = AstNode::addNext(markp, stmtsp);
        }
        // So is the object of a cycle merged into the solve, randomized with no callback, whose
        // post_randomize() the post-randomize phase calls (see mergedReachingHandle)
        if (inCycle && name == NOCB_RANDOMIZE_FUNC_NAME
            && mergedReachingHandle(memberVarp, nodep)) {
            walkedVarp = getCreateWalkedVarp(ownerClassp, memberVarp);
        }
        AstNodeStmt* resetp = nullptr;
        if (walkedVarp) {
            stmtsp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                new AstAssign{fl, new AstVarRef{fl, ownerClassp, walkedVarp, VAccess::WRITE},
                              new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}},
                stmtsp);
            // Null unless this call's walk reaches the object
            resetp = new AstAssign{fl, new AstVarRef{fl, ownerClassp, walkedVarp, VAccess::WRITE},
                                   new AstConst{fl, AstConst::Null{}}};
        }
        // An object of a class merged by its own class is stamped by the outermost call when its
        // basic randomization runs, so another handle holding it, also around a cycle, does not
        // run it again in the call (see applyOncePerCall)
        AstIf* const ifp = new AstIf{fl, condp, stmtsp};
        return AstNode::addNextNull<AstNodeStmt, AstNodeStmt>(
            resetp, wrapIfRandMode(nodep, memberVarp, ifp));
    }
    // The task of classp walking the objects of its rand class handles, see
    // RandDispatch::findJointSolves
    AstTask* getCreateReachTask(AstClass* const classp) {
        AstTask*& taskpr = m_reachTasks[classp];
        if (taskpr) return taskpr;
        FileLine* const fl = classp->fileline();
        AstTask* const taskp = new AstTask{fl, "__VreachObjs"};
        taskpr = taskp;
        taskp->classMethod(true);
        taskp->isVirtual(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        classp->foreachMember([&](AstClass* const ownerClassp, AstVar* const memberVarp) {
            if (isJointHandle(memberVarp)) {
                taskp->addStmtsp(newReachMemberp(fl, classp, ownerClassp, memberVarp));
            }
        });
        return taskp;
    }
    // Statement of classp reaching the object of its rand class handle memberVarp, of
    // ownerClassp, then walking its objects if it is reached first
    AstNodeStmt* newReachMemberp(FileLine* const fl, AstClass* const classp,
                                 AstClass* const ownerClassp, AstVar* const memberVarp) {
        AstTask* const walkp = getCreateReachTask(RandDispatch::randHandleClassp(memberVarp));
        AstNodeExpr* const nonNullp
            = new AstNeq{fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ},
                         new AstConst{fl, AstConst::Null{}}};
        nonNullp->dtypeSetBit();
        AstCExpr* const reachp = new AstCExpr{fl};
        reachp->dtypeSetBit();
        reachp->add("VlRandomizeCall::reach(&*");
        reachp->add(new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ});
        reachp->add(")");
        AstNodeExpr* const condp = new AstLogAnd{fl, nonNullp, reachp};
        condp->dtypeSetBit();
        AstMethodCall* const callp = new AstMethodCall{
            fl, new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}, walkp->name(), nullptr};
        callp->taskp(walkp);
        callp->dtypeSetVoid();
        return wrapIfRandMode(classp, memberVarp, new AstIf{fl, condp, callp->makeStmt()});
    }
    // The function of classp randomizing and merging into the randomizer __Vinto, at the
    // path __Vpath, the objects of its rand class handles, of a solve of all the objects an
    // object's handles reach (see newJointRandp)
    AstFunc* getCreateJointObjsFunc(AstClass* const classp) {
        AstFunc*& funcpr = m_jointObjsFuncs[classp];
        if (funcpr) return funcpr;
        FileLine* const fl = classp->fileline();
        AstFunc* const funcp = V3Randomize::newRandomizeFunc(m_memberMap, classp, "__VjointObjs");
        funcpr = funcp;
        AstVar* const intop = new AstVar{fl, VVarType::MEMBER, "__Vinto",
                                         classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        intop->direction(VDirection::REF);
        AstVar* const pathp
            = new AstVar{fl, VVarType::MEMBER, "__Vpath", classp->findStringDType()};
        pathp->direction(VDirection::INPUT);
        pathp->solverText(true);
        for (AstVar* const varp : {intop, pathp}) {
            varp->funcLocal(true);
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            funcp->addDeclsp(varp);
        }
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                       new AstConst{fl, AstConst::WidthedValue{}, 32, 1}});
        classp->foreachMember([&](AstClass* const ownerClassp, AstVar* const memberVarp) {
            if (!isJointHandle(memberVarp)) return;
            const auto newPathp = [&]() {
                AstNodeExpr* const namep = new AstConcatN{
                    fl, new AstVarRef{fl, pathp, VAccess::READ},
                    new AstConst{fl, AstConst::String{}, "." + memberVarp->name()}};
                namep->dtypeSetString();
                return namep;
            };
            funcp->addStmtsp(newJointMemberp(
                fl, classp, ownerClassp, memberVarp, funcp->fvarp(),
                [&]() { return new AstVarRef{fl, intop, VAccess::READWRITE}; }, newPathp));
        });
        return funcp;
    }
    // Whether the object of memberVarp is walked by __VreachObjs and __VjointObjs: a rand
    // class handle, not an array of them nor an interface class handle, which points into an
    // object; no such object is solved with others (see RandDispatch::findJointSolves)
    static bool isJointHandle(const AstVar* const memberVarp) {
        const AstClass* const memberClassp = RandDispatch::randHandleClassp(memberVarp);
        return memberClassp && !memberClassp->isInterfaceClass();
    }
    // Statements randomizing, in a solve of all the objects an object's handles reach (see
    // newJointRandp), the object of the rand class handle memberVarp, of ownerClassp, taken
    // for the solve: its members randomized by its own randomize() as such, then merging it
    // into the randomizer newIntop() at the path newPathp() if its class has constraints, then
    // the objects of its handles; clearing fvarp if a randomization fails
    AstNodeStmt* newJointTakenp(FileLine* const fl, AstClass* const ownerClassp,
                                AstVar* const memberVarp, AstVar* const fvarp,
                                const std::function<AstNodeExpr*()>& newIntop,
                                const std::function<AstNodeExpr*()>& newPathp) {
        AstClass* const memberClassp = RandDispatch::randHandleClassp(memberVarp);
        const auto newRefp
            = [&]() { return new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}; };
        const auto newCallp = [&](AstNodeFTask* const ftaskp, AstArg* const argsp) {
            AstMethodCall* const callp = new AstMethodCall{fl, newRefp(), ftaskp->name(), argsp};
            callp->taskp(ftaskp);
            callp->dtypeFrom(ftaskp);
            return callp;
        };
        AstNodeStmt* takenp = nullptr;
        const std::vector<const char*> parts
            = basicRandSplit(memberClassp)
                  ? std::vector<const char*>{BASIC_RANDOMIZE_VARS_FUNC_NAME,
                                             BASIC_RANDOMIZE_ELEMS_FUNC_NAME}
                  : std::vector<const char*>{BASIC_RANDOMIZE_FUNC_NAME};
        for (const char* const name : parts) {
            takenp = AstNode::addNext(
                takenp, newBasicAndAssignp(fl, fvarp,
                                           newCallp(V3Randomize::newRandomizeFunc(
                                                        m_memberMap, memberClassp, name),
                                                    nullptr)));
        }
        if (m_dispatch.jointMerges(memberClassp)) {
            takenp
                = AstNode::addNext(takenp, m_solverp->newJointMergep(fl, newRefp(), memberClassp,
                                                                     newIntop(), newPathp()));
        }
        AstArg* const argsp = new AstArg{fl, "", newIntop()};
        argsp->addNext(new AstArg{fl, "", newPathp()});
        return AstNode::addNext(
            takenp,
            newBasicAndAssignp(fl, fvarp, newCallp(getCreateJointObjsFunc(memberClassp), argsp)));
    }
    // Statement of classp walking, in a solve of all the objects an object's handles reach
    // (see newJointRandp), the object of its rand class handle memberVarp, of ownerClassp,
    // once: randomizing the members of the object randomized by its own randomize() as such,
    // merging it into the randomizer newIntop() at the path newPathp() if its class has
    // constraints, else only giving it the stamp of the call, as solved by the constraints of
    // classp; then those of its handles; clearing fvarp if a randomization fails
    AstNodeStmt* newJointMemberp(FileLine* const fl, AstClass* const classp,
                                 AstClass* const ownerClassp, AstVar* const memberVarp,
                                 AstVar* const fvarp,
                                 const std::function<AstNodeExpr*()>& newIntop,
                                 const std::function<AstNodeExpr*()>& newPathp) {
        AstClass* const memberClassp = RandDispatch::randHandleClassp(memberVarp);
        const auto newRefp
            = [&]() { return new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}; };
        const auto newCallp = [&](AstNodeFTask* const ftaskp, AstArg* const argsp) {
            AstMethodCall* const callp = new AstMethodCall{fl, newRefp(), ftaskp->name(), argsp};
            callp->taskp(ftaskp);
            callp->dtypeFrom(ftaskp);
            return callp;
        };
        const auto newStampp = [&](const char* const callName) -> AstNodeExpr* {
            if (!isRandTarget(memberClassp)) return nullptr;
            AstMemberRef* const stampRefp
                = new AstMemberRef{fl, newRefp(), getCreateStampVar(memberClassp, "rand")};
            stampRefp->access(VAccess::READWRITE);
            AstCExpr* const callp = new AstCExpr{fl};
            callp->dtypeSetBit();
            callp->add(std::string{"VlRandomizeCall::"} + callName + "(");
            callp->add(stampRefp);
            callp->add(")");
            return callp;
        };
        AstNodeStmt* thensp = nullptr;
        if (!memberVarp->globalConstrained()) {
            // Randomized by its own randomize() otherwise, but for the objects of its handles
            // walked here
            AstNodeStmt* const takenp
                = newJointTakenp(fl, ownerClassp, memberVarp, fvarp, newIntop, newPathp);
            // Not again if randomized in the call already
            AstNodeExpr* const takep = newStampp("jointTake");
            thensp = takep ? new AstIf{fl, takep, takenp} : takenp;
        } else {
            if (AstNodeExpr* const markp = newStampp("jointMark")) {
                AstCExpr* const stmtp = VN_AS(markp, CExpr);
                stmtp->dtypeSetVoid();
                thensp = new AstStmtExpr{fl, stmtp};
            }
            AstArg* const argsp = new AstArg{fl, "", newIntop()};
            argsp->addNext(new AstArg{fl, "", newPathp()});
            thensp = AstNode::addNextNull(
                thensp, newBasicAndAssignp(fl, fvarp,
                                           newCallp(getCreateJointObjsFunc(memberClassp), argsp)));
        }
        AstNodeExpr* const nonNullp
            = new AstNeq{fl, newRefp(), new AstConst{fl, AstConst::Null{}}};
        nonNullp->dtypeSetBit();
        AstCExpr* const visitp = new AstCExpr{fl};
        visitp->dtypeSetBit();
        visitp->add("VlRandomizeCall::jointVisit(&*");
        visitp->add(newRefp());
        visitp->add(")");
        AstNodeExpr* const condp = new AstLogAnd{fl, nonNullp, visitp};
        condp->dtypeSetBit();
        return wrapIfRandMode(classp, memberVarp, new AstIf{fl, condp, thensp});
    }
    // The randomization, in objsFuncp of nodep, of the objects of its rand class handles
    // jointps, of their classes, each randomized by its own randomize() separatep, unless one
    // object is reached along two of them: then they and all the objects they reach are
    // solved in one solve (IEEE 1800-2023 18.4), each merged by its own class, with the basic
    // randomization of each run once. As by its own randomize(), an object is randomized
    // there once per call (see applyOnceGuard).
    AstNodeStmt* newJointRandp(FileLine* const fl, AstClass* const nodep, AstFunc* const objsFuncp,
                               const std::vector<std::pair<AstClass*, AstVar*>>& jointps,
                               AstNodeStmt* const separatep) {
        makeJointTasks();
        AstVar* const fvarp = objsFuncp->fvarp();
        AstNodeStmt* const walkp = new AstCStmt{fl, "VlRandomizeCall::reachBegin();"};
        for (const auto& pair : jointps) {
            walkp->addNext(newReachMemberp(fl, nodep, pair.first, pair.second));
        }
        AstNodeStmt* beginp = nullptr;
        AstNodeStmt* endp = nullptr;
        AstVar* const jointVarp = m_solverp->newJointRandomizerp(nodep, fvarp, beginp, endp);
        AstNodeStmt* const jointp = new AstCStmt{fl, "VlRandomizeCall::jointBegin();"};
        jointp->addNext(beginp);
        for (const auto& pair : jointps) {
            AstVar* const memberVarp = pair.second;
            jointp->addNext(newJointMemberp(
                fl, nodep, pair.first, memberVarp, fvarp,
                [&]() {
                    return new AstVarRef{fl, VN_AS(jointVarp->user2p(), NodeModule), jointVarp,
                                         VAccess::READWRITE};
                },
                [&]() { return new AstConst{fl, AstConst::String{}, memberVarp->name()}; }));
        }
        // After the basic randomization, whose values the solve overrides
        jointp->addNext(endp);
        AstCExpr* const endCallp = new AstCExpr{fl};
        endCallp->dtypeSetVoid();
        endCallp->add("VlRandomizeCall::jointEnd(");
        endCallp->add(new AstVarRef{fl, fvarp, VAccess::READ});
        endCallp->add(")");
        jointp->addNext(new AstStmtExpr{fl, endCallp});
        AstCExpr* const twicep = new AstCExpr{fl, "VlRandomizeCall::reachEnd()", 1};
        twicep->dtypeSetBit();
        walkp->addNext(new AstIf{fl, twicep, jointp, separatep});
        return walkp;
    }
    // A rand class handle of an OwnJoin, see addOwnJoin
    struct OwnTaken final {
        AstVar* memberVarp;  // The handle
        AstClass* ownerClassp;  // Its class
        AstVar* takenVarp;  // Whether its object is taken for the solve in the call
    };
    // A new local flag of a randomize() function of classp, named from name
    AstVar* newOwnFlagp(FileLine* const fl, AstClass* const classp, const char* const name) {
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get(name), classp->findBitDType()};
        varp->funcLocal(true);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        return varp;
    }
    // Statement setting the flag varp to value
    static AstNodeStmt* newOwnFlagSetp(FileLine* const fl, AstVar* const varp, bool value) {
        return new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                             new AstConst{fl, AstConst::BitTrue{}, value}};
    }
    // Statements merging into the randomizer genp the objects of takens taken (see addOwnJoin),
    // clearing fvarp if a randomization fails
    AstNodeStmt* newOwnMergesp(FileLine* const fl, const std::vector<OwnTaken>& takens,
                               AstVar* const fvarp, AstVar* const genp) {
        AstNodeStmt* stmtsp = nullptr;
        for (const OwnTaken& taken : takens) {
            AstNodeStmt* const mergep = newJointTakenp(
                fl, taken.ownerClassp, taken.memberVarp, fvarp,
                [&]() {
                    return new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp,
                                         VAccess::READWRITE};
                },
                [&]() { return new AstConst{fl, AstConst::String{}, taken.memberVarp->name()}; });
            stmtsp = AstNode::addNext(
                stmtsp, new AstIf{fl, new AstVarRef{fl, taken.takenVarp, VAccess::READ}, mergep});
        }
        return stmtsp;
    }
    // Statements of nodep walking the objects of its handles globalps and takens, then, if an
    // object is reached twice, setting ownVarp, beginning a joint solve and taking the
    // objects of takens not randomized in the call already (see addOwnJoin)
    AstNodeStmt* newOwnTakesp(FileLine* const fl, AstClass* const nodep,
                              const std::vector<std::pair<AstClass*, AstVar*>>& globalps,
                              const std::vector<OwnTaken>& takens, AstVar* const ownVarp) {
        AstNodeStmt* const stmtsp = newOwnFlagSetp(fl, ownVarp, false);
        for (const OwnTaken& taken : takens) {
            stmtsp->addNext(newOwnFlagSetp(fl, taken.takenVarp, false));
        }
        stmtsp->addNext(new AstCStmt{fl, "VlRandomizeCall::reachBegin();"});
        for (const auto& pair : globalps) {
            stmtsp->addNext(newReachMemberp(fl, nodep, pair.first, pair.second));
        }
        for (const OwnTaken& taken : takens) {
            stmtsp->addNext(newReachMemberp(fl, nodep, taken.ownerClassp, taken.memberVarp));
        }
        AstNodeStmt* const takesp = newOwnFlagSetp(fl, ownVarp, true);
        takesp->addNext(new AstCStmt{fl, "VlRandomizeCall::jointBegin();"});
        for (const OwnTaken& taken : takens) {
            const auto newRefp = [&]() {
                return new AstVarRef{fl, taken.ownerClassp, taken.memberVarp, VAccess::READ};
            };
            AstNodeExpr* const nonNullp
                = new AstNeq{fl, newRefp(), new AstConst{fl, AstConst::Null{}}};
            nonNullp->dtypeSetBit();
            AstMemberRef* const stampRefp = new AstMemberRef{
                fl, newRefp(),
                getCreateStampVar(RandDispatch::randHandleClassp(taken.memberVarp), "rand")};
            stampRefp->access(VAccess::READWRITE);
            AstCExpr* const takep = new AstCExpr{fl};
            takep->dtypeSetBit();
            takep->add("VlRandomizeCall::jointVisit(&*");
            takep->add(newRefp());
            takep->add(") && VlRandomizeCall::jointTake(");
            takep->add(stampRefp);
            takep->add(")");
            AstNodeExpr* const condp = new AstLogAnd{fl, nonNullp, takep};
            condp->dtypeSetBit();
            takesp->addNext(
                wrapIfRandMode(nodep, taken.memberVarp,
                               new AstIf{fl, condp, newOwnFlagSetp(fl, taken.takenVarp, true)}));
        }
        AstCExpr* const twicep = new AstCExpr{fl, "VlRandomizeCall::reachEnd()", 1};
        twicep->dtypeSetBit();
        stmtsp->addNext(new AstIf{fl, twicep, takesp});
        return stmtsp;
    }
    // Solve in the solve of nodep, by its randomize() randomizep, the objects of its rand class
    // handles ownJoin.memberps, each randomized by its own randomize() otherwise, when the
    // objects of those and of the handles its constraints read, ownJoin.globalps, reach an
    // object twice: as the solve solves the objects it reads, an object they share would be
    // solved again after it, or the other way round (IEEE 1800-2023 18.4). They are taken in
    // beginp, before the objects of its handles are randomized, so are not randomized there,
    // then merged after the setup of its constraints, and so are the objects of their handles
    // not randomized in the call already, as by newJointRandp.
    void addOwnJoin(FileLine* const fl, AstClass* const nodep, AstFunc* const randomizep,
                    const RandDispatch::OwnJoin& ownJoin, AstBegin* const beginp) {
        makeJointTasks();
        std::unordered_map<const AstVar*, AstClass*> ownerps;
        nodep->foreachMember(
            [&](AstClass* const classp, AstVar* const varp) { ownerps.emplace(varp, classp); });
        const auto ownerOf = [&](AstVar* const memberVarp) {
            const auto it = ownerps.find(memberVarp);
            UASSERT_OBJ(it != ownerps.end(), memberVarp,
                        "Joined handle not a member of the class");
            return it->second;
        };
        AstVar* const fvarp = randomizep->fvarp();
        AstVar* const ownVarp = newOwnFlagp(fl, nodep, "__VownJoined");
        // Those of classes keeping stamps
        std::vector<OwnTaken> takens;
        for (AstVar* const memberVarp : ownJoin.memberps) {
            if (!isRandTarget(RandDispatch::randHandleClassp(memberVarp))) continue;
            takens.push_back(
                OwnTaken{memberVarp, ownerOf(memberVarp), newOwnFlagp(fl, nodep, "__VownTaken")});
        }
        const bool added
            = !takens.empty()
              && m_solverp->addSetupMerges(
                  nodep, randomizep, new AstVarRef{fl, ownVarp, VAccess::READ},
                  [&](AstVar* const genp) { return newOwnMergesp(fl, takens, fvarp, genp); });
        if (!added) {
            VL_DO_DANGLING(ownVarp->deleteTree(), ownVarp);
            for (const OwnTaken& taken : takens) taken.takenVarp->deleteTree();
            VL_DO_DANGLING(beginp->unlinkFrBack()->deleteTree(), beginp);
            return;
        }
        randomizep->addDeclsp(ownVarp);
        for (const OwnTaken& taken : takens) randomizep->addDeclsp(taken.takenVarp);
        std::vector<std::pair<AstClass*, AstVar*>> globalps;
        for (AstVar* const memberVarp : ownJoin.globalps) {
            globalps.emplace_back(ownerOf(memberVarp), memberVarp);
        }
        beginp->addStmtsp(newOwnTakesp(fl, nodep, globalps, takens, ownVarp));
        // After the basic randomization, whose parts of the objects it solves run once
        AstCExpr* const endCallp = new AstCExpr{fl};
        endCallp->dtypeSetVoid();
        endCallp->add("VlRandomizeCall::jointEnd(");
        endCallp->add(new AstVarRef{fl, fvarp, VAccess::READ});
        endCallp->add(")");
        randomizep->addStmtsp(new AstIf{fl, new AstVarRef{fl, ownVarp, VAccess::READ},
                                        new AstStmtExpr{fl, endCallp}});
    }
    // Create the tasks walking the objects of rand class handles of all the classes whose
    // objects such a solve reaches, as of a derived class's objects too
    void makeJointTasks() {
        if (m_jointTasksMade) return;
        m_jointTasksMade = true;
        std::vector<AstClass*> classps;
        v3Global.rootp()->foreach([&](AstClass* const classp) {
            if (m_dispatch.jointReaches(classp)) classps.push_back(classp);
        });
        for (AstClass* const classp : classps) {
            getCreateReachTask(classp);
            getCreateJointObjsFunc(classp);
        }
    }
    // Run each part of the basic randomization of an object of a class whose objects joint
    // solves reach once in such a solve, see RandDispatch::findJointSolves
    void addBasicOnceGuards(AstNetlist* const netlistp) {
        netlistp->foreach([&](AstClass* const classp) {
            if (!m_dispatch.jointReaches(classp)) return;
            int part = 0;
            for (const char* const name :
                 {BASIC_RANDOMIZE_FUNC_NAME, BASIC_RANDOMIZE_VARS_FUNC_NAME,
                  BASIC_RANDOMIZE_ELEMS_FUNC_NAME}) {
                ++part;
                AstFunc* const funcp = VN_CAST(m_memberMap.findMember(classp, name), Func);
                if (!funcp || !funcp->stmtsp()) continue;
                FileLine* const fl = funcp->fileline();
                AstNode* const bodyp = funcp->stmtsp()->unlinkFrBackWithNext();
                AstCExpr* const oncep = new AstCExpr{
                    fl, "VlRandomizeCall::basicOnce(this, " + std::to_string(part) + ")", 1};
                oncep->dtypeSetBit();
                AstNodeStmt* const elsep
                    = new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                    new AstConst{fl, AstConst::WidthedValue{}, 32, 1}};
                funcp->addStmtsp(new AstIf{fl, oncep, VN_AS(bodyp, NodeStmt), elsep});
            }
        });
    }
    // Whether the basic randomization of classp is split, see addBasicRandomizeBody: a class of
    // its hierarchy has a rand array of handles, a rand member object randomized by its own
    // randomize(), or a globally constrained one of a cycle or whose class is split. A hierarchy
    // is split as a whole, so a call through a base class handle reaches the parts of its class.
    bool basicRandSplit(AstClass* const classp) {
        AstClass* const rootp = classp->baseMostClassp();
        // Emplaced first, as a guard against recursion, which only a cycle of rand handles
        // could cause, but such a member is not recursed into
        const auto pair = m_basicRandSplit.emplace(rootp, false);
        if (!pair.second) return pair.first->second;
        const bool split = hasSplitMember(rootp);
        m_basicRandSplit[rootp] = split;
        return split;
    }
    // Whether a constraint of classp, a global constraint owner, reads an object of a class that
    // its member objects not solved by it, or the objects they hold, may be: then it reads their
    // values, so it randomizes them before its solve; otherwise after, as their constraints may
    // read its own variables (IEEE 1800-2023 18.5.8)
    bool constraintsReadMemberObjs(AstClass* const classp) {
        std::unordered_set<const AstClass*> reachable;
        classp->foreachMember([&](AstClass*, AstVar* const varp) {
            if (!varp->rand().isRandomizable() || varp->globalConstrained()) return;
            if (AstClass* const memberClassp = randHandleClassp(varp)) {
                addRandReachable(memberClassp, reachable);
            }
        });
        if (reachable.empty()) return false;
        // The classes of the handles that may hold such objects
        std::unordered_set<const AstClass*> handleClasses;
        for (const AstClass* const reachp : reachable) addWithBases(reachp, handleClasses);
        const auto readsReachable = [&](const AstMemberRef* refp) {
            const AstClassRefDType* const refDtp
                = VN_CAST(refp->fromp()->dtypep()->skipRefp(), ClassRefDType);
            return refDtp && handleClasses.count(refDtp->classp());
        };
        bool reads = false;
        classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
            reads = reads || constrp->exists(readsReachable);
        });
        return reads;
    }
    // The class of the objects of rand class handle or array of handles varp, or nullptr
    static AstClass* randHandleClassp(const AstVar* const varp) {
        if (const AstClassRefDType* const refDtp
            = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType)) {
            return refDtp->classp();
        }
        return RandomizeUtil::isClassHandleArray(varp) ? handleArrayClassp(varp) : nullptr;
    }
    // Add classp and the classes it extends or implements, directly or not
    static void addWithBases(const AstClass* const classp,
                             std::unordered_set<const AstClass*>& classesr) {
        if (!classesr.insert(classp).second) return;
        for (const AstClassExtends* const extendsp : classp->extendspList()) {
            addWithBases(extendsp->classp(), classesr);
        }
    }
    // Add classp, the classes derived from it, and those of the objects their rand handles hold
    void addRandReachable(AstClass* const classp,
                          std::unordered_set<const AstClass*>& reachabler) {
        if (!reachabler.insert(classp).second) return;
        for (AstClass* const derivedp : m_derivedClasses[classp]) {
            addRandReachable(derivedp, reachabler);
        }
        classp->foreachMember([&](AstClass*, AstVar* const varp) {
            if (!varp->rand().isRandomizable()) return;
            if (AstClass* const memberClassp = randHandleClassp(varp)) {
                addRandReachable(memberClassp, reachabler);
            }
        });
    }
    // Whether randomize() of classp copies its random variables first and assigns them back if
    // the call fails (IEEE 1800-2023 18.6.3), as a member object may fail after the solve: its
    // basic randomization is split, or a class of its hierarchy has a rand unpacked struct
    // holding a class handle, whose object the basic randomization randomizes after the solve
    bool restoresOnFailure(AstClass* const classp) {
        if (classp->isInterfaceClass()) return false;
        if (basicRandSplit(classp)) return true;
        AstClass* const rootp = classp->baseMostClassp();
        const auto it = m_structHandleClasses.find(rootp);
        if (it != m_structHandleClasses.end()) return it->second;
        return m_structHandleClasses[rootp] = hasStructHandleMember(rootp);
    }
    // Whether classp, or a class derived from it, declares a rand member holding a class handle
    // in a rand member of an unpacked struct
    bool hasStructHandleMember(AstClass* const classp) {
        for (AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
            const AstVar* const memberVarp = VN_CAST(itemp, Var);
            if (memberVarp && memberVarp->rand().isRandomizable()
                && structHoldsHandle(memberVarp->dtypep())) {
                return true;
            }
        }
        const auto& derivedps = m_derivedClasses[classp];
        return std::any_of(derivedps.begin(), derivedps.end(),
                           [&](AstClass* derivedp) { return hasStructHandleMember(derivedp); });
    }
    // Whether dtypep, or the elements of an array of it, is an unpacked struct with a rand
    // member holding a class handle
    static bool structHoldsHandle(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
        const AstStructDType* const structp = VN_CAST(dtypep, StructDType);
        if (!structp || structp->packed()) return false;
        for (const AstMemberDType* memberp = structp->membersp(); memberp;
             memberp = VN_AS(memberp->nextp(), MemberDType)) {
            if (!memberp->rand().isRandomizable()) continue;
            const AstNodeDType* subp = memberp->subDTypep()->skipRefp();
            while (subp->isNonPackedArray()) subp = subp->subDTypep()->skipRefp();
            if (VN_IS(subp, ClassRefDType) || structHoldsHandle(subp)) return true;
        }
        return false;
    }
    // Whether classp, or a class derived from it, declares a member splitting basicRandSplit
    bool hasSplitMember(AstClass* const classp) {
        for (AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
            const AstVar* const memberVarp = VN_CAST(itemp, Var);
            if (!memberVarp || !memberVarp->rand().isRandomizable()) continue;
            if (RandomizeUtil::isClassHandleArray(memberVarp)) return true;
            const AstClassRefDType* const classRefp
                = VN_CAST(memberVarp->dtypep()->skipRefp(), ClassRefDType);
            if (!classRefp) continue;
            // One of the class's own type is a member of a cycle, see mergedReachingHandle
            if (classRefp->classp() == classp && !mergedReachingHandle(memberVarp, classp)) {
                continue;
            }
            if (!memberVarp->globalConstrained() || inRandHandleCycle(memberVarp, classp)
                || basicRandSplit(classRefp->classp())) {
                return true;
            }
        }
        for (AstClass* const derivedp : m_derivedClasses[classp]) {
            if (hasSplitMember(derivedp)) return true;
        }
        return false;
    }
    // 'fvarp &= <the basic randomization part name of classp>()'
    AstNodeStmt* newBasicPartCallp(FileLine* const fl, AstClass* const classp,
                                   const char* const name, AstVar* const fvarp) {
        return newBasicAndAssignp(
            fl, fvarp,
            new AstFuncRef{fl, V3Randomize::newRandomizeFunc(m_memberMap, classp, name)});
    }
    // The function of classp randomizing, after a solve setting the members of the objects of
    // its rand arrays of handles that its constraints read, those objects further (see
    // addSolvedElems); called after classp's own solve, and by an object of a class holding an
    // array of objects of classp after its own
    AstFunc* getCreateSolvedElemsFunc(AstClass* const classp) {
        AstFunc* funcp = VN_CAST(
            m_memberMap.findMember(classp, BASIC_RANDOMIZE_SOLVED_ELEMS_FUNC_NAME), Func);
        if (funcp) return funcp;
        funcp = V3Randomize::newRandomizeFunc(m_memberMap, classp,
                                              BASIC_RANDOMIZE_SOLVED_ELEMS_FUNC_NAME);
        FileLine* const fl = classp->fileline();
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                       new AstConst{fl, AstConst::WidthedValue{}, 32, 1}});
        return funcp;
    }
    // Whether the rand member memberVarp is an array of handles that the constraints of its
    // class read, so a solve of the class, or of an object holding an object of it, sets the
    // members of its objects, randomized further after it (see addSolvedElems): of a class in a
    // cycle of rand handles, or of a class holding arrays of handles itself
    bool hasSolvedElems(const AstVar* const memberVarp) {
        if (!RandomizeUtil::isClassHandleArray(memberVarp)) return false;
        // Also one that only the constraints of an object holding objects of the class read
        if (!m_solverp->constraintReadps().count(memberVarp)) return false;
        AstClass* const elemClassp = handleArrayClassp(memberVarp);
        return classInRandHandleCycle(elemClassp)
               || elemClassp->existsMember([&](const AstClass*, const AstVar* varp) {
                      return varp->rand().isRandomizable()
                             && RandomizeUtil::isClassHandleArray(varp);
                  });
    }
    // Of such an array memberVarp of ownerClassp, a member of classp, in the function of classp
    // (getCreateSolvedElemsFunc): an object of a class in a cycle randomizes itself, once a
    // call, by its own constraints too, and the objects it holds, which it keeps for the
    // post-randomize phase; the solve that set its members then sets them back. An object of
    // another class has its own such arrays so randomized.
    void addSolvedElems(FileLine* fl, AstClass* classp, AstClass* ownerClassp,
                        AstVar* memberVarp) {
        AstClass* const elemClassp = handleArrayClassp(memberVarp);
        AstFunc* const funcp = getCreateSolvedElemsFunc(classp);
        AstFunc* const partp = classInRandHandleCycle(elemClassp)
                                   ? V3Randomize::newRandomizeFunc(m_memberMap, elemClassp,
                                                                   NOCB_RANDOMIZE_FUNC_NAME)
                                   : getCreateSolvedElemsFunc(elemClassp);
        AstVarRef* const refp = new AstVarRef{fl, ownerClassp, memberVarp, VAccess::WRITE};
        AstNodeStmt* loopp = createArrayForeachLoop(
            fl, memberVarp->dtypep()->skipRefp(), refp,
            [&](AstNodeExpr* elemp) {
                AstMethodCall* const callp
                    = new AstMethodCall{fl, elemp->cloneTree(false), partp->name()};
                callp->taskp(partp);
                callp->dtypeFrom(partp);
                return static_cast<AstNodeStmt*>(new AstIf{
                    fl,
                    new AstNeq{fl, elemp->cloneTree(false), new AstConst{fl, AstConst::Null{}}},
                    newBasicAndAssignp(fl, funcp->fvarp(), callp)});
            },
            elemModeVarp(memberVarp));
        if (!refp->backp()) VL_DO_DANGLING(refp->deleteTree(), refp);
        // Objects of a cycle that its own randomization walks, for the post-randomize phase,
        // which takes them as that walk keeps them (see m_walkedVarps)
        if (!isSolved(classp, memberVarp) && classInRandHandleCycle(elemClassp)
            && isRandTarget(elemClassp)) {
            AstVar* const walkedVarp = getCreateWalkedVarp(ownerClassp, memberVarp);
            loopp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                new AstAssign{fl, new AstVarRef{fl, ownerClassp, walkedVarp, VAccess::WRITE},
                              new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ}},
                loopp);
        }
        funcp->addStmtsp(wrapIfRandMode(classp, memberVarp, loopp));
    }
    // Randomize the rand members of the objects of the array of handles memberVarp of classp
    // that the solve of an object holding the array does not set, objects and arrays, into
    // funcp, the part of the basic randomization run where the solve keeps its solution (see
    // addBasicRandomizeBody)
    AstNodeStmt* newElemObjectsRandp(FileLine* fl, AstClass* classp, AstVar* memberVarp,
                                     AstFunc* funcp) {
        AstClass* const elemClassp = handleArrayClassp(memberVarp);
        VL_RESTORER(m_elemPart);
        m_elemPart = ElemPart::NOCB;
        AstVarRef* const refp = new AstVarRef{fl, classp, memberVarp, VAccess::WRITE};
        AstNodeStmt* const loopp = createArrayForeachLoop(
            fl, memberVarp->dtypep()->skipRefp(), refp,
            [&](AstNodeExpr* elemp) {
                AstNodeStmt* stmtsp = nullptr;
                elemClassp->foreachMember([&](AstClass* ownerClassp, AstVar* const elemMemberp) {
                    if (!elemMemberp->rand().isRandomizable()) return;
                    if (elemMemberp->lifetime().isStatic()) return;
                    const AstNodeDType* const dtypep = elemMemberp->dtypep()->skipRefp();
                    if (!VN_IS(dtypep, ClassRefDType) && !dtypep->isNonPackedArray()) return;
                    // An array that a constraint reads is not randomized here
                    if (!VN_IS(dtypep, ClassRefDType)
                        && m_solverp->constraintReadps().count(elemMemberp)) {
                        return;
                    }
                    AstMemberRef* const memberRefp
                        = new AstMemberRef{fl, elemp->cloneTree(false), elemMemberp};
                    memberRefp->access(VAccess::WRITE);
                    AstNodeStmt* stmtp = newRandStmtsp(fl, memberRefp, nullptr, funcp->fvarp());
                    if (!memberRefp->backp()) VL_DO_DANGLING(memberRefp->deleteTree(), memberRefp);
                    if (!stmtp) return;
                    // The objects of an array of a cycle randomized, for the post-randomize
                    // phase of the object holding it, as its own randomization keeps them (see
                    // m_walkedVarps)
                    if (RandomizeUtil::isClassHandleArray(elemMemberp)
                        && classInRandHandleCycle(handleArrayClassp(elemMemberp))
                        && isRandTarget(handleArrayClassp(elemMemberp))) {
                        AstVar* const walkedVarp = getCreateWalkedVarp(ownerClassp, elemMemberp);
                        AstMemberRef* const walkedRefp
                            = new AstMemberRef{fl, elemp->cloneTree(false), walkedVarp};
                        walkedRefp->access(VAccess::WRITE);
                        stmtp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                            new AstAssign{
                                fl, walkedRefp,
                                new AstMemberRef{fl, elemp->cloneTree(false), elemMemberp}},
                            stmtp);
                    }
                    // As the member's rand_mode in the object, if it has one
                    const RandomizeMode rmode = {.asUQuad = elemMemberp->user1()};
                    if (rmode.usesMode) {
                        AstDynArraySel* const modep = new AstDynArraySel{
                            fl,
                            new AstMemberRef{fl, elemp->cloneTree(false),
                                             RandModeVars::randModeVarp(elemClassp)},
                            new AstConst{fl, rmode.index}};
                        modep->dtypeSetUInt32();
                        stmtp = new AstIf{fl, modep, stmtp};
                    }
                    stmtsp = AstNode::addNext(stmtsp, stmtp);
                });
                if (!stmtsp) return static_cast<AstNodeStmt*>(nullptr);
                return static_cast<AstNodeStmt*>(new AstIf{
                    fl,
                    new AstNeq{fl, elemp->cloneTree(false), new AstConst{fl, AstConst::Null{}}},
                    stmtsp});
            },
            elemModeVarp(memberVarp));
        if (!refp->backp()) VL_DO_DANGLING(refp->deleteTree(), refp);
        return wrapIfRandMode(classp, memberVarp,
                              new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), loopp, false});
    }
    // Whether the solve of an object of classp sets its variable varp
    bool isSolved(const AstClass* const classp, const AstVar* const varp) const {
        const auto it = m_solvedps.find(classp);
        return it != m_solvedps.end() && it->second.count(varp);
    }
    // Build __VBasicRand. If split (basicRandSplit), it is __VBasicRandVars, __VBasicRandElems
    // then __VBasicRandObjs.
    void addBasicRandomizeBody(AstFunc* const basicRandomizep, AstClass* const nodep,
                               AstVar* randModeVarp) {
        m_solvedps[nodep] = m_solverp->solvedVars(nodep);
        // __VBasicRandVars runs no callback, __VBasicRandElems the randomization of the objects
        // the solve may constrain (__VBasicRandElemsFailPre the pre_randomize of those of a
        // cycle), __VBasicRandObjs that of the others, __VBasicRandObjsPre the pre_randomize of
        // those of a cycle. The pre-randomize phase calls that of the others.
        UINFO(9, "addBasicRTB " << nodep);
        FileLine* const fl = nodep->fileline();
        const bool split = basicRandSplit(nodep);
        const auto newPartp = [&](const char* const name) {
            return split ? V3Randomize::newRandomizeFunc(m_memberMap, nodep, name) : nullptr;
        };
        AstFunc* const varsFuncp
            = split ? newPartp(BASIC_RANDOMIZE_VARS_FUNC_NAME) : basicRandomizep;
        AstFunc* const elemsFuncp = newPartp(BASIC_RANDOMIZE_ELEMS_FUNC_NAME);
        AstFunc* const objsFuncp = newPartp(BASIC_RANDOMIZE_OBJS_FUNC_NAME);
        AstFunc* const objsPreFuncp = newPartp(BASIC_RANDOMIZE_OBJS_PRE_FUNC_NAME);
        AstFunc* const elemsFailPreFuncp = newPartp(BASIC_RANDOMIZE_ELEMS_FAIL_PRE_FUNC_NAME);
        const std::array<AstFunc*, 5> partFuncps{varsFuncp, elemsFuncp, objsFuncp, objsPreFuncp,
                                                 elemsFailPreFuncp};
        for (AstFunc* const funcp : partFuncps) {
            if (!funcp) continue;
            funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                           new AstConst{fl, AstConst::WidthedValue{}, 32, 1}});
        }
        // An object of a class merged into the solve by its own class may be reached by several
        // handles, and by several routes, in one call: each part randomizing it runs once per
        // call, so the call is linear in the objects, not in the paths to them. Only of a class
        // whose objects may be objects of rand handles, whose randomize() begins a call (see
        // addOnceGuard)
        if (m_dispatch.isMerged(nodep) && isRandTarget(nodep)) {
            m_oncePerCallFuncps.push_back(
                {varsFuncp, nodep, split ? "BasicRandVars" : "BasicRand"});
            if (elemsFuncp) m_oncePerCallFuncps.push_back({elemsFuncp, nodep, "BasicRandElems"});
            if (objsFuncp) m_oncePerCallFuncps.push_back({objsFuncp, nodep, "BasicRandObjs"});
            // And those a failed solve runs, around a cycle too
            if (objsPreFuncp) {
                m_oncePerCallFuncps.push_back({objsPreFuncp, nodep, "BasicRandObjsPre"});
            }
            if (elemsFailPreFuncp) {
                m_oncePerCallFuncps.push_back({elemsFailPreFuncp, nodep, "BasicRandElemsFailPre"});
            }
        }
        if (split) {
            basicRandomizep->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, basicRandomizep->fvarp(), VAccess::WRITE},
                              new AstFuncRef{fl, varsFuncp}});
            for (AstFunc* const funcp : {elemsFuncp, objsFuncp}) {
                basicRandomizep->addStmtsp(
                    newBasicAndAssignp(fl, basicRandomizep->fvarp(), new AstFuncRef{fl, funcp}));
            }
        }
        AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(nodep, "new"), NodeFTask);
        UASSERT_OBJ(newp, nodep, "No new() in class");
        // The handles whose objects may be solved in one solve (see newJointRandp)
        const std::vector<AstVar*>* const jointMembersp = m_dispatch.jointMembers(nodep);
        AstBegin* jointBlockp = nullptr;
        bool solvedElems = false;  // Has a function of addSolvedElems
        nodep->foreachMember([&](AstClass* classp, AstVar* memberVarp) {
            if (!memberVarp->rand().isRandomizable()) return;
            // Of the objects of an array of handles handled in constraints, the solve sets only
            // the value members
            if (isSolved(nodep, memberVarp) && RandomizeUtil::isClassHandleArray(memberVarp)
                && !classInRandHandleCycle(handleArrayClassp(memberVarp))) {
                elemsFuncp->addStmtsp(newElemObjectsRandp(fl, classp, memberVarp, elemsFuncp));
            }
            if (hasSolvedElems(memberVarp)) {
                addSolvedElems(fl, nodep, classp, memberVarp);
                solvedElems = true;
            }
            const RandomizeMode randMode = {.asUQuad = memberVarp->user1()};
            if (randMode.usesMode
                && !memberVarp->rand().isRand()) {  // Not randomizable by default
                AstDynArraySel* const setp = new AstDynArraySel{
                    nodep->fileline(),
                    new AstVarRef{fl, VN_AS(randModeVarp->user2p(), NodeModule), randModeVarp,
                                  VAccess::WRITE},
                    new AstConst{nodep->fileline(), randMode.index}};
                setp->dtypeSetUInt32();
                newp->addStmtsp(new AstAssign{fl, setp, new AstConst{fl, 0}});
            }
            if (isSolved(nodep, memberVarp)) {
                // Handled in constraints, but for the objects of class handles in it
                addSolvedHandleRandStmts(varsFuncp, classp, memberVarp);
                return;
            }
            const AstNodeDType* const dtypep = memberVarp->dtypep()->skipRefp();
            if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
                // The object of a handle merged into this solve by its own class (see
                // RandDispatch), also through a cycle of handles, is solved with this object
                const bool merged = mergedReachingHandle(memberVarp, nodep);
                if (merged && !m_dispatch.reachesItself(classRefp->classp())) {
                    ++m_statDerivedMerged;
                }
                if (classRefp->classp() == nodep && !merged) {
                    const std::string why = m_dispatch.unmergedWhy(nodep);
                    memberVarp->v3warn(E_UNSUPPORTED,
                                       "Unsupported: random member variable with the "
                                       "type of the containing class"
                                           << (why.empty() ? "" : ", " + why));
                    return;
                }
                // An object reached through a cycle of rand handles may need its own
                // constraints, which global constraints do not clone around the cycle
                const bool inCycle = inRandHandleCycle(memberVarp, nodep);
                const bool basicOnly = memberVarp->globalConstrained() && (!inCycle || merged);
                // Randomized without its callbacks, its phase called by this object's
                if (inCycle && merged && (basicOnly || !memberVarp->globalConstrained())) {
                    addCyclePreCall(basicOnly ? varsFuncp : objsFuncp, nodep, classp, memberVarp);
                }
                if (basicOnly && basicRandSplit(classRefp->classp())) {
                    for (AstFunc* const funcp : partFuncps) {
                        addBasicMemberCall(funcp, nodep, classp, memberVarp, inCycle,
                                           funcp->name());
                    }
                } else if (basicOnly) {
                    addBasicMemberCall(varsFuncp, nodep, classp, memberVarp, inCycle,
                                       BASIC_RANDOMIZE_FUNC_NAME);
                } else if (memberVarp->globalConstrained()) {
                    // A globally constrained member of a cycle is solved too
                    addBasicMemberCall(elemsFuncp, nodep, classp, memberVarp, inCycle,
                                       "randomize");
                    addBasicMemberCall(
                        elemsFailPreFuncp, nodep, classp, memberVarp, inCycle,
                        getCreateRandomizeNullFunc(classRefp->classp(), NullPhase::PRE)->name());
                } else if (!inCycle && jointMembersp
                           && std::find(jointMembersp->begin(), jointMembersp->end(), memberVarp)
                                  != jointMembersp->end()) {
                    // Where the first is, randomized with the others (see newJointRandp)
                    if (!jointBlockp) {
                        jointBlockp
                            = new AstBegin{fl, m_uniqueNames.get("__VjointBlock"), nullptr, false};
                        objsFuncp->addStmtsp(jointBlockp);
                    }
                } else if (!inCycle || merged) {
                    // Its pre-randomize phase is called by this object's, and its
                    // post-randomize phase once the whole call succeeded (IEEE 1800-2023
                    // 18.6.3), also of an object merged into the solve, see
                    // mergedReachingHandle
                    addBasicMemberCall(objsFuncp, nodep, classp, memberVarp, inCycle,
                                       NOCB_RANDOMIZE_FUNC_NAME);
                } else {
                    addBasicMemberCall(objsFuncp, nodep, classp, memberVarp, inCycle, "randomize");
                    // The pre_randomize of the object and of its rand objects, as randomize()
                    AstFunc* const prep
                        = getCreateRandomizeNullFunc(classRefp->classp(), NullPhase::PRE);
                    addBasicMemberCall(objsPreFuncp, nodep, classp, memberVarp, inCycle,
                                       prep->name());
                }
            } else {
                AstVar* const randcVarp = newRandcVarsp(memberVarp, nodep, classp);
                const bool handles = RandomizeUtil::isClassHandleArray(memberVarp);
                // The objects of an array of handles have their pre-randomize phase in this
                // object's, unless of a cycle, whose pre_randomize is called if it fails
                const bool inCycle
                    = handles && classInRandHandleCycle(handleArrayClassp(memberVarp));
                if (inCycle) {
                    VL_RESTORER(m_nullPhase);
                    m_nullPhase = NullPhase::PRE;
                    AstNodeStmt* const prep = newMemberRandStmtsp(
                        fl, memberVarp, new AstVarRef{fl, classp, memberVarp, VAccess::READ},
                        nullptr, elemsFailPreFuncp->fvarp());
                    elemsFailPreFuncp->addStmtsp(wrapIfRandMode(
                        nodep, memberVarp,
                        new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), prep, false}));
                }
                VL_RESTORER(m_elemPart);
                if (handles && !inCycle) m_elemPart = ElemPart::NOCB;
                AstVarRef* const refp
                    = new AstVarRef{memberVarp->fileline(), classp, memberVarp, VAccess::WRITE};
                AstFunc* const funcp = handles ? elemsFuncp : varsFuncp;
                AstNodeStmt* stmtp
                    = newMemberRandStmtsp(fl, memberVarp, refp, randcVarp, funcp->fvarp());
                // The objects of an array of a cycle the walk randomizes, for the
                // post-randomize phase, see m_walkedVarps
                if (inCycle && isRandTarget(handleArrayClassp(memberVarp))) {
                    AstVar* const walkedVarp = getCreateWalkedVarp(classp, memberVarp);
                    stmtp = AstNode::addNext<AstNodeStmt, AstNodeStmt>(
                        new AstAssign{fl, new AstVarRef{fl, classp, walkedVarp, VAccess::WRITE},
                                      new AstVarRef{fl, classp, memberVarp, VAccess::READ}},
                        stmtp);
                }
                AstNodeStmt* blockp
                    = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), stmtp, false};
                // Elements check the array's rand_mode themselves, unless they are objects
                if (handles) blockp = wrapIfRandMode(nodep, memberVarp, blockp);
                funcp->addStmtsp(blockp);
            }
        });
        // After the solve, inside keeping its solution (see addSolvedElems)
        if (solvedElems) {
            varsFuncp->addStmtsp(newBasicPartCallp(
                fl, nodep, BASIC_RANDOMIZE_SOLVED_ELEMS_FUNC_NAME, varsFuncp->fvarp()));
        }
        // Once the members are walked, as the function may be added to a class walked
        if (jointBlockp) {
            AstClass* const rootp = jointRootp(nodep);
            AstFuncRef* const callp = new AstFuncRef{fl, getCreateJointRandFunc(rootp)};
            if (rootp != nodep) callp->classOrPackagep(rootp);
            jointBlockp->addStmtsp(newBasicAndAssignp(fl, objsFuncp->fvarp(), callp));
        }
    }
    // The class whose function randomizes the objects of the rand class handles of classp solved
    // in one solve when they reach an object twice (see getCreateJointRandFunc): the base-most
    // class of those with the same handles so solved, as theirs, so their objects run one copy
    AstClass* jointRootp(AstClass* const classp) const {
        const std::vector<AstVar*>& memberps = *m_dispatch.jointMembers(classp);
        const std::set<const AstVar*> memberSet{memberps.begin(), memberps.end()};
        AstVar* const modeVarp = RandModeVars::randModeVarp(classp);
        AstClass* rootp = classp;
        while (rootp->extendsp()) {
            AstClass* const basep = rootp->extendsp()->classp();
            const std::vector<AstVar*>* const baseMembersp = m_dispatch.jointMembers(basep);
            if (!baseMembersp || RandModeVars::randModeVarp(basep) != modeVarp) break;
            if (std::set<const AstVar*>{baseMembersp->begin(), baseMembersp->end()} != memberSet) {
                break;
            }
            rootp = basep;
        }
        return rootp;
    }
    // The function of rootp randomizing the objects of its rand class handles solved in one
    // solve when they reach an object twice (see newJointRandp), else each by its own
    // randomize()
    AstFunc* getCreateJointRandFunc(AstClass* const rootp) {
        AstFunc*& funcpr = m_jointRandFuncs[rootp];
        if (funcpr) return funcpr;
        FileLine* const fl = rootp->fileline();
        AstFunc* const funcp
            = V3Randomize::newRandomizeFunc(m_memberMap, rootp, "__VjointRand", false);
        funcpr = funcp;
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                       new AstConst{fl, AstConst::WidthedValue{}, 32, 1}});
        const std::vector<AstVar*>& memberps = *m_dispatch.jointMembers(rootp);
        const std::unordered_set<const AstVar*> memberSet{memberps.begin(), memberps.end()};
        std::vector<std::pair<AstClass*, AstVar*>> jointps;
        AstNodeStmt* separatep = nullptr;
        rootp->foreachMember([&](AstClass* const ownerClassp, AstVar* const memberVarp) {
            if (!memberSet.count(memberVarp)) return;
            // Not of a cycle of rand class handles, see RandDispatch::findJointSolves
            separatep = AstNode::addNextNull(
                separatep, newBasicMemberCallp(funcp, rootp, ownerClassp, memberVarp, false,
                                               NOCB_RANDOMIZE_FUNC_NAME));
            jointps.emplace_back(ownerClassp, memberVarp);
        });
        funcp->addStmtsp(newJointRandp(fl, rootp, funcp, jointps, separatep));
        return funcp;
    }

    // Call setting the modes of the static constraints of the object fromp, or this if nullptr,
    // of classp to onRefp, see getCreateStaticModesTask
    AstNodeStmt* newStaticModesSetp(FileLine* const fl, AstClass* const classp,
                                    AstNodeExpr* const fromp, AstVarRef* const onRefp) {
        AstTask* const taskp = getCreateStaticModesTask(classp);
        AstNodeExpr* objp;
        if (fromp) {
            objp = fromp->cloneTree(false);
        } else {
            AstClassRefDType* const refDTypep = new AstClassRefDType{fl, classp, nullptr};
            v3Global.rootp()->typeTablep()->addTypesp(refDTypep);
            objp = new AstThisRef{fl, refDTypep};
        }
        AstArg* const argsp = new AstArg{fl, "", onRefp->cloneTree(false)};
        if (const int width = replaceableNameIds(baseMostClassOf(classp)).size()) {
            // No name is seen yet
            AstVar* const seenVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vseen"),
                             classp->findBitDType(width, width, VSigning::UNSIGNED)};
            seenVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            seenVarp->noSubst(true);
            addTempVarsp(seenVarp);
            m_stmtp->addHereThisAsNext(
                new AstAssign{fl, new AstVarRef{fl, seenVarp, VAccess::WRITE},
                              new AstConst{fl, AstConst::WidthedValue{}, width, 0}});
            argsp->addNext(new AstArg{fl, "", new AstVarRef{fl, seenVarp, VAccess::READWRITE}});
        }
        AstMethodCall* const callp = new AstMethodCall{fl, objp, taskp->name(), argsp};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Evaluate a mode-call operand once before the generated mode loop.
    AstVarRef* makeModeTempRefp(AstNodeExpr* const exprp) {
        FileLine* const flp = exprp->fileline();
        AstVar* const varp
            = new AstVar{flp, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vmode"), exprp->dtypep()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        varp->noSubst(true);
        addTempVarsp(varp);
        AstVarRef* const refp = new AstVarRef{flp, varp, VAccess::READ};
        exprp->replaceWith(refp);
        m_stmtp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE}, exprp});
        return refp;
    }
    // Creates a lvalue reference to the randomize mode var. Called by visit(AstNodeFTaskRef*)
    AstNodeExpr* makeModeAssignLhs(FileLine* const fl, AstClass* const classp,
                                   AstNodeExpr* const fromp, AstVar* const modeVarp) {
        // For static constraint mode vars, always use VarRef (not MemberRef).
        // At this point V3Class hasn't run yet, so user2p may be nullptr.
        // Generate VarRef with classp as module; V3Scope will update varScopep later
        // when the variable is moved to the class package.
        if (modeVarp->lifetime().isStatic()) {
            // Hint owning class so V3Scope resolves from derived call sites.
            if (fromp) VL_DO_DANGLING(fromp->unlinkFrBack()->deleteTree(), fromp);
            return new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp,
                                 VAccess::WRITE};
        } else if (classp == m_modp && !fromp) {
            // An implicit receiver refers to the current object.
            return new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp,
                                 VAccess::WRITE};
        } else {
            AstMemberRef* const memberRefp = new AstMemberRef{fl, fromp->unlinkFrBack(), modeVarp};
            memberRefp->access(VAccess::WRITE);
            return memberRefp;
        }
    }
    // Reference to the rand mode mask of the object a mode variable reference selects
    static AstNodeExpr* makeModeMaskRef(const AstNodeExpr* const modeRefp,
                                        AstVar* const maskVarp) {
        FileLine* const fl = modeRefp->fileline();
        if (const AstMemberRef* const memberRefp = VN_CAST(modeRefp, MemberRef)) {
            AstMemberRef* const maskRefp
                = new AstMemberRef{fl, memberRefp->fromp()->cloneTree(false), maskVarp};
            maskRefp->access(VAccess::READ);
            return maskRefp;
        }
        UASSERT_OBJ(VN_IS(modeRefp, VarRef), modeRefp, "Unexpected rand mode reference");
        return new AstVarRef{fl, VN_AS(maskVarp->user2p(), NodeModule), maskVarp, VAccess::READ};
    }
    // Replace the node with an assignment to the mode variable. Called by visit(AstNodeFTaskRef*)
    void replaceWithModeAssign(AstNodeFTaskRef* const ftaskRefp, AstNode* const receiverp,
                               AstNodeExpr* const lhsp) {
        replaceWithModeAssignAndAppend(ftaskRefp, receiverp, lhsp, nullptr);
    }
    // Append BEFORE swap; backp()/nextp() unreliable after replaceWith.
    void replaceWithModeAssignAndAppend(AstNodeFTaskRef* const ftaskRefp, AstNode* const receiverp,
                                        AstNodeExpr* const lhsp, AstNode* const appendStmtp,
                                        AstNodeExpr* const maskp = nullptr) {
        FileLine* const fl = ftaskRefp->fileline();
        if (ftaskRefp->argsp()) {
            UASSERT_OBJ(VN_IS(ftaskRefp->backp(), StmtExpr), ftaskRefp, "Should be a statement");
            AstNodeExpr* const rhsp = ftaskRefp->argsp()->exprp()->unlinkFrBack();
            AstNode* newStmtp = nullptr;
            if (receiverp) {
                // Called on a rand member variable/constraint. Set the variable/constraint's
                // mode
                const RandomizeMode rmode = {.asUQuad = receiverp->user1()};
                UASSERT_OBJ(rmode.usesMode, ftaskRefp, "Failed to set usesMode");
                AstDynArraySel* const setp
                    = new AstDynArraySel{fl, lhsp, new AstConst{fl, rmode.index}};
                setp->dtypeSetUInt32();
                newStmtp = new AstAssign{fl, setp, rhsp};
            } else {
                // For rand_mode: Called on 'this' or a non-rand class instance.
                // For constraint_mode: Called on a class instance.
                // Set the rand mode of all members
                newStmtp = makeModeSetLoop(fl, lhsp, rhsp, m_ftaskp, nullptr, maskp);
            }
            if (appendStmtp) newStmtp->addNext(appendStmtp);
            m_stmtp->replaceWith(newStmtp);
            VL_DO_CLEAR(pushDeletep(m_stmtp), m_stmtp = nullptr);
        } else {
            UASSERT_OBJ(receiverp, ftaskRefp, "Should have receiver");
            UASSERT_OBJ(!appendStmtp, ftaskRefp, "Append path requires arg-form rand_mode");
            // A $strobe or $monitor in a class displays from a static process, which has no
            // object to read the mode of (V3Assert reports the other non-static reads)
            const AstDisplay* const displayp = VN_CAST(m_stmtp, Display);
            const AstVarRef* const modeRefp = VN_CAST(lhsp, VarRef);
            if (displayp && VN_IS(m_modp, Class) && modeRefp
                && !modeRefp->varp()->lifetime().isStatic()
                && (displayp->displayType() == VDisplayType::DT_STROBE
                    || displayp->displayType() == VDisplayType::DT_MONITOR)) {
                ftaskRefp->v3warn(E_UNSUPPORTED,
                                  "Unsupported: " << displayp->verilogKwd()
                                                  << " of non-static class method call "
                                                  << ftaskRefp->prettyNameQ() << ".");
                VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
                ftaskRefp->replaceWith(new AstConst{fl, 0});
                VL_DO_DANGLING(pushDeletep(ftaskRefp), ftaskRefp);
                return;
            }
            const RandomizeMode rmode = {.asUQuad = receiverp->user1()};
            UASSERT_OBJ(rmode.usesMode, ftaskRefp, "Failed to set usesMode");
            // A read of the mode, not a write
            if (AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef)) {
                refp->access(VAccess::READ);
            } else if (AstMemberRef* const refp = VN_CAST(lhsp, MemberRef)) {
                refp->access(VAccess::READ);
            }
            const AstVarRef* const staticRefp = VN_CAST(lhsp, VarRef);
            AstNodeExpr* getp;
            if (staticRefp && staticRefp->varp()->lifetime().isStatic()) {
                getp = RandModeVars::newStaticModeReadp(fl, staticRefp->varp(), rmode.index);
                VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
            } else {
                getp = new AstDynArraySel{fl, lhsp, new AstConst{fl, rmode.index}};
                getp->dtypeSetUInt32();
            }
            ftaskRefp->replaceWith(getp);
            VL_DO_DANGLING(pushDeletep(ftaskRefp), ftaskRefp);
        }
    };

    // Statement clearing the element modes of array varp, of objp, or nullptr if none
    AstNodeStmt* newElemModeClearp(FileLine* const fl, AstNodeExpr* const objp,
                                   AstVar* const varp) {
        AstVar* const modeVarp = elemModeVarp(varp);
        if (!modeVarp) return nullptr;
        AstNodeExpr* const modesp = RandomizeUtil::newMemberRefp(fl, objp, modeVarp);
        modesp->foreach([](AstVarRef* varrefp) { varrefp->access(VAccess::WRITE); });
        AstCMethodHard* const clearp
            = new AstCMethodHard{fl, modesp, VCMethod::ASSOC_CLEAR, nullptr};
        clearp->dtypeSetVoid();
        return clearp->makeStmt();
    }
    // Make reference refp, a VarRef or MemberRef, refer to varp instead
    static void retargetMemberRef(AstNodeExpr* const refp, AstVar* const varp) {
        if (AstVarRef* const varrefp = VN_CAST(refp, VarRef)) {
            varrefp->varp(varp);
        } else {
            VN_AS(refp, MemberRef)->varp(varp);
        }
        refp->name(varp->name());
        refp->dtypep(varp->dtypep());
    }
    // Replace an array element's rand_mode() call with an access to the array's element modes
    void replaceWithElemModeAccess(AstNodeFTaskRef* const nodep, AstNodeExpr* const fromp,
                                   AstVar* const arrVarp) {
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* indexp;
        AstNodeExpr* modesp;  // Reached the same way as the array
        if (AstArraySel* const arraySelp = VN_CAST(fromp, ArraySel)) {
            indexp = arraySelp->bitp()->unlinkFrBack();
            modesp = arraySelp->fromp()->unlinkFrBack();
        } else {
            AstNodeSel* const selp = VN_AS(fromp, NodeSel);  // DynArraySel or QueueSel
            indexp = selp->bitp()->unlinkFrBack();
            modesp = selp->fromp()->unlinkFrBack();
        }
        retargetMemberRef(modesp, elemModeVarp(arrVarp));
        if (nodep->argsp()) {
            UASSERT_OBJ(VN_IS(nodep->backp(), StmtExpr), nodep, "Should be a statement");
            // The modes are written, the handles leading to them are only read
            if (AstMemberRef* const memberRefp = VN_CAST(modesp, MemberRef)) {
                memberRefp->access(VAccess::WRITE);
            } else {
                VN_AS(modesp, VarRef)->access(VAccess::WRITE);
            }
            AstNodeExpr* const onp = nodep->argsp()->exprp()->unlinkFrBack();
            AstAssocSel* const setp = new AstAssocSel{fl, modesp, indexp};
            setp->dtypeSetBit();
            AstNodeExpr* const offp
                = new AstEq{fl, onp, new AstConst{fl, AstConst::WidthedValue{}, onp->width(), 0}};
            m_stmtp->replaceWith(new AstAssign{fl, setp, offp});
            VL_DO_CLEAR(pushDeletep(m_stmtp), m_stmtp = nullptr);
            return;
        }
        const RandomizeMode randMode = {.asUQuad = arrVarp->user1()};
        AstNodeExpr* const slotsp = randMode.usesMode ? modesp->cloneTreePure(false) : nullptr;
        AstAssocSel* const atp = new AstAssocSel{fl, modesp, indexp};
        atp->dtypeSetUInt32();
        AstNodeExpr* onp = new AstXor{fl, new AstConst{fl, 1}, atp};
        onp->dtypeSetUInt32();
        if (slotsp) {  // Also off while the whole array is
            retargetMemberRef(slotsp, RandModeVars::randModeVarp(VN_AS(arrVarp->user2p(), Class)));
            AstDynArraySel* const slotp
                = new AstDynArraySel{fl, slotsp, new AstConst{fl, randMode.index}};
            slotp->dtypeSetUInt32();
            onp = new AstAnd{fl, slotp, onp};
            onp->dtypeSetUInt32();
        }
        nodep->replaceWith(onp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // Wrap obj.randomize() with null guard: (obj != null) ? obj.randomize() : 0
    // IEEE 1800 requires randomize() on null handle to return 0.
    // Uses user4() to prevent re-wrapping during iterateChildren.
    void wrapRandomizeCallWithNullGuard(AstNodeFTaskRef* nodep) {
        AstMethodCall* const callp = VN_CAST(nodep, MethodCall);
        if (!callp) return;
        if (callp->user4SetOnce()) return;
        FileLine* const fl = callp->fileline();
        VNRelinker relinker;
        callp->unlinkFrBack(&relinker);
        // The target is used twice, so evaluate one with side effects into a temporary
        AstAssign* assignp = nullptr;
        if (!callp->fromp()->isPure()) {
            AstVar* const varp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vobj"),
                                            callp->fromp()->dtypep()};
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            addTempVarsp(varp);
            assignp = new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                    callp->fromp()->unlinkFrBack()};
            callp->fromp(new AstVarRef{fl, varp, VAccess::READ});
        }
        AstNodeExpr* const checkp
            = new AstNeq{fl, callp->fromp()->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
        AstNodeExpr* newp = new AstCond{fl, checkp, callp, new AstConst{fl, 0}};
        if (assignp) newp = new AstExprStmt{fl, assignp, newp};
        relinker.relink(newp);
    }

    // Evaluate the target of the call, which has side effects, once into a temporary ahead of
    // the statement, and use the temporary also for the copies of the target in the arguments
    void evalTargetOnce(AstMethodCall* const callp) {
        FileLine* const fl = callp->fileline();
        AstNodeExpr* const fromp = callp->fromp();
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vobj"), fromp->dtypep()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        addTempVarsp(varp);
        for (AstArg* const argp : callp->argspList()) {
            for (AstNodeExpr* exprp = argp->exprp(); exprp; exprp = getFromp(exprp)) {
                if (!V3Randomize::isRandomizeTarget(exprp, fromp)) continue;
                exprp->replaceWith(new AstVarRef{fl, varp, VAccess::READ});
                VL_DO_DANGLING(pushDeletep(exprp), exprp);
                break;
            }
        }
        m_stmtp->addHereThisAsNext(
            new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, fromp->unlinkFrBack()});
        callp->fromp(new AstVarRef{fl, varp, VAccess::READ});
    }

    // Handle inline random variable control. After this, the randomize() call has no args
    // Lower the argument list of a randomize() call, and collect the variables it names
    // Return whether randomize(null), whose variables are all state (IEEE 1800-2023 18.11.1)
    bool handleRandomizeArgs(AstNodeFTaskRef* const nodep,
                             std::unordered_set<const AstVar*>& randomArgps) {
        if (!nodep->argsp()) return false;
        // Strip the null literal arg. V3Width already rejected mixed/non-null
        // AstConst args.
        bool hasNullArg = false;
        for (AstArg* const argp : nodep->argspList()) {
            if (const AstConst* const constp = VN_CAST(argp->exprp(), Const)) {
                UASSERT_OBJ(constp->num().isNull(), constp,
                            "Non-null AstConst arg to randomize() should have been "
                            "rejected by V3Width");
                hasNullArg = true;
                VL_DO_DANGLING(argp->unlinkFrBack()->deleteTree(), argp);
            }
        }
        // V3LinkDot repeated the target in each argument, and the rand_mode settings below
        // read it again, so a target with side effects is evaluated once, ahead of them
        AstMethodCall* const randCallp = VN_CAST(nodep, MethodCall);
        if (randCallp && !randCallp->fromp()->isPure()) evalTargetOnce(randCallp);
        // This assumes arguments to always be a member sel from nodep->fromp(), if applicable
        // e.g. LinkDot transformed a.randomize(b, a.c) -> a.randomize(a.b, a.c)
        // Merge pins with common prefixes so that setting their rand mode doesn't interfere
        // with each other.
        // e.g. a.randomize(a.b, a.c, a.b.d) -> a.randomize(a.b, a.c)
        for (AstArg *argp = nodep->argsp(), *nextp = nullptr; argp; argp = nextp) {
            nextp = VN_AS(argp->nextp(), Arg);
            for (AstArg* const otherArgp : VNList<AstArg>{nextp}) {
                if (AstNodeExpr* const prefixp
                    = sliceToCommonPrefix(argp->exprp(), otherArgp->exprp())) {
                    if (prefixp == argp->exprp()) {
                        if (nextp == otherArgp) nextp = VN_AS(nextp->nextp(), Arg);
                        VL_DO_DANGLING(otherArgp->unlinkFrBack()->deleteTree(), otherArgp);
                        continue;
                    }
                }
                if (AstNodeExpr* const prefixp
                    = sliceToCommonPrefix(otherArgp->exprp(), argp->exprp())) {
                    if (prefixp == otherArgp->exprp()) {
                        VL_DO_DANGLING(argp->unlinkFrBack()->deleteTree(), argp);
                        break;
                    }
                }
            }
        }
        // Construct temp vars, and store and restore statements
        // Saved rand_mode arrays, with the object of a per-instance one
        std::vector<std::pair<const AstVar*, const AstNodeExpr*>> savedModeps;
        AstVar* tmpVarps = nullptr;
        AstNode* storeStmtsp = nullptr;
        AstNode* setStmtsp = nullptr;
        AstNodeStmt* restoreStmtsp = nullptr;
        for (AstArg* const argp : nodep->argspList()) {
            AstNodeExpr* exprp = argp->exprp();
            randomArgps.emplace(getVarFromRef(exprp));
            AstNodeExpr* const commonPrefixp = sliceToCommonPrefix(exprp, nodep);
            UASSERT_OBJ(commonPrefixp != exprp, nodep,
                        "Common prefix should be different than pin");
            FileLine* const fl = argp->fileline();
            while (exprp) {
                if (commonPrefixp == exprp) break;
                AstVar* const randVarp = getVarFromRef(exprp);
                AstClass* const classp = VN_AS(randVarp->user2p(), Class);
                // The other members are state (IEEE 1800-2023 18.11), also the static ones, so
                // both the per-instance and the static rand_mode arrays are cleared
                for (AstVar* const modeVarp :
                     {RandModeVars::randModeVarp(classp), getStaticRandModeVar(classp)}) {
                    if (!modeVarp) continue;
                    // The per-instance array of the object of a static member named without it
                    // is that of the call's object
                    AstMethodCall* const callp = VN_CAST(nodep, MethodCall);
                    const bool callObj = callp && !VN_IS(exprp, MemberRef)
                                         && randVarp->lifetime().isStatic()
                                         && !modeVarp->lifetime().isStatic();
                    const AstNodeExpr* const ownerp = modeVarp->lifetime().isStatic() ? nullptr
                                                      : callObj ? callp->fromp()
                                                                : getFromp(exprp);
                    // Each object's array is saved once; argument lists are short, so a linear
                    // search
                    bool saved = false;
                    for (const std::pair<const AstVar*, const AstNodeExpr*>& savedp :
                         savedModeps) {
                        saved |= savedp.first == modeVarp
                                 && (savedp.second == ownerp
                                     || (savedp.second && ownerp
                                         && savedp.second->sameTree(ownerp)));
                    }
                    if (saved) continue;
                    savedModeps.emplace_back(modeVarp, ownerp);
                    AstNodeExpr* const objExprp
                        = callObj
                              ? new AstMemberRef{fl, callp->fromp()->cloneTree(false), randVarp}
                              : nullptr;
                    tmpVarps = AstNode::addNext(
                        tmpVarps,
                        makeTmpRandModeVar(objExprp ? objExprp : exprp, modeVarp, storeStmtsp,
                                           restoreStmtsp, newStaticModeSizingp(modeVarp)));
                    if (objExprp) VL_DO_DANGLING(objExprp->deleteTree(), objExprp);
                }
                AstVar* const randModeVarp = randVarp->lifetime().isStatic()
                                                 ? getStaticRandModeVar(classp)
                                                 : RandModeVars::randModeVarp(classp);
                UASSERT_OBJ(randModeVarp, randVarp,
                            "Rand var with rand_mode must have a mode array");
                const RandomizeMode randMode = {.asUQuad = randVarp->user1()};
                AstDynArraySel* const setp
                    = new AstDynArraySel{fl, makeModeVarRef(exprp, randModeVarp, VAccess::WRITE),
                                         new AstConst{fl, randMode.index}};
                setp->dtypeSetUInt32();
                setStmtsp
                    = AstNode::addNext(setStmtsp, new AstAssign{fl, setp, new AstConst{fl, 1}});
                exprp = getFromp(exprp);
            }
            // Deferred, as the saved objects above are in arguments
            VL_DO_DANGLING(pushDeletep(argp->unlinkFrBack()), argp);
        }
        // Re-point to the per-class __Vrandomize_null wrapper; with a 'with' clause, the
        // inline function checks the constraints instead
        if (hasNullArg && !nodep->withp()) {
            AstClass* targetClassp = nullptr;
            AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            if (methodCallp) {
                const AstNodeDType* const fromDTypep = methodCallp->fromp()->dtypep();
                const AstClassRefDType* const crdtp
                    = VN_CAST(fromDTypep->skipRefp(), ClassRefDType);
                UASSERT_OBJ(crdtp, nodep, "randomize(null) receiver is not a class type");
                targetClassp = crdtp->classp();
            } else {
                targetClassp = VN_CAST(m_modp, Class);
            }
            UASSERT_OBJ(targetClassp, nodep, "randomize(null) target class unresolved");
            AstFunc* const checkOnlyFuncp
                = getCreateRandomizeNullFunc(targetClassp, NullPhase::ENTRY);
            nodep->name(checkOnlyFuncp->name());
            nodep->taskp(checkOnlyFuncp);
            nodep->dtypeFrom(checkOnlyFuncp->dtypep());
        }
        if (tmpVarps) {
            UASSERT_OBJ(storeStmtsp && setStmtsp && restoreStmtsp, nodep, "Should have stmts");
            VNRelinker relinker;
            AstNode* stmtsp = AstNode::addNext(storeStmtsp, setStmtsp);
            if (randCallp) {
                // The call on a null object returns 0, leaving no rand_mode to save or set
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* const checkp = new AstNeq{fl, randCallp->fromp()->cloneTree(false),
                                                       new AstConst{fl, AstConst::Null{}}};
                stmtsp = new AstIf{fl, checkp, VN_AS(stmtsp, NodeStmt)};
                restoreStmtsp = new AstIf{fl, checkp->cloneTree(false), restoreStmtsp};
            }
            if (m_stmtp) {
                m_stmtp->unlinkFrBack(&relinker);
                stmtsp->addNext(m_stmtp);
                stmtsp->addNext(restoreStmtsp);
                relinker.relink(stmtsp);
            } else {
                FileLine* const fl = nodep->fileline();
                AstVar* const resultVarp = new AstVar{
                    fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vrandomize"), nodep->dtypep()};
                resultVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                tmpVarps->addNext(resultVarp);
                nodep->unlinkFrBack(&relinker);
                stmtsp->addNext(
                    new AstAssign{fl, new AstVarRef{fl, resultVarp, VAccess::WRITE}, nodep});
                stmtsp->addNext(restoreStmtsp);
                relinker.relink(new AstExprStmt{fl, VN_AS(stmtsp, NodeStmt),
                                                new AstVarRef{fl, resultVarp, VAccess::READ}});
            }
            // After relinking, so the function body is complete
            addTempVarsp(tmpVarps);
        }
        return hasNullArg;
    }

    // Get or create a randomize(null) method; its body is added by addRandomizeNullBody.
    AstFunc* getCreateRandomizeNullFunc(AstClass* const classp, const NullPhase phase) {
        static constexpr const char* const names[]
            = {"", "__Vrandomize_null", "__Vrandomize_null_pre", "__Vrandomize_null_check",
               "__Vrandomize_null_post"};
        const char* const name = names[static_cast<int>(phase)];
        if (AstFunc* const existingp = VN_AS(m_memberMap.findMember(classp, name), Func)) {
            return existingp;
        }
        AstFunc* const funcp = V3Randomize::newRandomizeFunc(m_memberMap, classp, name);
        m_randomizeNullFuncs.emplace_back(classp, phase, funcp);
        // As randomize(), see applyOnceGuard
        if (phase == NullPhase::ENTRY) {
            addOnceGuard(funcp, classp, OncePhase::NONE, false, false, false, true);
        } else if (phase == NullPhase::PRE || phase == NullPhase::POST) {
            addOnceGuard(funcp, classp, phase == NullPhase::PRE ? OncePhase::PRE : OncePhase::POST,
                         true, true, false, false);
        }
        return funcp;
    }
    // Build the body of a randomize(null) method
    void addRandomizeNullBody(AstClass* const classp, const NullPhase phase,
                              AstFunc* const funcp) {
        // Implements IEEE 1800-2023 18.11.1: check all constraints, including those of rand
        // member objects, against the current values without assigning new ones. As for
        // randomize() (18.6.2), pre_randomize() of the object and its active member objects
        // is called first, and post_randomize() last, only if the check succeeds (18.6.3).
        // ENTRY (the randomize(null) call) does PRE, CHECK, then POST if CHECK returned 1;
        // each of these phases also calls the same phase on the member objects.
        FileLine* const fl = classp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        const auto setResult = [&](AstNodeExpr* const valp) {
            funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, valp});
        };
        const auto callPhase = [&](NullPhase calledPhase) {
            return new AstFuncRef{fl, getCreateRandomizeNullFunc(classp, calledPhase)};
        };
        if (phase == NullPhase::ENTRY) {  // PRE and POST return 1
            setResult(callPhase(NullPhase::PRE));
            setResult(callPhase(NullPhase::CHECK));
            funcp->addStmtsp(new AstIf{fl, new AstVarRef{fl, fvarp, VAccess::READ},
                                       new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                                     callPhase(NullPhase::POST)}});
            return;
        }
        // Virtual, so an object of a derived class is checked by its own methods
        for (AstClass* const derivedp : m_derivedClasses[classp])
            getCreateRandomizeNullFunc(derivedp, phase);
        // As for randomize(), an object of a cycle of rand handles is flagged during each
        // phase, so the phase reaches it once
        AstVar* const randomizingVarp = getRandomizingVarIfCycle(classp);
        const auto setRandomizing = [&](bool value) {
            funcp->addStmtsp(
                new AstAssign{fl,
                              new AstVarRef{fl, VN_AS(randomizingVarp->user2p(), NodeModule),
                                            randomizingVarp, VAccess::WRITE},
                              new AstConst{fl, AstConst::BitTrue{}, value}});
        };
        if (randomizingVarp) setRandomizing(true);
        if (phase == NullPhase::PRE) addPrePostCall(classp, funcp, "pre_randomize");
        if (phase == NullPhase::CHECK) m_randEntryps.emplace_back(classp, funcp);
        setResult(phase == NullPhase::CHECK ? m_solverp->lowerCheckOnly(classp, funcp)
                                            : new AstConst{fl, AstConst::WidthedValue{}, 32, 1});
        {
            VL_RESTORER(m_nullPhase);
            m_nullPhase = phase;
            classp->foreachMember([&](AstClass* const ownerClassp, AstVar* const memberVarp) {
                if (!memberVarp->rand().isRandomizable()) return;
                if (!VN_IS(RandomizeUtil::arrayElementDTypep(memberVarp->dtypep()), ClassRefDType))
                    return;
                AstVarRef* const refp = new AstVarRef{fl, ownerClassp, memberVarp, VAccess::READ};
                // The selected leaf's null and cycle flag are checked in newRandStmtsp.
                AstNodeStmt* const stmtp
                    = newMemberRandStmtsp(fl, memberVarp, refp, nullptr, fvarp);
                funcp->addStmtsp(wrapIfRandMode(
                    classp, memberVarp,
                    new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), stmtp, false}));
            });
        }
        if (phase == NullPhase::POST) addPrePostCall(classp, funcp, "post_randomize");
        if (randomizingVarp) setRandomizing(false);
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        VL_RESTORER(m_randCaseNum);
        VL_RESTORER_COPY(m_randArrayUniqueNames);
        m_modp = nodep;
        m_randCaseNum = 0;
        m_randArrayUniqueNames.reset();
        iterateChildren(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstClass* nodep) override {
        m_visitedClasses.insert(nodep);
        // The class lowers the constraints of its base classes with its own, so their
        // array size methods must already be replaced by size variables
        if (nodep->extendsp() && !m_visitedClasses.count(nodep->extendsp()->classp())) {
            iterate(nodep->extendsp()->classp());
        }
        VL_RESTORER(m_modp);
        VL_RESTORER(m_randCaseNum);
        m_modp = nodep;
        m_randCaseNum = 0;
        m_solverp->startClass(nodep);

        iterateChildren(nodep);
        // Provides the RNG for the handles of an interface class it implements
        if (!nodep->isInterfaceClass() && nodep->implementsRNGAccessor()) {
            nodep->baseMostClassp()->needRNG(true);
        }
        if (!nodep->user1()) return;  // Doesn't need randomize, or already processed
        // Clear now so a cycle of rand class handles does not revisit this class
        nodep->user1(false);
        m_activeClasses.insert(nodep);
        UINFO(9, "Define randomize() for " << nodep);
        // An interface class has no data members, the RNG is in each implementing class
        if (!nodep->isInterfaceClass()) nodep->baseMostClassp()->needRNG(true);

        FileLine* const fl = nodep->fileline();
        // randomize() calls the pre-randomize phase, __VrandNoCb, the rest but the callbacks,
        // which a rand class member randomized by its own randomization also runs, then, if
        // all succeeded, the post-randomize phase
        AstFunc* const userRandp = V3Randomize::newRandomizeFunc(m_memberMap, nodep);
        AstFunc* const randomizep
            = V3Randomize::newRandomizeFunc(m_memberMap, nodep, NOCB_RANDOMIZE_FUNC_NAME);
        addStaticModeInit(randomizep, nodep);
        m_randEntryps.emplace_back(nodep, randomizep);
        AstVar* const fvarp = randomizep->fvarp();
        AstVar* const randModeVarp = RandModeVars::randModeVarp(nodep);
        // An object of a cycle of rand handles is flagged while randomized, so it is not
        // randomized again through the cycle
        AstVar* const randomizingVarp = getRandomizingVarIfCycle(nodep);
        if (randomizingVarp) {
            randomizep->addStmtsp(
                new AstAssign{fl,
                              new AstVarRef{fl, VN_AS(randomizingVarp->user2p(), NodeModule),
                                            randomizingVarp, VAccess::WRITE},
                              new AstConst{fl, AstConst::BitTrue{}}});
        }
        const bool split = basicRandSplit(nodep);
        // Members randomized after the solve may fail then, so the random variables are copied
        // first, assigned back if the call fails (18.6.3)
        AstNodeStmt* const restoresp
            = restoresOnFailure(nodep) ? m_solverp->addFailureRestore(randomizep, nodep) : nullptr;
        // The phases call pre/post_randomize of the object and its rand class members
        // (IEEE 1800-2023 18.6)
        AstTask* const preTaskp = getCreatePhaseTask(nodep, PRE_RANDOMIZE_TASK_NAME);
        populatePhaseTask(preTaskp, nodep, "pre_randomize");
        AstTask* const postTaskp = getCreatePhaseTask(nodep, POST_RANDOMIZE_TASK_NAME);
        // Called by an object holding the object, randomize() calls its phases as such too, so
        // each runs once per outermost call
        AstVar* const takenVarp
            = isRandTarget(nodep) ? newCallOriginLocalp(fl, userRandp) : nullptr;
        const auto newForwardp = [&]() -> AstNodeStmt* {
            if (!takenVarp) return nullptr;
            return new AstIf{fl, newMemberCalledp(fl, takenVarp), newMemberCallp(fl)};
        };
        addOnceGuard(userRandp, nodep, OncePhase::RAND, true, false, false, true, takenVarp);
        if (m_hasStaticRandc) userRandp->addStmtsp(new AstCStmt{fl, "++vlRandcCalls();"});
        addOnceGuard(randomizep, nodep, OncePhase::RAND, true, true, true, false);
        if (takenVarp) userRandp->addStmtsp(newForwardp());
        userRandp->addStmtsp((new AstTaskRef{fl, preTaskp})->makeStmt());
        if (takenVarp) userRandp->addStmtsp(newForwardp());
        userRandp->addStmtsp(new AstAssign{fl,
                                           new AstVarRef{fl, userRandp->fvarp(), VAccess::WRITE},
                                           new AstFuncRef{fl, randomizep}});

        // Both IS_RANDOMIZED and IS_RANDOMIZED_GLOBAL classes need full constraint support
        // IS_RANDOMIZED_GLOBAL classes can be randomized independently
        // The solve of a global constraint owner also sets leaves of its member objects, so
        // their own randomization runs before it and its registrations, and its solution is kept
        // over their basic randomization. Other classes randomize them after a successful solve,
        // as a global constraint owner does the member objects its solve does not set, unless
        // its constraints read them, see constraintsReadMemberObjs.
        const bool globalOwner = m_globalOwnerClassps.count(nodep);
        const bool elemsBeforeSolve = split && globalOwner;
        const bool objsBeforeSolve = elemsBeforeSolve && m_readsMemberObjsClassps.count(nodep);
        // Its rand class handles whose objects its own solve may solve, see addOwnJoin
        const RandDispatch::OwnJoin* const ownJoinp
            = objsBeforeSolve ? m_dispatch.ownJoin(nodep) : nullptr;
        AstBegin* const ownBeginp
            = ownJoinp ? new AstBegin{fl, m_uniqueNames.get("__VownJoin"), nullptr, false}
                       : nullptr;
        if (ownBeginp) randomizep->addStmtsp(ownBeginp);
        if (elemsBeforeSolve) {
            randomizep->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                new AstFuncRef{fl, V3Randomize::newRandomizeFunc(
                                       m_memberMap, nodep, BASIC_RANDOMIZE_ELEMS_FUNC_NAME)}});
        }
        if (objsBeforeSolve) {
            randomizep->addStmtsp(
                newBasicPartCallp(fl, nodep, BASIC_RANDOMIZE_OBJS_FUNC_NAME, fvarp));
        }
        // Also in a cycle of rand class handles, as the constraints of an object of the cycle may
        // set the variables of this one through its handle.
        AstNodeExpr* const beginValp = m_solverp->lowerClassRandomize(
            nodep, randomizep, randModeVarp, globalOwner || classInRandHandleCycle(nodep));

        AstFunc* const basicRandomizep
            = V3Randomize::newRandomizeFunc(m_memberMap, nodep, BASIC_RANDOMIZE_FUNC_NAME);
        addBasicRandomizeBody(basicRandomizep, nodep, randModeVarp);
        // After the lowering, which flags the variables the solve sets
        populatePhaseTask(postTaskp, nodep, "post_randomize");
        AstNodeStmt* afterp = nullptr;
        AstNodeStmt* failp = nullptr;
        if (split && !objsBeforeSolve) {
            afterp = newSolvedStampsp(fl, nodep);
            if (!elemsBeforeSolve) {
                afterp = AstNode::addNextNull(
                    afterp, newBasicPartCallp(fl, nodep, BASIC_RANDOMIZE_ELEMS_FUNC_NAME, fvarp));
            }
            afterp = AstNode::addNextNull(
                afterp, newBasicPartCallp(fl, nodep, BASIC_RANDOMIZE_OBJS_FUNC_NAME, fvarp));
            failp = newBasicPartCallp(fl, nodep, BASIC_RANDOMIZE_OBJS_PRE_FUNC_NAME, fvarp);
            if (!elemsBeforeSolve) {
                failp->addNext(
                    newBasicPartCallp(fl, nodep, BASIC_RANDOMIZE_ELEMS_FAIL_PRE_FUNC_NAME, fvarp));
            }
        }
        randomizep->addStmtsp(
            elemsBeforeSolve
                ? newBasicAndAssignp(fl, fvarp, beginValp)
                : new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, beginValp});
        m_solverp->addAfterClassSolve(nodep, randomizep);
        m_solverp->finishClassRandomize(
            nodep, randomizep,
            split
                ? V3Randomize::newRandomizeFunc(m_memberMap, nodep, BASIC_RANDOMIZE_VARS_FUNC_NAME)
                : basicRandomizep,
            afterp, failp);
        if (ownBeginp) addOwnJoin(fl, nodep, randomizep, *ownJoinp, ownBeginp);
        if (restoresp) randomizep->addStmtsp(restoresp);

        AstIf* const postIfp = addPostRandomizeStmts(
            userRandp, AstNode::addNextNull<AstNodeStmt, AstNodeStmt>(
                           newForwardp(), (new AstTaskRef{fl, postTaskp})->makeStmt()));
        // Only an object of a cycle, randomized as a member by its own randomize(), has its post
        // phase left to the object holding it, whose post-randomize phase reaches it
        if (takenVarp && classInRandHandleCycle(nodep)) {
            m_classPostIfs.emplace_back(nodep, postIfp, takenVarp);
        }
        if (randomizingVarp) {
            randomizep->addStmtsp(
                new AstAssign{fl,
                              new AstVarRef{fl, VN_AS(randomizingVarp->user2p(), NodeModule),
                                            randomizingVarp, VAccess::WRITE},
                              new AstConst{fl, AstConst::BitFalse{}}});
        }
        m_activeClasses.erase(nodep);
    }
    void visit(AstRandCase* nodep) override {
        // RANDCASE
        //   CASEITEM expr1 : stmt1
        //   CASEITEM expr2 : stmt2
        // ->
        //   w1 = expr1; w2 = expr2   // Unless constant
        //   tmp = URandomRange{0, num} + 1   // + 1 so weight 0 means never
        //   if (tmp <= w1) stmt1;
        //   else if (tmp <= (w2 + w1)) stmt2;
        //   else warning
        // Note this code assumes that the expressions after V3Const are fast to compute
        // Optimize: we would be better with a binary search tree to reduce ifs that execute
        UINFOTREE(9, nodep, "", "rcin:");
        AstNodeDType* const sumDTypep = nodep->findUInt64DType();

        FileLine* const fl = nodep->fileline();
        const std::string name = "__Vrandcase" + cvtToStr(m_randCaseNum++);
        AstVar* const randVarp = new AstVar{fl, VVarType::BLOCKTEMP, name, sumDTypep};
        randVarp->noSubst(true);
        randVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        addTempVarsp(randVarp);
        AstNodeExpr* sump = new AstConst{fl, AstConst::WidthedValue{}, 64, 0};
        AstIf* const firstIfsp
            = new AstIf{fl, new AstConst{fl, AstConst::BitFalse{}}, nullptr, nullptr};
        AstIf* ifsp = firstIfsp;
        // Assignments of non-constant weights to temporaries, as each weight is evaluated at
        // most once (IEEE 1800-2023 18.16), but the partial sums below repeat it
        AstNode* weightStmtsp = nullptr;
        int weightNum = 0;

        for (AstCaseItem* const itemp : nodep->itemspList()) {
            AstNodeExpr* const condp = itemp->condsp()->unlinkFrBack();
            AstNodeExpr* weightp = new AstExtend{itemp->fileline(), condp, 64};
            if (!VN_IS(condp, Const)) {
                AstVar* const weightVarp
                    = new AstVar{fl, VVarType::BLOCKTEMP,
                                 name + "__Vweight" + std::to_string(weightNum++), sumDTypep};
                weightVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                addTempVarsp(weightVarp);
                weightStmtsp = AstNode::addNextNull(
                    weightStmtsp,
                    new AstAssign{condp->fileline(),
                                  new AstVarRef{condp->fileline(), weightVarp, VAccess::WRITE},
                                  weightp});
                weightp = new AstVarRef{condp->fileline(), weightVarp, VAccess::READ};
            }
            sump = new AstAdd{condp->fileline(), sump, weightp};
            AstNodeStmt* const stmtsp
                = itemp->stmtsp() ? itemp->stmtsp()->unlinkFrBackWithNext() : nullptr;
            AstVarRef* const randVarRefp = new AstVarRef{fl, randVarp, VAccess::READ};
            AstIf* const newifp
                = new AstIf{itemp->fileline(),
                            new AstLte{condp->fileline(), randVarRefp, sump->cloneTreePure(true)},
                            stmtsp, nullptr};
            ifsp->addElsesp(newifp);
            ifsp = newifp;
        }
        AstDisplay* const dispp = new AstDisplay{
            fl, VDisplayType::DT_ERROR, "All randcase items had 0 weights (IEEE 1800-2023 18.16)",
            nullptr, nullptr};
        UASSERT_OBJ(m_modp, nodep, "randcase not under module");
        dispp->fmtp()->timeunit(m_modp->timeunit());
        ifsp->addElsesp(dispp);

        AstNodeExpr* const randp = new AstRand{fl, nullptr, false};
        randp->dtypeSetUInt64();
        AstVarRef* const randVarRefp = new AstVarRef{fl, randVarp, VAccess::WRITE};
        AstNode* const drawp
            = new AstAssign{fl, randVarRefp,
                            new AstAdd{fl, new AstConst{fl, AstConst::Unsized64{}, 1},
                                       new AstModDiv{fl, randp, sump}}};
        drawp->addNext(firstIfsp);
        AstNode* const newp = AstNode::addNextNull(weightStmtsp, drawp);
        if (debug() >= 9) newp->dumpTreeAndNext(cout, "-  rcnew: ");
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (nodep->name() == "rand_mode") {
            AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            AstNodeExpr* const fromp = methodCallp ? methodCallp->fromp() : nullptr;
            if (AstVar* const arrVarp = randModeElemArrayp(fromp);
                arrVarp && m_elemModes.hasModes(arrVarp)) {
                replaceWithElemModeAccess(nodep, fromp, arrVarp);
                return;
            }
            const RandModeTarget randModeTarget = RandModeTarget::get(fromp, m_modp);
            UASSERT_OBJ(randModeTarget.classp, nodep,
                        "Should have checked in RandomizeMarkVisitor");
            AstVar* const receiverp = randModeTarget.receiverp;
            const bool isClassLevel = !(receiverp && receiverp->rand().isRand());
            AstNodeExpr* modeFromp = randModeTarget.fromp;
            if (isClassLevel) {
                // The mark visitor rejected object-only getters, so the argument is present.
                // The receiver and argument are evaluated once, before changing any field modes.
                if (modeFromp) modeFromp = makeModeTempRefp(modeFromp);
                makeModeTempRefp(nodep->argsp()->exprp());
            }
            // rand_mode(N) of an object also sets the modes of its static rand variables, but
            // not of those of other classes of the hierarchy, which share its static array, and
            // those of the elements of its arrays, of the class of the object
            AstNode* classLevelStaticSetp = nullptr;
            if (isClassLevel
                && (chainDeclaresObjectModes(randModeTarget.classp)
                    || belowDeclaresObjectModes(randModeTarget.classp))) {
                classLevelStaticSetp = newObjectModesSetp(nodep->fileline(), randModeTarget.classp,
                                                          modeFromp, nodep->argsp()->exprp());
            }
            const bool receiverIsStaticRand
                = receiverp && receiverp->rand().isRand() && receiverp->lifetime().isStatic();
            AstVar* const randModeVarp = receiverIsStaticRand
                                             ? getStaticRandModeVar(randModeTarget.classp)
                                             : RandModeVars::randModeVarp(randModeTarget.classp);
            if (receiverIsStaticRand && nodep->argsp()) {
                // Sized and set on by the first setter, see RandModeVars::newStaticModeReadp
                m_stmtp->addHereThisAsNext(newStaticModeInitp(
                    randModeVarp, m_staticModeCounts.at(randModeVarp), m_ftaskp != nullptr));
            }
            if (!randModeVarp) {
                UASSERT_OBJ(isClassLevel, nodep, "Rand variable without a rand_mode array");
                UASSERT_OBJ(VN_IS(nodep->backp(), StmtExpr), nodep, "Should be a statement");
                // An object of a class with no rand variables has none to set: "the action is
                // applied to all random variables within the specified object" (IEEE 1800-2023
                // 18.8)
                if (classLevelStaticSetp) {
                    m_stmtp->replaceWith(classLevelStaticSetp);
                } else {
                    m_stmtp->unlinkFrBack();
                }
                VL_DO_CLEAR(pushDeletep(m_stmtp), m_stmtp = nullptr);
                return;
            }
            // Without an index, rand_mode(N) of an array sets all its elements
            // (IEEE 1800-2023 18.8), so drop their own modes; of an object, its task does
            AstNode* const clearsp
                = nodep->argsp() && !isClassLevel
                      ? newElemModeClearp(nodep->fileline(), modeFromp, receiverp)
                      : nullptr;
            AstNodeExpr* const lhsp = makeModeAssignLhs(nodep->fileline(), randModeTarget.classp,
                                                        modeFromp, randModeVarp);
            // IEEE 1800-2023 18.8: an object-wide rand_mode() acts on random variables only
            AstNodeExpr* maskp = nullptr;
            if (isClassLevel && nodep->argsp()) {
                if (AstVar* const maskVarp = getRandModeMaskVar(randModeTarget.classp)) {
                    maskp = makeModeMaskRef(lhsp, maskVarp);
                }
            }
            replaceWithModeAssignAndAppend(
                nodep, receiverp && receiverp->rand().isRand() ? receiverp : nullptr, lhsp,
                AstNode::addNextNull(classLevelStaticSetp, clearsp), maskp);
            return;
        }

        if (nodep->name() == "constraint_mode") {
            AstMethodCall* const methodCallp = VN_CAST(nodep, MethodCall);
            AstNodeExpr* fromp = methodCallp ? methodCallp->fromp() : nullptr;
            AstConstraint* constrp = nullptr;
            AstClass* classp = VN_CAST(m_modp, Class);
            if (AstConstraintRef* const constrRefp = VN_CAST(fromp, ConstraintRef)) {
                constrp = constrRefp->constrp();
                fromp = constrRefp->fromp();
                if (fromp) {
                    classp = VN_AS(fromp->dtypep()->skipRefp(), ClassRefDType)->classp();
                }
            } else if (fromp) {
                classp = VN_AS(fromp->dtypep()->skipRefp(), ClassRefDType)->classp();
            }
            if (constrp) {
                // The class declaring the constraint
                const auto it = m_constraintClasses.find(constrp);
                AstClass* const constrClassp
                    = it != m_constraintClasses.end() ? it->second : nullptr;
                if (constrp->isStatic()) {
                    // Static constraint, maybe through the class scope as 'C::c', from anywhere
                    // (IEEE 1800-2023 18.5.11): its class has the mode variable
                    classp = constrClassp;
                } else if (constrClassp && !fromp
                           && ((m_ftaskp && m_ftaskp->isStatic())
                               || !AstClass::isClassExtendedFrom(classp, constrClassp))) {
                    // No object: in a static method, or through the class scope from outside of
                    // the class and its derived classes (IEEE 1800-2023 8.23)
                    nodep->v3error("Non-static constraint "
                                   << constrp->prettyNameQ()
                                   << " needs an object for constraint_mode()"
                                      " (IEEE 1800-2023 18.9).");
                    nodep->replaceWith(new AstConst{nodep->fileline(), 0});
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }
            UASSERT_OBJ(classp, nodep, "Failed to find class");
            if (!constrp) {
                // The mark visitor rejected class-only getters, so the argument is present.
                if (fromp) fromp = makeModeTempRefp(fromp);
                AstVarRef* const onRefp = makeModeTempRefp(nodep->argsp()->exprp());
                // All the constraints of the object, also its static ones
                AstNodeStmt* const staticSetp
                    = newStaticModesSetp(nodep->fileline(), classp, fromp, onRefp);
                if (AstVar* const modeVarp = getConstraintModeVar(classp)) {
                    replaceWithModeAssignAndAppend(
                        nodep, nullptr,
                        makeModeAssignLhs(nodep->fileline(), classp, fromp, modeVarp), staticSetp);
                } else {
                    // Only static constraints
                    m_stmtp->replaceWith(staticSetp);
                    VL_DO_CLEAR(pushDeletep(m_stmtp), m_stmtp = nullptr);
                }
                return;
            }
            // Use correct mode variable based on whether constraint is static
            AstVar* const constraintModeVarp = constrp->isStatic()
                                                   ? getStaticConstraintModeVar(constrp)
                                                   : getConstraintModeVar(classp);
            if (constrp->isStatic() && nodep->argsp()) {
                // Sized and set on by the first setter, see RandModeVars::newStaticModeReadp
                m_stmtp->addHereThisAsNext(newStaticModeInitp(
                    constraintModeVarp, m_staticModeCounts.at(constraintModeVarp),
                    m_ftaskp != nullptr));
            }
            AstNodeExpr* const lhsp
                = makeModeAssignLhs(nodep->fileline(), classp, fromp, constraintModeVarp);
            replaceWithModeAssign(nodep, constrp, lhsp);
            return;
        }

        if (nodep->name() != "randomize") {
            // Iterate children so nested rand_mode/constraint_mode/randomize calls
            // inside function arguments are still visited and transformed
            iterateChildren(nodep);
            return;
        }
        // An empty constraint block, as of 'with () {}', adds no constraint (IEEE 1800-2023 18.7)
        if (AstWith* emptyp = nodep->withp()) {
            if (!emptyp->exprp()) VL_DO_DANGLING(pushDeletep(emptyp->unlinkFrBack()), emptyp);
        }
        if (nodep->withp()) m_solverp->prepareWith();

        if (nodep->classOrPackagep() && nodep->classOrPackagep()->name() == "std") {
            // Handle std::randomize; create wrapper function that calls basicStdRandomization on
            // each varref argument, then transform nodep to call that wrapper
            const bool inStaticContext = m_ftaskp && m_ftaskp->isStatic();
            AstVar* const stdrandp = createStdRandomGenerator(m_modp);
            AstFunc* const randomizeFuncp
                = V3Randomize::newRandomizeStdFunc(m_modp, m_inlineUniqueStdName.get(nodep));
            // When called from a static function, mark helper and stdrand as static
            // so V3Class moves them to __Vclpkg alongside the calling function
            if (inStaticContext) {
                stdrandp->lifetime(VLifetime::STATIC_EXPLICIT);
                randomizeFuncp->isStatic(true);
            }
            randomizeFuncp->addStmtsp(new AstAssign{
                nodep->fileline(),
                new AstVarRef{nodep->fileline(), randomizeFuncp->fvarp(), VAccess::WRITE},
                new AstConst{nodep->fileline(), AstConst::WidthedValue{}, 32, 1}});
            std::unique_ptr<CaptureVisitor> withCapturep;
            int argn = 0;
            AstWith* const withp = nodep->withp();
            // IEEE 1800-2023 18.6.3: "If randomize() fails, the constraints are infeasible, and
            // the random variables retain their previous values." Save every argument before
            // any basic randomization, and restore them if the solver fails.
            AstNodeStmt* restoreStmtsp = nullptr;
            AstNodeStmt* basicStmtsp = nullptr;
            VL_RESTORER(m_structRandcRootp);
            VL_RESTORER(m_structRandcPosps);
            std::vector<std::pair<AstVar*, AstVar*>> structRandcPosps;
            m_structRandcRootp = randomizeFuncp->fvarp();
            m_structRandcPosps = &structRandcPosps;
            VL_RESTORER(m_stdHandleCalls);
            m_stdHandleCalls = false;
            for (const AstArg* const argp : nodep->argspList()) {
                AstNodeExpr* const exprp = argp->exprp();
                AstVar* const refvarp
                    = new AstVar{exprp->fileline(), VVarType::MEMBER,
                                 "__Varg"s + std::to_string(++argn), exprp->dtypep()};
                refvarp->setStdRandomizeArg();
                // Replace argument occurrences in 'with' clause with __Varg* reference.
                if (withp) {
                    withp->foreach([&](AstNodeExpr* exp) {
                        if (sameSelection(exp, exprp)) {
                            AstVarRef* const replaceVarp
                                = new AstVarRef{exprp->fileline(), refvarp, VAccess::READ};
                            exp->replaceWith(replaceVarp);
                            replaceVarp->user1(exp->user1());
                            replaceVarp->varp()->user2p(m_modp);
                            VL_DO_DANGLING(pushDeletep(exp), exp);
                        }
                    });
                }
                refvarp->direction(VDirection::REF);
                refvarp->funcLocal(true);
                refvarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                randomizeFuncp->addDeclsp(refvarp);
                if (withp) {
                    FileLine* const fl = exprp->fileline();
                    AstVar* const prevVarp
                        = new AstVar{fl, VVarType::BLOCKTEMP, "__Vprev"s + std::to_string(argn),
                                     exprp->dtypep()};
                    prevVarp->funcLocal(true);
                    prevVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                    randomizeFuncp->addDeclsp(prevVarp);
                    randomizeFuncp->addStmtsp(
                        new AstAssign{fl, new AstVarRef{fl, prevVarp, VAccess::WRITE},
                                      new AstVarRef{fl, refvarp, VAccess::READ}});
                    restoreStmtsp = AstNode::addNextNull(
                        restoreStmtsp,
                        new AstAssign{fl, new AstVarRef{fl, refvarp, VAccess::WRITE},
                                      new AstVarRef{fl, prevVarp, VAccess::READ}});
                }

                basicStmtsp = AstNode::addNextNull(
                    basicStmtsp,
                    newBasicStdRandStmtsp(
                        nodep->fileline(), stdrandp, randomizeFuncp->fvarp(),
                        new AstVarRef{exprp->fileline(), refvarp, VAccess::READWRITE}));
            }
            // The counters of the instances of randc struct members start at 0 in each call;
            // newStructRandcStmtsp added them through m_structRandcPosps
            const bool hasStructRandc = !m_structRandcPosps->empty();
            for (const auto& itr : *m_structRandcPosps) {
                randomizeFuncp->addDeclsp(itr.second);
                randomizeFuncp->addStmtsp(
                    new AstAssign{nodep->fileline(),
                                  new AstVarRef{nodep->fileline(), itr.second, VAccess::WRITE},
                                  new AstConst{nodep->fileline(), AstConst::Unsized64{}, 0}});
            }
            m_structRandcPosps = nullptr;
            if (basicStmtsp) randomizeFuncp->addStmtsp(basicStmtsp);
            if (withp) {
                FileLine* const fl = nodep->fileline();
                withCapturep = std::make_unique<CaptureVisitor>(withp->exprp(), m_modp, nullptr);
                withCapturep->addFunctionArguments(randomizeFuncp);
                AstNodeExpr* const solverCallp = m_solverp->lowerStdRandomizeWith(
                    nodep, randomizeFuncp, withp->exprp()->unlinkFrBackWithNext(), stdrandp,
                    [&](AstVar* const okVarp, AstNodeExpr* const exprp) {
                        return newBasicStdRandStmtsp(fl, stdrandp, okVarp, exprp);
                    });
                AstVar* const fvarp = randomizeFuncp->fvarp();
                // The solver cycles of the randc struct members the call solves continue
                // across its calls, in a generator of the call, as their basic cycles do
                AstVar* const randcHistoryp
                    = hasStructRandc ? newStdRandcHistoryp(fl, nodep) : nullptr;
                if (randcHistoryp) {
                    randomizeFuncp->addStmtsp(newRandcHistoryFromp(fl, stdrandp, randcHistoryp));
                }
                AstNodeExpr* const andExprp
                    = new AstAnd{fl, new AstVarRef{fl, fvarp, VAccess::READ}, solverCallp};
                randomizeFuncp->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, andExprp});
                m_solverp->finishStdRandomizeWith(randomizeFuncp, stdrandp);
                // A failed call leaves the cycles alone
                if (randcHistoryp) {
                    randomizeFuncp->addStmtsp(
                        new AstIf{fl, new AstVarRef{fl, fvarp, VAccess::READ},
                                  newRandcHistoryFromp(fl, randcHistoryp, stdrandp)});
                }
                if (restoreStmtsp) {
                    randomizeFuncp->addStmtsp(
                        new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, fvarp, VAccess::READ}},
                                  restoreStmtsp});
                }
                // Remove With nodes as processed
                VL_DO_DANGLING(withp->unlinkFrBack()->deleteTree(), withp);
            }
            // The objects it randomizes take its stamp (see applyOnceGuard)
            if (m_stdHandleCalls) {
                randomizeFuncp->stmtsp()->addHereThisAsNext(
                    new AstCStmt{nodep->fileline(), "VlRandomizeCall::enter();"});
                randomizeFuncp->addStmtsp(
                    new AstCStmt{nodep->fileline(), "VlRandomizeCall::exit();"});
            }
            // Replace the node with a call to that function
            nodep->name(randomizeFuncp->name());
            nodep->taskp(randomizeFuncp);
            nodep->dtypeFrom(randomizeFuncp->dtypep());
            nodep->classOrPackagep(VN_CAST(m_modp, Class));
            if (withCapturep) nodep->addArgsp(withCapturep->getArgs());
            UINFOTREE(9, nodep, "", "std::rnd-call");
            UINFOTREE(9, randomizeFuncp, "", "std::rnd-func");
            return;
        }
        // The variables the argument list names, for this call's with constraints only
        std::unordered_set<const AstVar*> randomArgps;
        const bool checkOnly = handleRandomizeArgs(nodep, randomArgps);

        AstWith* const withp = nodep->withp();
        if (!withp) {
            iterateChildren(nodep);
            wrapRandomizeCallWithNullGuard(nodep);
            return;
        }
        withp->unlinkFrBack();
        iterateChildren(nodep);

        AstClass* classp = nullptr;
        if (AstMethodCall* const callp = VN_CAST(nodep, MethodCall)) {
            const AstNodeDType* const fromDTypep = callp->fromp()->dtypep();
            UASSERT_OBJ(fromDTypep, callp->fromp(), "Object dtype is not linked");
            const AstClassRefDType* const classrefdtypep
                = VN_CAST(fromDTypep->skipRefp(), ClassRefDType);
            UASSERT_OBJ(classrefdtypep, callp->fromp(),
                        "Randomize called on expression of non-class type "
                            << fromDTypep->skipRefp()->prettyDTypeNameQ()
                            << " (it should be detected earlier)");
            classp = classrefdtypep->classp();
            UASSERT_OBJ(classp, classrefdtypep, "Class type is unlinked to its ref type");
        } else {
            classp = VN_CAST(m_modp, Class);
            UASSERT_OBJ(classp, m_modp, "Module not class, should have failed in V3Width");
        }
        if (classp->user1()) {
            // We need to first ensure that the class constraints are transformed
            // NOTE: This is safe only because AstClass visit function overwrites all
            // nesting-dependent state variables
            iterate(classp);
        }

        m_solverp->prepareInlineRandomize(classp,
                                          [this](AstClass* const relatedp) { iterate(relatedp); });

        // Through a handle of a class others constraining arrays extend, an object of a class
        // constraining or resizing arrays is randomized by its own randomization, with these
        // constraints
        AstArg* argsp = nullptr;
        AstFunc* const randomizeFuncp
            = !checkOnly && classesConstrainArrays(classp)
                  ? newDelegatingRandomizeFunc(nodep, classp, withp, randomArgps, argsp)
                  : newInlineRandomizeFunc(nodep, classp, m_inlineUniqueNames.get(nodep), withp,
                                           checkOnly, randomArgps, argsp);

        // Replace the node with a call to that function
        nodep->name(randomizeFuncp->name());
        nodep->addArgsp(argsp);
        nodep->taskp(randomizeFuncp);
        nodep->dtypeFrom(randomizeFuncp->dtypep());
        nodep->classOrPackagep(classp);
        UINFO(9, "Added `%s` randomization procedure");
        wrapRandomizeCallWithNullGuard(nodep);
        VL_DO_DANGLING(withp->deleteTree(), withp);
    }
    // The function of classp for 'randomize() with' nodep of the constraints of withp, named
    // name, only checking them if checkOnly, randomizing only randomArgps if any; argsr is set
    // to the arguments a call of it passes, and *capturedpr, if given, to a copy of the
    // captured constraints
    AstFunc* newInlineRandomizeFunc(AstNodeFTaskRef* nodep, AstClass* classp, const string& name,
                                    AstWith* withp, bool checkOnly,
                                    const std::unordered_set<const AstVar*>& randomArgps,
                                    AstArg*& argsr, AstNode** capturedpr = nullptr) {
        AstFunc* const randomizeFuncp
            = V3Randomize::newRandomizeFunc(m_memberMap, classp, name, false);
        ++m_statInlineFuncs;
        addStaticModeInit(randomizeFuncp, classp);
        m_randEntryps.emplace_back(classp, randomizeFuncp);
        // As for randomize(), always called by user code
        addOnceGuard(randomizeFuncp, classp, OncePhase::RAND, false, true, true, true);
        if (m_hasStaticRandc) {
            randomizeFuncp->addStmtsp(new AstCStmt{nodep->fileline(), "++vlRandcCalls();"});
        }
        AstVar* const randomizingVarp = getRandomizingVarIfCycle(classp);
        if (randomizingVarp) {
            randomizeFuncp->addStmtsp(new AstAssign{
                nodep->fileline(),
                new AstVarRef{nodep->fileline(), VN_AS(randomizingVarp->user2p(), NodeModule),
                              randomizingVarp, VAccess::WRITE},
                new AstConst{nodep->fileline(), AstConst::BitTrue{}}});
        }

        // The phases of the object's class, also through a base-class handle (IEEE 1800-2023
        // 18.6)
        AstNodeStmt* const preCallp
            = newThisTaskCall(classp, getCreatePhaseTask(classp, PRE_RANDOMIZE_TASK_NAME));
        // The registrations of the object follow it, see addRandSetupGuards
        m_preRandomizeCallps[randomizeFuncp] = preCallp;
        randomizeFuncp->addStmtsp(preCallp);
        // As for randomize(), also through a base-class handle
        const bool split = !checkOnly && basicRandSplit(classp);
        AstNodeStmt* const restoresp = !checkOnly && restoresOnFailure(classp)
                                           ? m_solverp->addFailureRestore(randomizeFuncp, classp)
                                           : nullptr;

        // Detach the expression and prepare variable copies
        // (randomize() in class method is a FuncRef, not a MethodCall)
        const CaptureVisitor captured{withp->exprp(), m_modp,
                                      classp,         !VN_IS(nodep, MethodCall),
                                      &randomArgps,   m_classDeclModps.at(classp)};
        // Add function arguments
        captured.addFunctionArguments(randomizeFuncp);
        if (capturedpr) *capturedpr = withp->exprp()->cloneTree(true);

        // The member objects are randomized after a successful solve, see addBasicRandomizeBody;
        // the array elements, with a solve of array sizes, before the final solve
        FileLine* const fl = nodep->fileline();
        AstVar* const fvarp = randomizeFuncp->fvarp();
        AstNodeStmt* const basicp
            = checkOnly
                  ? nullptr
                  : new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                  new AstFuncRef{fl, V3Randomize::newRandomizeFunc(
                                                         m_memberMap, classp,
                                                         split ? BASIC_RANDOMIZE_VARS_FUNC_NAME
                                                               : BASIC_RANDOMIZE_FUNC_NAME)}};
        AstNodeExpr* const elemsp
            = split ? new AstFuncRef{fl, V3Randomize::newRandomizeFunc(
                                             m_memberMap, classp, BASIC_RANDOMIZE_ELEMS_FUNC_NAME)}
                    : nullptr;

        // Its rand class handles whose objects its solve may solve, see addOwnJoin
        const RandDispatch::OwnJoin* const ownJoinp = split ? m_dispatch.ownJoin(classp) : nullptr;
        AstBegin* const ownBeginp
            = ownJoinp ? new AstBegin{fl, m_uniqueNames.get("__VownJoin"), nullptr, false}
                       : nullptr;
        if (ownBeginp) randomizeFuncp->addStmtsp(ownBeginp);
        // Constraint setup and solver calls, which also set the return value
        m_solverp->lowerInlineRandomize(
            nodep, classp, randomizeFuncp, withp->exprp()->unlinkFrBackWithNext(),
            captured.getThisp(), basicp, elemsp,
            split ? newBasicPartCallp(fl, classp, BASIC_RANDOMIZE_ELEMS_FAIL_PRE_FUNC_NAME, fvarp)
                  : nullptr,
            split ? newSolvedObjsp(fl, classp, fvarp) : nullptr,
            split ? newBasicPartCallp(fl, classp, BASIC_RANDOMIZE_OBJS_PRE_FUNC_NAME, fvarp)
                  : nullptr);
        if (ownBeginp) addOwnJoin(fl, classp, randomizeFuncp, *ownJoinp, ownBeginp);
        if (restoresp) randomizeFuncp->addStmtsp(restoresp);
        // The constraints of the member objects are checked as by randomize(null)
        if (checkOnly) {
            randomizeFuncp->addStmtsp(new AstIf{
                fl, new AstVarRef{fl, fvarp, VAccess::READ},
                new AstAssign{
                    fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                    new AstFuncRef{fl, getCreateRandomizeNullFunc(classp, NullPhase::CHECK)}}});
        }

        addPostRandomizeStmts(
            randomizeFuncp,
            newThisTaskCall(classp, getCreatePhaseTask(classp, POST_RANDOMIZE_TASK_NAME)));
        if (randomizingVarp) {
            randomizeFuncp->addStmtsp(new AstAssign{
                nodep->fileline(),
                new AstVarRef{nodep->fileline(), VN_AS(randomizingVarp->user2p(), NodeModule),
                              randomizingVarp, VAccess::WRITE},
                new AstConst{nodep->fileline(), AstConst::BitFalse{}}});
        }
        argsr = captured.getArgs();
        return randomizeFuncp;
    }
    // Whether a constraint classp declares reads an array, or sizes one
    static bool declaresArrayConstraints(AstClass* const classp) {
        bool reads = false;
        for (AstNode* const memberp : classp->memberspList()) {
            const AstConstraint* const constrp = VN_CAST(memberp, Constraint);
            if (!constrp) continue;
            constrp->foreach([&](const AstNodeVarRef* const refp) {
                reads |= VN_IS(refp->varp()->dtypep()->skipRefp(), NodeArrayDType)
                         || VN_IS(refp->varp()->dtypep()->skipRefp(), DynArrayDType)
                         || VN_IS(refp->varp()->dtypep()->skipRefp(), QueueDType);
            });
            constrp->foreach([&](const AstCMethodHard* const methodp) {
                reads |= methodp->method() == VCMethod::DYN_SIZE;
            });
        }
        return reads;
    }
    // Whether classes extending classp, at any depth, have constraints on arrays
    bool classesConstrainArrays(AstClass* const classp) {
        const auto it = m_classesConstrainArrays.find(classp);
        if (it != m_classesConstrainArrays.end()) return it->second;
        bool constrains = false;
        const auto derivedIt = m_derivedClasses.find(classp);
        if (derivedIt != m_derivedClasses.end()) {
            for (AstClass* const derivedp : derivedIt->second) {
                constrains
                    |= m_arrayConstrainers.count(derivedp) || classesConstrainArrays(derivedp);
            }
        }
        m_classesConstrainArrays.emplace(classp, constrains);
        return constrains;
    }
    // The function for 'randomize() with' nodep of the constraints of withp through a handle of
    // classp, which classes constraining arrays extend. An object of a class constraining or
    // resizing arrays is randomized by its own randomization, with these constraints, between
    // the phases; others by the function of newInlineRandomizeFunc. randomArgps and argsr are
    // as there.
    AstFunc* newDelegatingRandomizeFunc(AstNodeFTaskRef* nodep, AstClass* classp, AstWith* withp,
                                        const std::unordered_set<const AstVar*>& randomArgps,
                                        AstArg*& argsr) {
        FileLine* const fl = nodep->fileline();
        AstFunc* const funcp = V3Randomize::newRandomizeFunc(
            m_memberMap, classp, m_inlineUniqueNames.get(nodep), false);
        AstFunc* const delegatep = V3Randomize::newRandomizeFunc(
            m_memberMap, classp, m_inlineUniqueNames.get(nodep), false);
        m_statInlineFuncs += 2;
        AstNode* capturedp = nullptr;
        AstFunc* const inlineFuncp
            = newInlineRandomizeFunc(nodep, classp, m_inlineUniqueNames.get(nodep), withp, false,
                                     randomArgps, argsr, &capturedp);
        // The same arguments, which it passes on, or captures for the delegated setup
        std::vector<std::pair<AstVar*, AstVar*>> captures;
        AstArg* passp = nullptr;
        AstArg* delegatedPassp = nullptr;  // The same, passed to delegatep
        for (AstNode* itemp = inlineFuncp->declsp(); itemp; itemp = itemp->nextp()) {
            AstVar* const argp = VN_CAST(itemp, Var);
            if (!argp || !argp->isIO() || argp->isFuncReturn()) continue;
            AstVar* const passedp = argp->cloneTree(false);
            funcp->addDeclsp(passedp);
            AstVar* const delegatedp = argp->cloneTree(false);
            delegatep->addDeclsp(delegatedp);
            captures.emplace_back(argp, delegatedp);
            passp = AstNode::addNext(
                passp, new AstArg{fl, "", new AstVarRef{fl, passedp, VAccess::READ}});
            delegatedPassp = AstNode::addNext(
                delegatedPassp, new AstArg{fl, "", new AstVarRef{fl, passedp, VAccess::READ}});
        }
        // As for randomize(), always called by user code
        addOnceGuard(delegatep, classp, OncePhase::RAND, false, true, true, true);
        if (m_hasStaticRandc) delegatep->addStmtsp(new AstCStmt{fl, "++vlRandcCalls();"});
        AstFunc* const sizingFuncp
            = V3Randomize::newRandomizeFunc(m_memberMap, classp, ARRAY_SIZING_FUNC_NAME);
        AstVar* const sizingVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsizing",
                                              classp->findBitDType(32, 32, VSigning::SIGNED)};
        sizingVarp->funcLocal(true);
        delegatep->addDeclsp(sizingVarp);
        delegatep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, sizingVarp, VAccess::WRITE},
                                           new AstFuncRef{fl, sizingFuncp}});
        // The phases of the object's class (IEEE 1800-2023 18.6.2)
        delegatep->addStmtsp(
            newThisTaskCall(classp, getCreatePhaseTask(classp, PRE_RANDOMIZE_TASK_NAME)));
        delegatep->addStmtsp(m_solverp->lowerInlineDelegated(
            nodep, classp, delegatep, capturedp, captures,
            V3Randomize::newRandomizeFunc(m_memberMap, classp, NOCB_RANDOMIZE_FUNC_NAME),
            sizingVarp));
        addPostRandomizeStmts(
            delegatep,
            newThisTaskCall(classp, getCreatePhaseTask(classp, POST_RANDOMIZE_TASK_NAME)));
        if (m_inlineSetupClassSet.insert(classp).second) m_inlineSetupClassps.push_back(classp);
        AstVar* const fvarp = funcp->fvarp();
        funcp->addStmtsp(new AstIf{fl,
                                   new AstNeq{fl, new AstFuncRef{fl, sizingFuncp},
                                              new AstConst{fl, AstConst::WidthedValue{}, 32, 0}},
                                   new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                                 new AstFuncRef{fl, delegatep, delegatedPassp}},
                                   new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                                 new AstFuncRef{fl, inlineFuncp, passp}}});
        return funcp;
    }
    // Have each class at or below a class 'randomize() with' calls delegate through run the
    // setups of the calls, and give how its randomization resizes arrays
    void addInlineDelegation() {
        for (AstClass* const classp : m_inlineSetupClassps) {
            // classp and the classes extending it, each with whether it or a class between it
            // and classp constrains arrays, so its randomize() solves the calls even if it
            // resizes none
            std::vector<std::pair<AstClass*, bool>> belowps{{classp, false}};
            for (size_t i = 0; i < belowps.size(); ++i) {
                const auto it = m_derivedClasses.find(belowps[i].first);
                if (it == m_derivedClasses.end()) continue;
                for (AstClass* const derivedp : it->second) {
                    belowps.emplace_back(derivedp,
                                         belowps[i].second || m_arrayConstrainers.count(derivedp));
                }
            }
            std::vector<AstClass*> classps;
            classps.reserve(belowps.size());
            for (const auto& below : belowps) classps.push_back(below.first);
            m_solverp->addInlineSetupCalls(classp, classps);
            for (const auto& sizerBelow : belowps) {
                AstClass* const sizerp = sizerBelow.first;
                const bool below = sizerBelow.second;
                if (!m_memberMap.findMember(sizerp, "randomize")) continue;
                AstFunc* const funcp
                    = V3Randomize::newRandomizeFunc(m_memberMap, sizerp, ARRAY_SIZING_FUNC_NAME);
                if (funcp->stmtsp()) continue;
                const uint32_t sizing = m_solverp->arraySizing(sizerp);
                FileLine* const fl = sizerp->fileline();
                funcp->addStmtsp(new AstAssign{fl,
                                               new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE},
                                               new AstConst{fl, AstConst::WidthedValue{}, 32,
                                                            sizing  ? sizing
                                                            : below ? 2U
                                                                    : 0U}});
            }
        }
    }
    void visit(AstConstraint* nodep) override {
        VL_RESTORER(m_constraintp);
        m_constraintp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        iterateChildren(nodep);
        if (m_constraintp) m_solverp->lowerConstraintMethod(m_modp, m_constraintp, nodep);
    }
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    RandomizeVisitor(AstNetlist* nodep, const ClonedConstraints& cloneObjps,
                     const std::unordered_set<AstVar*>& elemModeArrays,
                     const RandDispatch& dispatch, const ClassDeclModMap& classDeclModps,
                     const SolvedStructHandles& solvedStructHandles)
        : m_inlineUniqueNames{"__Vrandwith"}
        , m_elemModes{elemModeArrays}
        , m_dispatch{dispatch}
        , m_cloneObjps{cloneObjps}
        , m_solverp{v3Global.solverBackendp()->newLowering(m_memberMap, m_uniqueNames, m_modeVars,
                                                           m_elemModes, cloneObjps, dispatch,
                                                           deleter())}
        , m_classDeclModps{classDeclModps}
        , m_solvedStructHandles{solvedStructHandles} {
        nodep->foreach([&](AstClass* const classp) {
            if (!classp->extendsp()) return;
            m_derivedClasses[classp->extendsp()->classp()].push_back(classp);
            m_derivedClassps.push_back(classp);
            for (const AstClassExtends* extp = VN_AS(classp->extendsp()->nextp(), ClassExtends);
                 extp; extp = VN_AS(extp->nextp(), ClassExtends)) {
                m_implementers[extp->classp()].push_back(classp);
            }
        });
        createRandomizeClassVars(nodep);
        nodep->foreach([&](AstClass* const classp) {
            if (declaresArrayConstraints(classp)) m_arrayConstrainers.insert(classp);
        });
        // randomize() then counts its calls, see newRandValue()
        m_hasStaticRandc = nodep->exists([](const AstVar* const varp) {
            return varp->isRandC() && varp->lifetime().isStatic();
        });
        nodep->foreach([&](AstClass* const classp) {
            if (!classp->user1()) return;
            // Before any class unlinks the member-selects of the constraints it shares
            if (classOwnsGlobalConstraint(classp)) {
                m_globalOwnerClassps.insert(classp);
                // Found before any class is lowered, which moves the constraints that a derived
                // class inherits
                if (constraintsReadMemberObjs(classp)) m_readsMemberObjsClassps.insert(classp);
            }
        });

        // The objects of rand handles, of the handle's class or a class extending or implementing
        // it, keep stamps; see applyOnceGuard. Also of handles in members of rand structs, held
        // by an object randomizing them in its call, as any of its members (see holdsRandHandles)
        std::vector<AstClass*> heldClassps;
        nodep->foreach([&](const AstVar* const varp) {
            if (!varp->rand().isRandomizable()) return;
            const AstNodeDType* const elemDtp = RandomizeUtil::arrayElementDTypep(varp->dtypep());
            if (const AstClassRefDType* const classRefp = VN_CAST(elemDtp, ClassRefDType)) {
                heldClassps.push_back(classRefp->classp());
            } else if (VN_IS(elemDtp->skipRefp(), NodeUOrStructDType)) {
                addStructHandles(elemDtp, heldClassps);
            }
        });
        // Also of rand handles of unpacked structs wherever declared, as of a std::randomize()
        // argument, and of handle arguments of std::randomize(); the set below takes each once
        nodep->foreach([&](AstMemberDType* const memberp) {
            if (!memberp->rand().isRandomizable()) return;
            if (const AstClassRefDType* const classRefp = VN_CAST(
                    RandomizeUtil::arrayElementDTypep(memberp->subDTypep()), ClassRefDType)) {
                heldClassps.push_back(classRefp->classp());
            }
        });
        nodep->foreach([&](const AstNodeFTaskRef* const refp) {
            if (!refp->classOrPackagep() || refp->classOrPackagep()->name() != "std") return;
            for (const AstArg* const argp : refp->argspList()) {
                if (const AstClassRefDType* const classRefp
                    = VN_CAST(RandomizeUtil::arrayElementDTypep(argp->exprp()->dtypep()),
                              ClassRefDType)) {
                    heldClassps.push_back(classRefp->classp());
                }
            }
        });
        const std::unordered_set<const AstClass*> handleClassps{heldClassps.begin(),
                                                                heldClassps.end()};
        std::unordered_map<const AstClass*, bool> handledps;
        nodep->foreach([&](AstClass* const classp) {
            if (classp->isInterfaceClass()) return;
            if (isHandleClass(classp, handleClassps, handledps)) {
                m_randTargets.insert(stampOwnerp(classp));
            }
        });
        iterate(nodep);
        addInlineDelegation();
        // The classes implementing an interface class whose handles read the flag provide it
        for (AstClass* const ifacep : m_randomizingIfaces) {
            nodep->foreach([&](AstClass* const classp) {
                if (!classp->isInterfaceClass() && implementsIface(classp, ifacep)) {
                    getCreateRandomizingGetter(classp);
                }
            });
        }
        // Grows while the methods of member objects and derived classes are created
        for (size_t i = 0; i < m_randomizeNullFuncs.size(); ++i) {
            addRandomizeNullBody(std::get<0>(m_randomizeNullFuncs[i]),
                                 std::get<1>(m_randomizeNullFuncs[i]),
                                 std::get<2>(m_randomizeNullFuncs[i]));
        }
        m_solverp->buildFailureRestores();
        for (const OnceGuard& guard : m_onceGuards) applyOnceGuard(guard);
        // Of an object of a class merged by its own class, each part of the basic randomization
        // runs once per randomize() call not made by an object holding the object, by a stamp of
        // the call (applyOncePerCall); of an object a joint solve reaches, once in that solve,
        // by its frame (addBasicOnceGuards), whose stamps a failed solve restores. Applied in
        // that order, so of an object both reach, the joint solve's check is the outer one: a
        // part runs once in the solve, and not again in the call if the solve ran it.
        for (const OncePerCall& once : m_oncePerCallFuncps) applyOncePerCall(once);
        // The classes copying their variables are known once all are lowered
        for (const auto& post : m_classPostIfs) {
            m_solverp->deferNestedPost(std::get<0>(post), std::get<1>(post), std::get<2>(post));
        }
        m_solverp->markWalkCalls();
        addBasicOnceGuards(nodep);
        m_solverp->finish();
        addRandSetupGuards();
        nodep->foreach([&](AstConstraint* constrp) {
            VL_DO_DANGLING(pushDeletep(constrp->unlinkFrBack()), constrp);
        });
    }
    ~RandomizeVisitor() override {
        V3Stats::addStatSum("Randomize, Interface class search steps", m_statIfaceSteps);
        V3Stats::addStatSum("Randomize, Pre-randomize second pass handles", m_statPreSecondPass);
        V3Stats::addStatSum("Randomize, Solved object stamps", m_statSolvedStamps);
        V3Stats::addStat("Randomize, Rand class handles eligible to merge through derived classes",
                         m_statDerivedMerged);
        V3Stats::addStat("Randomize, Per-instance mode array sizing tasks", m_statModeInits);
        V3Stats::addStatSum("Randomize, randomize() with functions", m_statInlineFuncs);
    }
};

//######################################################################
// Protect the names of variables in the randomizer's strings

// Whether pin 'pin' of a randomizer call of 'method' holds no name of the design: a file name,
// which V3EmitCFunc protects as such, or the fixed reason of a warning
static bool isRandomizerNoNamePin(VCMethod method, size_t pin) {
    return (pin == 2
            && (method == VCMethod::RANDOMIZER_HARD || method == VCMethod::RANDOMIZER_SOFT
                || method == VCMethod::RANDOMIZER_SOFT_DIST
                || method == VCMethod::RANDOMIZER_DIST_ADD))
           || ((pin == 1 || pin == 3) && method == VCMethod::RANDOMIZER_STATE_CONSTR)
           || (pin == 8 && method == VCMethod::RANDOMIZER_CANDIDATE);
}

// Collects, for RandomizeProtectNames, the nodes of a tree holding strings of constraint text,
// each once: not those in a value of the design the text reads, whose strings, as a key "k" of
// an associative array, are no names. Such a value is a key of an associative array or an
// argument of its methods, an operand of a method of a string, an argument of a function, or
// the string operand of an operation giving another value, as a comparison, with all below it.
class RandomizeStringCollector final : public VNVisitorConst {
    std::vector<AstNode*>& m_nodepsr;  // Where collected
    std::unordered_set<AstNode*>& m_seenr;  // Those collected, of any tree
    bool m_value = false;  // In a value of the design

    void collect(AstNode* nodep) {
        if (!m_value && m_seenr.insert(nodep).second) m_nodepsr.push_back(nodep);
    }
    // Iterate nodep, a value of the design if 'value'
    void iterateValue(AstNode* nodep, bool value) {
        VL_RESTORER(m_value);
        m_value = m_value || value;
        iterateAndNextConstNull(nodep);
    }

    void visit(AstConst* nodep) override { collect(nodep); }
    void visit(AstText* nodep) override { collect(nodep); }
    void visit(AstSFormatF* nodep) override {
        collect(nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeSel* nodep) override {
        iterateConst(nodep->fromp());
        iterateValue(nodep->bitp(), true);
    }
    void visit(AstCMethodHard* nodep) override {
        const AstNodeDType* const fromDtp = nodep->fromp()->dtypep()->skipRefp();
        const bool ofString = nodep->fromp()->isString();
        iterateValue(nodep->fromp(), ofString);
        const bool value
            = ofString || VN_IS(fromDtp, AssocArrayDType) || VN_IS(fromDtp, WildcardArrayDType);
        // Of a randomizer call in a value, as of a read by its object, not a pin holding no name
        size_t pin = 0;
        for (AstNode* pinp = nodep->pinsp(); pinp; pinp = pinp->nextp(), ++pin) {
            if (isRandomizerNoNamePin(nodep->method(), pin)) continue;
            VL_RESTORER(m_value);
            m_value = m_value || value;
            iterateConst(pinp);
        }
    }
    void visit(AstArg* nodep) override { iterateValue(nodep->exprp(), true); }
    void visit(AstNodeBiop* nodep) override {
        iterateValue(nodep->lhsp(), !nodep->isString() && nodep->lhsp()->isString());
        iterateValue(nodep->rhsp(), !nodep->isString() && nodep->rhsp()->isString());
    }
    void visit(AstNodeUniop* nodep) override {
        iterateValue(nodep->lhsp(), !nodep->isString() && nodep->lhsp()->isString());
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    RandomizeStringCollector(AstNode* nodep, std::vector<AstNode*>& nodepsr,
                             std::unordered_set<AstNode*>& seenr)
        : m_nodepsr{nodepsr}
        , m_seenr{seenr} {
        iterateConst(nodep);
    }
};

// Under --protect-ids, the names of variables in the strings the randomizer is given, as the
// names of the solver's variables in write_var() and the constraints of hard(), are protected
// as the C++ names are, so that the generated code holds none of them. The randomizer reads
// the names only as given, but for the members of a constrained struct, whose names it is
// given protected too (see V3EmitCHeaders). Text built in string variables that the strings
// read, as the text of a constraint in a foreach, is protected likewise.
class RandomizeProtectNames final {
    // Of each variable and member of a struct or union, its name
    std::unordered_set<std::string> m_names;

    // Collects the variables holding constraint text (see AstVar::solverText) that are
    // arguments, as the path of the objects merged (see newJointMergep), and their writes: the
    // arguments of the calls for them, given by position
    class TextArgCollector final : public VNVisitorConst {
        // Of each such variable, its writes
        std::unordered_map<const AstVar*, std::vector<AstNode*>>& m_writersr;
        std::vector<const AstVar*>& m_varpsr;  // Each such variable written, once
        // Of each task or function, such arguments of it, with their positions; kept for the
        // collection only, in which no declaration changes
        std::unordered_map<const AstNodeFTask*, std::vector<std::pair<size_t, const AstVar*>>>
            m_textPorts;

        const std::vector<std::pair<size_t, const AstVar*>>& textPorts(const AstNodeFTask* taskp) {
            const auto pair
                = m_textPorts.emplace(taskp, std::vector<std::pair<size_t, const AstVar*>>{});
            if (pair.second) {
                size_t pos = 0;
                for (AstNode* declp = taskp->declsp(); declp; declp = declp->nextp()) {
                    const AstVar* const portp = VN_CAST(declp, Var);
                    if (!portp || !portp->isIO() || portp == taskp->fvarp()) continue;
                    if (portp->solverText()) pair.first->second.emplace_back(pos, portp);
                    ++pos;
                }
            }
            return pair.first->second;
        }

        void visit(AstNodeFTaskRef* nodep) override {
            if (const AstNodeFTask* const taskp = nodep->taskp()) {
                const AstArg* argp = nodep->argsp();
                size_t pos = 0;
                for (const auto& posPort : textPorts(taskp)) {
                    for (; argp && pos < posPort.first; ++pos) {
                        argp = VN_AS(argp->nextp(), Arg);
                    }
                    // The calls made for it give each argument, by position
                    UASSERT_OBJ(argp && argp->name().empty() && argp->exprp(), nodep,
                                "Text argument not given by position");
                    std::vector<AstNode*>& writesr = m_writersr[posPort.second];
                    if (writesr.empty()) m_varpsr.push_back(posPort.second);
                    writesr.push_back(argp->exprp());
                }
            }
            iterateChildrenConst(nodep);
        }
        void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    public:
        TextArgCollector(AstNetlist* netlistp,
                         std::unordered_map<const AstVar*, std::vector<AstNode*>>& writersr,
                         std::vector<const AstVar*>& varpsr)
            : m_writersr{writersr}
            , m_varpsr{varpsr} {
            iterateConst(netlistp);
        }
    };

    // Whether the word of text at pos, of length len, is not a name but part of a solver
    // literal, format or symbol
    static bool notName(const std::string& text, size_t pos, size_t len) {
        static const std::unordered_set<std::string> s_reserved{
            "_",           "and",    "or",          "not",          "xor",     "ite",
            "distinct",    "select", "store",       "concat",       "extract", "zero_extend",
            "sign_extend", "repeat", "rotate_left", "rotate_right", "true",    "false",
            "let",         "forall", "exists",      "as",           "Array",   "BitVec",
            "Bool",        "Int",    "Real",        "assert",       "bv2nat",  "nat2bv",
            "int2bv",      "bv2int", "bvnot",       "bvand",        "bvor",    "bvneg",
            "bvadd",       "bvmul",  "bvudiv",      "bvurem",       "bvshl",   "bvlshr",
            "bvult",       "bvnand", "bvnor",       "bvxor",        "bvxnor",  "bvcomp",
            "bvsub",       "bvsdiv", "bvsrem",      "bvsmod",       "bvashr",  "bvule",
            "bvugt",       "bvuge",  "bvslt",       "bvsle",        "bvsgt",   "bvsge"};
        const std::string word = text.substr(pos, len);
        if (std::isdigit(static_cast<unsigned char>(word[0]))) return true;
        // A format's conversion, a literal's base, or a solver theory symbol
        if (pos && (text[pos - 1] == '%' || text[pos - 1] == '#')) return true;
        // A bit-vector literal, as bv5 of (_ bv5 8)
        if (word.size() > 2 && word.compare(0, 2, "bv") == 0
            && word.find_first_not_of("0123456789", 2) == std::string::npos) {
            return true;
        }
        // The head of an indexed identifier
        if (pos >= 3 && text.compare(pos - 3, 3, "(_ ") == 0) return true;
        return s_reserved.count(word) > 0;
    }
    // The protected form of 'word', a name or the solver symbol of one: renamed from a reserved
    // word (see SmtUtil::smtSymbol), or reading an associative array by a random key (see
    // VlRandomizer::key_set); or empty if it is none of these
    std::string protectSymbol(const std::string& word) const {
        static const std::string s_smtPrefix = "__Vsmt_";
        static const std::string s_readPrefix = "__Vrd_";
        if (m_names.count(word)) return VIdProtect::protect(word);
        if (word.compare(0, s_smtPrefix.size(), s_smtPrefix) == 0
            && m_names.count(word.substr(s_smtPrefix.size()))) {
            return s_smtPrefix + VIdProtect::protect(word.substr(s_smtPrefix.size()));
        }
        if (word.size() > s_readPrefix.size()
            && word.compare(0, s_readPrefix.size(), s_readPrefix) == 0) {
            // Named from the array's name as the randomizer is given it, protected as text, so
            // as a reserved word not at all
            const std::string name = word.substr(s_readPrefix.size());
            const std::string protectedName = protect(name);
            if (protectedName != name) return s_readPrefix + protectedName;
        }
        return "";
    }
    // Text with the names in it protected
    std::string protect(const std::string& text) const {
        std::string out;
        size_t pos = 0;
        while (pos < text.size()) {
            const char c = text[pos];
            if (!std::isalnum(static_cast<unsigned char>(c)) && c != '_' && c != '$') {
                out += c;
                ++pos;
                continue;
            }
            size_t end = pos;
            while (end < text.size()
                   && (std::isalnum(static_cast<unsigned char>(text[end])) || text[end] == '_'
                       || text[end] == '$')) {
                ++end;
            }
            const std::string word = text.substr(pos, end - pos);
            std::string symbol;
            if (notName(text, pos, end - pos)) {
                out += word;
            } else if (word.size() > 8 && word.compare(0, 3, "__V") == 0
                       && word.compare(word.size() - 5, 5, "_size") == 0) {
                // The size of a dynamic array or queue (see SmtUtil::sizeVarName), named from
                // its array's name as that is given, as the randomizer names it (see
                // VlRandomizerState::sizeVarp), not as the size variable's own name
                const std::string arrayName = word.substr(3, word.size() - 8);
                symbol = protectSymbol(arrayName);
                out += "__V" + (symbol.empty() ? arrayName : symbol) + "_size";
            } else if (!(symbol = protectSymbol(word)).empty()) {
                out += symbol;
            } else {
                out += word;
            }
            pos = end;
        }
        return out;
    }
    // Protect the names in the string of nodep, one RandomizeStringCollector collected
    void protectString(AstNode* nodep) const {
        if (AstConst* const constp = VN_CAST(nodep, Const)) {
            if (!constp->num().isString()) return;
            const std::string text = constp->num().toString();
            const std::string newText = protect(text);
            if (newText == text) return;
            constp->replaceWith(new AstConst{constp->fileline(), AstConst::String{}, newText});
            VL_DO_DANGLING(constp->deleteTree(), constp);
        } else if (AstSFormatF* const formatp = VN_CAST(nodep, SFormatF)) {
            formatp->text(protect(formatp->text()));
        } else if (AstText* const textp = VN_CAST(nodep, Text)) {
            // Of C++ text, only the string literals
            const std::string& text = textp->text();
            std::string newText;
            bool quoted = false;
            size_t start = 0;
            for (size_t i = 0; i <= text.size(); ++i) {
                if (i < text.size() && (text[i] != '"' || (i && text[i - 1] == '\\'))) {
                    continue;
                }
                const std::string part = text.substr(start, i - start);
                newText += quoted ? protect(part) : part;
                if (i < text.size()) newText += '"';
                quoted = !quoted;
                start = i + 1;
            }
            if (newText == text) return;
            textp->replaceWith(new AstText{textp->fileline(), newText});
            VL_DO_DANGLING(textp->deleteTree(), textp);
        }
    }

public:
    explicit RandomizeProtectNames(AstNetlist* netlistp) {
        netlistp->foreach([&](const AstVar* varp) { m_names.insert(varp->name()); });
        netlistp->foreach([&](const AstMemberDType* itemp) { m_names.insert(itemp->name()); });
        std::vector<AstCMethodHard*> callps;
        netlistp->foreach([&](AstCMethodHard* callp) {
            const AstBasicDType* const basicp
                = VN_CAST(callp->fromp()->dtypep()->skipRefp(), BasicDType);
            if (basicp && (basicp->isRandomGenerator() || basicp->isStdRandomGenerator())) {
                callps.push_back(callp);
            }
        });
        // Constraint text is built in variables marked as holding it (see AstVar::solverText),
        // which the calls read, not in variables of the design, whose strings, as one a
        // constraint reads the length of, are kept. The writes of each text variable, by
        // assignments, never by $sformat (asserted).
        std::unordered_map<const AstVar*, std::vector<AstNode*>> writersp;
        netlistp->foreach([&](AstNodeAssign* assignp) {
            const AstNodeVarRef* const refp = VN_CAST(assignp->lhsp(), NodeVarRef);
            if (refp && refp->varp()->solverText()) {
                writersp[refp->varp()].push_back(assignp->rhsp());
            }
        });
        netlistp->foreach([&](const AstSFormat* formatp) {
            const AstNodeVarRef* const refp = VN_CAST(formatp->lhsp(), NodeVarRef);
            UASSERT_OBJ(!refp || !refp->varp()->solverText(), formatp,
                        "Constraint text variable written by $sformat");
        });
        // And by the arguments of calls for such a variable that is an argument
        std::vector<const AstVar*> argVarps;
        TextArgCollector{netlistp, writersp, argVarps};
        // The text variables a text read reads, to protect the text they hold too. Text is
        // built in variables, not returned by functions, so a function's result is not
        // followed.
        std::vector<const AstVar*> textVarps;
        std::unordered_set<const AstVar*> textVarSet;
        const auto addTextVars = [&](AstNode* nodep) {
            nodep->foreach([&](const AstNodeVarRef* refp) {
                if (refp->varp()->solverText() && textVarSet.insert(refp->varp()).second) {
                    textVarps.push_back(refp->varp());
                }
            });
        };
        // An argument holding text, as a path, also if no call reads it
        for (const AstVar* const varp : argVarps) {
            if (textVarSet.insert(varp).second) textVarps.push_back(varp);
        }
        // All collected first, each once, as a node protected may be replaced
        std::vector<AstNode*> nodeps;
        std::unordered_set<AstNode*> seen;
        for (AstCMethodHard* const callp : callps) {
            size_t pin = 0;
            for (AstNode* pinp = callp->pinsp(); pinp; pinp = pinp->nextp(), ++pin) {
                // The file name of hard(), soft() and the like is protected as a file name
                // (see V3EmitCFunc); the reason of a warning holds no name
                if (isRandomizerNoNamePin(callp->method(), pin)) continue;
                addTextVars(pinp);
                RandomizeStringCollector{pinp, nodeps, seen};
            }
        }
        // Each variable once, each write once, as a variable is listed once
        for (size_t i = 0; i < textVarps.size(); ++i) {
            const auto it = writersp.find(textVarps[i]);
            if (it == writersp.end()) continue;
            for (AstNode* const writep : it->second) {
                addTextVars(writep);
                RandomizeStringCollector{writep, nodeps, seen};
            }
        }
        for (AstNode* const nodep : nodeps) protectString(nodep);
    }
};

//######################################################################
// Randomize method class functions

// SMT application of op to one or more terms, a single term standing alone
static std::string smtJoin(const char* op, const std::vector<std::string>& terms) {
    // SMT-LIB 2.6 'and'/'or' take at least two arguments
    if (terms.size() == 1) return terms[0];
    std::string result = std::string{"("} + op;
    for (const std::string& term : terms) result += " " + term;
    return result + ")";
}

// SMT Bool term restricting packed valueExpr to its enum values, empty if it holds no enum
static std::string enumDomainTerm(const AstNodeDType* dtypep, const std::string& valueExpr) {
    dtypep = dtypep->skipRefToEnump();
    std::vector<std::string> terms;
    if (const AstEnumDType* const enumDtp = VN_CAST(dtypep, EnumDType)) {
        for (const AstEnumItem* const itemp : enumDtp->originalOrThisDTypep()->itemspList()) {
            const V3Number& num = VN_AS(itemp->valuep(), Const)->num();
            if (num.isFourState()) continue;  // The solver can't produce X/Z
            terms.push_back("(= " + valueExpr + " (_ bv" + num.toDecimalU() + " "
                            + cvtToStr(enumDtp->width()) + "))");
        }
        return terms.empty() ? "false" : smtJoin("or", terms);
    }
    // Enums inside packed arrays constrain their bit slice; not enum members of a packed
    // struct or union (IEEE 1800-2023 18.4)
    if (const AstPackArrayDType* const arrayDtp = VN_CAST(dtypep, PackArrayDType)) {
        const AstNodeDType* const elemDtp = arrayDtp->subDTypep();
        const int width = elemDtp->width();
        for (int i = 0; i < arrayDtp->elementsConst(); ++i) {
            const std::string term
                = enumDomainTerm(elemDtp, "((_ extract " + cvtToStr(i * width + width - 1) + " "
                                              + cvtToStr(i * width) + ") " + valueExpr + ")");
            if (term.empty()) break;  // No element holds an enum
            terms.push_back(term);
        }
    }
    return terms.empty() ? "" : smtJoin("and", terms);
}

std::string V3Randomize::enumDomain(AstNodeDType* dtypep) {
    return enumDomainTerm(RandomizeUtil::arrayElementDTypep(dtypep), "__Ve");
}

// Restrict each solver variable holding enums, or an array of such, to the enum's values
static void addEnumDomains(AstNetlist* nodep) {
    // At each registration, after lowering, so registrations made or copied anywhere are
    // covered: members reached through handles, elements of arrays, fields of object-array
    // elements (IEEE 1800-2023 18.4). Enum fields of unpacked structs are registered, with
    // their domain, by the runtime from the struct's memberEnumDomains().
    std::vector<AstCMethodHard*> writeVarps;
    nodep->foreach([&](AstCMethodHard* const methodp) {
        if (methodp->method() == VCMethod::RANDOMIZER_WRITE_VAR) writeVarps.push_back(methodp);
    });
    for (AstCMethodHard* const writeVarp : writeVarps) {
        // The type of the variable, as a cast of the same width the constraint reads it under
        // can retype the reference
        const AstNodeExpr* const varExprp = writeVarp->pinsp();
        AstNodeDType* dtp = varExprp->dtypep();
        if (const AstNodeVarRef* const refp = VN_CAST(varExprp, NodeVarRef)) {
            dtp = refp->varp()->dtypep();
        } else if (const AstMemberRef* const memberRefp = VN_CAST(varExprp, MemberRef)) {
            dtp = memberRefp->varp()->dtypep();
        }
        const std::string domain = V3Randomize::enumDomain(dtp);
        if (domain.empty()) continue;
        FileLine* const fl = writeVarp->fileline();
        AstNode* const namep = writeVarp->pinsp()->nextp()->nextp();  // After variable, width
        AstCMethodHard* const domainp = new AstCMethodHard{
            fl, writeVarp->fromp()->cloneTreePure(false), VCMethod::RANDOMIZER_ENUM_DOMAIN,
            VN_AS(namep, NodeExpr)->cloneTreePure(false)};
        domainp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "\"" + domain + "\""});
        domainp->dtypeSetVoid();
        AstNode* const domainStmtp = domainp->makeStmt();
        VN_AS(writeVarp->backp(), StmtExpr)->addNextHere(domainStmtp);
        // The values of an enum of each element, as ranges, for the runtime to sample within
        // without parsing the domain
        const AstEnumDType* const enumDtp
            = VN_CAST(RandomizeUtil::arrayElementDTypep(dtp)->skipRefToEnump(), EnumDType);
        if (!enumDtp || enumDtp->width() > VL_IDATASIZE) continue;
        std::vector<uint32_t> values;
        for (const AstEnumItem* const itemp : enumDtp->originalOrThisDTypep()->itemspList()) {
            const V3Number& num = VN_AS(itemp->valuep(), Const)->num();
            if (!num.isFourState()) values.push_back(num.toUInt());
        }
        std::sort(values.begin(), values.end());
        // Runs ascending and maximal, each starting above the end of the last plus one, as the
        // runtime keeps them as they come (see VlRandomizerState::enum_range)
        AstNode* lastp = domainStmtp;
        for (size_t i = 0; i < values.size();) {
            size_t end = i + 1;
            while (end < values.size() && values[end] <= values[end - 1] + 1) ++end;
            AstCMethodHard* const rangep = new AstCMethodHard{
                fl, writeVarp->fromp()->cloneTreePure(false), VCMethod::RANDOMIZER_ENUM_RANGE,
                VN_AS(namep, NodeExpr)->cloneTreePure(false)};
            rangep->addPinsp(new AstConst{fl, AstConst::WidthedValue{}, VL_IDATASIZE, values[i]});
            rangep->addPinsp(
                new AstConst{fl, AstConst::WidthedValue{}, VL_IDATASIZE, values[end - 1]});
            rangep->dtypeSetVoid();
            AstNode* const rangeStmtp = rangep->makeStmt();
            lastp->addNextHere(rangeStmtp);
            lastp = rangeStmtp;
            i = end;
        }
    }
}

void V3Randomize::constraintReadVars(AstNetlist* nodep,
                                     std::unordered_set<const AstVar*>& readpsr) {
    nodep->foreach([&](const AstConstraint* const constrp) {
        constrp->foreach([&](const AstNodeVarRef* const refp) { readpsr.insert(refp->varp()); });
        constrp->foreach([&](const AstMemberRef* const refp) { readpsr.insert(refp->varp()); });
    });
    // Inline ones too, which read the members of the object randomized through its lambda
    // argument
    nodep->foreach([&](const AstNodeFTaskRef* const refp) {
        if (const AstWith* const withp = refp->withp()) {
            withp->foreach([&](const AstMemberRef* const memberRefp) {
                if (VN_IS(pathRootp(memberRefp), LambdaArgRef)) readpsr.insert(memberRefp->varp());
            });
        }
    });
}

bool V3Randomize::isSolverElemArray(const AstNodeDType* dtypep) {
    const AstUnpackArrayDType* arrp = VN_CAST(dtypep->skipRefp(), UnpackArrayDType);
    if (!arrp) return false;
    while (const AstUnpackArrayDType* const subp
           = VN_CAST(arrp->subDTypep()->skipRefp(), UnpackArrayDType)) {
        arrp = subp;
    }
    return arrp->subDTypep()->skipRefp()->isIntegralOrPacked();
}

void V3Randomize::randomizeNetlist(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    {
        // Keyed by constraints, which are not deleted until RandomizeVisitor's end
        ClonedConstraints cloneObjps;
        std::unordered_set<AstVar*> elemModeArrays;
        // Before constraints are cloned, which would declare more in their classes
        RandDispatch dispatch{nodep};
        SolvedStructHandles solvedStructHandles;
        const RandomizeMarkVisitor markVisitor{nodep, cloneObjps, elemModeArrays, dispatch,
                                               solvedStructHandles};
        // Once the handles solved by constraints are marked
        dispatch.findJointSolves(nodep);
        const RandomizeVisitor randomizeVisitor{nodep,
                                                cloneObjps,
                                                elemModeArrays,
                                                dispatch,
                                                markVisitor.classDeclModps(),
                                                solvedStructHandles};
        for (const auto& it : cloneObjps) it.second.objp->deleteTree();
    }
    addEnumDomains(nodep);
    if (v3Global.opt.protectIds()) RandomizeProtectNames{nodep};
    V3Global::dumpCheckGlobalTree("randomize", 0, dumpTreeEitherLevel() >= 3);
}

AstFunc* V3Randomize::newRandomizeFunc(VMemberMap& memberMap, AstClass* nodep,
                                       const std::string& name, bool allowVirtual,
                                       bool childDType) {
    AstFunc* funcp = VN_AS(memberMap.findMember(nodep, name), Func);
    if (!funcp) {
        v3Global.useRandomizeMethods(true);
        if (childDType) {
            funcp = new AstFunc{nodep->fileline(), name, VFlagChildDType{},
                                new AstBasicDType{nodep->fileline(), VBasicDTypeKwd::INT}};
        } else {
            // IEEE says int return of 0/1
            funcp = new AstFunc{nodep->fileline(), name,
                                nodep->findBitDType(32, 32, VSigning::SIGNED)};
        }
        funcp->fileline()->warnOff(V3ErrorCode::NORETURN, true);
        funcp->classMethod(true);
        funcp->isVirtual(allowVirtual && nodep->isExtended());
        nodep->addMembersp(funcp);
        memberMap.insert(nodep, funcp);
    }
    return funcp;
}

AstFunc* V3Randomize::newRandomizeStdFunc(AstNodeModule* nodep, const std::string& name) {
    AstFunc* funcp = nullptr;
    v3Global.useRandomizeMethods(true);
    funcp = new AstFunc{nodep->fileline(), name, nodep->findBitDType(32, 32, VSigning::SIGNED)};
    if (VN_IS(nodep, Class)) {
        funcp->classMethod(true);
    } else {
        // Large, so do not repeat it in each caller
        funcp->addDeclsp(new AstPragma{nodep->fileline(), VPragmaType::NO_INLINE_TASK});
    }
    nodep->addStmtsp(funcp);
    return funcp;
}

AstFunc* V3Randomize::newSRandomFunc(VMemberMap& memberMap, AstClass* nodep) {
    AstClass* const basep = nodep->baseMostClassp();
    AstFunc* funcp = VN_AS(memberMap.findMember(basep, "srandom"), Func);
    if (!funcp) {
        v3Global.useRandomizeMethods(true);
        AstNodeDType* const dtypep
            = basep->findBitDType(32, 32, VSigning::SIGNED);  // IEEE says argument 0/1
        AstVar* const ivarp = new AstVar{basep->fileline(), VVarType::MEMBER, "seed", dtypep};
        ivarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        ivarp->funcLocal(true);
        ivarp->direction(VDirection::INPUT);
        funcp = new AstFunc{basep->fileline(), "srandom"};
        funcp->addDeclsp(ivarp);
        funcp->classMethod(true);
        funcp->isVirtual(false);
        basep->addMembersp(funcp);
        memberMap.insert(basep, funcp);
        // For std::process, seed the per-process RNG via m_process->srandom()
        // For regular classes, seed the per-object RNG via __Vm_rng
        AstCStmt* const cstmtp = new AstCStmt{basep->fileline()};
        if (basep->name() == "process") {
            cstmtp->add("m_process->srandom(");
        } else {
            cstmtp->add("__Vm_rng.srandom(");
            basep->needRNG(true);
        }
        cstmtp->add(new AstVarRef{basep->fileline(), ivarp, VAccess::READ});
        cstmtp->add(");");
        funcp->addStmtsp(cstmtp);
    }
    return funcp;
}

bool V3Randomize::isRandomizeTarget(const AstNodeExpr* exprp, const AstNodeExpr* fromp) {
    // V3LinkDot copied the target into each argument, which is an lvalue, so a
    // sameTree() would fail on the access. Compare the selected objects instead.
    while (exprp->type() == fromp->type()) {
        if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            return refp->varp() == VN_AS(fromp, VarRef)->varp();
        } else if (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
            const AstMemberRef* const fromSelp = VN_AS(fromp, MemberRef);
            if (selp->varp() != fromSelp->varp()) return false;
            exprp = selp->fromp();
            fromp = fromSelp->fromp();
        } else if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
            const AstArraySel* const fromSelp = VN_AS(fromp, ArraySel);
            if (!selp->bitp()->sameTree(fromSelp->bitp())) return false;
            exprp = selp->fromp();
            fromp = fromSelp->fromp();
        } else if (const AstNodeFTaskRef* const callp = VN_CAST(exprp, NodeFTaskRef)) {
            // The object a function or method returns
            const AstNodeFTaskRef* const fromCallp = VN_AS(fromp, NodeFTaskRef);
            if (callp->taskp() != fromCallp->taskp()) return false;
            // V3Width gave both calls of the same function an argument per port
            const AstArg* fromArgp = fromCallp->argsp();
            for (const AstArg* argp = callp->argsp(); argp; argp = VN_AS(argp->nextp(), Arg)) {
                if (!argp->sameTree(fromArgp)) return false;
                fromArgp = VN_AS(fromArgp->nextp(), Arg);
            }
            const AstMethodCall* const methodCallp = VN_CAST(callp, MethodCall);
            if (!methodCallp) return true;
            exprp = methodCallp->fromp();
            fromp = VN_AS(fromCallp, MethodCall)->fromp();
        } else {
            return false;
        }
    }
    return false;
}
