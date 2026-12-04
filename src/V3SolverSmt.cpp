// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: SMT-LIB constraint solver back-end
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
// V3SolverSmt's Transformations:
//
// Implements V3SolverBackend for solvers driven through SMT-LIB2 text by the
// VlRandomizer runtime (include/verilated_random.h), e.g. z3 or cvc5.
//
// Each class with constraints:
//      * gets a VlRandomizer member ('constraint'), set up in new()
//      * each constraint block becomes a <name>_setup_constraint task, which
//        registers variables (write_var) and adds SMT-LIB expressions (hard,
//        soft) built by ConstraintExprVisitor; __Vsetup_constraints calls them
//        in priority order (deepest-nested global constraints first)
//      * randomize() clears, re-runs the setup and calls the solver; arrays
//        with constrained sizes take a two-phase solve (sizes, then elements)
//      * eligible random struct fields absent before resizing use class-owned
//        staged storage in the size solve, under their canonical member names;
//        the phase flag is saved/restored, and final setup rebinds real members
//      * numeric field defaults and frozen-mode reads keep the member datatype;
//        reduction/function values keep preparation in their own evaluation scope
//      * a dist is lowered to a weighted bucket draw ahead of the constraints,
//        but an independent one (see lowerIndependentDist), which registers its
//        buckets for the runtime to draw against the solver (dist_add)
// In the constraints of a class whose objects may be merged into another's randomizer
// (see RandDispatch), a read of a rand member through a non-rand class handle is a
// candidate: VlRandomizer::candidate() names it, and the solve reads the variable for the
// same storage it randomizes, if any, else the value read.
// Each randomize() with {...} and std::randomize() with {...}:
//      * lowers its constraints into a local VlRandomizer, derived from the
//        class one for randomize() with {...}
//
// Runs within the V3Randomize pass, and uses the AstNode user fields it
// documents; those owned by this back-end are:
//  AstVar::user3()         -> bool. Handled in constraints (shared with front end)
//  AstClass::user3p()      -> AstVar*.  Constrained randomizer variable
//  AstConstraint::user2p() -> AstTask*. Pointer to constraint setup procedure
//  AstConstraint::user3p() -> AstTask*. Pointer to resize procedure
//  AstConstraintForeach::user3p() -> AstNodeStmt*. Dist bucket preamble stmts (foreach case)
//  AstVar::user4p()        -> AstVar*.  Size variable for constrained queues
//  AstVarRef::user3p()     -> AstVar*.  Array whose '.size()' this size variable replaced
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "verilatedos.h"

#include "V3SolverSmt.h"

#include "V3Const.h"
#include "V3EmitV.h"
#include "V3File.h"
#include "V3MemberMap.h"
#include "V3Randomize.h"
#include "V3Stats.h"
#include "V3Task.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Helpers shared by the lowering visitors

// A value with x or z bits in a constraint, written or of parameter paramp, is an error
static void fourStateError(const AstNode* nodep, const AstConst* valuep, const AstVar* paramp) {
    nodep->v3error("Constraint expression "
                   << (paramp ? "reads parameter " + paramp->prettyNameQ() + " of" : "has")
                   << " 4-state value '" << valuep->num().ascii()
                   << "' (x, z or '?' bits), but constraints support only 2-state values"
                      " (IEEE 1800-2023 18.3).");
}

// Report each x or z in nodep, written or of a 4-state parameter, as an error; return
// whether there was none. Constraints support only 2-state values (IEEE 1800-2023 18.3).
static bool checkTwoState(AstNode* nodep) {
    bool twoState = true;
    nodep->foreach([&](const AstNodeExpr* exprp) {
        const AstVarRef* const refp = VN_CAST(exprp, VarRef);
        const AstVar* const paramp
            = refp && refp->varp()->isParam() && refp->varp()->dtypep()->skipRefp()->isFourstate()
                  ? refp->varp()
                  : nullptr;
        const AstConst* const valuep
            = paramp ? VN_CAST(paramp->valuep(), Const) : VN_CAST(exprp, Const);
        if (valuep && valuep->num().isAnyXZ()) {
            fourStateError(exprp, valuep, paramp);
            twoState = false;
        }
    });
    return twoState;
}

static bool isDivModPow(const AstNode* nodep) {
    return VN_IS(nodep, Div) || VN_IS(nodep, DivS) || VN_IS(nodep, ModDiv) || VN_IS(nodep, ModDivS)
           || VN_IS(nodep, Pow) || VN_IS(nodep, PowSS) || VN_IS(nodep, PowSU)
           || VN_IS(nodep, PowUS);
}

// SMT constant with the value of nodep
static AstSFormatF* getConstFormat(AstNodeExpr* nodep) {
    // Constraints support only 2-state values (IEEE 1800-2023 18.3): an x or z written in
    // one, also by a 4-state parameter, is an error. As a computable value is formatted
    // whole, without visiting it, its subtree is searched.
    checkTwoState(nodep);
    std::vector<AstNodeBiop*> opps;  // Divisions, moduli and powers, outermost first
    nodep->foreach([&](AstNodeBiop* opp) {
        if (isDivModPow(opp)) opps.push_back(opp);
    });
    // The x of a division or modulus by zero, or of a power of 0 with a negative exponent,
    // of 2-state values is 0 where it is given (11.3.4), as in procedural code, so the value
    // does not depend on how its expression is grouped: innermost first, each is folded
    for (auto it = opps.rbegin(); it != opps.rend(); ++it) {
        AstNodeExpr* const foldedp = V3Const::constifyEdit(*it);
        if (*it == nodep) nodep = foldedp;
        AstConst* const constp = VN_CAST(foldedp, Const);
        if (constp && constp->num().isAnyXZ()) constp->num().setAllBits0();
    }
    nodep = V3Const::constifyEdit(nodep);
    // Any other x folding gives is 0 too, so no x or z is formatted
    if (AstConst* const constp = VN_CAST(nodep, Const)) {
        if (constp->num().isAnyXZ()) {
            const V3Number num{constp->num()};
            constp->num().opBitsOne(num);
        }
    }
    FileLine* const fl = nodep->fileline();
    // A constant wider than 64 bits is an indexed literal of its unsigned value, whose text does
    // not grow with the width for a small value as a binary or hex one does. A value computed
    // when randomize() is called stays hex or binary, which is formatted word by word.
    const AstConst* const constp = VN_CAST(nodep, Const);
    if (constp && nodep->width() > VL_QUADSIZE) {
        const std::string literal
            = "(_ bv" + constp->num().toDecimalU() + " " + cvtToStr(nodep->width()) + ")";
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        return new AstSFormatF{fl, literal, false, nullptr};
    }
    return new AstSFormatF{fl, (nodep->width() & 3) ? "#b%b" : "#x%x", false, nodep};
}

// Call f on each field that the solver registers for an element object of class classp
template <typename T_Func>
static void foreachSolverElemField(const AstClass* classp, T_Func f) {
    for (const AstClass* cp = classp; cp;
         cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
        for (AstNode* const mnodep : cp->memberspList()) {
            AstVar* const memberVarp = VN_CAST(mnodep, Var);
            if (!memberVarp || !memberVarp->rand().isRandomizable()) continue;
            // A static member is one variable for all the objects, of its class
            if (memberVarp->lifetime().isStatic()) continue;
            const AstNodeDType* const memberDtp = memberVarp->dtypep()->skipRefp();
            if (VN_IS(memberDtp, ClassRefDType) || memberDtp->isNonPackedArray()) continue;
            f(memberVarp);
        }
    }
}

// Static rand_mode array of classp, which may be declared by a base class
static AstVar* findStaticRandModeVar(VMemberMap& memberMap, AstClass* classp) {
    while (true) {
        if (AstVar* const varp = VN_CAST(memberMap.findMember(classp, "__Vstaticrandmode"), Var)) {
            return varp;
        }
        classp = classp->baseClassp();
        if (!classp) return nullptr;
    }
}

// Whether the handles on the path objp have rand_mode on (if modes) and are not null (if
// nonNull), nullptr if nothing to check
static AstNodeExpr* newHandlesActivep(VMemberMap& memberMap, AstNodeExpr* objp, bool modes,
                                      bool nonNull) {
    // The object of an inactive (IEEE 1800-2023 18.8) or null (18.4) handle is not
    // randomized. objp is a chain of member and element selects from a member of 'this'.
    AstNodeExpr* condp = nullptr;
    while (objp) {
        AstNodeExpr* elemArrayp = nullptr;  // Array of the element objp selects
        if (AstNodeSel* const nodeSelp = VN_CAST(objp, NodeSel)) {
            elemArrayp = nodeSelp->fromp();
        } else if (AstCMethodHard* const callp = VN_CAST(objp, CMethodHard)) {
            elemArrayp = callp->fromp();  // E.g. the array an array method returns from
        }
        if (elemArrayp) {
            // An element handle is checked like a member handle, after its owners
            if (nonNull && VN_IS(objp->dtypep()->skipRefp(), ClassRefDType)) {
                FileLine* const fl = objp->fileline();
                AstNodeExpr* const levelp
                    = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
                condp = condp ? new AstLogAnd{fl, levelp, condp} : levelp;
            }
            objp = elemArrayp;
            continue;
        }
        AstMemberRef* const selp = VN_CAST(objp, MemberRef);
        const AstVar* const varp = selp ? selp->varp() : VN_AS(objp, VarRef)->varp();
        AstNodeExpr* const ownerp = selp ? selp->fromp() : nullptr;  // nullptr: 'this'
        FileLine* const fl = objp->fileline();
        AstNodeExpr* levelp = nullptr;  // Checks of this handle, after those of its owner
        if (nonNull && VN_IS(varp->dtypep()->skipRefp(), ClassRefDType)) {
            levelp = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
        }
        const RandomizeMode mode = {.asUQuad = varp->user1()};
        // Of a rand member, not the mode of a randomize() argument
        if (modes && varp->isRand() && mode.usesMode) {
            // The mode of a static handle is in its class's static array
            const bool isStatic = varp->lifetime().isStatic();
            AstVar* const modeVarp
                = isStatic ? findStaticRandModeVar(memberMap, VN_AS(varp->user2p(), Class))
                           : RandModeVars::randModeVarp(VN_AS(varp->user2p(), NodeModule));
            AstNodeExpr* modesp;
            if (ownerp && !isStatic) {
                modesp = new AstMemberRef{fl, ownerp->cloneTree(false), modeVarp};
                modesp->dtypep(modeVarp->dtypep());
            } else {
                modesp = new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp,
                                       VAccess::READ};
            }
            AstDynArraySel* const atp
                = new AstDynArraySel{fl, modesp, new AstConst{fl, mode.index}};
            atp->dtypeSetUInt32();
            levelp = levelp ? new AstLogAnd{fl, levelp, atp} : static_cast<AstNodeExpr*>(atp);
        }
        if (levelp) condp = condp ? new AstLogAnd{fl, levelp, condp} : levelp;
        objp = ownerp;
    }
    return condp;
}

// Whether any operand of nodep depends on a randomized variable
static bool operandsRand(const AstNode* nodep) {
    return (nodep->op1p() && nodep->op1p()->user1()) || (nodep->op2p() && nodep->op2p()->user1())
           || (nodep->op3p() && nodep->op3p()->user1())
           || (nodep->op4p() && nodep->op4p()->user1());
}

// Whether an array index depends on a variable being randomized
// The arrays whose sizes index indexp reads, of sizes the solve does not size, which are
// state, as of 'q[$]' selected from the front (see selectFromFront)
static std::unordered_set<const AstNodeVarRef*> stateSizeRefs(const AstNodeExpr* indexp) {
    std::unordered_set<const AstNodeVarRef*> refps;
    indexp->foreach([&](const AstCMethodHard* const methodp) {
        const AstNodeVarRef* const refp = VN_CAST(methodp->fromp(), NodeVarRef);
        if (methodp->method() == VCMethod::DYN_SIZE && refp
            && !VN_IS(refp->varp()->user4p(), Var)) {
            refps.emplace(refp);
        }
    });
    return refps;
}

static bool isRandIndex(const AstNodeExpr* indexp) {
    const std::unordered_set<const AstNodeVarRef*> stateSizeRefps = stateSizeRefs(indexp);
    // Not user1, which can be over-marked in sum/with expansion contexts. A std::randomize()
    // with-clause argument carries no rand qualifier of its own but is still part of the solve,
    // as is the size variable of an array whose size the solve gives (q.size()).
    return indexp->exists([&](const AstNodeVarRef* const vrefp) {
        return (vrefp->varp()->rand().isRandomizable() || vrefp->varp()->isStdRandomizeArg()
                || vrefp->varp()->isRandSizeVar())
               && !stateSizeRefps.count(vrefp);
    });
}

// Whether index indexp of array arrayp is random: whether it reads a variable the solver
// randomizes, or a member through a random handle the array is not read through, which may
// be null where the array's are not. A member is read by its own variable, not by the
// handles of the array it is reached through, which may be random objects.
static bool isRandIndexOf(const AstNodeExpr* indexp, const AstNodeExpr* arrayp) {
    std::vector<const AstNodeExpr*> arrayHandlesp;  // Handles the array is read through
    for (const AstNodeExpr* pathp = arrayp; pathp;) {
        if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
            arrayHandlesp.push_back(refp->fromp());
            pathp = refp->fromp();
        } else if (const AstNodeSel* const selp = VN_CAST(pathp, NodeSel)) {
            pathp = selp->fromp();
        } else {
            break;
        }
    }
    std::unordered_set<const AstNode*> handlesp;  // Expressions a member is reached through
    bool offPath = false;  // A member is read through a random handle the array is not
    indexp->foreach([&](const AstMemberRef* refp) {
        handlesp.emplace(refp->fromp());
        // The variable of the handle, of an array element for an element; a state handle
        // reads its members as state, also through random handles, each checked itself
        const AstNodeExpr* handleVarp = refp->fromp();
        while (const AstNodeSel* const selp = VN_CAST(handleVarp, NodeSel)) {
            handleVarp = selp->fromp();
        }
        const AstNodeVarRef* const handleVarRefp = VN_CAST(handleVarp, NodeVarRef);
        const AstMemberRef* const handleMemberp = VN_CAST(handleVarp, MemberRef);
        const bool randHandle
            = (handleVarRefp && handleVarRefp->varp()->rand().isRandomizable())
              || (handleMemberp && handleMemberp->varp()->rand().isRandomizable());
        offPath |= randHandle
                   && std::none_of(arrayHandlesp.begin(), arrayHandlesp.end(),
                                   [&](const AstNodeExpr* handlep) {
                                       return handlep->sameTree(refp->fromp());
                                   });
    });
    const std::unordered_set<const AstNodeVarRef*> stateSizeRefps = stateSizeRefs(indexp);
    return offPath || indexp->exists([&](const AstNodeVarRef* refp) {
        return !handlesp.count(refp) && !stateSizeRefps.count(refp)
               && (refp->varp()->rand().isRandomizable() || refp->varp()->isStdRandomizeArg()
                   || refp->varp()->isRandSizeVar());
    }) || indexp->exists([&](const AstMemberRef* refp) {
        return !handlesp.count(refp) && refp->varp()->rand().isRandomizable();
    });
}

// Whether exprp selects the last element ('$') of an array of class handles
static bool isLastObjectSel(const AstNodeExpr* exprp) {
    const AstQueueSel* const selp = VN_CAST(exprp, QueueSel);
    return selp && selp->fromBack() && VN_IS(selp->dtypep()->skipRefp(), ClassRefDType);
}

// Whether an index reads the size variable of a size-constrained array
static bool isSizeIndex(const AstNodeExpr* indexp) {
    return indexp->exists(
        [](const AstNodeVarRef* const vrefp) { return vrefp->varp()->isRandSizeVar(); });
}

// A direct rand struct container whose size has a solver proxy.
static bool isSizeBackedStructContainer(const AstVar* varp) {
    const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
    if (!varp->rand().isRandomizable() || !VN_IS(varp->user4p(), Var)
        || !(VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, QueueDType))) {
        return false;
    }
    const AstStructDType* const structp = VN_CAST(dtypep->subDTypep()->skipRefp(), StructDType);
    return structp && !structp->packed();
}

// Return the index of an array element select
// Element select of a dynamic array or queue counted from the front, else nullptr
static const AstNodeSel* frontElemSelp(const AstNode* nodep) {
    if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) {
        return selp->fromBack() ? nullptr : selp;
    }
    return VN_CAST(nodep, DynArraySel);
}
static AstNodeSel* frontElemSelp(AstNode* nodep) {
    return const_cast<AstNodeSel*>(frontElemSelp(static_cast<const AstNode*>(nodep)));
}

static AstNodeExpr* selIndexp(AstNode* selp) {
    if (AstNodeSel* const nodeSelp = VN_CAST(selp, NodeSel)) return nodeSelp->bitp();
    return VN_AS(selp, CMethodHard)->pinsp();
}

// SMT name of a variable reference or of a member select chain rooted at one
static std::string buildMemberPath(const AstNodeExpr* const exprp) {
    if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) return refp->name();
    const AstMemberRef* const memberSelp = VN_CAST(exprp, MemberRef);
    UASSERT_OBJ(memberSelp, exprp, "Unexpected node type in MemberRef chain");
    return buildMemberPath(memberSelp->fromp()) + "." + memberSelp->name();
}

// Whether dtypep is an array of arrays whose elements are class handles
static bool isMultiDimHandleArray(AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefp();
    return dtypep->isNonPackedArray() && dtypep->subDTypep()->skipRefp()->isNonPackedArray()
           && VN_IS(RandomizeUtil::arrayElementDTypep(dtypep), ClassRefDType);
}

class SmtUtil final {
public:
    // Walk up the extends chain from classp to find the nearest ancestor (starting
    // with classp itself) that has its own persistent VlRandomizer generator
    // variable (stored in AstClass::user3p()). That is normally classp itself, or
    // otherwise the base-most class, since createRandomGenerator() only creates
    // one on a class that owns class-level constraints; a purely-derived class
    // with no constraints of its own has no user3p() and defers to its base.
    static AstVar* getRandomGenerator(AstClass* const classp) {
        if (classp->user3p()) return VN_AS(classp->user3p(), Var);
        if (AstClass* const basep = classp->baseClassp()) return getRandomGenerator(basep);
        return nullptr;
    }

    // Create __Vsetup_constraints function if non existant inside memberMap,
    // if existant return one already present
    static AstTask* getCreateConstraintSetupFunc(AstClass* classp, VMemberMap& memberMap) {
        static const char* const name = "__Vsetup_constraints";
        AstTask* setupAllTaskp = VN_AS(memberMap.findMember(classp, name), Task);
        if (setupAllTaskp) return setupAllTaskp;
        setupAllTaskp = new AstTask{classp->fileline(), "__Vsetup_constraints"};
        setupAllTaskp->classMethod(true);
        setupAllTaskp->isVirtual(true);
        classp->addMembersp(setupAllTaskp);
        memberMap.insert(classp, setupAllTaskp);
        return setupAllTaskp;
    }

    // A variable's solver symbol: its name, renamed if it is a reserved word or a theory symbol,
    // which a solver does not take as a declared name, even quoted, or a sort or literal head
    // that --protect-ids keeps in solver text (see V3Randomize). A user's name cannot start
    // with "__V".
    static std::string smtSymbol(const std::string& name) {
        // SMT-LIB 2.6 reserved words (3.1), and the symbols of the Core, FixedSizeBitVectors and
        // ArraysEx theories, the bv* operations below, and their sorts and conversions
        static const std::set<std::string> s_reserved{
            "!",           "_",           "as",          "BINARY",
            "DECIMAL",     "exists",      "forall",      "HEXADECIMAL",
            "let",         "match",       "NUMERAL",     "par",
            "STRING",      "true",        "false",       "not",
            "and",         "or",          "xor",         "=>",
            "=",           "distinct",    "ite",         "select",
            "store",       "concat",      "extract",     "repeat",
            "zero_extend", "sign_extend", "rotate_left", "rotate_right",
            "Array",       "BitVec",      "Bool",        "Int",
            "Real",        "assert",      "bv2nat",      "nat2bv",
            "int2bv",      "bv2int"};
        return s_reserved.count(name) || isBvOperation(name) || isBvLiteral(name)
                   ? "__Vsmt_" + name
                   : name;
    }
    // Whether a name is of the form of the head of a bit-vector literal, as bv5 of (_ bv5 8)
    static bool isBvLiteral(const std::string& name) {
        return name.size() > 2 && name.compare(0, 2, "bv") == 0
               && std::all_of(name.begin() + 2, name.end(),
                              [](char c) { return c >= '0' && c <= '9'; });
    }
    // Whether a name is of the form of a bit-vector operation, as bvadd
    static bool isBvOperation(const std::string& name) {
        return name.size() > 2 && name.compare(0, 2, "bv") == 0
               && std::all_of(name.begin() + 2, name.end(),
                              [](char c) { return c >= 'a' && c <= 'z'; });
    }
    // Solver variable name for a constrained dynamic or queue size. VlRandomizer::sizeVarp()
    // in verilated_random.cpp looks it up to pin the array by element between solve-before
    // phases, and func_round_next to pin an array argument of a function; keep them the same
    // (t_constraint_solve_before_array_pins checks it).
    static std::string sizeVarName(const AstVar* const varp) {
        return "__V" + smtSymbol(varp->name()) + "_size";
    }
    // Name of the variable holding the sizes of the elements of array of arrays varp for the
    // solve, see SolverSmtLowering::lowerElemSize; with suffix, of another variable of them
    static std::string elemSizesVarName(const AstVar* const varp, const std::string& suffix = "") {
        return "__V" + smtSymbol(varp->name()) + "_elem_sizes" + suffix;
    }
    // Whether varp is a static member of a class neither base nor derived of classp, e.g. of a
    // rand sub-object, so not of the object classp solves
    static bool isForeignStatic(const AstClass* classp, const AstVar* varp) {
        const AstClass* const declClassp = VN_CAST(varp->user2p(), Class);
        return classp && varp->lifetime().isStatic() && declClassp
               && !AstClass::isClassRelated(classp, declClassp);
    }
    // The solver variable name of a foreign static: by the name of its class with the scopes
    // declaring it, as $typename gives it, as an identifier, so a static of the same name of
    // another class, or of a class of the same name of another package, and this object's
    // variables are other variables. No other solver name starts with "__Vstatic.", as a
    // variable's name has no '.'.
    static std::string foreignStaticName(const AstVar* varp) {
        const AstClass* const classp = VN_AS(varp->user2p(), Class);
        return "__Vstatic." + AstNode::encodeName(classp->dtypeName(true)) + "." + varp->name();
    }
    // The solver variable name of varp, referenced by itself, in the solve of classp
    static std::string solverVarName(const AstClass* classp, const AstVar* varp) {
        return isForeignStatic(classp, varp) ? foreignStaticName(varp) : varp->name();
    }

    // A solve-before item orders variables; it does not constrain container size.
    static bool isSolveBeforeItem(const AstNode* nodep) {
        while ((nodep = nodep->aboveLoopp())) {
            if (VN_IS(nodep, ConstraintBefore)) return true;
            if (VN_IS(nodep, ConstraintExpr)) return false;
        }
        return false;
    }

    // Set up a new logical operator exprp on lhsp and rhsp, and return it
    static AstNodeExpr* logicOp(AstNodeExpr* exprp, const AstNodeExpr* lhsp,
                                const AstNodeExpr* rhsp = nullptr) {
        exprp->dtypeSetBit();
        exprp->user1(lhsp->user1() || (rhsp && rhsp->user1()));  // Solver-dependent if either
        return exprp;
    }

    // Whether a value of type dtypep is or holds an array whose elements can be added or
    // removed: a dynamic array, queue or associative array, also as an element of an unpacked
    // array or a member of an unpacked struct
    static bool holdsResizableArray(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, QueueDType)
            || VN_IS(dtypep, AssocArrayDType)) {
            return true;
        }
        if (VN_IS(dtypep, UnpackArrayDType)) return holdsResizableArray(dtypep->subDTypep());
        if (const AstNodeUOrStructDType* const structp = VN_CAST(dtypep, NodeUOrStructDType)) {
            if (structp->packed()) return false;
            for (const AstMemberDType* const memberp : structp->memberspList()) {
                if (holdsResizableArray(memberp->subDTypep())) return true;
            }
        }
        return false;
    }
    // Whether dtypep is, or contains anywhere through unpacked array/struct
    // nesting, a real value. A packed struct can't hold one (IEEE disallows
    // real as a packed-struct member), so it's never worth descending into.
    static bool dtypeContainsReal(AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (AstNodeDType* const subp = dtypep->subDTypep()) return dtypeContainsReal(subp);
        if (const AstNodeUOrStructDType* const structp = VN_CAST(dtypep, NodeUOrStructDType)) {
            if (structp->packed()) return false;
            for (AstMemberDType* const memberp : structp->memberspList()) {
                if (dtypeContainsReal(memberp->subDTypep())) return true;
            }
            return false;
        }
        const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType);
        return basicp && basicp->isDouble();
    }
    // Constraint items are lowered in place, so while lowered they are held in the declarations
    // of a temporary block. When lowered to statements, the block stands where these go.
    static AstBegin* newItemsHolderp(FileLine* fl, AstNode* itemsp) {
        AstBegin* const holderp = new AstBegin{fl, "[EditWrapper]", nullptr, false};
        holderp->addDeclsp(itemsp);
        return holderp;
    }
    // Replace 'holderp' with the statements the items it holds were lowered to
    static void replaceWithLowered(AstBegin* holderp) {
        if (AstNode* const stmtsp = holderp->declsp()) {
            holderp->addNextHere(VN_AS(stmtsp->unlinkFrBackWithNext(), NodeStmt));
        }
        VL_DO_DANGLING(holderp->unlinkFrBack()->deleteTree(), holderp);
    }
};

//######################################################################
// Constraint item calling a function with random arguments (IEEE 1800-2023 18.5.11)

struct ConstraintFuncCall final {
    FileLine* fileline;  // Location of the constraint item
    std::set<std::string> argNames;  // Solver names of the random function arguments
    std::set<std::string> otherNames;  // Solver names of the item's other random variables
};

//######################################################################
// Solve rounds for functions called in constraints (IEEE 1800-2023 18.5.11)

class ConstraintFuncRounds final {
    // Random variables passed to a function are solved before the other random variables of
    // the constraint item calling it. Each function argument is solved in the round after the
    // latest round of the arguments it depends on, then fixed; the final round solves the rest.
    static constexpr int VISITING = -1;  // Round of a variable whose round is being computed
    std::map<std::string, std::vector<const ConstraintFuncCall*>>
        m_callsUsing;  // Variable -> items using it outside of function arguments
    std::map<std::string, int> m_rounds;  // Function argument -> its round
    int m_lastRound = 0;  // Final round, 0 if no rounds are needed
    bool m_circular = false;  // Found a circular dependency

    int roundOf(const std::string& name, const ConstraintFuncCall& call) {
        const auto pair = m_rounds.emplace(name, int{VISITING});
        if (!pair.second) {
            if (pair.first->second == VISITING) {
                m_circular = true;
                call.fileline->v3error("Circular dependency between random variables passed to "
                                       "functions in constraints (IEEE 1800-2023 18.5.11): '"
                                       << name << "'");
            }
            return pair.first->second;
        }
        int round = 0;
        for (const ConstraintFuncCall* const callp : m_callsUsing[name]) {
            for (const std::string& argName : callp->argNames) {
                round = std::max(round, roundOf(argName, *callp) + 1);
            }
        }
        pair.first->second = round;
        return round;
    }

public:
    explicit ConstraintFuncRounds(const std::vector<ConstraintFuncCall>& calls) {
        for (const ConstraintFuncCall& call : calls) {
            for (const std::string& name : call.otherNames) {
                // A function argument used directly in the same item is solved first as well
                if (!call.argNames.count(name)) m_callsUsing[name].push_back(&call);
            }
        }
        for (const ConstraintFuncCall& call : calls) {
            for (const std::string& name : call.argNames) {
                m_lastRound = std::max(m_lastRound, roundOf(name, call) + 1);
            }
        }
        if (m_circular) m_lastRound = 0;
    }
    int lastRound() const { return m_lastRound; }
    // C++ initializer list of each function argument and its round
    std::string roundList() const {
        std::string list;
        for (const auto& pair : m_rounds) {
            list += (list.empty() ? "{{\"" : ", {\"") + pair.first + "\", "
                    + std::to_string(pair.second) + "}";
        }
        return list + "}";
    }
};

//######################################################################
// Values a dist range of constant bounds selects

// Key of a constant bound among the keys 0..2^width-1 that order the values of a width-bit
// expression as the bound compares with them; -1 if below all of them, 1 if above
static int distConstKey(const AstConst* constp, int width, bool isSigned, uint64_t& keyr) {
    const V3Number& num = constp->num();
    if (!isSigned) {
        if (static_cast<int>(num.mostSetBitP1()) > width) return 1;
        keyr = num.toUQuad();
        return 0;
    }
    int64_t value;
    if (num.width() <= VL_QUADSIZE) {
        value = num.toSQuad();
    } else {
        V3Number magnitude{num};
        if (num.isNegative()) magnitude.opNegate(num);
        if (magnitude.mostSetBitP1() >= VL_QUADSIZE) return num.isNegative() ? -1 : 1;
        value = static_cast<int64_t>(magnitude.toUQuad());
        if (num.isNegative()) value = -value;
    }
    const uint64_t half = 1ULL << (width - 1);
    if (width < VL_QUADSIZE) {
        if (value < -static_cast<int64_t>(half)) return -1;
        if (value >= static_cast<int64_t>(half)) return 1;
    }
    keyr = (static_cast<uint64_t>(value) + half) & VL_MASK_Q(width);
    return 0;
}

// IEEE 1800-2023 18.5.3 weighs a range as a whole, counting values that other
// constraints exclude. Earlier editions give each surviving value its weight.
static bool rangeMass(const AstDist* distp) {
    return distp->fileline()->language() > V3LangCode::L1800_2017;
}

// Consecutive values of a dist expression
struct DistRun final {
    uint64_t first;  // First value
    uint64_t count;  // Number of values, 0 for all 2^64
};

// The values of a width-bit dist expression, of 1 to 64 bits, that '[lo : hi]' of constant
// bounds selects, as each bound compares with the expression (IEEE 1800-2023 18.5.3, 11.4.4).
// Bounds compared in one order select at most one run; a signed and an unsigned comparison can
// select two.
static std::vector<DistRun> distConstRuns(int width, bool exprSigned, const AstConst* lop,
                                          const AstConst* hip) {
    UASSERT_OBJ(width >= 1 && width <= VL_QUADSIZE, lop, "Dist expression wider than 64 bits");
    const bool loSigned = exprSigned && lop->isSigned();
    const bool hiSigned = exprSigned && hip->isSigned();
    const uint64_t mask = VL_MASK_Q(width);
    const uint64_t half = 1ULL << (width - 1);
    std::vector<DistRun> runs;
    uint64_t loKey = 0;
    uint64_t hiKey = mask;
    const int loState = distConstKey(lop, width, loSigned, loKey);
    const int hiState = distConstKey(hip, width, hiSigned, hiKey);
    if (loState > 0 || hiState < 0) return runs;
    if (loState < 0) loKey = 0;
    if (hiState > 0) hiKey = mask;
    // Add the run of keys first..last of the lower bound's order from loKey on
    const auto addRun = [&](uint64_t first, uint64_t last) {
        const uint64_t firstKey = std::max(loKey, first);
        if (firstKey > last) return;
        runs.push_back({firstKey ^ (loSigned ? half : 0), last - firstKey + 1});
    };
    // The keys 0..hiKey of the upper bound, as keys of the lower bound's order, which are
    // offset by half when the orders differ
    if (loSigned == hiSigned) {
        addRun(0, hiKey);
    } else if (hiKey <= mask - half) {
        addRun(half, half + hiKey);
    } else {
        addRun(half, mask);
        addRun(0, hiKey - (mask - half) - 1);
    }
    return runs;
}

// The number of values of '[lo : hi]' of constant bounds, each read signed as it compares with
// the dist expression, counting those the expression cannot take (IEEE 1800-2023 18.5.3); 0 if
// hi is below lo
static V3Number distRangeSize(const AstConst* lop, const AstConst* hip, bool loSigned,
                              bool hiSigned) {
    const int width = std::max(lop->width(), hip->width()) + 2;
    V3Number lo{lop->fileline(), width, 0};
    V3Number hi{hip->fileline(), width, 0};
    if (loSigned) {
        lo.opExtendS(lop->num(), lop->width());
    } else {
        lo.opAssign(lop->num());
    }
    if (hiSigned) {
        hi.opExtendS(hip->num(), hip->width());
    } else {
        hi.opAssign(hip->num());
    }
    V3Number diff{lop->fileline(), width, 0};
    diff.opSub(hi, lo);
    V3Number size{lop->fileline(), width, 0};
    if (!diff.isNegative()) size.opAdd(diff, V3Number{lop->fileline(), width, 1});
    return size;
}

//######################################################################
// Structured fast-domain lowering, before dist is rewritten to a procedural
// bucket draw plus SMT membership/soft choices. Unsupported original items
// explicitly disable the optimization for the whole invocation. The runtime
// samples from these descriptions alone and never reads the SMT constraint
// text, so every constraint the solver receives must be described here or
// disable the optimization.

using FastDistGens = std::unordered_map<const AstDist*, AstVar*>;

// Whether indexp is the index of the foreach iteration, idxVarp
// The variable exprp references: of a variable reference, or of a member reference through
// the object a 'with' constraint of randomize() randomizes, which is the member, as a variable
// reference becomes when the constraint is lowered into a method of the object; else nullptr
static AstVar* withMemberVarp(const AstNode* exprp) {
    if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) return refp->varp();
    const AstMemberRef* const mrefp = VN_CAST(exprp, MemberRef);
    return mrefp && VN_IS(mrefp->fromp(), LambdaArgRef) ? mrefp->varp() : nullptr;
}
static bool isForeachIndex(const AstNodeExpr* indexp, const AstVar* idxVarp) {
    const AstNodeVarRef* const refp = VN_CAST(indexp, NodeVarRef);
    return refp && refp->varp() == idxVarp;
}

// Width an element index of 'width' bits is extended to, so its range check cannot wrap
static int guardedIndexWidth(int width) { return std::max(width, VL_IDATASIZE) + 1; }
// Non-random element index 'indexp' extended to guardedIndexWidth
static AstNodeExpr* newGuardedIndexp(AstNodeExpr* indexp) {
    FileLine* const fl = indexp->fileline();
    const int width = guardedIndexWidth(indexp->width());
    if (indexp->isSigned()) return new AstExtendS{fl, indexp, width};
    return new AstExtend{fl, indexp, width};
}
// Condition, evaluated when randomize() is called, that the select 'selp' a guard reads at a
// non-random index is at a valid index or key, an invalid one being an evaluation error of the
// guard (IEEE 1800-2023 18.5.12), or nullptr where it is not checked: an object, checked as a
// handle the guard reads through, and an element of a wildcard associative array. A key that
// does not exist reads the default the user gives the array, without which it is invalid
// (IEEE 1800-2023 7.8.6, 7.9.11). An index counting back, as in 'q[$-k]', is checked as one
// counting forward.
static AstNodeExpr* newGuardSelInRangep(AstNodeSel* selp) {
    if (selp->isClassHandleValue()) return nullptr;
    FileLine* const fl = selp->fileline();
    if (AstArraySel* const arraySelp = VN_CAST(selp, ArraySel)) {
        const AstUnpackArrayDType* const arrayDtp
            = VN_CAST(arraySelp->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
        if (!arrayDtp) return nullptr;
        const int width = arraySelp->bitp()->width();
        const uint32_t elements = arrayDtp->elementsConst();
        return new AstLt{
            fl, newGuardedIndexp(arraySelp->bitp()->cloneTreePure(false)),
            new AstConst{fl, AstConst::WidthedValue{}, guardedIndexWidth(width), elements}};
    }
    if (AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel)) {
        AstCMethodHard* const existsp
            = new AstCMethodHard{fl, assocSelp->fromp()->cloneTreePure(false),
                                 VCMethod::ASSOC_EXISTS, assocSelp->bitp()->cloneTreePure(false)};
        existsp->dtypeSetBit();
        AstCMethodHard* const defaultp = new AstCMethodHard{
            fl, assocSelp->fromp()->cloneTreePure(false), VCMethod::ASSOC_HAS_EXPLICIT_DEFAULT};
        defaultp->dtypeSetBit();
        return new AstLogOr{fl, existsp, defaultp};
    }
    if (VN_IS(selp, DynArraySel) || VN_IS(selp, QueueSel)) {
        AstCMethodHard* const sizep
            = new AstCMethodHard{fl, selp->fromp()->cloneTreePure(false), VCMethod::DYN_SIZE};
        sizep->dtypeSetInt();
        return new AstLt{fl, newGuardedIndexp(selp->bitp()->cloneTreePure(false)),
                         new AstExtend{fl, sizep, guardedIndexWidth(selp->bitp()->width())}};
    }
    return nullptr;
}

// Of arrays whose elements hard constraints keep at or below a constant, unconditionally, as
// 'foreach (a[i]) a[i] inside {[0:1]}', that bound (see FastConstraintBuilder::elementBound).
// Only looked up, never iterated, so its pointer keys order nothing. Should a variable be
// deleted and its address reused, the new variable could get a wrong bound, which only costs
// the solver time: a sum is narrowed under a test that its values are within the bound.
using ElementBounds = std::unordered_map<const AstVar*, uint64_t>;

class FastConstraintBuilder final {
    struct Range final {
        uint64_t lo;
        uint64_t hi;
        uint64_t weight = 1;
        // Per value: the original :/ size dividing the weight, else 1. Range
        // mass: the original := size multiplying the weight, else 1; 0 is 2^64.
        uint64_t scale = 1;
    };
    using Ranges = std::vector<Range>;
    AstVar* const m_genp;
    V3UniqueNames& m_names;
    AstNodeExpr* m_targetp = nullptr;  // Original physical storage access
    AstNodeExpr* m_viewp = nullptr;  // Unextended scalar or constant slice
    AstVar* m_varp = nullptr;
    int m_viewLsb = 0;
    int m_viewWidth = 0;
    bool m_viewSigned = false;
    bool m_supported = true;
    // The target is a member through class handles, which may be null or shared, so it is not
    // sampled, but its ranges narrow the values spreading ties it to (see buildSpread)
    bool m_spreadOnly = false;
    // Spreading a constraint of each element of an array, the item of a foreach over it, the
    // array (see buildSpreadArray)
    AstNodeExpr* m_spreadArrayp = nullptr;
    std::vector<AstNodeExpr*> m_constants;  // Detached bound references and constified copies
    // In element mode, describing a constraint of each element of a native array (see
    // SolverScalarArrayVisitor) the foreach over it iterates: its reference in the header
    AstNodeExpr* m_arrayRefp = nullptr;

    static Ranges unite(Ranges ranges) {
        std::sort(ranges.begin(), ranges.end(),
                  [](const Range& a, const Range& b) { return a.lo < b.lo; });
        Ranges result;
        for (const Range& range : ranges) {
            if (!result.empty()
                && (result.back().hi == std::numeric_limits<uint64_t>::max()
                    || range.lo <= result.back().hi + 1)) {
                result.back().hi = std::max(result.back().hi, range.hi);
            } else {
                result.push_back(range);
            }
        }
        return result;
    }
    static Ranges intersect(const Ranges& a, const Ranges& b) {
        Ranges result;
        size_t i = 0;
        size_t j = 0;
        while (i < a.size() && j < b.size()) {
            const uint64_t lo = std::max(a[i].lo, b[j].lo);
            const uint64_t hi = std::min(a[i].hi, b[j].hi);
            if (lo <= hi) result.push_back({lo, hi});
            if (a[i].hi < b[j].hi)
                ++i;
            else
                ++j;
        }
        return result;
    }
    uint64_t mask() const { return VL_MASK_Q(m_viewWidth); }
    uint64_t key(uint64_t bits) const {
        return (bits & mask()) ^ (m_viewSigned ? uint64_t{1} << (m_viewWidth - 1) : 0);
    }
    static const AstNode* ownerOf(const AstNode* nodep) {
        while (nodep && !VN_IS(nodep, NodeModule)) nodep = nodep->backp();
        return nodep;
    }
    // Whether 'refp' is a member through class handles from a variable, only
    static bool handlePath(const AstMemberRef* refp) {
        for (const AstNodeExpr* fromp = refp->fromp();;) {
            if (!VN_IS(fromp->dtypep()->skipRefp(), ClassRefDType)) return false;
            if (VN_IS(fromp, VarRef)) return true;
            const AstMemberRef* const fromRefp = VN_CAST(fromp, MemberRef);
            if (!fromRefp) return false;
            fromp = fromRefp->fromp();
        }
    }
    void findTarget(AstNodeExpr* exprp) {
        exprp->foreach([&](AstNodeExpr* const nodep) {
            AstVar* varp = nullptr;
            bool spreadOnly = false;
            if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                // The handle a member through class handles is read through is no target
                const AstMemberRef* const upRefp = VN_CAST(refp->backp(), MemberRef);
                if (upRefp && upRefp->fromp() == refp
                    && upRefp->user2p() != upRefp->varp()->user2p()
                    && VN_IS(refp->dtypep()->skipRefp(), ClassRefDType))
                    return;
                if (refp->user1()) varp = refp->varp();
            } else if (AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                // Only a capture of this object's scalar, not a path through a
                // possibly null/aliased member object.
                if (VN_IS(refp->fromp(), VarRef) && refp->fromp()->user1()
                    && refp->user2p() == refp->varp()->user2p()) {
                    varp = refp->varp();
                } else if (VN_IS(refp->dtypep()->skipRefToEnump(), BasicDType)
                           && handlePath(refp)) {
                    varp = refp->varp();
                    spreadOnly = true;
                }
            }
            // A solved array size too, so its spreading draws in its ranges, if it is of the
            // class constrained here rather than one it extends
            if (!varp
                || !(varp->rand().isRandomizable() || varp->isStdRandomizeArg()
                     || (varp->isRandSizeVar() && ownerOf(varp) == ownerOf(exprp)))) {
                return;
            }
            const AstNodeDType* const dtp = varp->dtypep()->skipRefToEnump();
            if ((!VN_IS(dtp, BasicDType) && !VN_IS(dtp, EnumDType)) || !dtp->isIntegralOrPacked()
                || varp->width() > 64 || varp->width() < 1 || varp->rand().isRandC()) {
                m_supported = false;
                return;
            }
            if (m_targetp && !m_targetp->sameTree(nodep)) m_supported = false;
            m_targetp = nodep;
            m_varp = varp;
            m_spreadOnly = spreadOnly;
        });
        if (!m_targetp) {
            m_supported = false;
            return;
        }
        m_viewp = m_targetp;
        m_viewWidth = m_varp->width();
        m_viewSigned = m_varp->isSigned();
        exprp->foreach([&](AstSel* const selp) {
            if (!m_targetp->sameTree(selp->fromp())) return;
            const AstConst* const lsbp = VN_CAST(selp->lsbp(), Const);
            if (!lsbp || lsbp->num().isFourState() || selp->lsbConst() < 0
                || selp->widthConst() < 1
                || selp->lsbConst() > m_varp->width() - selp->widthConst()
                || (m_viewp != m_targetp && !m_viewp->sameTree(selp))
                || VN_IS(m_varp->dtypep()->skipRefToEnump(), EnumDType)) {
                m_supported = false;
                return;
            }
            m_viewp = selp;
            m_viewLsb = selp->lsbConst();
            m_viewWidth = selp->widthConst();
            m_viewSigned = selp->isSigned();
        });
    }
    // In element mode, the element of each iteration as the target, the only one exprp reads
    void findElementTarget(AstNodeExpr* exprp, const AstVar* idxVarp) {
        const AstVar* const arrayVarp = withMemberVarp(m_arrayRefp);
        exprp->foreach([&](AstNodeExpr* const nodep) {
            const AstNodeExpr* fromp = nullptr;
            const AstNodeExpr* indexp = nullptr;
            if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
                fromp = selp->fromp();
                indexp = selp->bitp();
            } else if (const AstDynArraySel* const selp = VN_CAST(nodep, DynArraySel)) {
                fromp = selp->fromp();
                indexp = selp->bitp();
            } else if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) {
                if (selp->fromBack()) return;
                fromp = selp->fromp();
                indexp = selp->bitp();
            }
            if (!fromp || withMemberVarp(fromp) != arrayVarp) return;
            // SolverScalarArrayVisitor admits only these selects of a native array
            UASSERT_OBJ(isForeachIndex(indexp, idxVarp), nodep,
                        "Native array select not at its index");
            m_targetp = nodep;
        });
        if (!m_targetp) {
            m_supported = false;
            return;
        }
        m_viewp = m_targetp;
        const AstNodeDType* const elemDtp = arrayVarp->dtypep()->skipRefp()->subDTypep();
        m_viewWidth = elemDtp->width();
        m_viewSigned = elemDtp->isSigned();
    }
    // In element mode, the ranges of a constraint of the element, as constants only
    Ranges elementRanges(AstConstraintExpr* exprp, const AstVar* idxVarp, AstDist*& distpr) {
        findElementTarget(exprp->exprp(), idxVarp);
        distpr = VN_CAST(exprp->exprp(), Dist);
        if (!m_supported) return {};
        return distpr ? distribution(distpr) : parse(exprp->exprp());
    }
    bool isTarget(const AstNodeExpr* exprp) const {
        if (const AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            if (m_viewSigned) return false;
            exprp = extendp->lhsp();
        } else if (const AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            if (!m_viewSigned) return false;
            exprp = extendp->lhsp();
        }
        return m_viewp->sameTree(exprp);
    }
    AstConst* constant(AstNodeExpr* exprp) {
        AstConst* constp = VN_CAST(exprp, Const);
        if (!constp && exprp->isPure() && !exprp->exists([](const AstNodeVarRef*) { return true; })
            && !exprp->exists([](const AstMemberRef*) { return true; })
            && !exprp->exists([](const AstNodeFTaskRef*) { return true; })) {
            AstNodeExpr* const foldedp = V3Const::constifyEdit(exprp->cloneTreePure(false));
            m_constants.push_back(foldedp);
            constp = VN_CAST(foldedp, Const);
        }
        if (!constp || constp->width() > 64 || constp->num().isOpaque()
            || constp->num().isFourState())
            m_supported = false;
        return m_supported ? constp : nullptr;
    }
    Ranges comparison(AstNodeBiop* nodep) {
        AstNodeExpr* boundp = nodep->rhsp();
        AstNodeExpr* targetp = nodep->lhsp();
        bool reversed = false;
        if (!isTarget(targetp)) {
            std::swap(targetp, boundp);
            reversed = true;
        }
        if (!isTarget(targetp) || targetp->width() > 64) {
            m_supported = false;
            return {};
        }
        const AstConst* const constp = constant(boundp);
        if (!constp) return {};
        if (VN_IS(nodep, Eq) || VN_IS(nodep, EqWild) || VN_IS(nodep, Neq)) {
            const uint64_t bits = constp->toUQuad();
            uint64_t extended = bits & mask();
            if (m_viewSigned && (extended & (uint64_t{1} << (m_viewWidth - 1)))) {
                extended |= ~mask();
            }
            const uint64_t operandMask = targetp->width() == 64
                                             ? std::numeric_limits<uint64_t>::max()
                                             : (uint64_t{1} << targetp->width()) - 1;
            Ranges equal;
            if ((extended & operandMask) == bits) equal.push_back({key(bits), key(bits)});
            if (!VN_IS(nodep, Neq)) return equal;
            if (equal.empty()) return {{0, mask()}};
            Ranges result;
            if (equal[0].lo) result.push_back({0, equal[0].lo - 1});
            if (equal[0].hi < mask()) result.push_back({equal[0].hi + 1, mask()});
            return result;
        }
        const bool signedCompare
            = VN_IS(nodep, LtS) || VN_IS(nodep, LteS) || VN_IS(nodep, GtS) || VN_IS(nodep, GteS);
        if (signedCompare != m_viewSigned) {
            m_supported = false;
            return {};
        }
        // Compare in the effective operand's ordered coordinate, then map the
        // clipped bound into the narrower unextended view. No signed host
        // arithmetic or UINT64_MAX+1 sentinel is needed.
        const uint64_t operandMask = VL_MASK_Q(targetp->width());
        const uint64_t operandSign = signedCompare ? uint64_t{1} << (targetp->width() - 1) : 0;
        const uint64_t minBits
            = signedCompare ? (uint64_t{1} << (m_viewWidth - 1)) | (operandMask ^ mask()) : 0;
        const uint64_t maxBits = signedCompare ? mask() >> 1 : mask();
        const uint64_t minKey = minBits ^ operandSign;
        const uint64_t maxKey = maxBits ^ operandSign;
        const uint64_t bits = constp->toUQuad();
        const uint64_t boundKey = (bits & operandMask) ^ operandSign;
        bool lower
            = VN_IS(nodep, Gt) || VN_IS(nodep, Gte) || VN_IS(nodep, GtS) || VN_IS(nodep, GteS);
        const bool inclusive
            = VN_IS(nodep, Gte) || VN_IS(nodep, Lte) || VN_IS(nodep, GteS) || VN_IS(nodep, LteS);
        if (reversed) lower = !lower;
        if (lower) {
            if (boundKey > maxKey || (boundKey == maxKey && !inclusive)) return {};
            if (boundKey < minKey) return {{0, mask()}};
            return {{key(bits) + !inclusive, mask()}};
        }
        if (boundKey < minKey || (boundKey == minKey && !inclusive)) return {};
        if (boundKey > maxKey) return {{0, mask()}};
        return {{0, key(bits) - !inclusive}};
    }
    void parseUnion(AstNodeExpr* nodep, Ranges& ranges) {
        if (AstLogOr* const orp = VN_CAST(nodep, LogOr)) {
            parseUnion(orp->lhsp(), ranges);
            parseUnion(orp->rhsp(), ranges);
        } else {
            const Ranges term = parse(nodep);
            ranges.insert(ranges.end(), term.begin(), term.end());
        }
    }
    Ranges parse(AstNodeExpr* nodep) {
        if (const AstConst* const constp = VN_CAST(nodep, Const)) {
            if (constp->num().isFourState()) m_supported = false;
            return constp->isZero() ? Ranges{} : Ranges{{0, mask()}};
        }
        if (AstLogAnd* const andp = VN_CAST(nodep, LogAnd)) {
            const Ranges a = parse(andp->lhsp());
            const Ranges b = parse(andp->rhsp());
            return intersect(a, b);
        }
        if (VN_IS(nodep, LogOr)) {
            Ranges ranges;
            parseUnion(nodep, ranges);
            return unite(std::move(ranges));
        }
        if (VN_IS(nodep, Eq) || VN_IS(nodep, EqWild) || VN_IS(nodep, Neq) || VN_IS(nodep, Lt)
            || VN_IS(nodep, Lte) || VN_IS(nodep, Gt) || VN_IS(nodep, Gte) || VN_IS(nodep, LtS)
            || VN_IS(nodep, LteS) || VN_IS(nodep, GtS) || VN_IS(nodep, GteS))
            return comparison(VN_AS(nodep, NodeBiop));
        m_supported = false;
        return {};
    }
    Ranges distribution(AstDist* distp) {
        if (!isTarget(distp->exprp())) m_supported = false;
        Ranges ranges;
        for (AstDistItem* const itemp : distp->itemspList()) {
            const AstConst* const weightp = constant(itemp->weightp());
            if (!weightp) return {};
            if (weightp->isSigned() && weightp->num().isNegative()) {
                m_supported = false;
                return {};
            }
            const AstInsideRange* const rangep = VN_CAST(itemp->rangep(), InsideRange);
            const AstConst* const lop = constant(rangep ? rangep->lhsp() : itemp->rangep());
            const AstConst* const hip = constant(rangep ? rangep->rhsp() : itemp->rangep());
            if (!lop || !hip) return {};
            // The same values as the bound comparisons of the solver's membership
            const std::vector<DistRun> runs
                = distConstRuns(m_viewWidth, distp->exprp()->isSigned(), lop, hip);
            const uint64_t weight = weightp->toUQuad();
            if (runs.empty() || !weight) continue;
            // Each run as ranges of keys of the view, which wrap past the largest key; the
            // scale of each is the number of its values, 0 for 2^64
            Ranges pieces;
            uint64_t count = 0;
            for (const DistRun& run : runs) {
                count += run.count;
                const uint64_t lo = key(run.first);
                const uint64_t hi = (lo + run.count - 1) & mask();
                if (!run.count || lo <= hi) {
                    pieces.push_back(
                        {run.count ? lo : 0, run.count ? hi : mask(), weight, run.count});
                } else {
                    pieces.push_back({lo, mask(), weight, mask() - lo + 1});
                    pieces.push_back({0, hi, weight, hi + 1});
                }
            }
            // A := item weighs every value of its range, also those the expression cannot take
            // (IEEE 1800-2023 18.5.3), size of them. Bounds compared in mixed orders, which may
            // select two runs, or more values than they span, keep the weight of each value they
            // select.
            uint64_t size = 0;
            if (!itemp->isWhole() && runs.size() == 1 && count) {
                const bool exprSigned = distp->exprp()->isSigned();
                const V3Number sizeNum = distRangeSize(lop, hip, exprSigned && lop->isSigned(),
                                                       exprSigned && hip->isSigned());
                const bool wide = static_cast<int>(sizeNum.mostSetBitP1()) > VL_QUADSIZE;
                if (wide || sizeNum.toUQuad() > count) {
                    // Left to the solver: a weight of more bits, or of a run past the largest
                    // key, which this weighs by piece
                    if (wide || pieces.size() > 1
                        || (!rangeMass(distp)
                            && weight
                                   > std::numeric_limits<uint64_t>::max() / sizeNum.toUQuad())) {
                        m_supported = false;
                        return {};
                    }
                    size = sizeNum.toUQuad();
                }
            }
            if (rangeMass(distp)) {
                // A :/ item weighs once, so it must be one piece
                if (itemp->isWhole() && pieces.size() > 1) {
                    m_supported = false;
                    return {};
                }
                if (itemp->isWhole()) pieces.front().scale = 1;
                if (size) pieces.front().scale = size;
            } else {
                if (itemp->isWhole() && !count) {
                    m_supported = false;  // The original :/ cardinality is 2^64
                    return {};
                }
                for (Range& piece : pieces) piece.scale = itemp->isWhole() ? count : 1;
                if (size) {
                    // Each value it can take weighs its share of the whole range's
                    pieces.front().weight = weight * size;
                    pieces.front().scale = count;
                }
            }
            ranges.insert(ranges.end(), pieces.begin(), pieces.end());
        }
        if (ranges.empty()) m_supported = false;  // Preserve the existing all-zero dist policy
        return ranges;
    }
    AstCMethodHard* newCallp(FileLine* fl, VCMethod method) const {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            method};
        callp->dtypeSetVoid();
        return callp;
    }
    AstNodeStmt* newNativeDomainp(FileLine* fl, const Ranges& ranges, bool soft,
                                  const AstDist* distp) const {
        AstCMethodHard* const beginp = newCallp(fl, VCMethod::RANDOMIZER_NATIVE_BEGIN);
        AstNodeExpr* const arrayp = m_arrayRefp->cloneTreePure(false);
        VN_AS(arrayp, NodeVarRef)->access(VAccess::READWRITE);
        beginp->addPinsp(arrayp);
        beginp->addPinsp(new AstConst{fl, static_cast<uint32_t>(m_viewWidth)});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, m_viewSigned});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, soft});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, distp != nullptr});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, distp && rangeMass(distp)});
        AstNodeStmt* const stmtp = beginp->makeStmt();
        for (const Range& range : ranges) {
            AstCMethodHard* const callp = newCallp(fl, VCMethod::RANDOMIZER_NATIVE_RANGE);
            for (const uint64_t value : {range.lo, range.hi, range.weight, range.scale}) {
                callp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, value});
            }
            stmtp->addNext(callp->makeStmt());
        }
        return stmtp;
    }
    AstNodeStmt* newDomainp(FileLine* fl, const Ranges& ranges, bool soft, const AstDist* distp,
                            bool isEnum = false) const {
        AstCMethodHard* const beginp
            = newCallp(fl, m_spreadOnly ? VCMethod::RANDOMIZER_SPREAD_BEGIN
                                        : VCMethod::RANDOMIZER_FAST_BEGIN);
        AstNodeExpr* const targetp
            = (m_spreadArrayp ? m_spreadArrayp : m_targetp)->cloneTreePure(false);
        if (AstVarRef* const refp = VN_CAST(targetp, VarRef)) refp->access(VAccess::READWRITE);
        if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef))
            refp->access(VAccess::READWRITE);
        beginp->addPinsp(targetp);
        beginp->addPinsp(new AstConst{
            fl, static_cast<uint32_t>(m_spreadArrayp ? m_viewWidth : m_varp->width())});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, m_viewSigned});
        beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, soft});
        if (m_spreadOnly) {
            // Through class handles, a target of any spreading, else of one of many terms
            beginp->addPinsp(
                new AstConst{fl, AstConst::BitTrue{}, !VN_IS(m_spreadArrayp, VarRef)});
        } else {
            beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, distp != nullptr});
            beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, distp && rangeMass(distp)});
            beginp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, isEnum});
        }
        beginp->addPinsp(new AstConst{fl, static_cast<uint32_t>(m_viewLsb)});
        beginp->addPinsp(new AstConst{fl, static_cast<uint32_t>(m_viewWidth)});
        AstNodeStmt* const stmtp = beginp->makeStmt();
        for (const Range& range : ranges) {
            AstCMethodHard* const callp = newCallp(fl, VCMethod::RANDOMIZER_FAST_RANGE);
            for (const uint64_t value : {range.lo, range.hi, range.weight, range.scale}) {
                callp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, value});
            }
            stmtp->addNext(callp->makeStmt());
        }
        return stmtp;
    }

public:
    // State expressions may contain pure native functions, but never hidden
    // randomized reads, virtual/DPI dispatch, recursion, or side effects.
    static bool checkedReceiver(AstNode* nodep) {
        return nodep->exists([](const AstNode* partp) {
            if (const AstMemberRef* const refp = VN_CAST(partp, MemberRef))
                return refp->fromp()->isClassHandleValue();
            if (const AstMethodCall* const callp = VN_CAST(partp, MethodCall))
                return callp->fromp()->isClassHandleValue();
            return false;
        });
    }
    // Whether guard condition 'nodep' reads an element in the body of a 'with', whose index is
    // valid only in the iteration binding it, so not checked before it, but by the solver path
    static bool readsSelInWith(AstNode* nodep) {
        return nodep->exists([](const AstWith* withp) {
            return withp->exists(
                [](const AstNodeSel* selp) { return !selp->isClassHandleValue(); });
        });
    }
    // Condition, evaluated when randomize() is called, that the elements guard condition 'nodep'
    // reads are at valid indices and keys, those it reads through first, or nullptr if none is
    // checked (see newGuardSelInRangep)
    static AstNodeExpr* newGuardSelsInRangep(AstNode* nodep) {
        AstNodeExpr* validp = nullptr;
        const auto addp = [&](AstNodeExpr* const herep) {
            if (herep) validp = validp ? new AstLogAnd{herep->fileline(), validp, herep} : herep;
        };
        for (AstNode* const opp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* childp = opp; childp; childp = childp->nextp()) {
                addp(newGuardSelsInRangep(childp));
            }
        }
        if (AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) addp(newGuardSelInRangep(selp));
        return validp;
    }
    static bool stateExpression(AstNode* nodep, std::unordered_set<const AstNodeFTask*>& calls,
                                const AstNodeFTask* activationp = nullptr) {
        bool valid = true;
        nodep->foreach([&](AstNode* const partp) {
            if (!partp->isPure()) valid = false;
            if (const AstVarRef* const refp = VN_CAST(partp, VarRef)) {
                const AstVar* const varp = refp->varp();
                if (refp->user1() || varp->rand().isRandomizable() || varp->isStdRandomizeArg())
                    valid = false;
                // A hidden callee read of caller/global state may alias an implicit
                // std::randomize argument that has been marshalled to another var.
                if (activationp && !varp->isFuncLocal() && !varp->isParam()) valid = false;
                if (refp->access().isWriteOrRW()
                    && (!activationp || !varp->isFuncLocal() || varp->lifetime().isStatic()))
                    valid = false;
            } else if (const AstMemberRef* const refp = VN_CAST(partp, MemberRef)) {
                if (refp->user1() || refp->varp()->rand().isRandomizable()
                    || refp->varp()->isStdRandomizeArg() || refp->access().isWriteOrRW()
                    || activationp)
                    valid = false;
            } else if (AstNodeFTaskRef* const callp = VN_CAST(partp, NodeFTaskRef)) {
                AstNodeFTask* const taskp = callp->taskp();
                if (!VN_IS(callp, FuncRef) || !taskp || taskp->dpiImport() || taskp->isVirtual()
                    || taskp->recursive() || !calls.emplace(taskp).second) {
                    valid = false;
                    return;
                }
                for (AstNode* const listp :
                     std::initializer_list<AstNode*>{taskp->declsp(), taskp->stmtsp()}) {
                    for (AstNode* const itemp : VNList<AstNode>{listp}) {
                        if (!stateExpression(itemp, calls, taskp)) valid = false;
                    }
                }
                calls.erase(taskp);
            }
        });
        return valid;
    }
    static bool stateExpression(AstNode* nodep) {
        std::unordered_set<const AstNodeFTask*> calls;
        return stateExpression(nodep, calls);
    }

private:
    AstNodeStmt* newQueueDomainp(AstConstraintExpr* exprp) const {
        AstNodeExpr* nodep = exprp->exprp();
        const bool exclude = VN_IS(nodep, LogNot);
        if (exclude) nodep = VN_AS(nodep, LogNot)->lhsp();
        const AstCMethodHard* const insidep = VN_CAST(nodep, CMethodHard);
        if (!insidep || insidep->method() != VCMethod::ARRAY_INSIDE || !isTarget(insidep->pinsp())
            || insidep->pinsp()->nextp())
            return nullptr;
        AstNodeExpr* const queuep = insidep->fromp();
        const AstQueueDType* const queueDtp = VN_CAST(queuep->dtypep()->skipRefp(), QueueDType);
        if (!queueDtp || !stateExpression(queuep)
            || (!VN_IS(queuep, VarRef) && !VN_IS(queuep, MemberRef)))
            return nullptr;
        const AstNodeDType* const elemDtp = queueDtp->subDTypep()->skipRefp();
        if (!elemDtp->isIntegralOrPacked() || elemDtp->width() != m_viewWidth
            || elemDtp->isSigned() != m_viewSigned)
            return nullptr;
        FileLine* const fl = exprp->fileline();
        AstNodeStmt* const stmtp = newDomainp(fl, {}, exprp->isSoft(), nullptr);
        AstCMethodHard* const callp = newCallp(fl, VCMethod::RANDOMIZER_FAST_QUEUE);
        callp->addPinsp(queuep->cloneTreePure(false));
        callp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, exclude});
        stmtp->addNext(callp->makeStmt());
        if (const AstMemberRef* const refp = VN_CAST(queuep, MemberRef)) {
            // A simple receiver is tested before snapshotting. Deeper paths stay
            // with legacy receiver lowering rather than dereferencing a prefix.
            if (refp->fromp()->isClassHandleValue()) {
                if (!VN_IS(refp->fromp(), VarRef)) {
                    VL_DO_DANGLING(stmtp->deleteTree(), stmtp);
                    return nullptr;
                }
                return new AstIf{fl,
                                 new AstNeq{fl, refp->fromp()->cloneTreePure(false),
                                            new AstConst{fl, AstConst::Null{}}},
                                 stmtp,
                                 newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt()};
            }
        }
        return stmtp;
    }
    // A state scalar of the same width can pin a rand scalar without depending
    // on another solve. Copy only a pure leaf, never a function/callback expression.
    AstNodeStmt* newStatePinp(AstConstraintExpr* exprp) const {
        const AstEq* const eqp = VN_CAST(exprp->exprp(), Eq);
        if (!eqp) return nullptr;
        AstNodeExpr* boundp = eqp->rhsp();
        if (!isTarget(eqp->lhsp())) {
            if (!isTarget(eqp->rhsp())) return nullptr;
            boundp = eqp->lhsp();
        }
        if (!isStateLeaf(boundp) || boundp->width() != m_viewWidth
            || eqp->lhsp()->width() != m_viewWidth) {
            return nullptr;
        }
        FileLine* const fl = exprp->fileline();
        AstNodeStmt* const stmtp = newDomainp(fl, {}, exprp->isSoft(), nullptr);
        AstNodeExpr* const valuep = newBoundKeyp(boundp);
        AstCMethodHard* const rangep = newCallp(fl, VCMethod::RANDOMIZER_FAST_RANGE);
        rangep->addPinsp(valuep);
        rangep->addPinsp(valuep->cloneTreePure(false));
        rangep->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 1});
        rangep->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 1});
        stmtp->addNext(rangep->makeStmt());
        return stmtp;
    }
    // Pure state leaves can supply runtime bounds/weights without evaluating an
    // arbitrary constraint function or depending on another solve round.
    bool isStateLeaf(const AstNodeExpr* exprp) const {
        const AstVarRef* const refp = VN_CAST(exprp, VarRef);
        return refp && !refp->user1() && !refp->varp()->rand().isRandomizable()
               && !refp->varp()->isStdRandomizeArg()
               && exprp->dtypep()->skipRefp()->isIntegralOrPacked();
    }
    AstNodeExpr* newBoundKeyp(AstNodeExpr* boundp) const {
        FileLine* const fl = boundp->fileline();
        AstNodeExpr* valuep = boundp->cloneTreePure(false);
        if (valuep->width() > m_viewWidth) { valuep = new AstSel{fl, valuep, 0, m_viewWidth}; }
        if (m_viewSigned) {
            V3Number sign{fl, m_viewWidth, 0};
            sign.setQuad(uint64_t{1} << (m_viewWidth - 1));
            valuep = new AstXor{fl, valuep, new AstConst{fl, sign}};
        }
        return new AstExtend{fl, valuep, 64};
    }
    bool isStateBound(AstNodeExpr* exprp) const {
        return exprp->width() <= 64 && exprp->dtypep()->skipRefp()->isIntegralOrPacked()
               && stateExpression(exprp) && !checkedReceiver(exprp);
    }
    AstNodeExpr* newLimitComparep(AstNodeExpr* boundp, uint64_t limit, bool less, bool inclusive,
                                  bool isSigned) const {
        FileLine* const fl = boundp->fileline();
        const uint64_t boundMask = boundp->width() == 64 ? std::numeric_limits<uint64_t>::max()
                                                         : (uint64_t{1} << boundp->width()) - 1;
        const uint64_t typeMin = isSigned ? uint64_t{1} << (boundp->width() - 1) : 0;
        const uint64_t typeMax = isSigned ? typeMin - 1 : boundMask;
        const uint64_t encodedLimit = limit & boundMask;
        // Comparisons beyond the operand's type are compile-time truths, not
        // suspicious user comparisons. Do not generate unsigned x >= 0, etc.
        if (encodedLimit == typeMin && ((less && !inclusive) || (!less && inclusive))) {
            return new AstConst{fl, AstConst::BitTrue{}, !less};
        }
        if (encodedLimit == typeMax && ((less && inclusive) || (!less && !inclusive))) {
            return new AstConst{fl, AstConst::BitTrue{}, less};
        }
        AstNodeExpr* const valuep = boundp->cloneTreePure(false);
        V3Number num{fl, boundp->width(), 0};
        num.setQuad(limit);
        AstConst* const limitp = new AstConst{fl, num};
        if (less) {
            if (inclusive)
                return isSigned ? static_cast<AstNodeExpr*>(new AstLteS{fl, valuep, limitp})
                                : new AstLte{fl, valuep, limitp};
            return isSigned ? static_cast<AstNodeExpr*>(new AstLtS{fl, valuep, limitp})
                            : new AstLt{fl, valuep, limitp};
        }
        if (inclusive)
            return isSigned ? static_cast<AstNodeExpr*>(new AstGteS{fl, valuep, limitp})
                            : new AstGte{fl, valuep, limitp};
        return isSigned ? static_cast<AstNodeExpr*>(new AstGtS{fl, valuep, limitp})
                        : new AstGt{fl, valuep, limitp};
    }
    struct StateInterval final {
        AstNodeExpr* lop;
        AstNodeExpr* hip;
        AstNodeExpr* validp;
        bool hasLower = false;
        bool hasUpper = false;
    };
    // The lowered inside {[lo:hi]} is a conjunction of one lower and one upper
    // comparison. Clamp in the comparison's type before narrowing to SV storage.
    bool stateInterval(AstNodeExpr* exprp, StateInterval& interval, AstBegin* blockp) {
        if (AstLogAnd* const andp = VN_CAST(exprp, LogAnd)) {
            return stateInterval(andp->lhsp(), interval, blockp)
                   && stateInterval(andp->rhsp(), interval, blockp);
        }
        if (!(VN_IS(exprp, Lt) || VN_IS(exprp, Lte) || VN_IS(exprp, Gt) || VN_IS(exprp, Gte)
              || VN_IS(exprp, LtS) || VN_IS(exprp, LteS) || VN_IS(exprp, GtS)
              || VN_IS(exprp, GteS))) {
            return false;
        }
        const AstNodeBiop* const nodep = VN_AS(exprp, NodeBiop);
        AstNodeExpr* boundp = nodep->rhsp();
        bool reversed = false;
        if (!isTarget(nodep->lhsp())) {
            if (!isTarget(nodep->rhsp())) return false;
            boundp = nodep->lhsp();
            reversed = true;
        }
        if (VN_IS(boundp, Const)) {
            boundp = constant(boundp);
            if (!boundp) return false;
        } else if (isStateBound(boundp)) {
            // Captured parameters become state arguments. Keep the original
            // shift/subtract width in a native snapshot, not a widened rewrite.
            boundp = snapshotBound(blockp, boundp, boundp->dtypep());
            m_constants.push_back(boundp);
        } else {
            boundp = constant(boundp);
            if (!boundp) return false;
        }
        const bool signedCompare
            = VN_IS(nodep, LtS) || VN_IS(nodep, LteS) || VN_IS(nodep, GtS) || VN_IS(nodep, GteS);
        if (signedCompare != m_viewSigned || boundp->width() < m_viewWidth) return false;
        bool lower
            = VN_IS(nodep, Gt) || VN_IS(nodep, Gte) || VN_IS(nodep, GtS) || VN_IS(nodep, GteS);
        if (reversed) lower = !lower;
        const bool inclusive
            = VN_IS(nodep, Gte) || VN_IS(nodep, Lte) || VN_IS(nodep, GteS) || VN_IS(nodep, LteS);
        FileLine* const fl = exprp->fileline();
        const uint64_t min = signedCompare ? ~((uint64_t{1} << (m_viewWidth - 1)) - 1) : 0;
        const uint64_t max = signedCompare ? (uint64_t{1} << (m_viewWidth - 1)) - 1 : mask();
        if (lower) {
            if (interval.hasLower) return false;
            interval.hasLower = true;
            AstNodeExpr* edgep = newBoundKeyp(boundp);
            if (!inclusive)
                edgep = new AstAdd{fl, edgep, new AstConst{fl, AstConst::Unsized64{}, 1}};
            AstNodeExpr* const clippedp
                = new AstCond{fl, newLimitComparep(boundp, min, true, inclusive, signedCompare),
                              new AstConst{fl, AstConst::Unsized64{}, 0}, edgep};
            interval.validp
                = new AstLogAnd{fl, interval.validp,
                                newLimitComparep(boundp, max, true, inclusive, signedCompare)};
            VL_DO_DANGLING(interval.lop->deleteTree(), interval.lop);
            interval.lop = clippedp;
        } else {
            if (interval.hasUpper) return false;
            interval.hasUpper = true;
            AstNodeExpr* edgep = newBoundKeyp(boundp);
            if (!inclusive)
                edgep = new AstSub{fl, edgep, new AstConst{fl, AstConst::Unsized64{}, 1}};
            AstNodeExpr* const clippedp
                = new AstCond{fl, newLimitComparep(boundp, max, false, inclusive, signedCompare),
                              new AstConst{fl, AstConst::Unsized64{}, mask()}, edgep};
            VL_DO_DANGLING(interval.hip->deleteTree(), interval.hip);
            interval.hip = clippedp;
            interval.validp
                = new AstLogAnd{fl, interval.validp,
                                newLimitComparep(boundp, min, false, inclusive, signedCompare)};
        }
        return true;
    }
    AstNodeStmt* newStateRangep(AstConstraintExpr* exprp) {
        if (!exprp->exprp()->exists([&](const AstVarRef* refp) { return isStateLeaf(refp); })) {
            return nullptr;
        }
        FileLine* const fl = exprp->fileline();
        AstBegin* const blockp = new AstBegin{fl, m_names.get("__Vfast_range"), nullptr, true};
        StateInterval interval{new AstConst{fl, AstConst::Unsized64{}, 0},
                               new AstConst{fl, AstConst::Unsized64{}, mask()},
                               new AstConst{fl, AstConst::BitTrue{}}};
        if (!stateInterval(exprp->exprp(), interval, blockp)) {
            VL_DO_DANGLING(interval.lop->deleteTree(), interval.lop);
            VL_DO_DANGLING(interval.hip->deleteTree(), interval.hip);
            VL_DO_DANGLING(interval.validp->deleteTree(), interval.validp);
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return nullptr;
        }
        blockp->addStmtsp(newDomainp(fl, {}, exprp->isSoft(), nullptr));
        AstCMethodHard* const rangep = newCallp(fl, VCMethod::RANDOMIZER_FAST_RANGE);
        rangep->addPinsp(interval.lop);
        rangep->addPinsp(interval.hip);
        rangep->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 1});
        rangep->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 1});
        blockp->addStmtsp(new AstIf{fl, interval.validp, rangep->makeStmt()});
        return blockp;
    }
    AstNodeExpr* snapshotBound(AstBegin* blockp, AstNodeExpr* valuep, AstNodeDType* dtypep) {
        FileLine* const fl = valuep->fileline();
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_names.get("__Vfast_bound"), dtypep};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        varp->funcLocal(true);
        varp->isInternal(true);
        blockp->addDeclsp(varp);
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                        valuep->cloneTreePure(false)});
        return new AstVarRef{fl, varp, VAccess::READ};
    }
    AstNodeExpr* originalBoundKey(AstNodeExpr* boundp, bool isSigned) const {
        FileLine* const fl = boundp->fileline();
        AstNodeExpr* valuep = new AstExtend{fl, boundp->cloneTreePure(false), 64};
        if (isSigned) {
            V3Number sign{fl, 64, 0};
            sign.setQuad(uint64_t{1} << (boundp->width() - 1));
            valuep = new AstXor{fl, valuep, new AstConst{fl, sign}};
        }
        return valuep;
    }
    // Snapshot of a dist bound, extended to the dist expression as their comparison extends
    // it, with sign only if both are signed (IEEE 1800-2023 11.4.4)
    AstNodeExpr* snapshotOperandBound(AstBegin* blockp, AstNodeExpr* boundp, int width) {
        if (boundp->width() == width) return snapshotBound(blockp, boundp, boundp->dtypep());
        FileLine* const fl = boundp->fileline();
        const bool isSigned = m_viewSigned && boundp->isSigned();
        AstNodeExpr* const extendp
            = isSigned ? static_cast<AstNodeExpr*>(
                             new AstExtendS{fl, boundp->cloneTreePure(false), width})
                       : new AstExtend{fl, boundp->cloneTreePure(false), width};
        AstNodeExpr* const snapshotp = snapshotBound(
            blockp, extendp, boundp->findLogicDType(width, width, VSigning::fromBool(isSigned)));
        VL_DO_DANGLING(extendp->deleteTree(), extendp);
        return snapshotp;
    }
    AstNodeStmt* newStateDistp(AstConstraintExpr* exprp, AstDist* distp) {
        if (!isTarget(distp->exprp())) return nullptr;
        const bool needsNative
            = distp->exprp()->width() != m_viewWidth
              || distp->exists([&](const AstVarRef* refp) { return isStateLeaf(refp); })
              || distp->exists([](const AstNodeFTaskRef*) { return true; });
        if (!needsNative) return nullptr;
        const int operandWidth = distp->exprp()->width();
        const bool viewSigned = distp->exprp()->isSigned();
        if (operandWidth < m_viewWidth || operandWidth > 64 || viewSigned != m_viewSigned) {
            m_supported = false;
            return nullptr;
        }
        FileLine* const fl = exprp->fileline();
        AstBegin* const blockp = new AstBegin{fl, m_names.get("__Vfast_dist"), nullptr, true};
        blockp->addStmtsp(newDomainp(fl, {}, exprp->isSoft(), distp));
        const uint64_t min = viewSigned ? ~((uint64_t{1} << (m_viewWidth - 1)) - 1) : 0;
        const uint64_t max = viewSigned ? (uint64_t{1} << (m_viewWidth - 1)) - 1 : mask();
        bool hasPositiveWeight = false;
        for (AstDistItem* const itemp : distp->itemspList()) {
            const AstInsideRange* const sourcep = VN_CAST(itemp->rangep(), InsideRange);
            AstNodeExpr* const loSourcep = sourcep ? sourcep->lhsp() : itemp->rangep();
            AstNodeExpr* const hiSourcep = sourcep ? sourcep->rhsp() : itemp->rangep();
            AstNodeExpr* const weightSourcep = itemp->weightp();
            if (loSourcep->width() > operandWidth || hiSourcep->width() > operandWidth
                || weightSourcep->width() > 64 || !stateExpression(loSourcep)
                || !stateExpression(hiSourcep) || !stateExpression(weightSourcep)
                || checkedReceiver(loSourcep) || checkedReceiver(hiSourcep)
                || checkedReceiver(weightSourcep)) {
                m_supported = false;
                VL_DO_DANGLING(blockp->deleteTree(), blockp);
                return nullptr;
            }
            const AstConst* const weightConstp = VN_CAST(weightSourcep, Const);
            hasPositiveWeight |= !weightConstp || !weightConstp->isZero();
            AstNodeExpr* const lop = snapshotOperandBound(blockp, loSourcep, operandWidth);
            AstNodeExpr* const hip = snapshotOperandBound(blockp, hiSourcep, operandWidth);
            // Opposite-sign values outside the common nonnegative range need
            // legacy comparison semantics, not an empty soft-domain shortcut.
            for (AstNodeExpr* const boundp : {lop, hip}) {
                if (boundp->isSigned() == viewSigned) continue;
                AstNodeExpr* incompatiblep;
                if (viewSigned) {
                    V3Number sign{fl, boundp->width(), 0};
                    sign.setQuad(uint64_t{1} << (boundp->width() - 1));
                    incompatiblep
                        = new AstGte{fl, boundp->cloneTreePure(false), new AstConst{fl, sign}};
                } else {
                    incompatiblep = new AstLtS{
                        fl, boundp->cloneTreePure(false),
                        new AstConst{fl, AstConst::WidthedValue{}, boundp->width(), 0}};
                }
                blockp->addStmtsp(
                    new AstIf{fl, incompatiblep,
                              newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt()});
            }
            AstNodeExpr* const weightp
                = snapshotBound(blockp, weightSourcep, weightSourcep->dtypep());
            if (weightp->isSigned()) {
                blockp->addStmtsp(new AstIf{
                    fl,
                    new AstLtS{fl, weightp->cloneTreePure(false),
                               new AstConst{fl, AstConst::WidthedValue{}, weightp->width(), 0}},
                    newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt()});
            }
            AstNodeExpr* const lokeyp
                = new AstCond{fl, newLimitComparep(lop, min, true, false, viewSigned),
                              new AstConst{fl, AstConst::Unsized64{}, 0}, newBoundKeyp(lop)};
            AstNodeExpr* const hikeyp
                = new AstCond{fl, newLimitComparep(hip, max, false, false, viewSigned),
                              new AstConst{fl, AstConst::Unsized64{}, mask()}, newBoundKeyp(hip)};
            // Per value scales a :/ item, range mass a := item, by its size before
            // clipping to the view
            const bool scaled = itemp->isWhole() != rangeMass(distp);
            AstNodeExpr* const scalep
                = scaled ? static_cast<AstNodeExpr*>(
                               new AstAdd{fl,
                                          new AstSub{fl, originalBoundKey(hip, viewSigned),
                                                     originalBoundKey(lop, viewSigned)},
                                          new AstConst{fl, AstConst::Unsized64{}, 1}})
                         : new AstConst{fl, AstConst::Unsized64{}, 1};
            AstNodeExpr* const orderedp
                = viewSigned
                      ? static_cast<AstNodeExpr*>(
                            new AstLteS{fl, lop->cloneTreePure(false), hip->cloneTreePure(false)})
                      : new AstLte{fl, lop->cloneTreePure(false), hip->cloneTreePure(false)};
            AstNodeExpr* const validp = new AstLogAnd{
                fl, orderedp,
                new AstLogAnd{fl, newLimitComparep(lop, max, true, true, viewSigned),
                              newLimitComparep(hip, min, false, true, viewSigned)}};
            AstCMethodHard* const rangep = newCallp(fl, VCMethod::RANDOMIZER_FAST_RANGE);
            rangep->addPinsp(lokeyp);
            rangep->addPinsp(hikeyp);
            rangep->addPinsp(new AstExtend{fl, weightp->cloneTreePure(false), 64});
            rangep->addPinsp(scalep);
            blockp->addStmtsp(new AstIf{fl, validp, rangep->makeStmt()});
            VL_DO_DANGLING(lop->deleteTree(), lop);
            VL_DO_DANGLING(hip->deleteTree(), hip);
            VL_DO_DANGLING(weightp->deleteTree(), weightp);
        }
        if (!hasPositiveWeight) {
            m_supported = false;
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return nullptr;
        }
        return blockp;
    }
    // The description of constraint 'exprp' of a member through class handles, a target of
    // spreading only, read when no handle on its path is null; constant ranges only, as the
    // constraint is still not sampled
    AstNodeStmt* buildSpread(AstConstraintExpr* exprp) {
        FileLine* const fl = exprp->fileline();
        AstNodeStmt* const disablep = newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt();
        if (!m_supported || exprp->isDisableSoft() || VN_IS(exprp->exprp(), Dist)) return disablep;
        const Ranges ranges = parse(exprp->exprp());
        if (!m_supported) return disablep;
        disablep->addNext(
            newIfNonNullp(m_targetp, newDomainp(fl, ranges, exprp->isSoft(), nullptr)));
        V3Stats::addStat("Optimizations, Randomize spreading targets", 1);
        return disablep;
    }
    // 'stmtp' run when no class handle on the path to 'refp' is null
    static AstNodeStmt* newIfNonNullp(AstNodeExpr* refp, AstNodeStmt* stmtp) {
        FileLine* const fl = stmtp->fileline();
        AstNodeExpr* nonNullp = nullptr;
        for (AstNodeExpr* pathp = refp; VN_IS(pathp, MemberRef);) {
            AstNodeExpr* const fromp = VN_AS(pathp, MemberRef)->fromp();
            AstNodeExpr* const neqp
                = new AstNeq{fl, fromp->cloneTreePure(false), new AstConst{fl, AstConst::Null{}}};
            nonNullp = nonNullp ? new AstLogAnd{fl, neqp, nonNullp} : neqp;
            pathp = fromp;
        }
        return nonNullp ? new AstIf{fl, nonNullp, stmtp} : stmtp;
    }
    // The descriptions of the items of foreach 'foreachp' over an array of integral elements,
    // own or a member through class handles, that constrain the element of each iteration
    // against constants: targets of spreading only, as a non-native array is solved
    static AstNodeStmt* buildSpreadArray(AstConstraintForeach* foreachp, AstVar* genp,
                                         V3UniqueNames& names) {
        AstNodeExpr* const arrayp = foreachp->headerp()->fromp();
        const AstVar* const idxVarp = VN_CAST(foreachp->headerp()->elementsp(), Var);
        if (!idxVarp || idxVarp->nextp()) return nullptr;
        const AstMemberRef* const memberp = VN_CAST(arrayp, MemberRef);
        if (!VN_IS(arrayp, VarRef) && !(memberp && handlePath(memberp))) return nullptr;
        const AstNodeDType* const arrayDtp = arrayp->dtypep()->skipRefp();
        if (!VN_IS(arrayDtp, UnpackArrayDType) && !VN_IS(arrayDtp, DynArrayDType)
            && !VN_IS(arrayDtp, QueueDType))
            return nullptr;
        const AstNodeDType* const elemDtp = arrayDtp->subDTypep()->skipRefToEnump();
        if (!VN_IS(elemDtp, BasicDType) || !elemDtp->isIntegralOrPacked()
            || elemDtp->width() > VL_QUADSIZE)
            return nullptr;
        AstNodeStmt* stmtsp = nullptr;
        for (AstNode* const itemp : VNList<AstNode>{foreachp->bodyp()}) {
            AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
            if (!exprp || exprp->isDisableSoft() || VN_IS(exprp->exprp(), Dist)) continue;
            FastConstraintBuilder builder{genp, names};
            builder.m_spreadArrayp = arrayp;
            builder.m_spreadOnly = true;
            builder.m_viewWidth = elemDtp->width();
            builder.m_viewSigned = elemDtp->isSigned();
            // The element of each iteration, the only one the item reads
            exprp->exprp()->foreach([&](AstNodeExpr* const nodep) {
                const AstNodeExpr* fromp = nullptr;
                const AstNodeExpr* indexp = nullptr;
                if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
                    fromp = selp->fromp();
                    indexp = selp->bitp();
                } else if (const AstDynArraySel* const selp = VN_CAST(nodep, DynArraySel)) {
                    fromp = selp->fromp();
                    indexp = selp->bitp();
                } else if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) {
                    if (selp->fromBack()) builder.m_supported = false;
                    fromp = selp->fromp();
                    indexp = selp->bitp();
                }
                if (!fromp || !fromp->sameTree(arrayp)) return;
                if (!isForeachIndex(indexp, idxVarp)
                    || (builder.m_targetp && !builder.m_targetp->sameTree(nodep))) {
                    builder.m_supported = false;
                }
                builder.m_targetp = nodep;
            });
            if (!builder.m_targetp || !builder.m_supported) continue;
            builder.m_viewp = builder.m_targetp;
            const Ranges ranges = builder.parse(exprp->exprp());
            if (!builder.m_supported) continue;
            stmtsp = AstNode::addNext(
                stmtsp, newIfNonNullp(arrayp, builder.newDomainp(exprp->fileline(), ranges,
                                                                 exprp->isSoft(), nullptr)));
            V3Stats::addStat("Optimizations, Randomize spreading targets", 1);
        }
        return stmtsp;
    }
    AstNodeStmt* build(AstConstraintExpr* exprp) {
        findTarget(exprp->exprp());
        if (m_spreadOnly) return buildSpread(exprp);
        Ranges ranges;
        AstNodeStmt* stmtp = nullptr;
        AstDist* const distp = VN_CAST(exprp->exprp(), Dist);
        if (m_supported && !exprp->isDisableSoft()) {
            stmtp = distp ? newStateDistp(exprp, distp) : newQueueDomainp(exprp);
            if (!stmtp && !distp && m_supported) stmtp = newStatePinp(exprp);
            if (!stmtp && !distp && m_supported) stmtp = newStateRangep(exprp);
            if (!stmtp) ranges = distp ? distribution(distp) : parse(exprp->exprp());
        } else
            m_supported = false;
        FileLine* const fl = exprp->fileline();
        if (!m_supported) return newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt();
        if (!stmtp) stmtp = newDomainp(fl, ranges, exprp->isSoft(), distp);
        // The size is solved before the array's elements, never sampled without the solver
        if (m_varp->isRandSizeVar()) {
            stmtp->addNext(newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt());
        }
        if (const AstEnumDType* const enumDtp
            = VN_CAST(m_varp->dtypep()->skipRefToEnump(true), EnumDType)) {
            Ranges enumRanges;
            for (const AstEnumItem* const itemp : enumDtp->itemspList()) {
                const AstConst* const valuep = VN_AS(itemp->valuep(), Const);
                if (valuep->num().isFourState()) continue;
                const uint64_t value = key(valuep->toUQuad());
                enumRanges.push_back({value, value});
            }
            stmtp->addNext(newDomainp(fl, enumRanges, false, nullptr, true));
        }
        V3Stats::addStat("Optimizations, Randomize structured domains", 1);
        return stmtp;
    }
    explicit FastConstraintBuilder(AstVar* genp, V3UniqueNames& names)
        : m_genp{genp}
        , m_names{names} {}

public:
    ~FastConstraintBuilder() {
        for (AstNodeExpr* const exprp : m_constants) VL_DO_DANGLING(exprp->deleteTree(), exprp);
    }
    // Record in boundsr the bound the hard items of foreach 'foreachp', an item of a
    // constraint, keep the elements of an array of the class at or below, if they keep them
    // within non-negative constants
    static void elementBound(AstConstraintForeach* foreachp, V3UniqueNames& names,
                             ElementBounds& boundsr) {
        AstNodeExpr* const arrayp = foreachp->headerp()->fromp();
        const AstVarRef* const arrayRefp = VN_CAST(arrayp, VarRef);
        const AstVar* const idxVarp = VN_CAST(foreachp->headerp()->elementsp(), Var);
        if (!arrayRefp || !idxVarp || idxVarp->nextp()) return;
        const AstNodeDType* const arrayDtp = arrayp->dtypep()->skipRefp();
        if (!VN_IS(arrayDtp, UnpackArrayDType)) return;
        const AstNodeDType* const elemDtp = arrayDtp->subDTypep()->skipRefToEnump();
        if (!VN_IS(elemDtp, BasicDType) || !elemDtp->isIntegralOrPacked() || elemDtp->width() > 64)
            return;
        for (AstNode* const itemp : VNList<AstNode>{foreachp->bodyp()}) {
            AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
            if (!exprp || exprp->isSoft() || exprp->isDisableSoft() || VN_IS(exprp->exprp(), Dist))
                continue;
            FastConstraintBuilder builder{nullptr, names};
            builder.m_viewWidth = elemDtp->width();
            builder.m_viewSigned = elemDtp->isSigned();
            // The element of each iteration, the only value the item reads
            exprp->exprp()->foreach([&](AstNodeExpr* const nodep) {
                const AstArraySel* const selp = VN_CAST(nodep, ArraySel);
                if (!selp) return;
                if (!selp->fromp()->sameTree(arrayp) || !isForeachIndex(selp->bitp(), idxVarp)
                    || (builder.m_viewp && !builder.m_viewp->sameTree(nodep))) {
                    builder.m_supported = false;
                }
                builder.m_viewp = nodep;
            });
            if (!builder.m_viewp || !builder.m_supported) continue;
            const Ranges ranges = builder.parse(exprp->exprp());
            if (!builder.m_supported || ranges.empty()) continue;
            // Keys of signed values are offset by the sign bit, see key()
            const uint64_t sign = builder.m_viewSigned ? builder.key(0) : 0;
            if (ranges.front().lo < sign) continue;
            const uint64_t bound = ranges.back().hi ^ sign;
            const auto pair = boundsr.emplace(arrayRefp->varp(), bound);
            if (!pair.second) pair.first->second = std::min(pair.first->second, bound);
        }
    }
    // Whether the constraints of the elements of an array, each the item of a foreach over it
    // with its index, are described by constants, with the hard ones together satisfiable and
    // one distribution at most among them
    static bool
    nativeSupported(AstNodeExpr* arrayRefp,
                    const std::vector<std::pair<AstConstraintExpr*, const AstVar*>>& items) {
        V3UniqueNames names;
        Ranges hard;
        bool hardDist = false;
        for (const auto& item : items) {
            FastConstraintBuilder builder{nullptr, names};
            builder.m_arrayRefp = arrayRefp;
            AstDist* distp;
            const Ranges ranges = builder.elementRanges(item.first, item.second, distp);
            if (!builder.m_supported) return false;
            if (hard.empty()) hard = {{0, builder.mask()}};
            if (item.first->isSoft()) {
                if (distp) return false;  // Not with nextFast's soft retention
                continue;
            }
            if (distp && hardDist) return false;
            hardDist |= distp != nullptr;
            const Ranges united = unite(ranges);
            // A distribution over all 2^64 values may leave a domain fastSample cannot number,
            // as other constraints can be turned off
            if (distp && united.size() == 1 && !united[0].lo
                && united[0].hi == std::numeric_limits<uint64_t>::max())
                return false;
            hard = intersect(hard, united);
            if (hard.empty()) return false;
        }
        return true;
    }
    // The descriptions of the items of a foreach over a native array, see nativeSupported
    static AstNodeStmt* applyNative(AstConstraintForeach* foreachp, AstVar* genp) {
        V3UniqueNames names;
        const AstVar* const idxVarp = VN_AS(foreachp->headerp()->elementsp(), Var);
        AstNodeStmt* stmtsp = nullptr;
        for (AstNode* const itemp : VNList<AstNode>{foreachp->bodyp()}) {
            AstConstraintExpr* const exprp = VN_AS(itemp, ConstraintExpr);
            FastConstraintBuilder builder{genp, names};
            builder.m_arrayRefp = foreachp->headerp()->fromp();
            AstDist* distp;
            const Ranges ranges = builder.elementRanges(exprp, idxVarp, distp);
            UASSERT_OBJ(builder.m_supported, exprp, "Native array item not described");
            stmtsp = AstNode::addNext(stmtsp, builder.newNativeDomainp(exprp->fileline(), ranges,
                                                                       exprp->isSoft(), distp));
        }
        V3Stats::addStat("Optimizations, Randomize native array domains", 1);
        return stmtsp;
    }
    static AstNodeStmt* apply(AstNode* itemsp, AstVar* genp, bool allow = true,
                              FastDistGens* distGensp = nullptr, V3UniqueNames* namesp = nullptr) {
        // Without any description the runtime keeps the solver (nextFast needs metadata)
        if (!allow || !v3Global.opt.fConstraintFast() || v3Global.opt.fourstate()) return nullptr;
        V3UniqueNames names;
        if (!namesp) namesp = &names;
        AstNodeStmt* stmtsp = nullptr;
        for (AstNode* const itemp : VNList<AstNode>{itemsp}) {
            FastConstraintBuilder builder{genp, *namesp};
            if (AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach)) {
                const AstNodeVarRef* const refp
                    = VN_CAST(foreachp->headerp()->fromp(), NodeVarRef);
                if (refp && refp->varp()->solverNative()) {
                    stmtsp = AstNode::addNext(stmtsp, applyNative(foreachp, genp));
                    continue;
                }
            }
            if (AstConstraintIf* const ifp = VN_CAST(itemp, ConstraintIf)) {
                if (stateExpression(ifp->condp()) && !checkedReceiver(ifp->condp())
                    && !readsSelInWith(ifp->condp())) {
                    FileLine* const fl = ifp->fileline();
                    AstNodeStmt* const thenp = apply(ifp->thensp(), genp, true, distGensp, namesp);
                    AstNodeStmt* const elsep
                        = ifp->elsesp() ? apply(ifp->elsesp(), genp, true, distGensp, namesp)
                                        : nullptr;
                    AstNodeStmt* stmtp
                        = new AstIf{fl, ifp->condp()->cloneTreePure(false), thenp, elsep};
                    // An element read at an invalid index or key, an evaluation error, is left
                    // to the solver path
                    if (AstNodeExpr* const inRangep = newGuardSelsInRangep(ifp->condp())) {
                        stmtp = new AstIf{
                            fl, inRangep, stmtp,
                            builder.newCallp(fl, VCMethod::RANDOMIZER_FAST_DISABLE)->makeStmt()};
                    }
                    stmtsp = AstNode::addNext(stmtsp, stmtp);
                    continue;
                }
            }
            AstNodeStmt* const stmtp
                = VN_IS(itemp, ConstraintExpr)
                      ? builder.build(VN_AS(itemp, ConstraintExpr))
                      : builder.newCallp(itemp->fileline(), VCMethod::RANDOMIZER_FAST_DISABLE)
                            ->makeStmt();
            if (AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach)) {
                if (AstNodeStmt* const spreadp = buildSpreadArray(foreachp, genp, *namesp)) {
                    stmtp->addNext(spreadp);
                }
            }
            if (distGensp && builder.m_supported) {
                if (const AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr)) {
                    if (AstDist* const distp = VN_CAST(exprp->exprp(), Dist)) {
                        // Promoted/sliced expressions are not assignable storage references.
                        if (VN_IS(distp->exprp(), VarRef) || VN_IS(distp->exprp(), MemberRef))
                            distGensp->emplace(distp, genp);
                    }
                }
            }
            stmtsp = AstNode::addNext(stmtsp, stmtp);
        }
        return stmtsp;
    }
};

//######################################################################
// Visitor that finds the conditions under which each reference to the size of a
// size-constrained array in constraint items is in force: those of the enclosing 'if's,
// implications and conditional operator branches, and the array of each enclosing 'foreach'
// not being empty. A condition reading a loop variable is taken as holding.
// A function called with a random argument, or with side effects, is called only as part of
// its constraint, so a reference under a condition calling one is taken as always in force.
// A reference in a soft constraint is in force only while the soft constraint also holds: one
// discarded, as incompatible with the constraints kept, then holds in no solution
// (IEEE 1800-2023 18.5.13).

struct ConstraintSizeRef final {
    AstVar* arrVarp;  // The array
    AstNodeExpr* guardp;  // Conjunction of the conditions, nullptr if always in force
};

class ConstraintSizeGuardVisitor final : public VNVisitor {
    // NODE STATE
    // AstVarRef::user3p() -> AstVar*. Array whose '.size()' this size variable replaced
    // VNuser3InUse m_inuser3; (Allocated for use in RandomizeVisitor)

    // STATE
    struct Cond final {
        AstNodeExpr* condp;  // The condition
        bool negate;  // Holds where condp is false
        // cppcheck-suppress unusedStructMember  // Read by the std::any_of in visit(AstVarRef)
        bool uncopiable;  // condp cannot be copied, see uncopiable()
    };
    std::vector<Cond> m_conds;  // Enclosing conditions reading no loop variable
    std::unordered_set<const AstVar*> m_loopVarps;  // Loop variables of the enclosing 'foreach'es
    AstNodeExpr* m_softExprp = nullptr;  // Expression of the enclosing soft constraint, if any
    std::vector<ConstraintSizeRef> m_refs;  // Found references, in order
    VNDeleter* const m_deleterp;  // Deletes the guards later, if any

    // METHODS
    // Whether exprp cannot be copied into another constraint: it calls a function with a random
    // argument or side effects, or has a 'dist'
    static bool uncopiable(AstNodeExpr* exprp) {
        return exprp->exists([](AstNode* np) {
            if (VN_IS(np, Dist)) return true;
            AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef);
            return refp && (refp->user1() || !refp->isPure());
        });
    }
    // Whether exprp reads a loop variable of an enclosing 'foreach'
    bool readsLoopVar(AstNodeExpr* exprp) const {
        return exprp->exists(
            [this](const AstVarRef* refp) { return m_loopVarps.count(refp->varp()) != 0; });
    }
    // A condition holding where the array that a 'foreach' iterates is not empty, nullptr if
    // never empty
    static AstNodeExpr* newNotEmptyp(AstNodeExpr* fromp) {
        const AstNodeDType* const dtypep = fromp->dtypep()->skipRefp();
        VCMethod method;
        if (VN_IS(dtypep, QueueDType) || VN_IS(dtypep, DynArrayDType)) {
            method = VCMethod::DYN_SIZE;
        } else if (VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, WildcardArrayDType)) {
            method = VCMethod::ASSOC_SIZE;
        } else {
            return nullptr;
        }
        FileLine* const fl = fromp->fileline();
        AstCMethodHard* const sizep = new AstCMethodHard{fl, fromp->cloneTree(false), method};
        sizep->dtypeSetUInt32();
        return SmtUtil::logicOp(
            new AstNeq{fl, sizep, new AstConst{fl, AstConst::WidthedValue{}, 32, 0}}, sizep);
    }
    // Conjunction of lhsp, if any, and rhsp
    static AstNodeExpr* newAndp(AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        if (!lhsp) return rhsp;
        return SmtUtil::logicOp(new AstLogAnd{rhsp->fileline(), lhsp, rhsp}, lhsp, rhsp);
    }
    // A condition holding where cond does
    static AstNodeExpr* newCondp(const Cond& cond) {
        AstNodeExpr* const condp = cond.condp->cloneTree(false);
        if (!cond.negate) return condp;
        return SmtUtil::logicOp(new AstLogNot{condp->fileline(), condp}, condp);
    }
    void iterateUnder(AstNode* nodep, const Cond& cond) {
        if (readsLoopVar(cond.condp)) {
            iterateAndNextNull(nodep);
            return;
        }
        m_conds.push_back(cond);
        iterateAndNextNull(nodep);
        m_conds.pop_back();
    }

    // VISITORS
    void visit(AstConstraintIf* nodep) override {
        iterateAndNextNull(nodep->condp());
        const bool fixed = uncopiable(nodep->condp());
        iterateUnder(nodep->thensp(), {nodep->condp(), false, fixed});
        iterateUnder(nodep->elsesp(), {nodep->condp(), true, fixed});
    }
    void visit(AstLogIf* nodep) override {
        iterateAndNextNull(nodep->lhsp());
        iterateUnder(nodep->rhsp(), {nodep->lhsp(), false, uncopiable(nodep->lhsp())});
    }
    void visit(AstCond* nodep) override {
        iterateAndNextNull(nodep->condp());
        const bool fixed = uncopiable(nodep->condp());
        iterateUnder(nodep->thenp(), {nodep->condp(), false, fixed});
        iterateUnder(nodep->elsep(), {nodep->condp(), true, fixed});
    }
    void visit(AstConstraintExpr* nodep) override {
        // A 'disable soft' constrains nothing
        if (nodep->isDisableSoft()) return;
        VL_RESTORER(m_softExprp);
        // A soft constraint that cannot be copied is taken as a hard one
        if (nodep->isSoft() && !readsLoopVar(nodep->exprp()) && !uncopiable(nodep->exprp())) {
            m_softExprp = nodep->exprp();
        }
        iterateChildren(nodep);
    }
    void visit(AstConstraintForeach* nodep) override {
        AstNodeExpr* const fromp = nodep->headerp()->fromp();
        iterateAndNextNull(fromp);
        AstNodeExpr* const notEmptyp = newNotEmptyp(fromp);
        VL_RESTORER_COPY(m_loopVarps);
        for (AstNode* const elemp : nodep->headerp()->elementspList()) {
            if (const AstVar* const varp = VN_CAST(elemp, Var)) m_loopVarps.insert(varp);
        }
        if (notEmptyp) {
            iterateUnder(nodep->bodyp(), {notEmptyp, false, uncopiable(fromp)});
            VL_DO_DANGLING(notEmptyp->deleteTree(), notEmptyp);
        } else {
            iterateAndNextNull(nodep->bodyp());
        }
    }
    void visit(AstVarRef* nodep) override {
        AstVar* const arrVarp = VN_CAST(nodep->user3p(), Var);
        if (!arrVarp) return;
        if (std::any_of(m_conds.begin(), m_conds.end(),
                        [](const Cond& cond) { return cond.uncopiable; })) {
            m_refs.push_back({arrVarp, nullptr});
            return;
        }
        AstNodeExpr* guardp = nullptr;
        for (const Cond& cond : m_conds) guardp = newAndp(guardp, newCondp(cond));
        if (m_softExprp) guardp = newAndp(guardp, m_softExprp->cloneTree(false));
        if (m_deleterp && guardp) m_deleterp->pushDeletep(guardp);
        m_refs.push_back({arrVarp, guardp});
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // CONSTRUCTORS
    ConstraintSizeGuardVisitor(AstNode* nodep, VNDeleter* deleterp)
        : m_deleterp{deleterp} {
        iterateAndNextNull(nodep);
    }

public:
    // The size references in the constraint items from nodep on, in order; their guards are
    // deleted by deleterp if any, else owned by the caller
    static std::vector<ConstraintSizeRef> apply(AstNode* nodep, VNDeleter* deleterp) {
        return ConstraintSizeGuardVisitor{nodep, deleterp}.m_refs;
    }
};

//######################################################################
// Visitor that turns constraints into template strings for solvers

// Registration statements are collected separately from constraint text. The native
// buffers are class members, while these holders live only during SMT lowering.
struct StagedFieldGroup final {
    AstClass* ownerp = nullptr;
    StagedFieldGroup* parentp = nullptr;  // Inline group shares its class's phase indicator
    AstVar* phasep = nullptr;
    AstTask* resetp = nullptr;
    AstTask* registerp = nullptr;
    AstVar* registerGenp = nullptr;
    AstBegin* registrationsp = nullptr;
};

static AstClass* stagedFieldOwner(AstClass* classp) { return classp->baseMostClassp(); }

static AstVar* newStagedMemberp(StagedFieldGroup& group, VMemberMap& memberMap,
                                V3UniqueNames& names, const std::string& name,
                                AstNodeDType* const dtypep) {
    AstVar* const varp
        = new AstVar{group.ownerp->fileline(), VVarType::MEMBER, names.get(name), dtypep};
    varp->user2p(group.ownerp);
    group.ownerp->addMembersp(varp);
    memberMap.insert(group.ownerp, varp);
    return varp;
}

static AstTask* newStagedTaskp(StagedFieldGroup& group, VMemberMap& memberMap,
                               V3UniqueNames& names, const std::string& name) {
    AstTask* const taskp = new AstTask{group.ownerp->fileline(), names.get(name)};
    taskp->classMethod(true);
    group.ownerp->addMembersp(taskp);
    memberMap.insert(group.ownerp, taskp);
    return taskp;
}

// Staged storage is declared on its owner, which may be a base of the caller's class.
static AstVarRef* newStagedRefp(FileLine* const fl, AstVar* const varp, const VAccess access) {
    return new AstVarRef{fl, VN_AS(varp->user2p(), NodeModule), varp, access};
}

static AstNodeStmt* newStagedTaskCallp(FileLine* const fl, AstTask* const taskp,
                                       AstClass* const ownerp) {
    AstTaskRef* const callp = new AstTaskRef{fl, taskp};
    callp->classOrPackagep(ownerp);
    return callp->makeStmt();
}

//######################################################################
// Whether the randomized object reaches the static rand members of a class

// A constraint takes a static rand member of another class, whose objects the objects of the
// constraint's class may reach through rand class handles, as a random variable, but only
// while the randomized object reaches one through handles that are not null and whose rand_mode
// is on (IEEE 1800-2023 18.4, 18.8); else as a state variable, see newCallp(). For each class
// of such members (owner), every class of the class hierarchies reached gets a virtual method
// __Vstatic_members<N>(walk): whether its object is of the owner's class, or reaches one
// through its rand class handles; the base-most class of each a method __Vstatic_reaches<N>(walk)
// calling it, unless the walk already reached the object, so a walk reaches each object once,
// also in a cycle; and the owner a static method __Vstatic_walk<N>() numbering the walks. The
// bodies are made after the lowering, by makeBodies().
class StaticReachFuncs final {
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    V3UniqueNames& m_uniqueNames;  // Unique names of loop variables
    std::unordered_map<const AstClass*, size_t> m_ownerIds;  // Number of each owner
    // The base-most classes of the hierarchies whose methods for an owner are called
    std::vector<std::pair<AstClass*, AstClass*>> m_roots;  // (Owner, class)
    // The classes extending each class
    using DerivedMap = std::unordered_map<const AstClass*, std::vector<AstClass*>>;
    std::unordered_map<const AstFunc*, AstVar*> m_walkVarps;  // Argument of each method

    // The class extended by classp, if any
    static AstClass* baseClassp(const AstClass* classp) {
        const AstClassExtends* const extp = classp->extendsp();
        return extp && !extp->isImplements() ? extp->classp() : nullptr;
    }
    static AstClass* rootClassp(AstClass* classp) {
        while (AstClass* const basep = baseClassp(classp)) classp = basep;
        return classp;
    }
    std::string ownerName(const char* prefix, const AstClass* ownerp) const {
        return prefix + cvtToStr(m_ownerIds.at(ownerp));
    }
    // A member variable name of classp, static if isStatic
    AstVar* getCreateVarp(AstClass* classp, const std::string& name, bool isStatic) {
        if (AstVar* const varp = VN_CAST(m_memberMap.findMember(classp, name), Var)) return varp;
        AstVar* const varp
            = new AstVar{classp->fileline(), VVarType::MEMBER, name, classp->findUInt64DType()};
        if (isStatic) varp->lifetime(VLifetime::STATIC_EXPLICIT);
        varp->user2p(classp);
        classp->addMembersp(varp);
        m_memberMap.insert(classp, varp);
        return varp;
    }
    // A method name of classp, taking the number of the walk unless static
    AstFunc* getCreateFuncp(AstClass* classp, const std::string& name, bool isVirtual,
                            bool isStatic) {
        if (AstFunc* const funcp = VN_CAST(m_memberMap.findMember(classp, name), Func)) {
            return funcp;
        }
        FileLine* const fl = classp->fileline();
        AstFunc* const funcp
            = new AstFunc{fl, name, isStatic ? classp->findUInt64DType() : classp->findBitDType()};
        if (!isStatic) {
            AstVar* const walkVarp
                = new AstVar{fl, VVarType::MEMBER, "__Vwalk", classp->findUInt64DType()};
            walkVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            walkVarp->funcLocal(true);
            walkVarp->direction(VDirection::INPUT);
            funcp->addDeclsp(walkVarp);
            m_walkVarps.emplace(funcp, walkVarp);
        }
        funcp->classMethod(true);
        funcp->isStatic(isStatic);
        funcp->isVirtual(isVirtual);
        classp->addMembersp(funcp);
        m_memberMap.insert(classp, funcp);
        return funcp;
    }
    // __Vstatic_members<N> of classp, dispatched to the object's class
    AstFunc* getCreateMembersp(AstClass* classp, AstClass* ownerp) {
        return getCreateFuncp(classp, ownerName("__Vstatic_members", ownerp), true, false);
    }
    AstFunc* getCreateReachesp(AstClass* classp, AstClass* ownerp) {
        AstClass* const rootp = rootClassp(classp);
        m_roots.emplace_back(ownerp, rootp);
        return getCreateFuncp(rootp, ownerName("__Vstatic_reaches", ownerp), false, false);
    }
    // A call of funcp passing the number of the walk walkp
    static AstNodeFTaskRef* newWalkCallp(AstNodeFTaskRef* callp, AstFunc* funcp,
                                         AstNodeExpr* walkp) {
        callp->taskp(funcp);
        callp->addArgsp(new AstArg{callp->fileline(), "", walkp});
        callp->dtypeSetBit();
        return callp;
    }
    AstVarRef* newWalkRefp(AstFunc* funcp) const {
        return new AstVarRef{funcp->fileline(), m_walkVarps.at(funcp), VAccess::READ};
    }
    void makeReachesBody(AstClass* rootp, AstClass* ownerp) {
        AstFunc* const funcp = getCreateReachesp(rootp, ownerp);
        FileLine* const fl = funcp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        AstVar* const walkedVarp
            = getCreateVarp(rootp, ownerName("__Vstatic_walked", ownerp), false);
        // No walk reached a new object: the walks are numbered from 1
        AstNodeFTask* const newp = VN_CAST(m_memberMap.findMember(rootp, "new"), NodeFTask);
        UASSERT_OBJ(newp, rootp, "No constructor");
        newp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, walkedVarp, VAccess::WRITE},
                                      new AstConst{fl, AstConst::Unsized64{}, 0}});
        AstFunc* const membersFuncp = getCreateMembersp(rootp, ownerp);
        AstNodeExpr* const membersp
            = newWalkCallp(new AstFuncRef{fl, membersFuncp}, membersFuncp, newWalkRefp(funcp));
        AstNodeStmt* const stmtsp
            = new AstAssign{fl, new AstVarRef{fl, walkedVarp, VAccess::WRITE}, newWalkRefp(funcp)};
        stmtsp->addNext(new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, membersp});
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                       new AstConst{fl, AstConst::BitFalse{}}});
        funcp->addStmtsp(new AstIf{
            fl, new AstNeq{fl, new AstVarRef{fl, walkedVarp, VAccess::READ}, newWalkRefp(funcp)},
            stmtsp});
    }
    // Statement: unless already true, whether the object of handle objp reaches the members
    AstNodeStmt* newHandleReachp(AstFunc* funcp, AstNodeExpr* objp, AstClass* ownerp) {
        FileLine* const fl = objp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        AstClass* const classp = VN_AS(objp->dtypep()->skipRefp(), ClassRefDType)->classp();
        AstFunc* const reachesp = getCreateReachesp(classp, ownerp);
        AstNodeExpr* const callp = newWalkCallp(
            new AstMethodCall{fl, objp->cloneTree(false), reachesp->name(), nullptr}, reachesp,
            newWalkRefp(funcp));
        AstNodeExpr* condp = new AstNot{fl, new AstVarRef{fl, fvarp, VAccess::READ}};
        condp = new AstLogAnd{
            fl, condp, new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}}};
        if (AstNodeExpr* const activep = newHandlesActivep(m_memberMap, objp, true, false)) {
            condp = new AstLogAnd{fl, condp, activep};
        }
        VL_DO_DANGLING(objp->deleteTree(), objp);
        return new AstIf{fl, condp,
                         new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, callp}};
    }
    // Statement: unless already true, whether an object of array arrayRefp reaches the members
    AstNodeStmt* newElementsReachp(AstFunc* funcp, AstVarRef* arrayRefp, AstNodeDType* elemDtp,
                                   AstClass* ownerp) {
        FileLine* const fl = arrayRefp->fileline();
        AstNodeDType* const dtypep = arrayRefp->dtypep()->skipRefp();
        const AstAssocArrayDType* const assocDtp = VN_CAST(dtypep, AssocArrayDType);
        const AstUnpackArrayDType* const unpackDtp = VN_CAST(dtypep, UnpackArrayDType);
        const bool wildcard = VN_IS(dtypep, WildcardArrayDType);
        AstNodeDType* const idxDtp = assocDtp   ? assocDtp->keyDTypep()
                                     : wildcard ? dtypep->findStringDType()
                                                : dtypep->findIntDType();
        AstVar* const idxVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vindex"), idxDtp};
        AstNodeExpr* idxp = new AstVarRef{fl, idxVarp, VAccess::READ};
        AstNodeExpr* const fromp = arrayRefp->cloneTree(false);
        AstNodeExpr* elemp;
        if (assocDtp) {
            elemp = new AstAssocSel{fl, fromp, idxp};
        } else if (wildcard) {
            elemp = new AstWildcardSel{fl, fromp, idxp};
        } else if (unpackDtp) {
            // The offset of the element from the low bound, as in ArraySel
            idxp = new AstSub{fl, idxp, new AstConst{fl, static_cast<uint32_t>(unpackDtp->lo())}};
            idxp->dtypeFrom(idxVarp);
            elemp = new AstArraySel{fl, fromp, idxp};
        } else if (VN_IS(fromp->dtypep()->skipRefp(), QueueDType)) {
            elemp = new AstQueueSel{fl, fromp, idxp};
        } else {
            elemp = new AstDynArraySel{fl, fromp, idxp};
        }
        elemp->dtypep(elemDtp);
        AstForeachHeader* const headerp = new AstForeachHeader{fl, arrayRefp, idxVarp};
        return new AstForeach{fl, headerp, newHandleReachp(funcp, elemp, ownerp)};
    }
    // The body of __Vstatic_members<N> of classp, true if its objects have the members
    void makeMembersBody(AstClass* classp, AstClass* ownerp, bool has) {
        AstFunc* const funcp = getCreateMembersp(classp, ownerp);
        FileLine* const fl = funcp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        AstNodeExpr* initp = new AstConst{fl, AstConst::WidthedValue{}, 1, has};
        AstClass* const basep = baseClassp(classp);
        if (!has && basep) {
            AstFunc* const superFuncp = getCreateMembersp(basep, ownerp);
            AstFuncRef* const superp = new AstFuncRef{fl, superFuncp};
            superp->classOrPackagep(basep);
            superp->superReference(true);
            VL_DO_DANGLING(initp->deleteTree(), initp);
            initp = newWalkCallp(superp, superFuncp, newWalkRefp(funcp));
        }
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, initp});
        if (has) return;
        // The rand class handles it declares, and the arrays of them
        for (AstNode* const memberp : classp->memberspList()) {
            AstVar* const varp = VN_CAST(memberp, Var);
            if (!varp || !varp->rand().isRandomizable()) continue;
            AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
            AstNodeDType* const elemDtp
                = dtypep->isNonPackedArray() ? dtypep->subDTypep()->skipRefp() : dtypep;
            const AstClassRefDType* const refp = VN_CAST(elemDtp, ClassRefDType);
            if (!refp || refp->classp()->isInterfaceClass()) continue;
            AstVarRef* const varRefp = new AstVarRef{fl, classp, varp, VAccess::READ};
            funcp->addStmtsp(elemDtp == dtypep
                                 ? newHandleReachp(funcp, varRefp, ownerp)
                                 : newElementsReachp(funcp, varRefp, elemDtp, ownerp));
        }
    }

    // The bodies of __Vstatic_members<N> of classp and the classes derived from it, given
    // whether its base class is or extends the owner
    void makeMembersBodies(AstClass* classp, AstClass* ownerp, bool baseHas,
                           const DerivedMap& derivedps) {
        const bool has = baseHas || classp == ownerp;
        makeMembersBody(classp, ownerp, has);
        const auto it = derivedps.find(classp);
        if (it != derivedps.end()) {
            for (AstClass* const cp : it->second) makeMembersBodies(cp, ownerp, has, derivedps);
        }
    }

public:
    StaticReachFuncs(VMemberMap& memberMap, V3UniqueNames& uniqueNames)
        : m_memberMap{memberMap}
        , m_uniqueNames{uniqueNames} {}
    // Whether the object of a method of classp reaches objects of class ownerp, in a new walk
    AstNodeExpr* newCallp(FileLine* fl, AstClass* classp, AstClass* ownerp) {
        const bool newOwner = m_ownerIds.emplace(ownerp, m_ownerIds.size()).second;
        AstFunc* const walkFuncp
            = getCreateFuncp(ownerp, ownerName("__Vstatic_walk", ownerp), false, true);
        if (newOwner) {
            // Number the walks from 1, see makeReachesBody()
            AstVar* const walksVarp
                = getCreateVarp(ownerp, ownerName("__Vstatic_walks", ownerp), true);
            AstVarRef* const walksRefp = new AstVarRef{fl, walksVarp, VAccess::READ};
            walkFuncp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, walksVarp, VAccess::WRITE},
                new AstAdd{fl, walksRefp, new AstConst{fl, AstConst::Unsized64{}, 1}}});
            walkFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, walkFuncp->fvarp(), VAccess::WRITE},
                              new AstVarRef{fl, walksVarp, VAccess::READ}});
        }
        AstFuncRef* const walkp = new AstFuncRef{fl, walkFuncp};
        walkp->classOrPackagep(ownerp);
        walkp->dtypeFrom(walkFuncp);
        AstFunc* const reachesp = getCreateReachesp(classp, ownerp);
        return newWalkCallp(new AstFuncRef{fl, reachesp}, reachesp, walkp);
    }
    // Make the bodies of the methods of the hierarchies reached, each once per owner
    void makeBodies() {
        DerivedMap derivedps;
        v3Global.rootp()->foreach([&](AstClass* const classp) {
            if (AstClass* const basep = baseClassp(classp)) derivedps[basep].push_back(classp);
        });
        std::unordered_map<const AstClass*, std::unordered_set<const AstClass*>> made;
        // Grows as the bodies reach other hierarchies
        for (size_t i = 0; i < m_roots.size(); ++i) {
            AstClass* const ownerp = m_roots[i].first;
            AstClass* const rootp = m_roots[i].second;
            if (!made[ownerp].insert(rootp).second) continue;
            makeReachesBody(rootp, ownerp);
            makeMembersBodies(rootp, ownerp, false, derivedps);
        }
    }
};

// The values a foreach constraint item allows every element of a random array, registered for
// the runtime's check that a uniqueness constraint has values enough for its elements
// (VlRandomizer::uniqueDomainsUnsat). Only a comparison of the loop's own element with
// constants, under && and ||, is read: anything else allows values unknown here.
class UniqueDomainBuilder final {
public:
    using Ranges = std::vector<std::pair<uint64_t, uint64_t>>;  // Keys of values, see key()

private:
    const AstVar* const m_arrVarp;  // The array
    const AstVar* const m_idxVarp;  // Its loop index
    const int m_width;  // Of an element
    const bool m_signed;  // Elements are signed

    // Keys order the values from 0, the least signed value first
    uint64_t key(uint64_t value) const {
        return (value & VL_MASK_Q(m_width)) ^ (m_signed ? uint64_t{1} << (m_width - 1) : 0);
    }
    static Ranges unite(Ranges a, const Ranges& b) {
        a.insert(a.end(), b.begin(), b.end());
        std::sort(a.begin(), a.end());
        Ranges result;
        for (size_t i = 0; i < a.size(); ++i) {
            if (!result.empty()
                && (result.back().second == std::numeric_limits<uint64_t>::max()
                    || a[i].first <= result.back().second + 1)) {
                result.back().second = std::max(result.back().second, a[i].second);
            } else {
                result.push_back(a[i]);
            }
        }
        return result;
    }
    static Ranges intersect(const Ranges& a, const Ranges& b) {
        Ranges result;
        size_t i = 0;
        size_t j = 0;
        while (i < a.size() && j < b.size()) {
            const uint64_t lo = std::max(a[i].first, b[j].first);
            const uint64_t hi = std::min(a[i].second, b[j].second);
            if (lo <= hi) result.emplace_back(lo, hi);
            if (a[i].second < b[j].second) {
                ++i;
            } else {
                ++j;
            }
        }
        return result;
    }
    // Whether exprp is the element at the loop index, or an extension keeping its order
    bool isElement(const AstNodeExpr* exprp) const {
        if (const AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            if (m_signed) return false;
            exprp = extendp->lhsp();
        } else if (const AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            if (!m_signed) return false;
            exprp = extendp->lhsp();
        }
        // An element of a fixed-size array, dynamic array or queue, counted from the front
        const AstNodeSel* const elemSelp = VN_CAST(exprp, NodeSel);
        const AstQueueSel* const queueSelp = VN_CAST(exprp, QueueSel);
        if (!(VN_IS(exprp, ArraySel) || VN_IS(exprp, DynArraySel)
              || (queueSelp && !queueSelp->fromBack()))) {
            return false;
        }
        const AstNodeExpr* const fromp = elemSelp->fromp();
        const AstNodeExpr* indexp = elemSelp->bitp();
        // Less the low bound of a fixed-size array's range
        if (const AstSub* const subp = VN_CAST(indexp, Sub)) {
            if (!VN_IS(subp->rhsp(), Const)) return false;
            indexp = subp->lhsp();
        }
        const AstVarRef* const arrRefp = VN_CAST(fromp, VarRef);
        const AstVarRef* const idxRefp = VN_CAST(indexp, VarRef);
        return arrRefp && idxRefp && arrRefp->varp() == m_arrVarp && idxRefp->varp() == m_idxVarp
               && exprp->width() == m_width;
    }
    // The keys of the element values v with 'v rel c', in the element's own order
    template <typename T>
    Ranges relation(char rel, T c, T min, T max) const {
        T lo = min;
        T hi = max;
        switch (rel) {
        case 'g':  // >=
            if (c > max) return {};
            lo = std::max(c, min);
            break;
        case 'G':  // >
            if (c >= max) return {};
            lo = c < min ? min : c + 1;
            break;
        case 'l':  // <=
            if (c < min) return {};
            hi = std::min(c, max);
            break;
        case 'L':  // <
            if (c <= min) return {};
            hi = c > max ? max : c - 1;
            break;
        case '!': {  // !=
            if (c < min || c > max) break;
            Ranges result;
            if (c > min) {
                result.emplace_back(key(static_cast<uint64_t>(min)),
                                    key(static_cast<uint64_t>(c - 1)));
            }
            if (c < max) {
                result.emplace_back(key(static_cast<uint64_t>(c + 1)),
                                    key(static_cast<uint64_t>(max)));
            }
            return result;
        }
        default:  // ==
            if (c < min || c > max) return {};
            lo = c;
            hi = c;
        }
        return {{key(static_cast<uint64_t>(lo)), key(static_cast<uint64_t>(hi))}};
    }
    // The value of a constant, or of a negated one, as a negative bound is left before V3Const
    static bool constValue(const AstNodeExpr* exprp, uint64_t& valuer) {
        const AstNegate* const negatep = VN_CAST(exprp, Negate);
        const AstConst* const constp = VN_CAST(negatep ? negatep->lhsp() : exprp, Const);
        if (!constp || constp->num().isFourState() || exprp->width() > 64
            || constp->width() != exprp->width()) {
            return false;
        }
        valuer = constp->num().toUQuad();
        if (negatep) valuer = (~valuer + 1) & VL_MASK_Q(exprp->width());
        return true;
    }
    bool compare(const AstNodeBiop* nodep, Ranges& rangesr) const {
        const bool lhsElement = isElement(nodep->lhsp());
        if (!lhsElement && !isElement(nodep->rhsp())) return false;
        const AstNodeExpr* const boundp = lhsElement ? nodep->rhsp() : nodep->lhsp();
        uint64_t value;
        if (!constValue(boundp, value)) return false;
        // The relation with the element on the left, and the order compared in
        char rel;
        bool isSigned = m_signed;
        if (VN_IS(nodep, Gte) || VN_IS(nodep, GteS)) {
            rel = lhsElement ? 'g' : 'l';
            isSigned = VN_IS(nodep, GteS);
        } else if (VN_IS(nodep, Gt) || VN_IS(nodep, GtS)) {
            rel = lhsElement ? 'G' : 'L';
            isSigned = VN_IS(nodep, GtS);
        } else if (VN_IS(nodep, Lte) || VN_IS(nodep, LteS)) {
            rel = lhsElement ? 'l' : 'g';
            isSigned = VN_IS(nodep, LteS);
        } else if (VN_IS(nodep, Lt) || VN_IS(nodep, LtS)) {
            rel = lhsElement ? 'L' : 'G';
            isSigned = VN_IS(nodep, LtS);
        } else if (VN_IS(nodep, Eq) || VN_IS(nodep, EqWild)) {
            rel = '=';
        } else if (VN_IS(nodep, Neq) || VN_IS(nodep, NeqWild)) {
            rel = '!';
        } else {
            return false;
        }
        if (isSigned != m_signed) return false;
        const int width = boundp->width();
        if (m_signed && width < 64 && (value >> (width - 1)) & 1) value |= ~VL_MASK_Q(width);
        if (m_signed) {
            const int64_t max = static_cast<int64_t>(VL_MASK_Q(m_width - 1));
            rangesr = relation<int64_t>(rel, static_cast<int64_t>(value), -max - 1, max);
        } else {
            rangesr = relation<uint64_t>(rel, value, 0, VL_MASK_Q(m_width));
        }
        return true;
    }

public:
    UniqueDomainBuilder(const AstVar* arrVarp, const AstVar* idxVarp, int width, bool isSigned)
        : m_arrVarp{arrVarp}
        , m_idxVarp{idxVarp}
        , m_width{width}
        , m_signed{isSigned} {}
    // The keys of the values exprp allows the element, false if not known here
    bool ranges(const AstNodeExpr* exprp, Ranges& rangesr) const {
        if (const AstLogOr* const orp = VN_CAST(exprp, LogOr)) {
            Ranges lhs;
            Ranges rhs;
            if (!ranges(orp->lhsp(), lhs) || !ranges(orp->rhsp(), rhs)) return false;
            rangesr = unite(lhs, rhs);
            return true;
        }
        if (const AstLogAnd* const andp = VN_CAST(exprp, LogAnd)) {
            Ranges lhs;
            Ranges rhs;
            if (!ranges(andp->lhsp(), lhs) || !ranges(andp->rhsp(), rhs)) return false;
            rangesr = intersect(lhs, rhs);
            return true;
        }
        if (const AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop)) {
            return compare(biopp, rangesr);
        }
        return false;
    }
};

// Whether the body of a 'foreach' over a dynamic array or queue runs for each of its elements:
// the header names the loop variable of the array, and no inner dimension it iterates can be
// empty
static bool foreachBodyRunsPerElement(const AstConstraintForeach* foreachp) {
    const AstNode* elemp = foreachp->headerp()->elementsp();
    if (!VN_IS(elemp, Var)) return false;
    const AstNodeDType* dtypep = foreachp->headerp()->fromp()->dtypep()->skipRefp();
    for (elemp = elemp->nextp(); elemp; elemp = elemp->nextp()) {
        const AstNodeDType* const subp = dtypep->subDTypep();
        if (!subp) return false;
        dtypep = subp->skipRefp();
        const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType);
        const bool fixed = VN_IS(dtypep, UnpackArrayDType) || VN_IS(dtypep, PackArrayDType)
                           || (basicp && !basicp->isString());
        if (!fixed) return false;
    }
    return true;
}

// Whether a reference reads the size variable of a size-solved array
static bool isSizeVarRef(const AstVarRef* refp) { return refp->varp()->isRandSizeVar(); }

// Moves each conjunct of the body of a 'foreach' over a dynamic array or queue whose size is
// solved, which reads a solved size and no loop variable, out of the body, as
// '<size> > 0 -> <conditions> -> <conjunct>' after the 'foreach', where the conditions are
// those of the 'if's and implications of the body the conjunct is under, which read no loop
// variable either. If the body runs for each element, the 'foreach' requires such a conjunct
// exactly when the array has an element. In the body, the solve of the size, which expands the
// 'foreach' over the elements the array has before it (see gateOnCurrentSize), would miss the
// conjunct when the array starts empty, and require it when the array ends empty (IEEE
// 1800-2023 18.5.8.1: size constraints are solved first). Any other conjunct of the body that
// reads a solved size, or is of one bit and reads a loop variable, and reads no element of the
// array, is made '<index> < <size> -> <conjunct>', so that the solve of the size requires it
// only for the elements the array keeps.
class ForeachSizeConjunctMover final {
    // TYPES
    struct Guard final {
        AstNodeExpr* condp;  // Condition
        bool negated;  // Under its 'else'
    };
    struct Move final {
        AstNodeExpr* termp;  // Conjunct
        std::vector<Guard> guards;  // Conditions it is under, outermost first
    };

    // STATE
    const AstVar* const m_arrVarp;  // Array of the 'foreach'
    AstVar* const m_idxVarp;  // Loop variable of the array
    const bool m_movable;  // Whether the body runs for each element (see move)
    std::unordered_set<const AstVar*> m_loopVarps;  // Loop variables of the 'foreach'
    std::vector<Guard> m_guards;  // Conditions of the current position
    bool m_localGuard = false;  // Under a condition that reads a loop variable
    std::vector<Move> m_moves;  // Conjuncts to move, in order
    std::vector<AstNodeExpr*> m_gates;  // Conjuncts to gate on the index

    // METHODS
    bool readsLoopVar(const AstNodeExpr* exprp) const {
        return exprp->exists(
            [&](const AstVarRef* refp) { return m_loopVarps.count(refp->varp()) > 0; });
    }
    // Whether an expression is solved or called once per constraint, so not copied
    static bool once(const AstNodeExpr* exprp) {
        return exprp->exists(
            [](const AstNode* nodep) { return VN_IS(nodep, Dist) || VN_IS(nodep, NodeFTaskRef); });
    }
    // Collect what is under a condition
    template <typename T_Collect>
    void collectUnder(AstNodeExpr* condp, bool negated, T_Collect collect) {
        if (readsLoopVar(condp) || once(condp)) {
            const bool wasLocal = m_localGuard;
            m_localGuard = true;
            collect();
            m_localGuard = wasLocal;
            return;
        }
        m_guards.push_back({condp, negated});
        collect();
        m_guards.pop_back();
    }
    void collectTerm(AstNodeExpr* termp) {
        AstLogIf* const ifp = VN_CAST(termp, LogIf);
        if (AstLogAnd* const andp = VN_CAST(termp, LogAnd)) {
            collectTerm(andp->lhsp());
            collectTerm(andp->rhsp());
        } else if (ifp) {
            collectUnder(ifp->lhsp(), false, [&]() { collectTerm(ifp->rhsp()); });
        } else if (!once(termp)
                   && ((readsLoopVar(termp) && termp->width() == 1)
                       || termp->exists([](const AstVarRef* refp) { return isSizeVarRef(refp); }))
                   && !termp->exists(
                       [&](const AstVarRef* refp) { return refp->varp() == m_arrVarp; })) {
            if (m_movable && !m_localGuard && !readsLoopVar(termp)) {
                m_moves.push_back({termp, m_guards});
            } else {
                m_gates.push_back(termp);
            }
        }
    }
    void collectItems(AstNode* itemsp) {
        for (AstNode* itemp = itemsp; itemp; itemp = itemp->nextp()) {
            const AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
            AstConstraintIf* const ifp = VN_CAST(itemp, ConstraintIf);
            if (exprp && !exprp->isSoft() && !exprp->isDisableSoft()) {
                collectTerm(exprp->exprp());
            } else if (ifp) {
                collectUnder(ifp->condp(), false, [&]() { collectItems(ifp->thensp()); });
                collectUnder(ifp->condp(), true, [&]() { collectItems(ifp->elsesp()); });
            }
        }
    }
    static AstNodeExpr* newImpliesp(FileLine* fl, AstNodeExpr* condp, AstNodeExpr* thenp) {
        AstLogIf* const ifp = new AstLogIf{fl, condp, thenp};
        ifp->dtypeSetBit();
        ifp->user1(true);
        return ifp;
    }
    // '<size> > 0 -> <conditions> -> <conjunct>'
    static AstNodeExpr* newMovedp(const Move& move, AstVarRef* sizeRefp) {
        FileLine* const fl = move.termp->fileline();
        AstNodeExpr* exprp = move.termp->cloneTree(false);
        for (size_t i = move.guards.size(); i > 0; --i) {
            const Guard& guard = move.guards[i - 1];
            AstNodeExpr* condp = guard.condp->cloneTree(false);
            if (guard.negated) {
                condp = new AstLogNot{fl, condp};
                condp->dtypeSetBit();
                condp->user1(guard.condp->user1());
            }
            exprp = newImpliesp(fl, condp, exprp);
        }
        AstGtS* const nonEmptyp = new AstGtS{fl, sizeRefp->cloneTree(false),
                                             new AstConst{fl, AstConst::WidthedValue{}, 32, 0}};
        nonEmptyp->dtypeSetBit();
        nonEmptyp->user1(true);
        return newImpliesp(fl, nonEmptyp, exprp);
    }
    // Remove a moved conjunct from the body
    static void remove(AstNodeExpr* termp) {
        if (AstLogAnd* const andp = VN_CAST(termp->backp(), LogAnd)) {
            AstNodeExpr* const keptp = andp->lhsp() == termp ? andp->rhsp() : andp->lhsp();
            andp->replaceWith(keptp->unlinkFrBack());
            VL_DO_DANGLING(andp->deleteTree(), andp);
            return;
        }
        termp->replaceWith(new AstConst{termp->fileline(), AstConst::BitTrue{}});
        VL_DO_DANGLING(termp->deleteTree(), termp);
    }
    // Make a conjunct '<index> < <size> -> <conjunct>'
    void gate(AstNodeExpr* termp, AstVarRef* sizeRefp) const {
        FileLine* const fl = termp->fileline();
        VNRelinker relinker;
        termp->unlinkFrBack(&relinker);
        AstLtS* const keptp = new AstLtS{fl, new AstVarRef{fl, m_idxVarp, VAccess::READ},
                                         sizeRefp->cloneTree(false)};
        keptp->dtypeSetBit();
        keptp->user1(true);
        relinker.relink(newImpliesp(fl, keptp, termp));
    }
    ForeachSizeConjunctMover(AstConstraintForeach* foreachp, const AstVar* arrVarp,
                             AstVar* idxVarp)
        : m_arrVarp{arrVarp}
        , m_idxVarp{idxVarp}
        , m_movable{foreachBodyRunsPerElement(foreachp)} {
        for (AstNode* elemp = foreachp->headerp()->elementsp(); elemp; elemp = elemp->nextp()) {
            if (const AstVar* const varp = VN_CAST(elemp, Var)) m_loopVarps.insert(varp);
        }
        collectItems(foreachp->bodyp());
    }
    void apply(AstConstraintForeach* foreachp, AstVarRef* sizeRefp) {
        AstNode* lastp = foreachp;
        for (size_t i = 0; i < m_moves.size(); ++i) {
            AstConstraintExpr* const newp
                = new AstConstraintExpr{foreachp->fileline(), newMovedp(m_moves[i], sizeRefp)};
            lastp->addNextHere(newp);
            lastp = newp;
        }
        for (size_t i = 0; i < m_gates.size(); ++i) gate(m_gates[i], sizeRefp);
        for (size_t i = 0; i < m_moves.size(); ++i) remove(m_moves[i].termp);
    }

    // Into foreachps the 'foreach'es of the constraint items from itemsp on, and into sizeRefps
    // a copy of a reference to each size variable they read, as rewriting a 'foreach' may delete
    // the reference copied from: in one walk of the items, each counted
    static void scan(AstNode* itemsp, std::vector<AstConstraintForeach*>& foreachps,
                     std::unordered_map<const AstVar*, AstVarRef*>& sizeRefps) {
        V3Stats::addStatSum("Randomize, Constraint size reference scans", 1);
        for (AstNode* nodep = itemsp; nodep; nodep = nodep->nextp()) {
            nodep->foreach([&](AstNode* const subp) {
                if (AstConstraintForeach* const foreachp = VN_CAST(subp, ConstraintForeach)) {
                    foreachps.push_back(foreachp);
                } else if (AstVarRef* const refp = VN_CAST(subp, VarRef)) {
                    if (isSizeVarRef(refp)) sizeRefps[refp->varp()] = refp;
                }
            });
        }
        for (auto& entry : sizeRefps) entry.second = entry.second->cloneTree(false);
    }

public:
    static void apply(AstNode* itemsp) {
        std::vector<AstConstraintForeach*> foreachps;
        std::unordered_map<const AstVar*, AstVarRef*> sizeRefps;
        scan(itemsp, foreachps, sizeRefps);
        // Innermost first, so that what an inner one moves out moves out of the outer one too
        for (size_t i = foreachps.size(); i > 0; --i) {
            AstConstraintForeach* const foreachp = foreachps[i - 1];
            const AstVarRef* const arrRefp = VN_CAST(foreachp->headerp()->fromp(), VarRef);
            const AstVar* const sizeVarp
                = arrRefp ? VN_CAST(arrRefp->varp()->user4p(), Var) : nullptr;
            AstVar* const idxVarp = VN_CAST(foreachp->headerp()->elementsp(), Var);
            if (!sizeVarp || !idxVarp || foreachp->isSoft()) continue;
            const auto it = sizeRefps.find(sizeVarp);
            if (it == sizeRefps.end()) continue;
            ForeachSizeConjunctMover{foreachp, arrRefp->varp(), idxVarp}.apply(foreachp,
                                                                               it->second);
        }
        for (auto& entry : sizeRefps) { VL_DO_DANGLING(entry.second->deleteTree(), entry.second); }
    }
};

class ConstraintExprVisitor final : public VNVisitor {
public:
    struct MemberSizeBindings final {
        const std::map<const AstVar*, AstVar*>& vars;  // Existing member SIZE proxies
        const std::set<std::string>& paths;  // Specific instances resized by this solve
        // Gated paths, each with a member select of it, owned by the map's owner
        std::map<std::string, AstMemberRef*>* gatedp = nullptr;
        // Variables holding the sizes of the elements of arrays of arrays, see
        // SolverSmtLowering::lowerElemSize
        const std::unordered_map<const AstVar*, AstVar*>* elemSizesp = nullptr;
    };

private:
    // NODE STATE
    // AstVar::user3() -> bool. Handled in constraints
    // AstNodeExpr::user1()    -> bool. Depending on a randomized variable
    // AstMemberRef::user2p()  -> AstNodeModule*. Pointer to containing module
    // AstLogIf::user2()       -> bool. A constraint implication, not one in an expression
    // VNuser3InUse m_inuser3; (Allocated for use in RandomizeVisitor)

    AstClass* const m_classp;  // Class being processed
    // The rand class handles a state read is compared with, see randHoldersp()
    struct RandHolders final {
        std::vector<RandomizeUtil::HolderPath> pathps;  // The holders
        size_t candidates = 0;  // The rand class handles of the class there are
    };
    // Of each class read through, the RandHolders of m_classp, and those of a read compared
    // only with its own rand class handles
    std::unordered_map<const AstClass*, RandHolders> m_randHolderps;
    std::unordered_map<const AstClass*, RandHolders> m_callerHolderps;
    AstClassRefDType* m_thisDTypep = nullptr;  // Type of 'this' compared with holders
    // Whether reads are compared only with the objects of the class's own rand class handles,
    // as in a constraint cloned from an object not coupled for its reads, see randHoldersp()
    const bool m_ownHolders;
    // Whether reads through non-rand class handles are read as candidates (see
    // isCandidateRead), as in a constraint of a class whose objects may be merged into another's
    // randomizer (see RandDispatch)
    const bool m_candidates;
    AstBegin* const m_inlineInitBlockp;  // Block to add write_var calls to
                                         // (may be null, then new() is used)
    AstNodeFTask* const m_memberrefInitTaskp;  // Setup of the constraint, for memberref
                                               // write_var
    AstVar* const m_genp;  // VlRandomizer variable of the class
    AstVar* m_randModeVarp;  // Relevant randmode state variable
    bool m_wantSingle = false;  // Whether to merge constraint expressions with LOGAND
    bool m_ignoreConstraint = false;  // Current constraint is ignored, as unsupported
    bool m_inSoftItem = false;  // Keep soft payload/name grouping when deferring array layouts
    AstNodeExpr* m_layoutRootp = nullptr;  // Positive hard conjunct currently allowed to split
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    StaticReachFuncs& m_staticReaches;  // Methods telling whether the object reaches statics
    const ElementBounds& m_elementBounds;  // Bounds of the elements of arrays
    // Variables constraints read (V3Randomize::constraintReadVars), or nullptr
    const std::unordered_set<const AstVar*>* m_constraintReadps = nullptr;
    const std::map<const AstVar*, AstVar*>& m_memberSizeVars;  // Existing member SIZE proxies
    const std::set<std::string>& m_sizedMemberPaths;  // Paths resized by this solve
    std::map<std::string, AstMemberRef*>* const m_gatedMemberPathsp;  // Gated, see bindings
    // Variables holding the sizes of the elements of arrays of arrays, if any
    const std::unordered_map<const AstVar*, AstVar*>* const m_elemSizesVarsp;
    bool m_structSel = false;  // Marks when inside structSel
                               // (used to format "%s.%s" for struct arrays and nested structs)
    bool m_deferRandModeHoist = false;  // Wait for the complete struct member path
    std::set<std::string>& m_writtenVars;  // Track which variable paths have write_var generated
                                           // (shared across all constraints)
    std::set<std::string> m_inlineWrittenVars;  // Per-instance tracking for inline constraints
    std::set<std::string> m_setupWrittenVars;  // Select paths registered by this setup
    VInsertionSet<AstVar*>* m_sizeConstrainedArraysp = nullptr;  // Arrays with size constraints
    // Disjunction "(or ...)" that a random index selects one of the objects of a rand handle
    // array read by the comparison being formatted, which conjoins it (see
    // lowerRandIndexedObjectMember)
    AstNodeExpr* m_objIndexValidp = nullptr;
    bool m_inComparison = false;  // Formatting the operands of a comparison
    uint32_t m_objIndexValidations = 0;  // Comparisons that took the validity of an object select
    uint32_t m_randIndexLowerings = 0;  // Struct or object selects at a random index lowered
    bool m_objIndexValidated = false;  // The operand just formatted is a comparison that took
                                       // the validity of a random object select
    // Why a random object select here cannot be required valid, or nullptr
    const char* m_objIndexRejectp = nullptr;
    AstNodeExpr* m_conditionp = nullptr;  // Condition under which current expression is defined
                                          // (nullptr == always defined)
    const AstArraySel* m_inRangeSelp = nullptr;  // Select already guarded by its range check
    const AstNodeExpr* m_heldSelp = nullptr;  // Select already split by its rand_mode()
    AstNodeFTask* m_prepareConstrainedArraysp = nullptr;  // Grow arrays for indexed struct access
    uint32_t* m_uniqueConstraintIdp = nullptr;  // Current ID of unique call
    VDouble0 m_statUniqueTerms;  // Statistic tracking
    VDouble0 m_statHolderLimitReads;  // State reads of more holders than compared
    VDouble0 m_statCandidateReads;  // Reads as candidates, see editCandidateRead()
    V3UniqueNames& m_uniqueNames;  // Unique names of temporaries, and of blocks holding them
    // Array 'inside's of the current constraint it is monotone in (see markPositiveInsides)
    std::unordered_set<const AstCMethodHard*> m_positiveInsides;
    const AstNodeExpr* m_freshIndexp = nullptr;  // Fresh element index, see newFreshInsidep
    VDouble0 m_statFreshInsides;  // Statistic tracking
    VDouble0 m_statElemGuardNames;  // Guards named once for all elements, see newTableTermp
    AstBegin* m_foreachBodyp = nullptr;  // Holder of the body of the innermost constraint-foreach
    std::set<const AstVar*> m_foreachIdxVars;  // Index vars of all enclosing constraint-foreaches
    struct ForeachDim final {
        const AstNodeExpr* arrayp;  // Array the foreach iterates
        int dim;  // Dimension of it the index iterates
    };
    // Dimensions the index vars of all enclosing constraint-foreaches iterate
    std::unordered_map<const AstVar*, ForeachDim> m_foreachDims;
    // Solver variables named by constraints folded into a single expression (m_wantSingle)
    // by a top-level if; empty except between that fold and m_foldTakerp taking them over
    std::set<std::string> m_constraintVars;
    // Constraint replacing the top-level if whose folded names m_constraintVars holds
    const AstConstraintExpr* m_foldTakerp = nullptr;
    struct GuardItem final {
        AstVar* errorVarp = nullptr;  // Out-of-band ERROR of this active constraint item
    };
    GuardItem* m_guardItemp = nullptr;  // Shared by nested formatting within one item
    // Lowering an implication in an expression, whose antecedent is no guard condition
    bool m_valueImplication = false;
    // The carrier of the guard of the 'disable soft' newGuardedDisableSoftp set up last, for its
    // caller to place after it, and by the item of each, its calls to make pass its text
    AstConstraintIf* m_disableCarrierp = nullptr;
    std::unordered_map<const AstConstraintExpr*, AstNodeStmt*> m_disableCarriers;
    // Residual guard predicates validate reduction receivers after their iterators are bound.
    bool m_inGuardPredicate = false;
    bool m_inSum = false;  // Within a sum whether to narrow was decided for, see editNarrowSum
    // Blocks formatGuardPredicateLevel made in the current formatGuardPredicate, whose
    // declarations are moved to the outermost one
    std::unordered_set<const AstBegin*> m_guardPredicateBlocks;
    bool m_inGuardCondition = false;  // Lowering the condition of a constraint guard
    // Lowering the elements an index the solver picks may select, whose nulls read as zero
    bool m_inRandIndexElems = false;
    AstVar* m_foldErrorVarp = nullptr;  // Error status taken over with m_foldTakerp
    // Where the variable references being lowered record their solver names. Set by
    // visit(AstConstraintExpr*), the only visit reaching a variable reference: the other
    // constraint items either move their expressions into one or never iterate them.
    std::set<std::string>* m_constraintVarsp = nullptr;
    std::set<std::string> m_foldSizeGuardVars;  // Auxiliary names carried by a folded constraint
    std::set<std::string>* m_sizeGuardVarsp = nullptr;  // Not part of soft payload identity
    // Condition that the arrays reduced in the current constraint keep their current sizes
    AstNodeExpr* m_sizeGatep = nullptr;
    bool m_allowFieldStaging = true;  // Typed field preparation excludes controls and carriers
    AstBegin* m_valuePreparationp = nullptr;  // Owns preparation before an expression's use
    StagedFieldGroup* m_stagedFieldsp = nullptr;
    bool m_stagingField = false;  // Canonical name is being lowered for a staged member
    bool m_inFuncArg = false;  // Registering the random variables of a function argument
    std::set<std::string> m_funcArgNames;  // Random function arguments in the current item
    std::set<std::string> m_itemVarNames;  // Other random variables in the current item
    std::vector<ConstraintFuncCall> m_funcCalls;  // Items calling functions with random arguments
    // Solver names of the fields of objects in arrays that a constraint payload names,
    // formatted as createWriteVarForClassFields registers them. Collected like
    // m_constraintVars, which has only the names of the arrays.
    struct ElemNames final {
        std::vector<AstNodeExpr*> namesp;  // Field name expressions, owned until used
        void clear() {
            for (AstNodeExpr* namep : namesp) VL_DO_DANGLING(namep->deleteTree(), namep);
            namesp.clear();
        }
    };
    ElemNames m_foldElemNames;  // Of a fold, until its taker takes them over
    ElemNames* m_elemNamesp = nullptr;  // Where the current constraint records them

    class NestedAccessPath final {
        AstMemberRef* m_topNestedArrayMemberRefp
            = nullptr;  // Top node of nested array/member access
        AstSFormatF* m_nestedNameFormatTopp = nullptr;  // Top node of variable's name format
        AstSFormatF* m_nestedNameFormatp = nullptr;  // Last node of variable's name format

        std::string m_smtName;  // string name for shouldWriteVar checking

    public:
        void addVarNamePart(AstSFormatF* const nodep, std::string&& name) {
            if (!m_nestedNameFormatp) {
                m_nestedNameFormatTopp = nodep;
                m_nestedNameFormatp = m_nestedNameFormatTopp;
            } else {
                m_nestedNameFormatp->prependExprsp(nodep);
            }
            m_nestedNameFormatp = nodep;

            m_smtName.insert(0, "." + name);
        }

        AstMemberRef* accessTree() { return m_topNestedArrayMemberRefp; }
        const std::string& smtName() { return m_smtName; }

        AstStmtExpr* makeWriteVarStmt(AstVar* varp, AstVar* genp) {
            AstCMethodHard* const methodp = new AstCMethodHard{
                varp->fileline(),
                new AstVarRef{varp->fileline(), VN_AS(genp->user2p(), NodeModule), genp,
                              VAccess::READWRITE},
                VCMethod::RANDOMIZER_WRITE_VAR};
            methodp->dtypeSetVoid();

            methodp->addPinsp(m_topNestedArrayMemberRefp);  // Variable

            // Of an array, the width of an element and its dimensions, as createSolverVarHandle
            AstNodeDType* const dtypep = m_topNestedArrayMemberRefp->varp()->dtypep();
            const size_t width = RandomizeUtil::arrayElementDTypep(dtypep)->width();
            methodp->addPinsp(new AstConst{dtypep->fileline(), AstConst::Unsized64{}, width});

            methodp->addPinsp(m_nestedNameFormatTopp);  // Solver name
            m_nestedNameFormatp = nullptr;

            const uint32_t dimension
                = dtypep->skipRefp()->isNonPackedArray() ? dtypep->dimensions(false).second : 0;
            methodp->addPinsp(new AstConst{dtypep->fileline(), AstConst::Unsized64{}, dimension});

            m_topNestedArrayMemberRefp = nullptr;
            return methodp->makeStmt();
        }

        AstNodeExpr* cloneName() { return m_nestedNameFormatTopp->cloneTree(false); }

        void error() {
            VL_DO_CLEAR(m_topNestedArrayMemberRefp->deleteTree(),
                        m_topNestedArrayMemberRefp = nullptr);
        }

        explicit NestedAccessPath(AstMemberRef* topMemberRefp)
            : m_topNestedArrayMemberRefp{topMemberRefp} {}
        ~NestedAccessPath() {
            // Not registered, as for a state expression or an already written variable
            if (m_topNestedArrayMemberRefp) {
                VL_DO_DANGLING(m_topNestedArrayMemberRefp->deleteTree(),
                               m_topNestedArrayMemberRefp);
            }
            if (m_nestedNameFormatp) {
                VL_DO_CLEAR(m_nestedNameFormatTopp->deleteTree(),
                            m_nestedNameFormatTopp = nullptr);
                m_nestedNameFormatp = nullptr;
            }
        }
    };
    NestedAccessPath* m_nestedAccessp = nullptr;  // Indicates state of nested access
    // Whether dtypep is, or is an unpacked array of, a dynamic array, queue or associative
    // array
    static bool holdsDynamicArray(const AstNodeDType* dtypep) {
        for (dtypep = dtypep->skipRefp(); dtypep->isNonPackedArray();
             dtypep = dtypep->subDTypep()->skipRefp()) {
            if (!VN_IS(dtypep, UnpackArrayDType)) return true;
        }
        return false;
    }

    // Reference to the static rand_mode array of a static variable's own class, if any
    AstVarRef* newStaticRandModeRefp(const AstVar* varp) const {
        AstClass* const classp = VN_CAST(varp->user2p(), Class);
        AstVar* const modeVarp = varp->lifetime().isStatic() && classp
                                     ? findStaticRandModeVar(m_memberMap, classp)
                                     : nullptr;
        if (!modeVarp) return nullptr;
        return new AstVarRef{varp->fileline(), VN_AS(modeVarp->user2p(), NodeModule), modeVarp,
                             VAccess::READ};
    }

    // True when the aggregate is reached through rand-qualified struct members only
    bool isRandQualifiedPath(const AstNodeExpr* nodep) {
        while (nodep) {
            if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
                if (VN_IS(selp->memberp()->parentp(), StructDType)
                    && !selp->memberp()->rand().isRandomizable()) {
                    return false;
                }
                nodep = selp->fromp();
            } else if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
                nodep = selp->fromp();
            } else if (const AstDynArraySel* const selp = VN_CAST(nodep, DynArraySel)) {
                nodep = selp->fromp();
            } else if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) {
                nodep = selp->fromp();
            } else if (const AstCMethodHard* const methodp = VN_CAST(nodep, CMethodHard)) {
                nodep = methodp->fromp();
            } else {
                break;
            }
        }
        return true;
    }

    // Whether memberp is a class handle, or an array of them, which the object holding its
    // struct does not solve: its object is randomized by its own randomize() (V3Randomize)
    static bool isClassHandleMember(const AstMemberDType* memberp) {
        return VN_IS(RandomizeUtil::arrayElementDTypep(memberp->subDTypep()), ClassRefDType);
    }
    // IEEE 1800-2023 18.4: all rand members of a rand unpacked struct are solved
    // concurrently, so unreferenced rand members must still reach the solver.
    static void markStructConstrainedRandRecurse(AstNodeDType* const dtypep) {
        AstStructDType* const structp
            = VN_CAST(RandomizeUtil::arrayElementDTypep(dtypep), StructDType);
        if (!structp || structp->packed()) return;
        structp->markConstrainedRand(true);
        for (AstMemberDType* const memberp : structp->memberspList()) {
            // Non-rand members keep their value. TODO: randc members are solved as
            // plain rand (uniform); per-member cyclic state is not generated for structs.
            if (!memberp->rand().isRandomizable() || isClassHandleMember(memberp)) continue;
            memberp->markConstrainedRand(true);
            markStructConstrainedRandRecurse(memberp->subDTypep());
        }
    }

    // C++ initializer list of the recorded symbols
    static std::string constraintVarsList(const std::set<std::string>& vars) {
        std::string list = "{";
        for (const std::string& name : vars) {
            if (list.size() > 1) list += ", ";
            list += "\"" + name + "\"";
        }
        return list + "}";
    }
    // C++ initializer list of the names a soft constraint is disabled by: the solver variables
    // of its payload, and each field of an object in an array named as registered
    static AstCExpr* newSoftVarsListp(FileLine* fl, const std::set<std::string>& vars,
                                      ElemNames& elemNames) {
        // Each field name is followed by a comma, which a braced list allows before its end
        AstCExpr* const listp = new AstCExpr{fl, AstCExpr::Pure{}, "{"};
        for (AstNodeExpr* const namep : elemNames.namesp) {
            listp->add(namep);
            listp->add(", ");
        }
        elemNames.namesp.clear();
        listp->add(constraintVarsList(vars).substr(1));
        return listp;
    }
    // Append to fmt and argsp the solver name of the variable, object field or object exprp
    // selects by state indices, with each object of an array by its index or key as
    // createWriteVarForClassFields and the nested access path register it; false if a part of
    // exprp is not one of these. The element select starSelp is named '*', by any index.
    bool addSolverPathFormat(const AstNodeExpr* exprp, std::string& fmt, AstNodeExpr*& argsp,
                             const AstNodeExpr* starSelp = nullptr) const {
        if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            fmt += refp->name();
            return true;
        }
        const AstNodeExpr* fromp;
        std::string partFmt;  // Appended after the name of fromp
        AstNodeExpr* indexp = nullptr;  // Index or key the part formats
        const AstNodeSel* dynSelp = nullptr;  // Element of a dynamic array or queue
        if (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
            // A member of the object being randomized, named like the payload names it
            if (isCapturedThisSel(selp)) {
                fmt += selp->name();
                return true;
            }
            fromp = selp->fromp();
            partFmt = "." + selp->name();
        } else if (const AstArraySel* const arraySelp = VN_CAST(exprp, ArraySel)) {
            fromp = arraySelp->fromp();
            partFmt = ".%0x";
            indexp = arraySelp->bitp();
        } else if (const AstAssocSel* const assocSelp = VN_CAST(exprp, AssocSel)) {
            fromp = assocSelp->fromp();
            indexp = assocSelp->bitp();
            partFmt = "." + keyHexFormat(indexp->dtypep()->skipRefp());
        } else if (VN_IS(exprp, DynArraySel) || VN_IS(exprp, QueueSel)) {
            const AstNodeSel* const selp = VN_AS(exprp, NodeSel);
            fromp = selp->fromp();
            partFmt = "." + keyHexFormat(selp->findUInt32DType());
            indexp = selp->bitp();
            dynSelp = selp;
        } else {
            UASSERT_OBJ(!VN_IS(exprp, CMethodHard), exprp,
                        "Selects of a 'disable soft' variable are elements and members");
            return false;
        }
        if (!addSolverPathFormat(fromp, fmt, argsp, starSelp)) return false;
        if (exprp == starSelp) {
            fmt += ".*";
            return true;
        }
        fmt += partFmt;
        if (!indexp) return true;
        FileLine* const fl = indexp->fileline();
        AstNodeExpr* idxp = newKeyp(indexp->cloneTreePure(false));
        if (dynSelp) {
            // Registered by a 32-bit index
            if (idxp->width() < 32) {
                idxp = new AstExtend{fl, idxp, 32};
            } else if (idxp->width() > 32) {
                idxp = new AstSel{fl, idxp, 0, 32};
            }
            if (VN_IS(dynSelp, QueueSel) && VN_AS(dynSelp, QueueSel)->fromBack()) {
                // As atBack(): of the elements the queue has when its objects are registered
                AstCMethodHard* const sizep = new AstCMethodHard{
                    fl, dynSelp->fromp()->cloneTreePure(false), VCMethod::DYN_SIZE};
                sizep->dtypeSetUInt32();
                idxp = new AstSub{fl, new AstSub{fl, sizep, new AstConst{fl, 1}}, idxp};
            }
        }
        argsp = AstNode::addNextNull(argsp, idxp);
        return true;
    }
    // The call result the select chain of selp selects from, which a constraint_primary does
    // not allow (IEEE 1800-2023 A.1.10), else nullptr; sets randIndex if an element of the chain
    // before it is chosen by a random index or key
    static const AstNodeExpr* findSelCallp(const AstMemberRef* selp, bool& randIndex) {
        for (const AstNodeExpr* exprp = selp->fromp();;) {
            if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
                exprp = memberRefp->fromp();
            } else if (const AstStructSel* const structSelp = VN_CAST(exprp, StructSel)) {
                exprp = structSelp->fromp();
            } else if (const AstNodeSel* const nodeSelp = VN_CAST(exprp, NodeSel)) {
                randIndex |= isRandIndexOf(nodeSelp->bitp(), nodeSelp->fromp());
                exprp = nodeSelp->fromp();
            } else if (const AstCMethodHard* const callp = VN_CAST(exprp, CMethodHard)) {
                return callp;
            } else {
                return VN_IS(exprp, NodeFTaskRef) ? exprp : nullptr;
            }
        }
    }
    // Whether selp is a solver variable field of an object in an array, selected by state
    // indices only, so its solver name is a value fixed before solving
    static bool isStateElemField(const AstMemberRef* selp) {
        bool randIndex = false;
        findSelCallp(selp, randIndex);
        return !VN_IS(selp->dtypep()->skipRefp(), ClassRefDType) && !randIndex;
    }
    // Record the solver name namep formats of an object field, as the payload names it
    void addElemName(const AstNode* nodep, AstNodeExpr* namep) {
        UASSERT_OBJ(m_elemNamesp, nodep, "Object field outside a constraint expression");
        m_elemNamesp->namesp.push_back(namep->cloneTreePure(false));
    }

    static AstNodeExpr* getFromp(const AstNodeExpr* const nodep) {
        if (const AstDynArraySel* const selp = VN_CAST(nodep, DynArraySel)) return selp->fromp();
        if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) return selp->fromp();
        return getSelFromp(nodep);
    }
    // Element of a dynamic array or queue, counted from the front
    static bool isFrontElementSel(const AstNode* nodep) {
        if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) return !selp->fromBack();
        return VN_IS(nodep, DynArraySel);
    }
    static bool isSelOrMethod(const AstNode* nodep) {
        return VN_IS(nodep, StructSel) || VN_IS(nodep, DynArraySel) || VN_IS(nodep, QueueSel)
               || VN_IS(nodep, CMethodHard);
    }

    static std::string extractSolveBeforeBaseName(const AstNodeExpr* exprp) {
        while (const AstNodeExpr* const fromp = getFromp(exprp)) exprp = fromp;
        if (const AstVarRef* const vrefp = VN_CAST(exprp, VarRef)) return vrefp->name();
        return "";
    }

    // An object of a one-dimensional array of objects of a variable or member, selected by an
    // index from the front, whose members the solver has as variables of their own
    static bool isObjectElementSel(const AstNode* nodep) {
        if (!VN_IS(nodep, ArraySel) && !isFrontElementSel(nodep)) return false;
        const AstNodeExpr* const fromp = VN_AS(nodep, NodeSel)->fromp();
        return VN_IS(VN_AS(nodep, NodeExpr)->dtypep()->skipRefp(), ClassRefDType)
               && (VN_IS(fromp, VarRef) || VN_IS(fromp, MemberRef));
    }

    // Solver name of the element at index 'idxp' of the array named 'namep'. The index is
    // formatted as 32 bits, so as 8 hex digits, or as hexFormat. An object of an array of
    // fixed size is registered with an index of hex digits without padding, of other arrays
    // with 8 (createWriteVarForClassFields).
    static AstNodeExpr* newElementNamep(FileLine* fl, AstNodeExpr* namep, AstNodeExpr* idxp,
                                        const char* const hexFormat = "%x") {
        AstNodeExpr* const idx32p
            = adjustWidth(fl, idxp->cloneTreePure(false), 32, VSigning::UNSIGNED);
        AstSFormatF* const hexp = new AstSFormatF{fl, hexFormat, false, idx32p};
        AstNodeExpr* const prefixp
            = new AstConcatN{fl, namep, new AstConst{fl, AstConst::String{}, "."}};
        return new AstConcatN{fl, prefixp, hexp};
    }

    // Solver name of the variable referenced by the selects and array elements in 'nodep'
    AstNodeExpr* buildNamePrefix(FileLine* fl, const AstNodeExpr* const nodep) const {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            return new AstConst{fl, AstConst::String{}, solverVarName(refp)};
        }

        // An object of an array of fixed size of objects
        if (VN_IS(nodep, ArraySel) && isObjectElementSel(nodep)) {
            const AstArraySel* const selp = VN_AS(nodep, ArraySel);
            return newElementNamep(fl, buildNamePrefix(fl, selp->fromp()), selp->bitp(), "%0x");
        }

        // Empty if not rooted in a variable, as under an unsupported MemberRef reported below
        const AstNodeExpr* const fromp = getFromp(nodep);
        AstNodeExpr* const namep
            = fromp ? buildNamePrefix(fl, fromp) : new AstConst{fl, AstConst::String{}, ""};

        // A member of a member object chain (e.g. 'r.c.x' in a global constraint), also of an
        // object of an array of them (e.g. 'r.a[i].x'), is registered with its dotted path, as
        // a struct member is
        if (VN_IS(nodep, StructSel)
            || (VN_IS(nodep, MemberRef)
                && (VN_IS(fromp, VarRef) || VN_IS(fromp, MemberRef)
                    || isObjectElementSel(fromp)))) {
            return new AstConcatN{fl, namep,
                                  new AstConst{fl, AstConst::String{}, "." + nodep->name()}};
        } else if (VN_IS(nodep, MemberRef)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Nested array element access in global constraint");
        } else if (const AstDynArraySel* const selp = VN_CAST(nodep, DynArraySel)) {
            return newElementNamep(fl, namep, selp->bitp());
        } else if (const AstQueueSel* const selp = VN_CAST(nodep, QueueSel)) {
            UASSERT_OBJ(!selp->fromBack(), selp, "Unexpected queue select from back");
            return newElementNamep(fl, namep, selp->bitp());
        } else if (VN_IS(nodep, CMethodHard)) {
            nodep->v3fatalSrc("Unexpected CMethodHard: " << nodep->prettyTypeNameQ());
        }
        return namep;
    }

    // Solver name of a solve-before variable reference, as a string expression.
    // Handles simple vars, struct selects, and array element selects (for foreach).
    AstNodeExpr* buildPathExpr(FileLine* const fl, const AstNodeExpr* nodep,
                               const std::string selName) const {
        AstNodeExpr* const namep = buildNamePrefix(fl, nodep);
        if (selName.empty()) return namep;
        return new AstConcatN{fl, namep, new AstConst{fl, AstConst::String{}, "." + selName}};
    }
    // Array and index of element select selp, a NodeSel, else nullptr
    static AstNodeExpr* elemSelFromp(const AstNode* selp, AstNodeExpr*& indexpr) {
        const AstNodeSel* const nodeSelp = VN_CAST(selp, NodeSel);
        if (!nodeSelp) return nullptr;
        indexpr = nodeSelp->bitp();
        return nodeSelp->fromp();
    }
    // Solver name of element select selp (see elemSelFromp), nullptr if unsupported
    AstNodeExpr* buildArraySelNameExpr(FileLine* fl, const AstNodeExpr* selp) {
        AstNodeExpr* indexp = nullptr;
        AstNodeExpr* const fromp = elemSelFromp(selp, indexp);
        AstNodeExpr* fromIndexp = nullptr;
        AstNodeExpr* prefixp = nullptr;  // Name of the array
        if (elemSelFromp(fromp, fromIndexp)) {
            prefixp = buildArraySelNameExpr(fl, fromp);  // Of a multi-dimensional array
        } else if (const AstVarRef* const vp = VN_CAST(fromp, VarRef)) {
            prefixp = new AstConst{fl, AstConst::String{}, solverVarName(vp)};
        } else if (const AstMemberRef* const mp = VN_CAST(fromp, MemberRef)) {
            prefixp = new AstConst{fl, AstConst::String{}, buildMemberPath(mp)};
        }
        if (!prefixp) return nullptr;
        return newElementNamep(fl, prefixp, indexp);
    }

    // Helper: get fromp from MemberRef or StructSel
    static AstNodeExpr* getSelFromp(const AstNodeExpr* exprp) {
        if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef))
            return memberRefp->fromp();
        if (const AstStructSel* const sp = VN_CAST(exprp, StructSel)) return sp->fromp();
        return nullptr;
    }

    // Solver name of a solve-before variable reference, as a string expression.
    // Returns nullptr for unsupported expression types.
    AstNodeExpr* buildSolveBeforeNameExpr(FileLine* fl, AstNodeExpr* exprp) {
        if (const AstVarRef* const varrefp = VN_CAST(exprp, VarRef)) {
            return new AstConst{fl, AstConst::String{},
                                SmtUtil::smtSymbol(solverVarName(varrefp))};
        }
        // Handle MemberRef or StructSel (V3Width converts MemberRef -> StructSel for structs)
        if (AstNodeExpr* const selFromp = getSelFromp(exprp)) {
            const std::string selName = exprp->name();
            // A member of an object of an array of them has a variable of its own (e.g.
            // objs[i].w); another member of an element (e.g. structs[i].w) is in the element
            if (isObjectElementSel(selFromp)) return buildPathExpr(fl, selFromp, selName);
            if (const AstArraySel* const arrSelp = VN_CAST(selFromp, ArraySel)) {
                return buildArraySelNameExpr(fl, arrSelp);
            }
            // Static member path (obj.field)
            if (const AstVarRef* const vp = VN_CAST(selFromp, VarRef)) {
                return new AstConst{fl, AstConst::String{}, solverVarName(vp) + "." + selName};
            }
            if (VN_IS(selFromp, MemberRef) || VN_IS(selFromp, StructSel)
                || VN_IS(selFromp, DynArraySel) || VN_IS(selFromp, QueueSel)) {
                return buildPathExpr(fl, selFromp, selName);
            }
            return nullptr;
        }
        if (const AstCMethodHard* const methodp = VN_CAST(exprp, CMethodHard)) {
            if (methodp->method() == VCMethod::DYN_SIZE) {
                const AstVar* varp = nullptr;
                if (const AstVarRef* const varrefp = VN_CAST(methodp->fromp(), VarRef)) {
                    varp = varrefp->varp();
                } else if (const AstMemberRef* const memberp
                           = VN_CAST(methodp->fromp(), MemberRef)) {
                    // A member of an object selected from an array has no solver path.
                    const AstNodeExpr* rootp = memberp;
                    while (const AstMemberRef* const refp = VN_CAST(rootp, MemberRef)) {
                        rootp = refp->fromp();
                    }
                    if (!VN_IS(rootp, VarRef)) return nullptr;
                    const std::string path = buildMemberPath(memberp);
                    return new AstConst{fl, AstConst::String{},
                                        path.substr(0, path.size() - memberp->name().size())
                                            + SmtUtil::sizeVarName(memberp->varp())};
                }
                if (varp) {
                    // The size may be introduced later by an inline constraint; the solver
                    // ignores the edge when no size variable is registered.
                    return new AstConst{fl, AstConst::String{}, SmtUtil::sizeVarName(varp)};
                }
                // The size of an array selected from another or from a struct.
                return nullptr;
            }
        }
        // An element at an index from the back of a queue has no solver path
        if (VN_IS(exprp, DynArraySel)
            || (VN_IS(exprp, QueueSel) && !VN_AS(exprp, QueueSel)->fromBack())) {
            return buildPathExpr(fl, exprp, "");
        }
        const AstNodeSel* selp = VN_CAST(exprp, ArraySel);
        if (!selp) selp = VN_CAST(exprp, AssocSel);
        if (selp) return buildArraySelNameExpr(fl, selp);  // arr[i] -> dynamic name
        return nullptr;
    }
    // Add the solver name, lsb and width (0 for all bits) of solve-before operand 'exprp'.
    // Return false, adding nothing, if the operand has no solver name.
    bool addSolveBeforePins(AstCMethodHard* const callp, AstNodeExpr* exprp) {
        // A packed struct member or another part of a variable or array element is a select,
        // possibly of a select
        FileLine* const fl = exprp->fileline();
        AstNodeExpr* basep = exprp;
        while (const AstSel* const selp = VN_CAST(basep, Sel)) basep = selp->fromp();
        AstNodeExpr* const namep = buildSolveBeforeNameExpr(fl, basep);
        if (!namep) return false;
        AstNodeExpr* lsbp = nullptr;
        AstNodeExpr* validp = nullptr;  // Whether each select of a select is in its range
        uint32_t width = 0;
        while (const AstSel* const selp = VN_CAST(exprp, Sel)) {
            AstNodeExpr* partLsbp = selp->lsbp()->cloneTreePure(false);
            if (partLsbp->width() < 32) partLsbp = new AstExtend{fl, partLsbp, 32};
            // The runtime checks the select of the variable or element, not one of a select,
            // which out of range would select bits next to that select
            if (const AstSel* const fromSelp = VN_CAST(selp->fromp(), Sel)) {
                AstNodeExpr* const inRangep
                    = new AstLte{fl, partLsbp->cloneTreePure(false),
                                 new AstConst{fl, static_cast<uint32_t>(fromSelp->widthConst()
                                                                        - selp->widthConst())}};
                validp = validp ? new AstLogAnd{fl, validp, inRangep} : inRangep;
            }
            lsbp = lsbp ? new AstAdd{fl, lsbp, partLsbp} : partLsbp;
            if (!width) width = selp->widthConst();
            exprp = selp->fromp();
        }
        // An lsb past the end of any variable, which the runtime does not order
        if (validp) lsbp = new AstCond{fl, validp, lsbp, new AstConst{fl, ~0U}};
        callp->addPinsp(namep);
        callp->addPinsp(lsbp ? lsbp : new AstConst{fl, 0});
        callp->addPinsp(new AstConst{fl, width});
        return true;
    }

    // Whether 'nodep' reads a member through a class handle below a ?:, &&, || or ->, which
    // other operands may keep from being read (see collectMemberReads)
    static bool readsMemberShortCircuited(const AstNode* const nodep, const bool below = false) {
        const bool belowHere = below || VN_IS(nodep, Cond) || VN_IS(nodep, LogAnd)
                               || VN_IS(nodep, LogOr) || VN_IS(nodep, LogIf);
        if (belowHere && VN_IS(nodep, MemberRef)) return true;
        for (const AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* itemp = childp; itemp; itemp = itemp->nextp()) {
                if (readsMemberShortCircuited(itemp, belowHere)) return true;
            }
        }
        return false;
    }
    bool editFormat(AstNodeExpr* nodep) {
        if (nodep->user1()) return editStateArraySel(nodep);
        // Replace computable expression with SMT constant
        VNRelinker handle;
        nodep->unlinkFrBack(&handle);
        // A null read is an ERROR of the item only where it is evaluated (IEEE 1800-2023
        // 11.4.7, 11.4.11, 18.5.12), as in a guard
        if (m_inGuardPredicate || (m_guardItemp && readsMemberShortCircuited(nodep))) {
            handle.relink(formatStateGuardValue(nodep));
            return true;
        }
        // Nothing is read through a null class handle. Before the value is formatted, which
        // may fold nodep, deleting it and its reads
        AstNodeExpr* pathp = nullptr;
        AstNodeExpr* const handlesp = nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                                          ? newReadHandlesNonNullp(nodep, pathp)
                                          : nullptr;
        const int width = nodep->width();
        AstNodeExpr* const nullTextp
            = handlesp ? newNullReadTextp(handlesp->cloneTreePure(false), pathp, width) : nullptr;
        AstSFormatF* const valuep = getConstFormat(nodep);
        handle.relink(valuep);
        if (handlesp) editStateInRange(valuep, handlesp, width, nullTextp);
        return true;
    }
    // The size proxy of 'memberRefp', an array of a member object, if this solve resizes it
    AstVar* memberSizeVarp(const AstMemberRef* memberRefp) const {
        // Only a member select chain from a variable has a path; an array element of
        // objects, e.g. objs[i].q, is not gated
        const AstNodeExpr* rootp = memberRefp;
        while (const AstMemberRef* const ownerp = VN_CAST(rootp, MemberRef)) {
            rootp = ownerp->fromp();
        }
        if (!VN_IS(rootp, VarRef)) return nullptr;
        const auto it = m_memberSizeVars.find(memberRefp->varp());
        if (it == m_memberSizeVars.end()) return nullptr;
        // A type's size proxy is used only for the particular instances this solve resizes.
        const std::string path = buildMemberPath(memberRefp);
        return m_sizedMemberPaths.count(path) ? it->second : nullptr;
    }
    // A read of 'sizeVarp', the size proxy of 'memberRefp' (see memberSizeVarp), whose array
    // is then resized between the solves
    AstMemberRef* newMemberSizeRefp(const AstMemberRef* memberRefp, AstVar* sizeVarp) {
        FileLine* const fl = memberRefp->fileline();
        if (m_gatedMemberPathsp) {
            const std::string path = buildMemberPath(memberRefp);
            if (!m_gatedMemberPathsp->count(path)) {
                m_gatedMemberPathsp->emplace(
                    path, new AstMemberRef{fl, memberRefp->fromp()->cloneTreePure(false),
                                           memberRefp->varp()});
            }
        }
        AstMemberRef* const refp
            = new AstMemberRef{fl, memberRefp->fromp()->cloneTreePure(false), sizeVarp};
        refp->access(VAccess::READ);
        return refp;
    }
    // Members that 'nodep' reads through class handles, outermost first, not below a ?:, &&
    // or ||, whose operands may be kept from being read by the others; a read through the item
    // of an array method's 'with', which only the method has, reading it for each element in
    // turn, as nullptr. Whether 'nodep' reads such an item.
    static bool collectMemberReads(AstNode* nodep, std::vector<AstMemberRef*>& refps) {
        if (VN_IS(nodep, Cond) || VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr)
            || VN_IS(nodep, LogIf)) {
            return nodep->exists([](const AstLambdaArgRef*) { return true; });
        }
        AstMemberRef* const refp = VN_CAST(nodep, MemberRef);
        const size_t refIndex = refps.size();
        if (refp) refps.push_back(refp);
        bool readsItem = VN_IS(nodep, LambdaArgRef);
        for (AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* itemp = childp; itemp; itemp = itemp->nextp()) {
                if (collectMemberReads(itemp, refps)) readsItem = true;
            }
        }
        if (refp && readsItem) refps[refIndex] = nullptr;
        return readsItem;
    }
    // Condition that no class handle expression 'exprp' reads a member through is null, each
    // path from the variable outwards, and in 'pathpr' its outermost member read; nullptr if
    // it reads none (see collectMemberReads)
    static AstNodeExpr* newReadHandlesNonNullp(AstNodeExpr* exprp, AstNodeExpr*& pathpr) {
        std::vector<AstMemberRef*> refps;
        collectMemberReads(exprp, refps);
        refps.erase(std::remove(refps.begin(), refps.end(), nullptr), refps.end());
        if (refps.empty()) return nullptr;
        pathpr = refps.front();
        AstNodeExpr* condp = nullptr;
        // A path's inner members follow its outer ones
        for (size_t i = refps.size(); i > 0; --i) {
            FileLine* const fl = refps[i - 1]->fileline();
            AstNodeExpr* const neqp = new AstNeq{fl, refps[i - 1]->fromp()->cloneTreePure(false),
                                                 new AstConst{fl, AstConst::Null{}}};
            condp = condp ? new AstLogAnd{fl, condp, neqp} : neqp;
        }
        return condp;
    }
    // Whether exprp reads an element a foreach selects of an array solved for its size
    bool hasGatedElement(AstNode* const exprp) const {
        return exprp->exists([&](const AstNodeSel* selp) {
            if (!isFrontElementSel(selp)) return false;
            const AstVarRef* const arrRefp = VN_CAST(selp->fromp(), VarRef);
            return arrRefp && arrRefp->varp()->user4p()
                   && selp->bitp()->exists([&](const AstVarRef* refp) {
                          return m_foreachIdxVars.count(refp->varp()) != 0;
                      });
        });
    }
    // The variable holding the sizes of the elements of array of arrays arrVarp for the solve,
    // if it has one (see SolverSmtLowering::lowerElemSize), else nullptr
    AstVar* elemSizesVarp(const AstVar* const arrVarp) const {
        if (!m_elemSizesVarsp) return nullptr;
        const auto it = m_elemSizesVarsp->find(arrVarp);
        return it == m_elemSizesVarsp->end() ? nullptr : it->second;
    }
    // The array variable exprp selects an element of, through element selects only, else
    // nullptr
    static AstVar* elementArrayVarp(AstNodeExpr* exprp) {
        bool selected = false;
        while (true) {
            if (AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
                exprp = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(exprp, NodeSel)) {
                if (!isFrontElementSel(selp)) return nullptr;
                exprp = selp->fromp();
            } else {
                break;
            }
            selected = true;
        }
        AstVarRef* const refp = VN_CAST(exprp, VarRef);
        return selected && refp ? refp->varp() : nullptr;
    }
    // Make the current constraint hold only while a solver-sized array keeps its size
    void gateOnCurrentSize(AstNodeExpr* arrayp) {
        // A reduction of the array, an 'inside' it, or a foreach over it, is expanded over the
        // elements the array has when the constraints are set up. A dynamic array or queue
        // with a size constraint is solved twice: first for its new size (IEEE 1800-2023
        // 18.5.8.1: size constraints are solved before iterative ones) while it still has its
        // previous size, then resized and solved with the size pinned. So the expansion is
        // only right in the first solve if that keeps the previous size, and must not
        // constrain any other.
        if (VN_IS(arrayp->dtypep()->skipRefp(), AssocArrayDType)) return;
        FileLine* const fl = arrayp->fileline();
        AstVar* sizeVarp = nullptr;
        AstNodeExpr* sizeRefp = nullptr;
        AstNodeExpr* ownersActivep = nullptr;
        AstVarRef* const arrRefp = VN_CAST(arrayp, VarRef);
        if (arrRefp) {
            sizeVarp = VN_CAST(arrRefp->varp()->user4p(), Var);
            if (!sizeVarp) return;
            sizeRefp = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule), sizeVarp,
                                     VAccess::READ};
        } else if (const AstMemberRef* const memberRefp = VN_CAST(arrayp, MemberRef)) {
            sizeVarp = memberSizeVarp(memberRefp);
            if (!sizeVarp) return;
            sizeRefp = newMemberSizeRefp(memberRefp, sizeVarp);
            ownersActivep = newHandlesActivep(m_memberMap, memberRefp->fromp(), false, true);
        } else if (AstNodeSel* const elemSelp = VN_CAST(arrayp, NodeSel)) {
            // An element of an array of arrays the solve gives the sizes of the elements of,
            // first while they still have their sizes (see addElemSizeStage)
            const AstVarRef* const elemArrRefp = VN_CAST(elemSelp->fromp(), VarRef);
            if (!elemArrRefp || !isFrontElementSel(elemSelp)) return;
            sizeVarp = elemSizesVarp(elemArrRefp->varp());
            if (!sizeVarp) return;
            AstVarRef* const sizesRefp = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule),
                                                       sizeVarp, VAccess::READ};
            sizesRefp->user1(true);
            sizeRefp = new AstDynArraySel{fl, sizesRefp, elemSelp->bitp()->cloneTreePure(false)};
        } else {
            return;
        }
        sizeRefp->user1(true);
        AstCMethodHard* const curSizep
            = new AstCMethodHard{fl, arrayp->cloneTreePure(false), VCMethod::DYN_SIZE};
        curSizep->dtypeFrom(sizeRefp);
        AstNodeExpr* gatep = new AstEq{fl, sizeRefp, curSizep};
        gatep->user1(true);
        if (ownersActivep) {
            // The generated layout test is irrelevant without an owner. Source receiver
            // errors still belong to their original value/guard expressions.
            gatep = new AstLogOr{fl, new AstLogNot{fl, ownersActivep}, gatep};
            gatep->user1(true);
        }
        if (m_sizeGatep) {
            m_sizeGatep = new AstLogAnd{fl, m_sizeGatep, gatep};
            m_sizeGatep->user1(true);
        } else {
            m_sizeGatep = gatep;
        }
        // Solve twice even if no element is referenced, e.g. with only 'item.index'
        if (arrRefp && m_sizeConstrainedArraysp) m_sizeConstrainedArraysp->insert(arrRefp->varp());
    }
    AstNodeExpr* wrapWithCond(AstNodeExpr* const exprp, AstNodeExpr* const condp,
                              const int width) {
        if (condp) {
            FileLine* const flp = exprp->fileline();
            return new AstCond{
                flp, condp, exprp,
                getConstFormat(new AstConst{flp, AstConst::WidthedValue{}, width, 0})};
        }
        return exprp;
    }
    AstSFormatF* editSMT(AstNodeExpr* nodep, AstNodeExpr* lhsp = nullptr,
                         AstNodeExpr* rhsp = nullptr, AstNodeExpr* thsp = nullptr,
                         std::string smtExpr = "") {
        // Replace incomputable (result-dependent) expression with SMT expression
        if (smtExpr.empty()) smtExpr = nodep->emitSMT();  // Might need child width (AstExtend)
        if (smtExpr == "") {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported expression inside constraint");
            return nullptr;
        }

        // A comparison takes the validity of the object selects read by its operands
        const bool comparison = isComparison(nodep);
        bool operandValidated = false;  // A conjunction or disjunction of a validated comparison
        AstNodeExpr* const outerValidp = comparison ? m_objIndexValidp : nullptr;
        if (comparison) m_objIndexValidp = nullptr;
        // A conjunction or disjunction is a predicate again, not a value of the comparison
        VL_RESTORER(m_inComparison);
        m_inComparison
            = comparison || (m_inComparison && !VN_IS(nodep, LogAnd) && !VN_IS(nodep, LogOr));
        const int lhsWidth = lhsp ? lhsp->width() : 0;
        const int rhsWidth = rhsp ? rhsp->width() : 0;
        const int thsWidth = thsp ? thsp->width() : 0;
        AstNodeExpr* lhsCondp = nullptr;
        AstNodeExpr* rhsCondp = nullptr;
        AstNodeExpr* thsCondp = nullptr;

        if (lhsp) {
            VL_RESTORER(m_conditionp);
            m_conditionp = nullptr;
            m_objIndexValidated = false;
            lhsp = VN_AS(iterateSubtreeReturnEdits(lhsp->backp() ? lhsp->unlinkFrBack() : lhsp),
                         NodeExpr);
            lhsCondp = m_conditionp;
            checkObjIndexValidated(nodep, operandValidated);
        }
        if (rhsp) {
            VL_RESTORER(m_conditionp);
            m_conditionp = nullptr;
            m_objIndexValidated = false;
            rhsp = VN_AS(iterateSubtreeReturnEdits(rhsp->backp() ? rhsp->unlinkFrBack() : rhsp),
                         NodeExpr);
            rhsCondp = m_conditionp;
            checkObjIndexValidated(nodep, operandValidated);
        }
        if (thsp) {
            VL_RESTORER(m_conditionp);
            m_conditionp = nullptr;
            m_objIndexValidated = false;
            thsp = VN_AS(iterateSubtreeReturnEdits(thsp->backp() ? thsp->unlinkFrBack() : thsp),
                         NodeExpr);
            thsCondp = m_conditionp;
            checkObjIndexValidated(nodep, operandValidated);
        }

        AstNodeExpr* argsp = nullptr;
        for (string::iterator pos = smtExpr.begin(); pos != smtExpr.end(); ++pos) {
            if (pos[0] == '%') {
                ++pos;
                switch (pos[0]) {
                case '%': break;
                case 'l':
                    pos[0] = 's';
                    UASSERT_OBJ(lhsp, nodep, "emitSMT() references undef node");
                    argsp = AstNode::addNext(argsp, wrapWithCond(lhsp, lhsCondp, lhsWidth));
                    lhsp = nullptr;
                    break;
                case 'r':
                    pos[0] = 's';
                    UASSERT_OBJ(rhsp, nodep, "emitSMT() references undef node");
                    argsp = AstNode::addNext(argsp, wrapWithCond(rhsp, rhsCondp, rhsWidth));
                    rhsp = nullptr;
                    break;
                case 't':
                    pos[0] = 's';
                    UASSERT_OBJ(thsp, nodep, "emitSMT() references undef node");
                    argsp = AstNode::addNext(argsp, wrapWithCond(thsp, thsCondp, thsWidth));
                    thsp = nullptr;
                    break;
                default: nodep->v3fatalSrc("Unknown emitSMT format code: %" << pos[0]); break;
                }
            }
        }
        UASSERT_OBJ(!lhsp, nodep, "Missing emitSMT %l for " << lhsp);
        UASSERT_OBJ(!rhsp, nodep, "Missing emitSMT %r for " << rhsp);
        UASSERT_OBJ(!thsp, nodep, "Missing emitSMT %t for " << thsp);
        AstSFormatF* newp = new AstSFormatF{nodep->fileline(), smtExpr, false, argsp};
        m_objIndexValidated = operandValidated;
        if (comparison) {
            const bool validated = m_objIndexValidp;
            if (validated) {
                ++m_objIndexValidations;
                newp = new AstSFormatF{nodep->fileline(), "(bvand %s (__Vbv %s))", false, newp};
                newp->addExprsp(m_objIndexValidp);
            }
            m_objIndexValidated = validated;
            m_objIndexValidp = outerValidp;
        }

        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return newp;
    }
    // A comparison that requires a random object select valid is a predicate of the constraint
    // only as an operand of a conjunction or disjunction, not as a value
    // A conjunction or disjunction of one is such a predicate too, so passes it on (see editSMT)
    void checkObjIndexValidated(AstNode* const nodep, bool& validatedr) {
        if (!m_objIndexValidated) return;
        m_objIndexValidated = false;
        if (VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr)) {
            validatedr = true;
            return;
        }
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: Randomized index into an array of class "
                                     "objects selecting a member in a predicate used as a value.");
    }
    static bool isComparison(const AstNode* const nodep) {
        return VN_IS(nodep, Eq) || VN_IS(nodep, Neq) || VN_IS(nodep, Lt) || VN_IS(nodep, Lte)
               || VN_IS(nodep, Gt) || VN_IS(nodep, Gte) || VN_IS(nodep, LtS) || VN_IS(nodep, LteS)
               || VN_IS(nodep, GtS) || VN_IS(nodep, GteS) || VN_IS(nodep, EqCase)
               || VN_IS(nodep, NeqCase) || VN_IS(nodep, EqWild) || VN_IS(nodep, NeqWild);
    }

    // Keep value preparation ahead of every use, inside one owned expression block.
    // The result is visited again as an operand of the enclosing SMT expression, which
    // leaves only an AstSFormatF unchanged; other text, such as the AstCond of a
    // condition, would be formatted once more as a constant.
    AstSFormatF* finishValuePreparation(AstNodeExpr* const exprp, AstBegin* const blockp) {
        if (!blockp->stmtsp()) {
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            if (AstSFormatF* const fmtp = VN_CAST(exprp, SFormatF)) return fmtp;
            return new AstSFormatF{exprp->fileline(), "%s", false, exprp};
        }
        blockp->addStmtsp(new AstCReturn{exprp->fileline(), exprp});
        return newReturnedTextp(exprp->fileline(), blockp);
    }
    // Format one expression with its owned preparation and original range default.
    AstSFormatF* formatValueRegion(AstNodeExpr* exprp) {
        FileLine* const fl = exprp->fileline();
        const int width = exprp->width();
        if (exprp->backp()) exprp->unlinkFrBack();
        VL_RESTORER(m_conditionp);
        VL_RESTORER(m_valuePreparationp);
        AstBegin* const preparationp
            = new AstBegin{fl, m_uniqueNames.get("__VvalueRegion"), nullptr, true};
        m_valuePreparationp = preparationp;
        m_conditionp = nullptr;
        exprp = VN_AS(iterateSubtreeReturnEdits(exprp), NodeExpr);
        return finishValuePreparation(wrapWithCond(exprp, m_conditionp, width), preparationp);
    }

    // Runtime loop elements and function values are not independent predicate regions.
    AstNodeExpr* formatCarrierValue(AstNodeExpr* const exprp) {
        VL_RESTORER(m_valuePreparationp);
        VL_RESTORER(m_allowFieldStaging);
        m_valuePreparationp = nullptr;
        m_allowFieldStaging = false;
        return VN_AS(iterateSubtreeReturnEdits(exprp), NodeExpr);
    }

    AstNodeExpr* editSingle(FileLine* fl, AstNode* itemsp) {
        if (!itemsp) return nullptr;

        VL_RESTORER(m_wantSingle);
        m_wantSingle = true;

        {
            AstBegin* const tempp = SmtUtil::newItemsHolderp(fl, itemsp->unlinkFrBackWithNext());
            VL_DO_DANGLING(iterateAndNextNull(tempp->declsp()), itemsp);
            itemsp = tempp->declsp();
            if (itemsp) itemsp->unlinkFrBackWithNext();
            VL_DO_DANGLING(tempp->deleteTree(), tempp);
        }
        if (!itemsp) return nullptr;

        AstNodeExpr* const exprsp = VN_CAST(itemsp, NodeExpr);
        UASSERT_OBJ(exprsp, itemsp, "Single not expression?");

        if (!exprsp->nextp()) return exprsp;

        std::ostringstream fmt;
        fmt << "(bvand";
        for (AstNode* itemp = exprsp; itemp; itemp = itemp->nextp()) fmt << " %s";
        fmt << ')';
        return new AstSFormatF{fl, fmt.str(), false, exprsp};
    }

    static AstNodeExpr* newSel(FileLine* fl, AstNodeExpr* arrayp, AstNodeExpr* idxp) {
        // similar to V3WidthSel.cpp
        // skipRefp() unwraps typedef wrappers (AstRefDType) so the dtype kind
        // checks below recognize types spelled as `typedef <scalar> <name>[$]`.
        if (arrayp->backp()) arrayp->unlinkFrBack();
        AstNodeDType* const arrDtp = arrayp->dtypep()->skipRefp();
        AstNodeExpr* selp = nullptr;
        if (VN_IS(arrDtp, DynArrayDType))
            selp = new AstDynArraySel{fl, arrayp, idxp};
        else if (VN_IS(arrDtp, QueueDType))
            selp = new AstQueueSel{fl, arrayp, idxp};
        else if (VN_IS(arrDtp, UnpackArrayDType))
            selp = new AstArraySel{fl, arrayp, idxp};
        else if (VN_IS(arrDtp, AssocArrayDType))
            selp = new AstAssocSel{fl, arrayp, idxp};
        else if (VN_IS(arrDtp, WildcardArrayDType))
            selp = new AstWildcardSel{fl, arrayp, idxp};
        UASSERT_OBJ(selp, arrayp, "Selecting from non-array?");
        return selp;
    }

    // Whether a reduction cannot iterate over the row array selected by exprp
    static bool unsupportedRowSel(const AstNodeExpr* exprp) {
        // The rows of a queue, dynamic or associative array are not solver variables, and a
        // random index would select a dynamically sized row before solving
        const bool dynRow = !VN_IS(exprp->dtypep()->skipRefp(), UnpackArrayDType);
        while (true) {
            if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
                if (dynRow && selp->bitp()->exists([](const AstNodeVarRef* refp) {
                        return refp->varp()->rand().isRandomizable();
                    })) {
                    return true;
                }
                exprp = selp->fromp();
            } else if (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) {
                exprp = selp->fromp();
            } else if (const AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
                exprp = selp->fromp();
            } else {
                return VN_IS(exprp, AssocSel) || VN_IS(exprp, DynArraySel)
                       || VN_IS(exprp, QueueSel) || VN_IS(exprp, CMethodHard);
            }
        }
    }

    // Mark the expressions under nodep that depend on a random variable, returning nodep's mark
    static bool markRandDependent(AstNode* nodep) {
        // Needed where 'with' arguments were replaced by array elements and loop indices.
        // Variable references and member selections keep the marks RandomizeMarkVisitor gave
        // them; any other expression is random if an operand is, so the state variables and
        // state array elements in it stay state. Unlike propagateUser1InlineRecurse, which marks
        // a function body RandomizeMarkVisitor never saw, this keeps those marks, as they also
        // depend on context (e.g. std::randomize() arguments, members of a random object).
        bool randOperand = false;
        for (AstNode* const opp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* itemp = opp; itemp; itemp = itemp->nextp()) {
                randOperand |= markRandDependent(itemp);
            }
        }
        if (!VN_IS(nodep, NodeVarRef) && !VN_IS(nodep, MemberRef)) nodep->user1(randOperand);
        return nodep->user1();
    }

    // Convert expression to target width using extend or truncate as needed
    static AstNodeExpr* adjustWidth(FileLine* fl, AstNodeExpr* exprp, int targetWidth,
                                    VSigning targetSigning) {
        const int exprWidth = exprp->width();
        if (targetWidth > exprWidth) {
            // Extend to match target width
            AstNodeExpr* const resultp = new AstExtend{fl, exprp, targetWidth};
            resultp->dtypeChgSigned(targetSigning);
            return resultp;
        } else if (targetWidth < exprWidth) {
            // Truncate to match target width
            AstNodeExpr* const resultp = new AstSel{fl, exprp, 0, targetWidth};
            resultp->dtypeChgSigned(targetSigning);
            return resultp;
        } else {
            // Width already matches
            return exprp;
        }
    }

    // Extract return expression from a simple function body, or nullptr if too complex
    AstNodeExpr* extractReturnExpr(const AstNodeFTaskRef* refp, AstFunc* funcp) {
        // Uses foreach to walk all assigns regardless of body organization (JumpBlock etc.)
        AstVar* const retVarp = funcp->fvarp();
        if (!retVarp) return nullptr;
        AstNodeExpr* retExprp = nullptr;
        int retWrites = 0;
        funcp->foreach([&](AstNodeAssign* assignp) {
            // Skip the initializer of an automatic function's return value
            if (VN_IS(assignp->rhsp(), CReset)) return;
            if (!assignp->lhsp()->exists(
                    [&](const AstNodeVarRef* vrefp) { return vrefp->varp() == retVarp; })) {
                return;
            }
            ++retWrites;
            retExprp = VN_IS(assignp->lhsp(), VarRef) ? assignp->rhsp() : nullptr;
        });
        // Simple function: a single assignment of the whole return value
        if (retWrites != 1 || !retExprp) return nullptr;
        std::set<const AstVar*> writtenVarps;
        funcp->foreach([&](const AstNodeVarRef* vrefp) {
            if (vrefp->access().isWriteOrRW()) writtenVarps.emplace(vrefp->varp());
        });
        // The inlined copy is evaluated in the constraint, where the ports read the arguments.
        // Written variables (including all automatic locals, which are initialized), and
        // members of another object than the one randomized, do not have the value the
        // function would see.
        const bool otherObject = VN_IS(refp, MethodCall);
        if (retExprp->exists([&](const AstNodeVarRef* vrefp) {
                const AstVar* const varp = vrefp->varp();
                return writtenVarps.count(varp)
                       || (otherObject && varp->isClassMember() && !varp->lifetime().isStatic());
            })) {
            return nullptr;
        }
        return retExprp;
    }

    // Whether a random variable of dtypep can be solved before a call it is an argument of: an
    // integral one, or an array of them, which a round pins element by element. Only the
    // outermost dimension may have a size the solve chooses, which the round pins too.
    static bool isFuncArgDType(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, QueueDType)) {
            dtypep = dtypep->subDTypep()->skipRefp();
        }
        while (VN_IS(dtypep, UnpackArrayDType)) dtypep = dtypep->subDTypep()->skipRefp();
        return dtypep->isIntegralOrPacked();
    }
    // Register the random variables in a function call's arguments, false if unsupported
    bool addFuncArgVars(const AstNodeFTaskRef* nodep) {
        std::vector<AstNodeExpr*> leafps;
        bool supported = true;
        // A call depends on random variables only through its arguments
        nodep->argsp()->foreachAndNext([&](AstNodeVarRef* refp) {
            // A member of a random object, or of the object randomized by 'randomize() with',
            // is random if declared rand
            AstNodeExpr* leafp = refp;
            bool random = refp->user1();
            while (AstMemberRef* const selp = VN_CAST(leafp->backp(), MemberRef)) {
                leafp = selp;
                random |= selp->user1();
            }
            if (const AstMemberRef* const selp = VN_CAST(leafp, MemberRef)) {
                random &= selp->varp()->rand().isRandomizable();
            }
            if (!random) return;
            // Only an integral variable, or an array of integral elements, can be solved on its
            // own before the call
            supported &= isFuncArgDType(leafp->dtypep());
            leafps.push_back(leafp);
        });
        if (!supported) return false;
        VL_RESTORER(m_inFuncArg);
        m_inFuncArg = true;
        for (AstNodeExpr* const leafp : leafps) {
            pushDeletep(iterateSubtreeReturnEdits(leafp->cloneTreePure(false)));
        }
        return true;
    }

    // Bottom-up user1 propagation on inlined expression tree
    void propagateUser1InlineRecurse(AstNodeExpr* nodep) {
        if (VN_IS(nodep, NodeVarRef)) {
            nodep->user1(VN_AS(nodep, NodeVarRef)->varp()->rand().isRandomizable());
            return;
        }
        if (VN_IS(nodep, Const)) {
            nodep->user1(false);
            return;
        }
        if (const AstNodeFTaskRef* const refp = VN_CAST(nodep, NodeFTaskRef)) {
            // A call depends on random variables only through its arguments
            bool anyArg = false;
            for (AstNode* argp = refp->argsp(); argp; argp = argp->nextp()) {
                AstNodeExpr* const exprp = VN_AS(argp, Arg)->exprp();
                propagateUser1InlineRecurse(exprp);
                anyArg |= exprp->user1();
            }
            nodep->user1(anyArg);
            return;
        }
        int anyChild = false;  // Used as bool
        if (AstNodeExpr* const cp = VN_CAST(nodep->op1p(), NodeExpr)) {
            propagateUser1InlineRecurse(cp);
            anyChild |= cp->user1();
        }
        if (AstNodeExpr* const cp = VN_CAST(nodep->op2p(), NodeExpr)) {
            propagateUser1InlineRecurse(cp);
            anyChild |= cp->user1();
        }
        if (AstNodeExpr* const cp = VN_CAST(nodep->op3p(), NodeExpr)) {
            propagateUser1InlineRecurse(cp);
            anyChild |= cp->user1();
        }
        if (AstNodeExpr* const cp = VN_CAST(nodep->op4p(), NodeExpr)) {
            propagateUser1InlineRecurse(cp);
            anyChild |= cp->user1();
        }
        nodep->user1(anyChild);
    }

    // Prepend the bucket preamble stmts stored on user3p by lowerDistConstraints to the
    // statements that will become the body of the generated AstForeach, so the per-element
    // bucket draw is evaluated in the same scope as its references.
    static AstNodeStmt* prependDistPreamble(AstConstraintForeach* nodep, AstNodeStmt* bodyp) {
        AstNodeStmt* const preamblep = VN_AS(nodep->user3p(), NodeStmt);
        if (!preamblep) return bodyp;
        nodep->user3p(nullptr);
        preamblep->addNext(bodyp);
        return preamblep;
    }

    // The name of the 'width'-bit solver term 'textp' builds, defined once for all equal terms
    // in each solver session (see VlRandomizerState::table_term)
    AstNodeExpr* newTableTermp(AstNodeExpr* const textp, int width) const {
        FileLine* const fl = textp->fileline();
        AstNodeExpr* const argsp = new AstConst{fl, static_cast<uint32_t>(width)};
        argsp->addNext(new AstConst{fl, AstConst::WidthedValue{}, 8,
                                    static_cast<uint32_t>(textNeeds(textp))});
        argsp->addNext(textp);
        AstCMethodHard* const callp
            = newRandomizerCallp(fl, VCMethod::RANDOMIZER_TABLE_TERM, argsp);
        callp->dtypeSetString();
        return new AstSFormatF{fl, "%s", false, callp};
    }
    // Call of 'method' of the randomizer
    AstCMethodHard* newRandomizerCallp(FileLine* fl, VCMethod method, AstNodeExpr* pinsp) const {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            method, pinsp};
        callp->dtypeSetVoid();
        return callp;
    }
    // What the solver must support for the text 'textp' builds, found in its fixed parts as the
    // runtime would find it in a constraint's (see VlRandomizer::TableNeeds)
    static uint8_t textNeeds(const AstNode* textp) {
        uint8_t needs = 0;
        const auto add = [&needs](const std::string& text) {
            if (text.find("(as const (Array ") != std::string::npos) needs |= 1;
            if (text.find("(Array ") != std::string::npos) needs |= 2;
            // A product or quotient, of variables or not
            for (const char* const opp :
                 {"(bvmul ", "(bvudiv ", "(bvurem ", "(bvsdiv ", "(bvsrem ", "(bvsmod "}) {
                if (text.find(opp) != std::string::npos) needs |= 2;
            }
        };
        textp->foreach([&add](const AstSFormatF* fmtp) { add(fmtp->name()); });
        textp->foreach([&add](const AstConst* constp) {
            if (constp->num().isString()) add(constp->num().toString());
        });
        return needs;
    }

    // Constraint text over the elements of an array is built at run time, by a loop
    // appending to a string variable.

    // Variable the text is built in
    static AstVar* newTextVarp(AstNode* nodep) {
        AstVar* const varp = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, "__Vtext",
                                        nodep->findStringDType()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        varp->solverText(true);
        return varp;
    }
    // Statement appending 'exprp' to the text in 'varp'
    static AstStmtExpr* newTextAppendp(FileLine* flp, AstVar* varp, AstNodeExpr* exprp) {
        AstCFuncHard* const callp = new AstCFuncHard{flp, VCFunction::STRING_APPEND,
                                                     new AstVarRef{flp, varp, VAccess::READWRITE}};
        callp->addPinsp(exprp);
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Variable counting the terms appended to a text
    static AstVar* newTermCountVarp(AstNode* nodep) {
        AstVar* const varp = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, "__Vterms",
                                        nodep->findIntDType()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        return varp;
    }
    // Statements appending a space and the term 'termp' to the text in 'varp', and counting
    // it in 'countVarp' if not nullptr
    static AstNodeStmt* newTermAppendp(FileLine* flp, AstVar* varp, AstVar* countVarp,
                                       AstNodeExpr* termp) {
        AstNodeStmt* const appendp = newTextAppendp(
            flp, varp, new AstConcatN{flp, new AstConst{flp, AstConst::String{}, " "}, termp});
        if (countVarp) {
            appendp->addNext(
                new AstAssign{flp, new AstVarRef{flp, countVarp, VAccess::WRITE},
                              new AstAdd{flp, new AstConst{flp, 1},
                                         new AstVarRef{flp, countVarp, VAccess::READ}}});
        }
        return appendp;
    }
    // The SMT operator 'op' applied to the 'countVarp' terms in 'varp': 'identity' if there
    // are none, and the term itself if there is one, as the SMT-LIB operators take at least two
    static AstCond* newTextApplyp(FileLine* flp, AstVar* varp, AstVar* countVarp,
                                  const std::string& op, const std::string& identity) {
        const auto newCountEqp = [&](uint32_t count) {
            return new AstEq{flp, new AstVarRef{flp, countVarp, VAccess::READ},
                             new AstConst{flp, count}};
        };
        AstNodeExpr* const openp
            = new AstConcatN{flp, new AstConst{flp, AstConst::String{}, "(" + op},
                             new AstVarRef{flp, varp, VAccess::READ}};
        AstNodeExpr* const appliedp
            = new AstConcatN{flp, openp, new AstConst{flp, AstConst::String{}, ")"}};
        AstNodeExpr* const nonEmptyp
            = new AstCond{flp, newCountEqp(1), new AstVarRef{flp, varp, VAccess::READ}, appliedp};
        return new AstCond{flp, newCountEqp(0), new AstConst{flp, AstConst::String{}, identity},
                           nonEmptyp};
    }
    // The text the statements of blockp return with AstCReturn, as an expression. Each
    // return becomes an assignment of a text variable, and the statements after a
    // conditional return become the else branch of the conditional.
    AstSFormatF* newReturnedTextp(FileLine* fl, AstBegin* blockp) {
        AstVar* const textVarp = newTextVarp(blockp);
        blockp->addDeclsp(textVarp);
        lowerTextReturns(blockp->stmtsp(), textVarp);
        return new AstSFormatF{
            fl, "%s", false,
            new AstExprStmt{fl, blockp, new AstVarRef{fl, textVarp, VAccess::READ}}};
    }
    // Make each AstCReturn in the linked statements from stmtp on assign textVarp instead,
    // see newReturnedTextp
    static void lowerTextReturns(AstNodeStmt* stmtsp, AstVar* const textVarp) {
        for (AstNodeStmt* const stmtp : VNList<AstNodeStmt>{stmtsp}) {
            if (AstCReturn* const returnp = VN_CAST(stmtp, CReturn)) {
                UASSERT_OBJ(!returnp->nextp(), returnp, "Statement after return");
                FileLine* const fl = returnp->fileline();
                returnp->replaceWith(new AstAssign{fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                                                   returnp->lhsp()->unlinkFrBack()});
                VL_DO_DANGLING(returnp->deleteTree(), returnp);
                return;
            }
            AstIf* const ifp = VN_CAST(stmtp, If);
            if (!ifp || !ifp->thensp() || !VN_IS(ifp->thensp()->lastp(), CReturn)) continue;
            lowerTextReturns(ifp->thensp(), textVarp);
            // The statements after the conditional return only run when it does not
            if (AstNodeStmt* const restp = VN_AS(ifp->nextp(), NodeStmt)) {
                UASSERT_OBJ(!ifp->elsesp(), ifp, "Statement after returns in both branches");
                ifp->addElsesp(restp->unlinkFrBackWithNext());
            }
            lowerTextReturns(ifp->elsesp(), textVarp);
            return;
        }
    }
    // The text 'resultp', after the loop 'loopp' built it in 'varp', starting from 'init',
    // counting its terms in 'countVarp' if not nullptr
    AstSFormatF* newTextBuildp(FileLine* flp, AstVar* varp, const std::string& init,
                               AstNodeStmt* loopp, AstNodeExpr* resultp,
                               AstVar* countVarp = nullptr) {
        AstBegin* const blockp
            = new AstBegin{flp, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        blockp->addDeclsp(varp);
        blockp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                        new AstConst{flp, AstConst::String{}, init}});
        if (countVarp) {
            blockp->addDeclsp(countVarp);
            blockp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, countVarp, VAccess::WRITE},
                                            new AstConst{flp, 0}});
        }
        blockp->addStmtsp(loopp);
        return new AstSFormatF{flp, "%s", false, new AstExprStmt{flp, blockp, resultp}};
    }

    // True if the statement references an index variable of an enclosing
    // constraint-foreach. Such a statement must stay inside the loop body; hoisting
    // it out leaves a dangling reference once task inlining deletes the index.
    bool referencesForeachIdx(const AstNode* nodep) const {
        if (m_foreachIdxVars.empty()) return false;
        return nodep->exists(
            [&](const AstVarRef* refp) { return m_foreachIdxVars.count(refp->varp()) != 0; });
    }

    AstBegin* newInitBlockp(AstNodeFTask* const taskp) const {
        AstBegin* const blockp = new AstBegin{
            taskp->fileline(), m_uniqueNames.get("__Vconstraint_init"), nullptr, true};
        taskp->addStmtsp(blockp);
        return blockp;
    }

    // Place a solver-registration statement: into the enclosing foreach body when it
    // references an enclosing foreach index (so it is not hoisted out of the index's
    // scope), otherwise into the init block.
    void addRegistrationStmt(AstNodeStmt* const stmtp, AstBegin* const initp) {
        if (m_foreachBodyp && referencesForeachIdx(stmtp)) {
            // Appending to the body mid-iteration is safe: visit(AstNodeStmt) is a
            // no-op so the appended node is not re-processed, and prependDistPreamble()
            // correctly keeps it as a loop-body statement.
            m_foreachBodyp->addDeclsp(stmtp);
        } else {
            initp->addStmtsp(stmtp);
        }
    }

    // The variable of a rand array declared element by element (see SolverScalarArrayVisitor)
    // that fromp names, if a select of it here is of an element term
    AstVar* scalarArrayVarp(const AstNodeExpr* fromp) const {
        if (m_structSel || m_nestedAccessp) return nullptr;
        const AstNodeVarRef* const refp = VN_CAST(fromp, NodeVarRef);
        return refp && refp->varp()->solverScalar() && refp->user1() ? refp->varp() : nullptr;
    }
    // Replace selp, the SMT select of an element of scalar array varp at index indexp, with
    // the element's own constant, named by the randomizer as the constraint is built
    AstSFormatF* replaceWithElemTermp(AstSFormatF* selp, AstVar* varp, AstNodeExpr* indexp) {
        FileLine* const fl = selp->fileline();
        // Of the array's select width, or the 32 bits of the solver's index sort
        UASSERT_OBJ(indexp->width() <= VL_IDATASIZE, indexp, "Index wider than the index sort");
        if (indexp->width() < VL_IDATASIZE) indexp = new AstExtend{fl, indexp, VL_IDATASIZE};
        AstCMethodHard* const termp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_ELEM_TERM,
            new AstConst{fl, AstConst::String{}, SmtUtil::smtSymbol(varp->name())}};
        termp->addPinsp(indexp);
        termp->dtypeSetString();
        AstSFormatF* const newp = new AstSFormatF{fl, "%s", false, termp};
        newp->dtypeSetString();
        selp->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(selp), selp);
        return newp;
    }

    // Replace selp, the SMT select of an element of scalar array varp at an index the solver
    // gives, '(select <array> <index>)', with the element's term at that index term, or at
    // indexp's if given, as the select's may be a name bound only where it is (editLetBound)
    AstSFormatF* replaceWithElemChainp(AstSFormatF* selp, AstVar* varp, AstNodeExpr* indexp) {
        FileLine* const fl = selp->fileline();
        if (!indexp) indexp = VN_AS(selp->exprsp()->nextp(), NodeExpr)->unlinkFrBack();
        AstSFormatF* const indexTextp = new AstSFormatF{fl, "%s", false, indexp};
        indexTextp->dtypeSetString();
        AstCMethodHard* const termp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_ELEM_CHAIN,
            new AstConst{fl, AstConst::String{}, SmtUtil::smtSymbol(varp->name())}};
        termp->addPinsp(indexTextp);
        termp->dtypeSetString();
        AstSFormatF* const newp = new AstSFormatF{fl, "%s", false, termp};
        newp->dtypeSetString();
        selp->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(selp), selp);
        return newp;
    }
    // Create SFormatF for array dereference inside solver
    AstSFormatF* createSolverArrDerefp(FileLine* const fl, AstNodeExpr* const arrExprp,
                                       AstNodeExpr* const idxExprp) {
        AstNodeExpr* const argsp = AstNode::addNext(arrExprp, idxExprp);
        AstSFormatF* const formatp = new AstSFormatF{fl, "(select %s %s)", false, argsp};
        return formatp;
    }
    // Whether element 'elemp' of an array 'inside' equals the value 'valuep'
    static AstNodeExpr* newElementEqp(FileLine* fl, AstNodeExpr* elemp, AstNodeExpr* valuep) {
        AstNodeExpr* const eqp = new AstEq{fl, elemp, valuep};
        eqp->user1(true);
        return eqp;
    }
    // Collect into m_positiveInsides the array 'inside's of constraint expression 'nodep' the
    // constraint is monotone in: under &&, ||, an implication's consequent or a ?: branch, but
    // not negated, in a condition or compared. Only there may an 'inside' hold for some element
    // a fresh constant picks (see newFreshInsidep). Only rand-dependent nodes, which are all
    // visited, so visit(AstCMethodHard) erases each before its address can be reused.
    void markPositiveInsides(AstNode* nodep) {
        if (!nodep->user1()) return;
        if (const AstCMethodHard* const methodp = VN_CAST(nodep, CMethodHard)) {
            if (methodp->method() == VCMethod::ARRAY_INSIDE) m_positiveInsides.emplace(methodp);
        } else if (const AstLogIf* const ifp = VN_CAST(nodep, LogIf)) {
            markPositiveInsides(ifp->rhsp());
        } else if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            markPositiveInsides(condp->thenp());
            markPositiveInsides(condp->elsep());
        } else if (const AstNodeBiop* const biopp = VN_CAST(nodep, NodeBiop)) {
            // A 1-bit & or | is a logical one
            if (VN_IS(biopp, LogAnd) || VN_IS(biopp, LogOr)
                || ((VN_IS(biopp, And) || VN_IS(biopp, Or)) && biopp->width() == 1)) {
                markPositiveInsides(biopp->lhsp());
                markPositiveInsides(biopp->rhsp());
            }
        }
    }
    // 'x inside {arr}' as one term over a fresh constant index instead of one term per
    // element, which is quadratic to solve:
    //   (let ((__Vk <fresh>)) (and (bvult __Vk <size>) (= (select arr __Vk) x)))
    // The runtime never samples the constant, so a value in several elements is not picked
    // more often. Only for an 'inside' the constraint is monotone in, as the constant is
    // existential. Returns nullptr if 'arr' is not one plain solver array.
    AstSFormatF* newFreshInsidep(AstCMethodHard* nodep) {
        AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
        if (!refp || !refp->user1() || m_structSel || m_nestedAccessp) return nullptr;
        const AstNodeDType* const arrDtp = refp->dtypep()->skipRefp();
        const AstUnpackArrayDType* const fixedDtp = VN_CAST(arrDtp, UnpackArrayDType);
        if (!fixedDtp && !VN_IS(arrDtp, DynArrayDType) && !VN_IS(arrDtp, QueueDType)) {
            return nullptr;
        }
        if (!arrDtp->subDTypep()->skipRefp()->isIntegralOrPacked()) return nullptr;
        const AstVar* const varp = refp->varp();
        // An array with a rand_mode, or of another class, may be state: formatted per element
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        if (randMode.usesMode || isForeignStatic(varp)) return nullptr;
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* sizep;
        if (fixedDtp) {
            sizep = new AstConst{fl, static_cast<uint32_t>(fixedDtp->elementsConst())};
        } else {
            sizep = new AstCMethodHard{fl, refp->cloneTreePure(false), VCMethod::DYN_SIZE};
            sizep->dtypeSetInt();
        }
        AstSFormatF* const idxp = new AstSFormatF{fl, "__Vk", false, nullptr};
        idxp->dtypeSetString();
        VL_RESTORER(m_freshIndexp);
        m_freshIndexp = idxp;
        AstNodeExpr* const selp = newSel(fl, nodep->fromp()->unlinkFrBack(), idxp);
        selp->user1(true);
        AstNodeExpr* const termp
            = formatCarrierValue(newElementEqp(fl, selp, nodep->pinsp()->unlinkFrBack()));
        // The constant, named when the constraint is set up, so each instance has its own
        AstNodeExpr* const constp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_FRESH_CONST};
        constp->dtypeSetString();
        AstNodeExpr* const argsp = AstNode::addNext(AstNode::addNext(constp, sizep), termp);
        return new AstSFormatF{fl, "(let ((__Vk %s)) (bvand (__Vbv (bvult __Vk #x%8x)) %s))",
                               false, argsp};
    }

    // Return a random array index in the index sort of solver arrays
    static AstNodeExpr* newSmtIndexp(AstNodeExpr* indexp, bool isSigned, int sortWidth = 32) {
        FileLine* const fl = indexp->fileline();
        const int width = indexp->width();
        AstNodeExpr* newp;
        if (width < sortWidth) {
            newp = isSigned ? static_cast<AstNodeExpr*>(new AstExtendS{fl, indexp, sortWidth})
                            : new AstExtend{fl, indexp, sortWidth};
        } else if (width > sortWidth) {
            // An index with any bit set above the sort's width is out of range, so map it to
            // the out of range all-ones index rather than truncate it into range
            AstSel* const highp
                = new AstSel{fl, indexp->cloneTreePure(false), sortWidth, width - sortWidth};
            AstEq* const inRangep = new AstEq{
                fl, highp, new AstConst{fl, AstConst::WidthedValue{}, width - sortWidth, 0}};
            AstSel* const lowp = new AstSel{fl, indexp, 0, sortWidth};
            highp->user1(true);
            inRangep->user1(true);
            lowp->user1(true);
            V3Number allOnes{indexp, sortWidth};
            allOnes.setAllBits1();
            newp = new AstCond{fl, inRangep, lowp, new AstConst{fl, allOnes}};
        } else {
            return indexp;
        }
        newp->user1(true);
        return newp;
    }
    // Width of the SMT index sort of the array selp selects from
    static int smtIndexWidth(AstNode* selp) {
        if (const AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel)) {
            const AstNodeDType* const dtypep = assocSelp->fromp()->dtypep()->skipRefp();
            return keySmtWidth(VN_AS(dtypep, AssocArrayDType)->keyDTypep()->skipRefp());
        }
        return std::max(32, selIndexp(selp)->width());
    }
    // Fresh compound defaults derive dependency marks from their children, not the source read.
    class DefaultRandVisitor final : public VNVisitor {
        void visit(AstNode* nodep) override {
            iterateChildren(nodep);
            if (!VN_IS(nodep, NodeVarRef) && !VN_IS(nodep, MemberRef))
                nodep->user1(operandsRand(nodep));
        }

    public:
        explicit DefaultRandVisitor(AstNodeExpr* nodep) { iterate(nodep); }
    };
    // Default of the selected value, preserving initialized fields of an aggregate entry.
    AstNodeExpr* newIndexedDefaultp(AstNodeExpr* exprp, AstNodeExpr* selp) {
        bool selectedDefault = VN_IS(selp->dtypep()->skipRefp(), StructDType);
        for (AstNodeExpr* pathp = exprp; selectedDefault && pathp != selp;) {
            AstNodeExpr* const fromp = V3Const::selectionFromp(pathp);
            selectedDefault = fromp && pathp->isPure();
            pathp = fromp;
        }
        // Other legacy STATE read paths keep their original default; the shared factory
        // models only its documented pure selected-value path.
        AstNodeExpr* defaultp
            = selectedDefault ? V3Const::newSelectedDefaultp(exprp, selp, m_memberMap) : nullptr;
        if (defaultp) {
            // The solver takes two-state values, so unknown bits of a four-state default are
            // zero, as in the default for other reads below; native reads keep them unknown.
            defaultp = V3Const::constifyEdit(defaultp);
            defaultp->foreach([](AstConst* const constp) {
                if (!constp->num().isFourState()) return;
                const V3Number num{constp->num()};
                constp->num().opAssignNonXZ(num);
            });
            DefaultRandVisitor{defaultp};
            return defaultp;
        }
        return new AstConst{exprp->fileline(), AstConst::WidthedValue{}, exprp->width(), 0};
    }
    // Text of a bit of whether condp holds
    static AstNodeExpr* newExistsTextp(FileLine* const fl, AstNodeExpr* const condp) {
        AstCond* const textp = new AstCond{fl, condp, new AstConst{fl, AstConst::String{}, "#b1"},
                                           new AstConst{fl, AstConst::String{}, "#b0"}};
        textp->dtypeSetString();
        return textp;
    }
    // What a table of newIndexedArrayp holds for each element of the array
    enum class IndexedTable : uint8_t {
        VALUE,  // The value of the expression at the element
        EXISTS,  // #b1 if the handles on the path to the expression are not null, else #b0
        // As EXISTS, but a key an associative array does not hold selects its default element,
        // as a read of the element does
        EXISTS_OR_DEFAULT
    };
    // Return an SMT array of the value of exprp at each element of the array selp selects, the
    // elements stored into solver array 'baseName' if not empty, or if 'selected', the name of a
    // table of what 'table' says at the index '?i' (see editStateArraySel)
    AstSFormatF* newIndexedArrayp(AstNodeExpr* exprp, AstNodeExpr* selp, bool selected = false,
                                  const std::string& baseName = "",
                                  IndexedTable table = IndexedTable::VALUE) {
        const bool existing = table != IndexedTable::VALUE;
        bool keyedDefault = table == IndexedTable::EXISTS_OR_DEFAULT;
        VL_RESTORER(m_inRandIndexElems);
        m_inRandIndexElems = true;
        // Element i is exprp with the random index of selp replaced by i, so it may read
        // members of the array element and depend on other random variables. Missing entries
        // use the selected value's type/declaration default (IEEE 1800-2023 7.4.5, Table 7-1).
        // Associative arrays retain their default element (7.8.6, 7.9.11). The index
        // of a fixed-size array was already truncated to the width that addresses the array,
        // as in other expressions.
        FileLine* const fl = selp->fileline();
        AstNodeExpr* const arrayp = VN_AS(selp, NodeSel)->fromp();
        const int idxWidth = smtIndexWidth(selp);
        const AstAssocArrayDType* const assocDtp
            = VN_CAST(arrayp->dtypep()->skipRefp(), AssocArrayDType);
        AstVar* const idxVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, "__VarrIdx",
                         assocDtp ? assocDtp->keyDTypep() : arrayp->findIntDType()};
        AstForeachHeader* const headerp
            = new AstForeachHeader{fl, arrayp->cloneTreePure(false), idxVarp};
        // Key is the offset from the low bound, as in ArraySel
        AstNodeExpr* posp = new AstVarRef{fl, idxVarp, VAccess::READ};
        if (const AstUnpackArrayDType* const adtypep
            = VN_CAST(arrayp->dtypep()->skipRefp(), UnpackArrayDType)) {
            posp = new AstSub{fl, posp,
                              new AstConst{fl, AstConst::WidthedValue{}, 32,
                                           static_cast<uint32_t>(adtypep->lo())}};
            posp->dtypeFrom(idxVarp);
        }
        AstNodeExpr* const elemp = exprp->cloneTreePure(false);
        AstNode* const elemSelp = selp->clonep();
        AstNodeExpr* const oldIndexp = selIndexp(elemSelp);
        oldIndexp->replaceWith(posp->cloneTreePure(false));
        VL_DO_DANGLING(oldIndexp->deleteTree(), oldIndexp);
        // The path from elemp down to the element select, through fromp (see randIndexSelp),
        // no longer depends on the index
        std::vector<AstNodeExpr*> pathps;
        for (AstNode* nodep = elemp;; nodep = nodep->op1p()) {
            pathps.push_back(VN_AS(nodep, NodeExpr));
            if (nodep == elemSelp) break;
        }
        // A null handle on the path has no members, so the element reads as zero like a
        // nonexistent one, also for a null handle reached from a member of the element
        AstNodeExpr* nonNullp = nullptr;
        for (auto it = pathps.rbegin(); it != pathps.rend(); ++it) {
            (*it)->user1(operandsRand(*it));
            if (!VN_IS((*it)->dtypep()->skipRefp(), ClassRefDType)) continue;
            AstNodeExpr* const neqp
                = new AstNeq{fl, (*it)->cloneTreePure(false), new AstConst{fl, AstConst::Null{}}};
            nonNullp = nonNullp ? new AstLogAnd{fl, nonNullp, neqp} : neqp;
        }
        const int width = existing ? 1 : exprp->width();
        AstNodeExpr* const keyTextp
            = getConstFormat(posp->width() < idxWidth ? new AstExtend{fl, posp, idxWidth} : posp);
        AstNodeExpr* valueTextp;
        // Each key of an associative array whose default element exists, so as not to select it
        keyedDefault = keyedDefault && assocDtp && nonNullp;
        if (keyedDefault) {
            VL_DO_DANGLING(pushDeletep(elemp), elemp);
            valueTextp = newExistsTextp(fl, nonNullp);
            nonNullp = nullptr;
        } else if (existing) {
            VL_DO_DANGLING(pushDeletep(elemp), elemp);
            valueTextp = new AstConst{fl, AstConst::String{}, "#b1"};
        } else {
            valueTextp = VN_AS(iterateSubtreeReturnEdits(elemp), NodeExpr);
        }
        AstVar* textVarp = nullptr;
        // The opening parentheses of the stores
        AstVar* outerVarp = nullptr;
        AstNodeStmt* bodyp;
        if (selected) {
            // Each element is an entry of a table the runtime defines once (see
            // VlRandomizer::table_end)
            keyTextp->addNext(valueTextp);
            bodyp = newRandomizerCallp(fl, VCMethod::RANDOMIZER_TABLE_ENTRY, keyTextp)->makeStmt();
        } else {
            textVarp = newTextVarp(selp);
            outerVarp = newTextVarp(selp);
            outerVarp->name(m_uniqueNames.get("__Vouter"));
            // Each element stores its value in the array built so far
            bodyp = newTextAppendp(fl, outerVarp, new AstConst{fl, AstConst::String{}, "(store "});
            bodyp->addNext(newTermAppendp(fl, textVarp, nullptr, keyTextp));
            bodyp->addNext(newTermAppendp(fl, textVarp, nullptr, valueTextp));
            bodyp->addNext(
                newTextAppendp(fl, textVarp, new AstConst{fl, AstConst::String{}, ")"}));
        }
        if (nonNullp) bodyp = new AstIf{fl, nonNullp, bodyp};
        const bool handleElem = VN_IS(selp->dtypep()->skipRefp(), ClassRefDType);
        AstNodeExpr* defaultp;  // Value of an element that does not exist
        // Whether the handles on the path of a read through the default element are not null
        AstNodeExpr* defaultNonNullp = nullptr;
        if (assocDtp && (!handleElem || exprp != selp)) {
            // exprp with the element selp replaced by the default element
            defaultp = exprp->cloneTreePure(false);
            AstNode* const defaultSelp = selp->clonep();
            AstNodeExpr* atDefaultp;
            if (handleElem) {
                // Pure, as read again by the null checks
                atDefaultp = new AstCMethodHard{fl, arrayp->cloneTreePure(false),
                                                VCMethod::ASSOC_AT_DEFAULT};
            } else {
                AstCExpr* const cexprp = new AstCExpr{fl};
                cexprp->add(arrayp->cloneTreePure(false));
                cexprp->add(".atDefault()");
                atDefaultp = cexprp;
            }
            atDefaultp->dtypeFrom(selp);
            if (defaultSelp == defaultp) {
                defaultp = atDefaultp;
            } else {
                defaultSelp->replaceWith(atDefaultp);
            }
            VL_DO_DANGLING(defaultSelp->deleteTree(), defaultSelp);
            // A member of a default object reads as of the elements, and as zero through a
            // null handle (IEEE 1800-2023 7.8.6)
            for (AstNode* nodep = defaultp;; nodep = nodep->op1p()) {
                if (VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType)) {
                    AstNodeExpr* const neqp
                        = new AstNeq{fl, VN_AS(nodep, NodeExpr)->cloneTreePure(false),
                                     new AstConst{fl, AstConst::Null{}}};
                    // A handle nearer the default element is checked first
                    defaultNonNullp
                        = defaultNonNullp ? new AstLogAnd{fl, neqp, defaultNonNullp} : neqp;
                }
                if (nodep == atDefaultp) break;
            }
            if (defaultNonNullp && !existing) {
                defaultp
                    = new AstCond{fl, defaultNonNullp, defaultp, newIndexedDefaultp(exprp, selp)};
                defaultNonNullp = nullptr;
            }
        } else {
            defaultp = newIndexedDefaultp(exprp, selp);
        }
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        if (keyedDefault && defaultNonNullp) {
            // A read through the default element exists if its handles are not null
            VL_DO_DANGLING(pushDeletep(defaultp), defaultp);
            defaultp = newExistsTextp(fl, defaultNonNullp);
            defaultNonNullp = nullptr;
        } else if (keyedDefault) {
            VL_DO_DANGLING(pushDeletep(defaultp), defaultp);
            AstCMethodHard* const atDefaultp
                = new AstCMethodHard{fl, arrayp->cloneTreePure(false), VCMethod::ASSOC_AT_DEFAULT};
            atDefaultp->dtypeFrom(selp);
            defaultp = newExistsTextp(
                fl, new AstNeq{fl, atDefaultp, new AstConst{fl, AstConst::Null{}}});
        } else if (existing) {
            VL_DO_DANGLING(pushDeletep(defaultp), defaultp);
            defaultp = new AstConst{fl, AstConst::String{}, "#b0"};
        }
        if (defaultNonNullp) VL_DO_DANGLING(defaultNonNullp->deleteTree(), defaultNonNullp);
        if (selected) {
            AstNodeExpr* const otherwisep
                = existing   ? defaultp
                  : assocDtp ? getConstFormat(defaultp)
                             : VN_AS(iterateSubtreeReturnEdits(defaultp), NodeExpr);
            // The keys are the positions in order, but for an associative array, an array
            // declared high to low or an element that may be skipped
            const AstUnpackArrayDType* const udtypep
                = VN_CAST(arrayp->dtypep()->skipRefp(), UnpackArrayDType);
            const bool positional
                = !assocDtp && !nonNullp && (!udtypep || udtypep->declRange().ascending());
            AstNodeExpr* const argsp = new AstConst{fl, static_cast<uint32_t>(idxWidth)};
            argsp->addNext(new AstConst{fl, static_cast<uint32_t>(width)});
            argsp->addNext(new AstConst{fl, AstConst::BitTrue{}, positional});
            argsp->addNext(new AstConst{
                fl, AstConst::WidthedValue{}, 8,
                static_cast<uint32_t>(textNeeds(valueTextp) | textNeeds(otherwisep))});
            blockp->addStmtsp(
                newRandomizerCallp(fl, VCMethod::RANDOMIZER_TABLE_BEGIN, argsp)->makeStmt());
            // No element of an array through a null class handle exists (see editStateArraySel)
            AstNodeStmt* foreachp = new AstForeach{fl, headerp, bodyp};
            if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                foreachp = new AstIf{fl, handlesp, foreachp};
            }
            blockp->addStmtsp(foreachp);
            // Ended in the block, as a value the block builds may be another table's
            AstVar* const nameVarp = newTextVarp(selp);
            nameVarp->name(m_uniqueNames.get("__Vtable"));
            blockp->addDeclsp(nameVarp);
            AstCMethodHard* const endp
                = newRandomizerCallp(fl, VCMethod::RANDOMIZER_TABLE_END, otherwisep);
            endp->dtypeSetString();
            blockp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, nameVarp, VAccess::WRITE}, endp});
            return new AstSFormatF{
                fl, "%s", false,
                new AstExprStmt{fl, blockp, new AstVarRef{fl, nameVarp, VAccess::READ}}};
        }
        blockp->addDeclsp(textVarp);
        blockp->addDeclsp(outerVarp);
        for (AstVar* const varp : {textVarp, outerVarp}) {
            blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                            new AstConst{fl, AstConst::String{}, ""}});
        }
        // No element of an array through a null class handle exists (see newNullReadTextp)
        AstNodeStmt* foreachp = new AstForeach{fl, headerp, bodyp};
        if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
            foreachp = new AstIf{fl, handlesp, foreachp};
        }
        blockp->addStmtsp(foreachp);
        if (!baseName.empty()) {
            // An element not stored is out of range, so is not read
            VL_DO_DANGLING(pushDeletep(defaultp), defaultp);
            blockp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                new AstConcatN{fl,
                               new AstConcatN{fl, new AstVarRef{fl, outerVarp, VAccess::READ},
                                              new AstConst{fl, AstConst::String{}, baseName}},
                               new AstVarRef{fl, textVarp, VAccess::READ}}});
        } else {
            AstNodeExpr* const defaultTextp
                = assocDtp ? getConstFormat(defaultp)
                           : VN_AS(iterateSubtreeReturnEdits(defaultp), NodeExpr);
            // Elements not stored read the default
            const std::string sort = "(Array (_ BitVec " + cvtToStr(idxWidth) + ") (_ BitVec "
                                     + cvtToStr(width) + "))";
            blockp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                new AstConcatN{
                    fl,
                    new AstConcatN{fl,
                                   new AstConcatN{fl, new AstVarRef{fl, outerVarp, VAccess::READ},
                                                  new AstConst{fl, AstConst::String{},
                                                               "((as const " + sort + ") "}},
                                   new AstConcatN{fl, defaultTextp,
                                                  new AstConst{fl, AstConst::String{}, ")"}}},
                    new AstVarRef{fl, textVarp, VAccess::READ}}});
        }
        return new AstSFormatF{
            fl, "%s", false,
            new AstExprStmt{fl, blockp, new AstVarRef{fl, textVarp, VAccess::READ}}};
    }
    // SMT constant with the current value of a variable, an SMT array for an array, which is
    // the solver array 'smtName' with its elements stored but for an associative array
    AstNodeExpr* newStateFormatp(AstNodeExpr* varExprp, const std::string& smtName) {
        // A rand_mode(0) array selected by a random index needs all of its elements
        const AstNodeDType* const dtypep = varExprp->dtypep()->skipRefp();
        if (!dtypep->isNonPackedArray() || !dtypep->subDTypep()->skipRefp()->isIntegralOrPacked())
            return getConstFormat(varExprp);
        varExprp->user1(false);  // Read the elements as state
        // newIndexedArrayp replaces the index by each element's
        AstNodeExpr* const selp
            = newSel(varExprp->fileline(), varExprp, new AstConst{varExprp->fileline(), 0});
        // A key that does not exist reads the default, which only a constant array gives
        AstSFormatF* const arrayp = newIndexedArrayp(
            selp, selp, false, VN_IS(dtypep, AssocArrayDType) ? std::string{} : smtName);
        // varExprp may be the visited reference, which a global constraint keeps for later
        VL_DO_DANGLING(pushDeletep(selp), selp);
        return arrayp;
    }
    // Whether nodep reads through a class handle of the element selp selects, or that element
    static bool readsThroughHandle(AstNode* nodep, const AstNode* const selp) {
        for (; nodep != selp; nodep = nodep->op1p()) {
            UASSERT_OBJ(nodep, selp, "Element select not reached from the expression reading it");
            if (VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType)) return true;
        }
        return VN_IS(selp->dtypep()->skipRefp(), ClassRefDType);
    }
    // Replace an expression reading a non-random array through a random index
    bool editStateArraySel(AstNodeExpr* nodep) {
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked()) return false;
        AstNodeExpr* const selp = RandomizeUtil::randIndexSelp(nodep, isRandIndex);
        if (!selp) return false;
        AstSFormatF* const valuep = newIndexedArrayp(nodep, selp, true);
        // A member read through a null handle of an element, or of an element that does not
        // exist, has no value, so a comparison reading it requires the index to select an
        // element whose handles are not null, as for a rand array (see
        // lowerRandIndexedObjectMember). Elsewhere, where that cannot be required, as in the
        // condition of an implication or if, it reads zero.
        AstSFormatF* const existsp
            = m_inComparison && !m_inSoftItem && !m_objIndexRejectp && !m_inGuardCondition
                      && readsThroughHandle(nodep, selp)
                  ? newIndexedArrayp(nodep, selp, true, "", IndexedTable::EXISTS_OR_DEFAULT)
                  : nullptr;
        const int sortWidth = smtIndexWidth(selp);
        AstNodeExpr* const indexp = selIndexp(selp)->unlinkFrBack();
        // The offset into a fixed-size array is unsigned, even when computed as signed
        AstNodeExpr* const smtIndexp = newSmtIndexp(
            indexp, (VN_IS(selp, DynArraySel) || VN_IS(selp, QueueSel)) && indexp->isSigned(),
            sortWidth);
        // The value of the element at the index: a function of '?i' defined once per
        // randomize(), so that other reads of the array, e.g. in a foreach, add no text
        AstSFormatF* const newp = new AstSFormatF{nodep->fileline(), "(%s %s)", false, valuep};
        // The index formatted again for the validity, as its formatting may declare variables
        AstNodeExpr* const validIndexp = existsp ? smtIndexp->cloneTreePure(false) : nullptr;
        newp->addExprsp(VN_AS(iterateSubtreeReturnEdits(smtIndexp), NodeExpr));
        if (existsp) {
            AstSFormatF* const validp
                = new AstSFormatF{nodep->fileline(), "(= #b1 (%s %s))", false, existsp};
            validp->addExprsp(VN_AS(iterateSubtreeReturnEdits(validIndexp), NodeExpr));
            if (m_objIndexValidp) {
                AstSFormatF* const bothp
                    = new AstSFormatF{nodep->fileline(), "(and %s %s)", false, m_objIndexValidp};
                bothp->addExprsp(validp);
                m_objIndexValidp = bothp;
            } else {
                m_objIndexValidp = validp;
            }
        }
        // Nothing is read through a null class handle on the path to the array
        AstNodeExpr* const arrayp = VN_AS(selp, NodeSel)->fromp();
        AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp);
        AstNodeExpr* const nullTextp
            = handlesp ? newNullReadTextp(handlesp->cloneTreePure(false), arrayp, nodep->width())
                       : nullptr;
        const int width = nodep->width();
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        if (handlesp) editStateInRange(newp, handlesp, width, nullTextp);
        return true;
    }
    // Whether nodep, a comparison with null of the object a random index selects from an array
    // of class handles, is lowered to whether the index selects an object, from the table of
    // which elements are objects (see editStateArraySel); an element out of range reads as null
    // (IEEE 1800-2023 7.4.6)
    bool editRandIndexNullCheck(AstNodeBiop* const nodep) {
        if (!nodep->user1()) return false;
        const AstConst* const rConstp = VN_CAST(nodep->rhsp(), Const);
        const AstConst* const lConstp = VN_CAST(nodep->lhsp(), Const);
        AstNodeExpr* const handlep = rConstp && rConstp->num().isNull()   ? nodep->lhsp()
                                     : lConstp && lConstp->num().isNull() ? nodep->rhsp()
                                                                          : nullptr;
        if (!handlep || !VN_IS(handlep->dtypep()->skipRefp(), ClassRefDType)) return false;
        // The element itself, of an array not reached through a class handle
        AstNodeSel* const selp = VN_CAST(handlep, NodeSel);
        if (!selp || !isRandIndex(selp->bitp())) return false;
        if (AstNodeExpr* const handlesp = newHandlesNonNullp(selp->fromp())) {
            VL_DO_DANGLING(pushDeletep(handlesp), handlesp);
            return false;
        }
        FileLine* const fl = nodep->fileline();
        AstSFormatF* const existsp
            = newIndexedArrayp(handlep, selp, true, "", IndexedTable::EXISTS_OR_DEFAULT);
        AstNodeExpr* const indexp = selIndexp(selp)->cloneTreePure(false);
        // The offset into a fixed-size array is unsigned, even when computed as signed
        AstNodeExpr* const smtIndexp = newSmtIndexp(
            indexp, (VN_IS(selp, DynArraySel) || VN_IS(selp, QueueSel)) && indexp->isSigned(),
            smtIndexWidth(selp));
        AstSFormatF* const newp = new AstSFormatF{
            fl, VN_IS(nodep, Eq) ? "(__Vbv (= #b0 (%s %s)))" : "(__Vbv (= #b1 (%s %s)))", false,
            existsp};
        newp->addExprsp(VN_AS(iterateSubtreeReturnEdits(smtIndexp), NodeExpr));
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // Report a random index into a non-random array not read as an integral value
    void unsupportedStateArraySel(AstNodeExpr* selp) {
        selp->v3warn(E_UNSUPPORTED, "Unsupported: Randomized index into a non-random array "
                                    "selecting a non-integral value");
        selp->user1(false);
        editFormat(selp);
    }
    // The fields of the objects of an array are named by their index
    // (createWriteVarForClassFields), which a random index does not give before solving
    void unsupportedObjectRandIndex(AstNodeExpr* const selp) {
        selp->v3warn(E_UNSUPPORTED, "Unsupported: Randomized index into an array of class "
                                    "objects selecting a member.");
        selp->user1(false);
        editFormat(selp);
    }

    // Add registration regp of a variable reached through member objects, or of a foreign
    // static (memberRefp nullptr)
    // Whether every index into a fixed-size array on path pathp is within the array, or nullptr
    // if none can be outside it. An index out of range, as a constraint-foreach reads under a
    // false guard, gives no element, but the name formatted from it, of the index truncated to
    // the array's index width, may be that of an element that exists.
    static AstNodeExpr* newIndicesInRangep(AstNode* pathp) {
        AstNodeExpr* inRangep = nullptr;
        pathp->foreach([&](AstArraySel* selp) {
            const AstUnpackArrayDType* const arrayDtp
                = VN_CAST(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
            AstNodeExpr* const indexp = selp->bitp();
            if (!arrayDtp || VN_IS(indexp, Const)) return;
            const uint64_t elements = arrayDtp->elementsConst();
            if (indexp->width() < 64 && elements >= (uint64_t{1} << indexp->width())) return;
            FileLine* const fl = selp->fileline();
            AstNodeExpr* const ltp
                = new AstLt{fl, indexp->cloneTreePure(false),
                            new AstConst{fl, AstConst::WidthedValue{}, indexp->width(),
                                         static_cast<uint32_t>(elements)}};
            ltp->dtypeSetBit();
            inRangep = inRangep ? new AstLogAnd{fl, inRangep, ltp} : ltp;
        });
        return inRangep;
    }
    void addMemberRefRegistration(AstNodeStmt* regp, AstVar* const varp,
                                  AstMemberRef* const memberRefp, const std::string& smtName,
                                  const RandomizeMode& randMode, AstBegin* const initp) {
        // Not written back while the variable's own rand_mode (if randMode.usesMode) or a
        // handle on the path to it is off. Not registered through a null handle (IEEE
        // 1800-2023 18.4), and a registration made before is removed, as its object may be
        // gone. A static's rand_mode is held by its class, a member's by its object.
        FileLine* const fl = varp->fileline();
        const auto newGenCallp = [&](VCMethod method) {
            AstCMethodHard* const callp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
                method};
            callp->dtypeSetVoid();
            AstNodeExpr* const namep = m_nestedAccessp
                                           ? m_nestedAccessp->cloneName()
                                           : new AstSFormatF{fl, smtName, false, nullptr};
            callp->addPinsp(namep);
            return callp->makeStmt();
        };
        AstNodeExpr* activep
            = memberRefp ? newHandlesActivep(m_memberMap, memberRefp->fromp(), true, false)
                         : newStaticReachp(varp, memberRefp);
        AstNodeExpr* randModeArrayp = randMode.usesMode ? newStaticRandModeRefp(varp) : nullptr;
        if (randMode.usesMode && !randModeArrayp) {
            UASSERT_OBJ(!varp->lifetime().isStatic(), varp, "No static rand_mode array");
            UASSERT_OBJ(memberRefp, varp, "No member select for an object's rand_mode array");
            if (AstVar* const subRandModeVarp
                = RandModeVars::randModeVarp(VN_AS(varp->user2p(), NodeModule))) {
                AstMemberRef* const randModeRefp
                    = new AstMemberRef{fl, memberRefp->fromp()->cloneTree(false), subRandModeVarp};
                randModeRefp->dtypep(subRandModeVarp->dtypep());
                randModeArrayp = randModeRefp;
            }
        }
        if (randModeArrayp) {
            AstDynArraySel* const leafAtp
                = new AstDynArraySel{fl, randModeArrayp, new AstConst{fl, randMode.index}};
            leafAtp->dtypeSetUInt32();
            activep = activep ? new AstLogAnd{fl, activep, leafAtp}
                              : static_cast<AstNodeExpr*>(leafAtp);
        }
        if (activep) {
            regp->addNext(new AstIf{fl, activep,
                                    newGenCallp(VCMethod::RANDOMIZER_CLEAR_VAR_DISABLED),
                                    newGenCallp(VCMethod::RANDOMIZER_SET_VAR_DISABLED)});
        }
        if (AstNodeExpr* const nonNullp
            = memberRefp ? newHandlesActivep(m_memberMap, memberRefp->fromp(), false, true)
                         : nullptr) {
            regp = new AstIf{fl, nonNullp, regp, newGenCallp(VCMethod::RANDOMIZER_CLEAR_VAR)};
        }
        if (AstNodeExpr* const inRangep = memberRefp ? newIndicesInRangep(memberRefp) : nullptr) {
            regp = new AstIf{fl, inRangep, regp};
        }
        addRegistrationStmt(regp, initp);
    }

    // isStatic: a static randc variable of this class, whose cycle all its objects share
    void markRandc(AstVar* const varp, const std::string& smtName, AstBegin* const initp,
                   const bool isStatic) {
        addMarkStmt(isStatic ? VCMethod::RANDOMIZER_MARK_RANDC_STATIC
                             : VCMethod::RANDOMIZER_MARK_RANDC,
                    varp, smtName, initp);
    }
    // Register the kind of the variable varp registered as smtName, by method
    void addMarkStmt(const VCMethod method, AstVar* const varp, const std::string& smtName,
                     AstBegin* const initp) {
        AstCMethodHard* const markp = new AstCMethodHard{
            varp->fileline(),
            new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            method};
        markp->dtypeSetVoid();
        AstNodeExpr* const nameExprp
            = m_nestedAccessp ? m_nestedAccessp->cloneName()
                              : new AstSFormatF{varp->fileline(), smtName, false, nullptr};
        markp->addPinsp(nameExprp);
        addRegistrationStmt(markp->makeStmt(), initp);
    }

    AstNodeModule* getLeftmostVarModulep(AstMemberRef* const memberRefp,
                                         AstVar* const varp) const {
        if (memberRefp) {
            // For memberRefp, find the leftmost varref to get the class
            AstNode* leftMostNodep = memberRefp->fromp();
            while (AstMemberRef* const nestedMemberRefp = VN_CAST(leftMostNodep, MemberRef)) {
                leftMostNodep = nestedMemberRefp->fromp();
            }
            if (AstNodeVarRef* const rootVarRefp = VN_CAST(leftMostNodep, NodeVarRef)) {
                return VN_AS(rootVarRefp->varp()->user2p(), NodeModule);
            }
            return VN_AS(memberRefp->user2p(), NodeModule);
        }
        return VN_AS(varp->user2p(), NodeModule);
    }
    // For a foreign static, whether the randomized object reaches objects of its class
    AstNodeExpr* newStaticReachp(const AstVar* varp, const AstMemberRef* memberRefp) {
        if (memberRefp || !isForeignStatic(varp)) return nullptr;
        return m_staticReaches.newCallp(varp->fileline(), m_classp, VN_AS(varp->user2p(), Class));
    }
    // A static member of a class neither base nor derived of this class, e.g. of a rand
    // sub-object, so not of this object
    bool isForeignStatic(const AstVar* varp) const {
        return SmtUtil::isForeignStatic(m_classp, varp);
    }
    // The solver variable name of a variable referenced by itself, not as a member of an object
    std::string solverVarName(const AstNodeVarRef* refp) const {
        return isForeignStatic(refp->varp()) ? SmtUtil::foreignStaticName(refp->varp())
                                             : refp->name();
    }

    AstBegin* getInitp(AstVar* const varp, const bool memberrefOrStructSel,
                       AstNodeModule* const classp) const {
        if (m_inlineInitBlockp) return m_inlineInitBlockp;
        // Only this class's solver handles a foreign static; its own class still randomizes it
        if (!isForeignStatic(varp)) varp->user3(true);
        if (memberrefOrStructSel) {
            // Not in new(), as the selected object may not exist yet. In the setup of the
            // constraint, as every class solving the constraint runs it.
            UASSERT_OBJ(m_memberrefInitTaskp, varp, "No setup task for the constraint");
            return newInitBlockp(m_memberrefInitTaskp);
        } else {
            AstNodeFTask* const taskp = VN_AS(m_memberMap.findMember(classp, "new"), NodeFTask);
            UASSERT_OBJ(taskp, classp, "No new() in class");
            return newInitBlockp(taskp);
        }
        return nullptr;
    }

    // The instance field's mode is read from its selected object.
    AstNodeExpr* newMemberModep(AstVar* const varp, AstVar* const modeVarp,
                                AstNodeExpr* const elemReadp) const {
        const RandomizeMode mode = {.asUQuad = varp->user1()};
        if (!mode.usesMode) return nullptr;
        FileLine* const flp = elemReadp->fileline();
        UASSERT_OBJ(modeVarp, varp, "Field mode without a mode array");
        AstMemberRef* const arrayp = new AstMemberRef{flp, elemReadp->cloneTree(false), modeVarp};
        AstDynArraySel* const atp = new AstDynArraySel{flp, arrayp, new AstConst{flp, mode.index}};
        atp->dtypeSetUInt32();
        return atp;
    }

    void createWriteVarForClassFields(AstClass* const elemClassp, const std::string& smtName,
                                      AstVar* const iterVarp, const bool isUnpackedClassRefArray,
                                      AstNodeExpr* const arrayRefp, AstIf* const ifNonNullp,
                                      AstClassRefDType* elemClassRefDtp,
                                      AstNodeExpr* const activep, AstNodeExpr* const elemReadp) {
        FileLine* const fl = arrayRefp->fileline();
        const std::string idxFmt
            = isUnpackedClassRefArray ? "%0x" : keyHexFormat(iterVarp->dtypep()->skipRefp());
        AstNodeStmt* enablesp = nullptr;  // While activep, written back
        AstNodeStmt* disablesp = nullptr;  // Otherwise not
        AstNodeStmt* fieldModesp = nullptr;  // Then by the mode of each field
        // Resolve the hierarchy-owned instance mode array once, not once per field.
        AstVar* const modeVarp = RandModeVars::randModeVarp(elemClassp);

        // Register memberVarp, a scalar field, or if isArray an array of values (see
        // V3Randomize::isSolverElemArray), of the elements
        const auto registerField = [&](AstVar* const memberVarp, bool isArray) {
            const AstNodeDType* const memberDtp = memberVarp->dtypep()->skipRefp();
            const int memberWidth
                = isArray ? memberDtp->subDTypep()->skipRefp()->width() : memberDtp->width();
            const uint32_t dimension = isArray ? memberDtp->dimensions(false).second : 0;

            AstNodeExpr* const arrayWrRefp = arrayRefp->cloneTree(false);
            if (AstVarRef* const varRefp = VN_CAST(arrayWrRefp, VarRef)) {
                varRefp->access(VAccess::WRITE);
            } else {
                VN_AS(arrayWrRefp, MemberRef)->access(VAccess::WRITE);
            }
            AstNodeExpr* const atWritep
                = newSel(fl, arrayWrRefp, new AstVarRef{fl, iterVarp, VAccess::READ});
            atWritep->dtypep(elemClassRefDtp);
            AstMemberRef* const memberRefp = new AstMemberRef{fl, atWritep, memberVarp};

            AstCMethodHard* const writeVarp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_WRITE_VAR};
            writeVarp->dtypeSetVoid();
            writeVarp->addPinsp(memberRefp);
            writeVarp->addPinsp(
                new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(memberWidth)});
            AstSFormatF* const namep
                = new AstSFormatF{fl, smtName + "." + idxFmt + "." + memberVarp->name(), false,
                                  newKeyp(new AstVarRef{fl, iterVarp, VAccess::READ})};
            if (activep) {
                AstCMethodHard* const enablep = new AstCMethodHard{
                    fl, writeVarp->fromp()->cloneTree(false),
                    VCMethod::RANDOMIZER_CLEAR_VAR_DISABLED, namep->cloneTree(false)};
                enablep->dtypeSetVoid();
                AstCMethodHard* const disablep = enablep->cloneTree(false);
                disablep->method(VCMethod::RANDOMIZER_SET_VAR_DISABLED);
                enablesp = AstNode::addNext(enablesp, enablep->makeStmt());
                disablesp = AstNode::addNext(disablesp, disablep->makeStmt());
            }
            writeVarp->addPinsp(namep);
            writeVarp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, uint64_t{dimension}});
            ifNonNullp->addThensp(writeVarp->makeStmt());
            // A randc field cycles in each object (IEEE 1800-2023 18.4.2)
            if (memberVarp->isRandC()) {
                AstCMethodHard* const markp
                    = new AstCMethodHard{fl, writeVarp->fromp()->cloneTree(false),
                                         VCMethod::RANDOMIZER_MARK_RANDC, namep->cloneTree(false)};
                markp->dtypeSetVoid();
                ifNonNullp->addThensp(markp->makeStmt());
            }
            // Only instance scalar/packed leaves have a per-object bit-vector value to pin.
            // Keep the existing static and structured-field registration protocols unchanged.
            AstNodeExpr* const modep
                = !memberVarp->lifetime().isStatic()
                          && (isArray || memberVarp->dtypep()->skipRefp()->isIntegralOrPacked())
                      ? newMemberModep(memberVarp, modeVarp, elemReadp)
                      : nullptr;
            if (modep) {
                AstCMethodHard* const disablep = new AstCMethodHard{
                    fl, writeVarp->fromp()->cloneTree(false),
                    VCMethod::RANDOMIZER_SET_VAR_DISABLED, namep->cloneTree(false)};
                disablep->dtypeSetVoid();
                // Enabled only where the array is active, set before (activep)
                AstNodeStmt* enablep = nullptr;
                if (!activep) {
                    AstCMethodHard* const clearp = disablep->cloneTree(false);
                    clearp->method(VCMethod::RANDOMIZER_CLEAR_VAR_DISABLED);
                    enablep = clearp->makeStmt();
                }
                // The frozen scalar remains a solver symbol, pinned to its current value; a
                // frozen array, each element of it, at its position in each dimension, as the
                // solver indexes it
                std::vector<AstVar*> kVarps;
                AstNodeExpr* const valuep
                    = new AstMemberRef{fl, elemReadp->cloneTree(false), memberVarp};
                AstNodeExpr* argsp = namep->cloneTree(false);
                std::string pinFmt = "%s";
                if (isArray) {
                    for (const AstNodeDType* dimDtp = memberDtp; VN_IS(dimDtp, UnpackArrayDType);
                         dimDtp = dimDtp->subDTypep()->skipRefp()) {
                        AstVar* const kVarp
                            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vk"),
                                         memberVarp->findUInt32DType()};
                        kVarps.push_back(kVarp);
                        argsp = AstNode::addNext(
                            argsp, RandomizeUtil::newElemOffsetp(
                                       fl, dimDtp, new AstVarRef{fl, kVarp, VAccess::READ}));
                        pinFmt = "(select " + pinFmt + " #x%8x)";
                    }
                    argsp = AstNode::addNext(
                        argsp, getConstFormat(RandomizeUtil::newElemSelp(fl, valuep, kVarps)));
                } else {
                    argsp = AstNode::addNext(argsp, getConstFormat(valuep));
                }
                AstSFormatF* const pinTextp
                    = new AstSFormatF{fl, "(__Vbv (= " + pinFmt + " %s))", false, argsp};
                AstCMethodHard* const pinp = new AstCMethodHard{
                    fl, writeVarp->fromp()->cloneTree(false), VCMethod::RANDOMIZER_HARD, pinTextp};
                // Runtime-formatted names are not borrowed as constraint-name pointers.
                pinp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
                // Every hard pin needs a line record to keep unsat-core indexes aligned.
                FileLine* const pinFlp = memberVarp->fileline();
                pinp->addPinsp(
                    new AstCExpr{pinFlp, AstCExpr::Pure{}, "\"" + pinFlp->filename() + "\""});
                pinp->addPinsp(new AstConst{pinFlp, static_cast<uint32_t>(pinFlp->lineno())});
                pinp->addPinsp(new AstCExpr{pinFlp, AstCExpr::Pure{}, "\"\""});
                pinp->addPinsp(new AstConst{pinFlp, 0U});  // Implicit
                pinp->dtypeSetVoid();
                AstNodeStmt* const frozenp = disablep->makeStmt();
                if (isArray) {
                    // In a block, so the loop variables are moved out of the enclosing 'if'
                    AstVar* loopVarsp = nullptr;
                    for (AstVar* const kVarp : kVarps)
                        loopVarsp = AstNode::addNext(loopVarsp, kVarp);
                    frozenp->addNext(new AstBegin{
                        fl, m_uniqueNames.get("__VrandBlock"),
                        new AstForeach{
                            fl,
                            new AstForeachHeader{
                                fl, new AstMemberRef{fl, elemReadp->cloneTree(false), memberVarp},
                                loopVarsp},
                            pinp->makeStmt()},
                        false});
                } else {
                    frozenp->addNext(pinp->makeStmt());
                }
                fieldModesp
                    = AstNode::addNext(fieldModesp, new AstIf{fl, modep, enablep, frozenp});
            }
        };
        foreachSolverElemField(
            elemClassp, [&](AstVar* const memberVarp) { registerField(memberVarp, false); });
        // The fixed-size arrays of values of the objects that a constraint reads, by their
        // elements (see V3Randomize::isSolverElemArray); others keep their values, which the
        // solve reads, or are randomized as basic values
        for (const AstClass* cp = elemClassp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (AstNode* const mnodep : cp->memberspList()) {
                AstVar* const memberVarp = VN_CAST(mnodep, Var);
                if (memberVarp && memberVarp->rand().isRandomizable()
                    && !memberVarp->lifetime().isStatic()
                    && V3Randomize::isSolverElemArray(memberVarp->dtypep()) && m_constraintReadps
                    && m_constraintReadps->count(memberVarp)) {
                    registerField(memberVarp, true);
                }
            }
        }
        // The static members of the objects, one variable for all of them, registered as a
        // static member of another class, when an object of the class is not null
        for (const AstClass* cp = elemClassp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (AstNode* const mnodep : cp->memberspList()) {
                AstVar* const memberVarp = VN_CAST(mnodep, Var);
                if (!memberVarp || !memberVarp->rand().isRandomizable()
                    || !memberVarp->lifetime().isStatic()) {
                    continue;
                }
                const AstNodeDType* const memberDtp = memberVarp->dtypep()->skipRefp();
                if (VN_IS(memberDtp, ClassRefDType) || memberDtp->isNonPackedArray()
                    || !isForeignStatic(memberVarp)) {
                    continue;
                }
                AstNodeModule* const ownerp = VN_AS(memberVarp->user2p(), NodeModule);
                AstBegin* const regp = new AstBegin{fl, "", nullptr, true};
                const RandomizeMode randMode = {.asUQuad = memberVarp->user1()};
                createSolverVarHandle(memberVarp, false, false, true, randMode, nullptr,
                                      SmtUtil::foreignStaticName(memberVarp), ownerp, ownerp,
                                      regp);
                ifNonNullp->addThensp(regp);
            }
        }
        // The fields of the objects of an inactive array are not written back
        if (enablesp) {
            ifNonNullp->addThensp(new AstIf{fl, activep->cloneTree(false), enablesp, disablesp});
        }
        // Nor are those whose mode is off, which keep their values: enabled only if both
        if (fieldModesp) ifNonNullp->addThensp(fieldModesp);
    }

    // A path through member objects of an object of a one-dimensional handle array of this
    // class, e.g. 'arr[i].obj.x', registers the array too, once in each constraint setup and
    // before the path. The first registration of the array in a randomize() clears the
    // registrations through its objects made before it (see clear_elem_vars), so one made by
    // an earlier setup naming the array only through such a path would be lost. An inline
    // constraint's registrations are all in its own randomize(), after the class's setups.
    void registerPathArray(const AstMemberRef* memberRefp) {
        if (m_inlineInitBlockp) return;
        const AstNodeExpr* exprp = memberRefp;
        while (const AstMemberRef* const selp = VN_CAST(exprp, MemberRef)) exprp = selp->fromp();
        const AstNodeExpr* arrExprp = nullptr;
        if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
            arrExprp = selp->fromp();
        } else if (const AstDynArraySel* const selp = VN_CAST(exprp, DynArraySel)) {
            arrExprp = selp->fromp();
        } else if (const AstQueueSel* const selp = VN_CAST(exprp, QueueSel)) {
            arrExprp = selp->fromp();
        }
        const AstVarRef* const arrRefp = VN_CAST(arrExprp, VarRef);
        if (!arrRefp || exprp == memberRefp->fromp()) return;
        AstVar* const arrVarp = arrRefp->varp();
        AstNodeDType* const arrDtp = arrVarp->dtypep()->skipRefp();
        AstClassRefDType* const elemDtp = VN_CAST(arrDtp->subDTypep()->skipRefp(), ClassRefDType);
        if (!elemDtp || !arrVarp->rand().isRandomizable()) return;
        const std::string smtName = SmtUtil::smtSymbol(solverVarName(arrRefp));
        if (!m_setupWrittenVars.insert(smtName).second) return;
        m_writtenVars.insert(smtName);
        AstVarRef* const refp = new AstVarRef{
            arrRefp->fileline(), VN_AS(arrVarp->user2p(), NodeModule), arrVarp, VAccess::READ};
        refp->classOrPackagep(arrRefp->classOrPackagep());
        // Its objects are still basic-randomized unless a constraint selects their own fields,
        // as their member objects' fields this path does not select may not be registered
        createSolverArrayHandle(arrVarp, elemDtp, refp, VN_IS(arrDtp, UnpackArrayDType), smtName,
                                false);
    }
    void createSolverArrayHandle(AstVar* const varp, AstClassRefDType* elemClassRefDtp,
                                 AstNodeExpr* const arrayRefp, const bool isUnpackedClassRefArray,
                                 const std::string& smtName, const bool solved = true) {
        // arrayRefp is the array of this or of a member object, consumed
        FileLine* const fl = varp->fileline();
        AstClass* const elemClassp = elemClassRefDtp->classp();

        AstVar* const iterVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vi"),
                                            varp->findUInt32DType()};
        iterVarp->funcLocal(true);
        iterVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        // Associative array elements are reached by key, walked with first()/next()
        AstAssocArrayDType* const assocDtp = VN_CAST(varp->dtypep()->skipRefp(), AssocArrayDType);
        AstVar* const idxVarp = assocDtp
                                    ? new AstVar{fl, VVarType::BLOCKTEMP,
                                                 m_uniqueNames.get("__Vk"), assocDtp->keyDTypep()}
                                    : iterVarp;

        // Registered at each randomize(), as the array may hold other objects, after its
        // previous registration is cleared
        AstCMethodHard* const clearp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_CLEAR_ELEM_VARS,
            new AstCExpr{fl, AstCExpr::Pure{}, "\"" + smtName + "\""}};
        clearp->dtypeSetBit();
        AstNodeStmt* stmtsp
            = new AstAssign{fl, new AstVarRef{fl, iterVarp, VAccess::WRITE}, new AstConst{fl, 0}};

        AstNodeExpr* sizep;
        if (isUnpackedClassRefArray) {
            const int arraySize
                = VN_AS(varp->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
            sizep = new AstConst{fl, static_cast<uint32_t>(arraySize)};
        } else {
            AstCMethodHard* const dynSizep
                = new AstCMethodHard{fl, arrayRefp->cloneTree(false), VCMethod::DYN_SIZE, nullptr};
            dynSizep->dtypeSetUInt32();
            sizep = dynSizep;
        }

        AstLoop* const loopp = new AstLoop{fl};
        stmtsp->addNext(loopp);
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp, new AstLt{fl, new AstVarRef{fl, iterVarp, VAccess::READ}, sizep}});

        AstNodeExpr* const arrayReadRefp = arrayRefp->cloneTree(false);
        AstNodeExpr* const atReadp
            = newSel(fl, arrayReadRefp, new AstVarRef{fl, idxVarp, VAccess::READ});
        atReadp->dtypep(elemClassRefDtp);
        AstIf* const ifNonNullp
            = new AstIf{fl, new AstNeq{fl, atReadp, new AstConst{fl, AstConst::Null{}}}, nullptr};
        loopp->addStmtsp(ifNonNullp);

        AstNodeExpr* const activep = newHandlesActivep(m_memberMap, arrayReadRefp, true, false);
        createWriteVarForClassFields(elemClassp, smtName, idxVarp, isUnpackedClassRefArray,
                                     arrayRefp, ifNonNullp, elemClassRefDtp, activep, atReadp);
        if (activep) VL_DO_DANGLING(activep->deleteTree(), activep);

        loopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, iterVarp, VAccess::WRITE},
            new AstAdd{fl, new AstConst{fl, 1}, new AstVarRef{fl, iterVarp, VAccess::READ}}});

        // Not basic-randomized, unless the array is of a member object, which may also be
        // randomized on its own
        if (solved && VN_IS(arrayRefp, VarRef)) varp->user3(true);
        // Not through a null member object
        AstNodeExpr* const nonNullp = newHandlesActivep(m_memberMap, arrayRefp, false, true);
        VL_DO_DANGLING(arrayRefp->deleteTree(), arrayRefp);
        AstBegin* initp = m_inlineInitBlockp;
        if (!initp) {
            UASSERT_OBJ(m_memberrefInitTaskp, varp, "No randomize() to register array in");
            initp = newInitBlockp(m_memberrefInitTaskp);
        }
        // At the beginning, so declared before referenced
        initp->addDeclsp(iterVarp);
        if (assocDtp) {
            idxVarp->funcLocal(true);
            initp->addDeclsp(idxVarp);
            AstCMethodHard* const firstp
                = new AstCMethodHard{fl, arrayReadRefp->cloneTree(false), VCMethod::ASSOC_FIRST,
                                     new AstVarRef{fl, idxVarp, VAccess::READWRITE}};
            firstp->dtypeSetInt();
            AstCMethodHard* const nextp = firstp->cloneTree(false);
            nextp->method(VCMethod::ASSOC_NEXT);
            AstNodeStmt* const firstStmtp = firstp->makeStmt();
            stmtsp = AstNode::addNext(firstStmtp, stmtsp);
            loopp->addStmtsp(nextp->makeStmt());
        }
        initp->addStmtsp(
            new AstIf{fl, clearp, nonNullp ? new AstIf{fl, nonNullp, stmtsp} : stmtsp});
    }

    void createSolverVarHandle(AstVar* const varp, const bool structSelOrCMeth,
                               const bool isGlobalConstrained, const bool foreignStatic,
                               const RandomizeMode randMode, AstMemberRef* const memberRefp,
                               const std::string& smtName, AstNodeModule* const classOrPackagep,
                               AstNodeModule* const classp, AstBegin* const initp) {
        uint32_t unpackedDims = 0;
        if (varp->dtypeSkipRefp()->isNonPackedArray()) {
            unpackedDims = varp->dtypep()->dimensions(false).second;
        }
        if (VN_IS(varp->dtypeSkipRefp(), StructDType)
            && !VN_AS(varp->dtypeSkipRefp(), StructDType)->packed()) {
            markStructConstrainedRandRecurse(varp->dtypeSkipRefp());
            unpackedDims = 1;
        }
        AstCMethodHard* const methodp = new AstCMethodHard{
            varp->fileline(),
            new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            VCMethod::RANDOMIZER_WRITE_VAR};
        methodp->dtypeSetVoid();
        if (memberRefp) {
            methodp->addPinsp(memberRefp);
        } else {
            AstVarRef* const varRefp
                = new AstVarRef{varp->fileline(), classp, varp, VAccess::WRITE};
            varRefp->classOrPackagep(classOrPackagep);
            methodp->addPinsp(varRefp);
        }
        const size_t width = RandomizeUtil::arrayElementDTypep(varp->dtypep())->width();
        methodp->addPinsp(new AstConst{varp->fileline(), AstConst::Unsized64{}, width});
        AstNodeExpr* const varnamep = new AstCExpr{varp->fileline(), AstCExpr::Pure{},
                                                   "\"" + smtName + "\"", varp->width()};
        varnamep->dtypep(varp->dtypep());
        methodp->addPinsp(varnamep);
        methodp->addPinsp(
            new AstConst{varp->dtypep()->fileline(), AstConst::Unsized64{}, unpackedDims});
        // The rand_mode of a globalConstrained sub-object member or of a foreign
        // static is not in this generator's rand_mode arrays
        const bool foreignMode = (isGlobalConstrained && memberRefp) || foreignStatic;
        if (randMode.usesMode && !foreignMode) {
            methodp->addPinsp(
                new AstConst{varp->fileline(), AstConst::Unsized64{}, randMode.index});
        }
        // For globalConstrained sub-object members and foreign statics with rand_mode:
        // Always call write_var (keeps variable in solver for constraint
        // evaluation), but toggle disabled state so the solver skips
        // write-back when rand_mode is off.
        if (memberRefp || foreignStatic) {
            addMemberRefRegistration(methodp->makeStmt(), varp, memberRefp, smtName,
                                     foreignMode ? randMode : RandomizeMode{}, initp);
        } else {
            initp->addStmtsp(methodp->makeStmt());
            if (varp->solverScalar()) {
                // Declared element by element, see SolverScalarArrayVisitor
                AstCMethodHard* const markp = new AstCMethodHard{
                    varp->fileline(),
                    new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                                  VAccess::READWRITE},
                    VCMethod::RANDOMIZER_MARK_SCALAR,
                    new AstConst{varp->fileline(), AstConst::String{}, smtName}};
                markp->dtypeSetVoid();
                initp->addStmtsp(markp->makeStmt());
            }
        }
        if (varp->lifetime().isStatic() && randMode.usesMode) {
            AstCMethodHard* const markp = new AstCMethodHard{
                varp->fileline(),
                new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                              VAccess::READWRITE},
                VCMethod::RANDOMIZER_MARK_VAR_STATIC};
            AstNodeExpr* const namep = new AstCExpr{varp->fileline(), AstCExpr::Pure{},
                                                    "\"" + smtName + "\"", varp->width()};
            namep->dtypep(varp->dtypep());
            markp->addPinsp(namep);
            markp->dtypeSetVoid();
            initp->addStmtsp(markp->makeStmt());
        }
        // If randc, also emit markRandc() for cyclic tracking
        if (varp->isRandC()) {
            markRandc(varp, smtName, initp,
                      varp->lifetime().isStatic() && !foreignStatic && !memberRefp);
        }
        // A solve of array sizes sets them alone
        if (varp->isRandSizeVar()) {
            addMarkStmt(VCMethod::RANDOMIZER_MARK_SIZE_VAR, varp, smtName, initp);
        }
    }

    // Text exprp of the size variable of an array of the member object memberRefp selects from:
    // through a null handle, a read of the array's size (see newNullCheckedReadp)
    AstNodeExpr* newNullCheckedSizep(AstMemberRef* memberRefp, AstNodeExpr* exprp) {
        const AstVar* arrVarp = nullptr;  // Named by the read, if found
        for (const auto& arrSize : m_memberSizeVars)
            if (arrSize.second == memberRefp->varp()) arrVarp = arrSize.first;
        return newNullCheckedReadp(
            memberRefp, newHandlesActivep(m_memberMap, memberRefp->fromp(), false, true), exprp,
            arrVarp);
    }
    // If varp is the size variable of a static array, the array's current size: its size where
    // the array is not randomized, no object of its class being reached, rather than a value of
    // the variable's own, which may be stale from an earlier solve; else nullptr
    static AstNodeExpr* newFollowedSizep(const AstVar* varp) {
        if (!varp->isRandSizeVar() || !varp->lifetime().isStatic()) return nullptr;
        AstClass* const classp = VN_CAST(varp->user2p(), Class);
        if (!classp) return nullptr;
        for (AstNode* memberp = classp->membersp(); memberp; memberp = memberp->nextp()) {
            AstVar* const arrVarp = VN_CAST(memberp, Var);
            if (!arrVarp || arrVarp->user4p() != varp) continue;
            AstVarRef* const arrRefp
                = new AstVarRef{varp->fileline(), classp, arrVarp, VAccess::READ};
            arrRefp->classOrPackagep(classp);
            AstCMethodHard* const sizep
                = new AstCMethodHard{varp->fileline(), arrRefp, VCMethod::DYN_SIZE};
            sizep->dtypeFrom(varp);
            return sizep;
        }
        return nullptr;
    }
    AstNodeExpr* createVarExprp(AstNodeVarRef* nodep, const RandomizeMode randMode,
                                const std::string& smtName, const bool isGlobalConstrained,
                                AstMemberRef* memberRefp, AstVar* const varp) {
        // Use AstSFormatF (not AstConst{String}) to prevent editFormat/V3Const
        // from reformatting the SMT variable name into a hex literal
        AstNodeExpr* exprp = new AstSFormatF{
            nodep->fileline(), m_nestedAccessp ? nodep->name() : smtName, false, nullptr};
        // A variable of the object of an inactive handle is a state variable. The objects of
        // a handle array are checked where their fields are selected.
        // rand_mode() only affects rand variables, so not the size variable of an array of
        // the object, which is pinned instead.
        const bool classHandleArray = RandomizeUtil::isClassHandleArray(varp);
        AstNodeExpr* const handlesActivep
            = memberRefp && !classHandleArray && varp->rand().isRandomizable()
                  ? newHandlesActivep(m_memberMap, memberRefp->fromp(), true, false)
                  : newStaticReachp(varp, memberRefp);
        if ((!randMode.usesMode || classHandleArray) && !handlesActivep) {
            // Global constraints keep nodep alive for write_var processing
            if (!isGlobalConstrained) VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return memberRefp && varp->isRandSizeVar() ? newNullCheckedSizep(memberRefp, exprp)
                                                       : exprp;
        }

        // Get const format, using memberRefp if available for correct width/value. The size
        // variable of a static array not randomized follows the array (see newFollowedSizep).
        AstNodeExpr* const followedSizep = memberRefp ? nullptr : newFollowedSizep(varp);
        AstNodeExpr* constFormatp
            = followedSizep ? getConstFormat(followedSizep)
                            : newStateFormatp(memberRefp ? memberRefp->cloneTree(false)
                                                         : static_cast<AstNodeExpr*>(nodep),
                                              m_nestedAccessp ? std::string{} : smtName);
        if (followedSizep && !isGlobalConstrained) pushDeletep(nodep);
        // Then nodep is not in the expression; a global constraint keeps it for write_var
        // processing
        if (memberRefp && !isGlobalConstrained) pushDeletep(nodep);
        if (!randMode.usesMode) {
            exprp = new AstCond{varp->fileline(), handlesActivep, exprp, constFormatp};
            exprp->user1(true);  // Mark as formatted
            return exprp;
        }

        AstNodeExpr* const onp = newRandModeOnp(nodep, randMode, memberRefp, varp);
        AstNodeExpr* const condp
            = handlesActivep ? new AstLogAnd{varp->fileline(), onp, handlesActivep} : onp;
        exprp = new AstCond{varp->fileline(), condp, exprp, constFormatp};
        exprp->user1(true);  // Mark as formatted
        return exprp;
    }
    // Read of whether the rand_mode() of variable varp, of the object memberRefp selects it
    // from if any, is on
    AstNodeExpr* newRandModeOnp(const AstNode* nodep, const RandomizeMode randMode,
                                AstMemberRef* memberRefp, AstVar* const varp) {
        // Static rand vars route through the var's owning class's static array
        // (may differ from m_classp when the rand var lives in a sub-object).
        AstNodeExpr* randModeAccessp = newStaticRandModeRefp(varp);
        if (!randModeAccessp && memberRefp) {
            AstNodeModule* const varClassp = VN_AS(varp->user2p(), NodeModule);
            AstVar* const effectiveRandModeVarp = RandModeVars::randModeVarp(varClassp);
            if (effectiveRandModeVarp) {
                // Member's class has randmode, use it
                AstNodeExpr* parentAccessp = memberRefp->fromp()->cloneTree(false);
                AstMemberRef* randModeRefp
                    = new AstMemberRef{varp->fileline(), parentAccessp, effectiveRandModeVarp};
                randModeRefp->dtypep(effectiveRandModeVarp->dtypep());
                randModeAccessp = randModeRefp;
            } else {
                // Member's class has no randmode, use current scope's randmode
                UASSERT_OBJ(m_randModeVarp, nodep, "No m_randModeVarp");
                randModeAccessp
                    = new AstVarRef{varp->fileline(), VN_AS(m_randModeVarp->user2p(), NodeModule),
                                    m_randModeVarp, VAccess::READ};
            }
        } else if (!randModeAccessp) {
            UASSERT_OBJ(m_randModeVarp, nodep, "No m_randModeVarp");
            randModeAccessp
                = new AstVarRef{varp->fileline(), VN_AS(m_randModeVarp->user2p(), NodeModule),
                                m_randModeVarp, VAccess::READ};
        }
        AstDynArraySel* const atp = new AstDynArraySel{
            nodep->fileline(), randModeAccessp, new AstConst{nodep->fileline(), randMode.index}};
        atp->dtypeSetUInt32();
        // On through a null handle on the path of a member, so the name, which reads nothing,
        // is chosen, as the text is formatted before the check of the handles around it
        if (AstNodeExpr* const handlesp = memberRefp ? newHandlesNonNullp(memberRefp) : nullptr) {
            return new AstLogOr{varp->fileline(), new AstLogNot{varp->fileline(), handlesp}, atp};
        }
        return atp;
    }
    // Split the select nodep of an integral element by the random index indexp, from the array
    // fromp, whose rand_mode() can be off: then read as state, by a lookup of its elements,
    // which solvers handle much faster than an array term. Return whether split.
    bool editHeldArraySel(AstNodeExpr* nodep, AstNodeExpr* fromp, const AstNodeExpr* indexp) {
        if (nodep == m_heldSelp || m_structSel || m_nestedAccessp || !fromp->user1()) {
            return false;
        }
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked() || !isRandIndex(indexp)) {
            return false;
        }
        AstMemberRef* const memberRefp = VN_CAST(fromp, MemberRef);
        const AstNodeVarRef* const varRefp = VN_CAST(fromp, NodeVarRef);
        if (!(memberRefp && VN_IS(memberRefp->fromp(), NodeVarRef)) && !varRefp) return false;
        AstVar* const varp = memberRefp ? memberRefp->varp() : varRefp->varp();
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        if (!randMode.usesMode) return false;
        FileLine* const fl = nodep->fileline();
        // While off, the array is read as state, so the constraint names it only while it is
        // solved: the runtime may leave it out of a solve while off (see markHeldLookup), unless
        // a randc cycle or another read of it names it
        const std::string smtName = memberRefp ? buildMemberPath(memberRefp) : varRefp->name();
        if (!varp->isRandC()) {
            // Not yet handled in constraints for getInitp(): the read below registers the array
            const bool handled = varp->user3();
            AstBegin* const initp
                = getInitp(varp, memberRefp, getLeftmostVarModulep(memberRefp, varp));
            varp->user3(handled);
            addMarkStmt(VCMethod::RANDOMIZER_MARK_HELD_LOOKUP, varp, smtName, initp);
        }
        const bool listed = !m_constraintVarsp || m_constraintVarsp->count(smtName);
        AstNodeExpr* const onp = newRandModeOnp(nodep, randMode, memberRefp, varp);
        AstNodeExpr* const heldp = nodep->cloneTree(false);
        VNRelinker handle;
        nodep->unlinkFrBack(&handle);
        AstCond* const condp = new AstCond{fl, onp, nodep, heldp};
        condp->user1(true);  // Mark as formatted
        handle.relink(condp);
        // Its elements, read as state
        AstNodeExpr* const heldFromp = VN_AS(heldp, NodeSel)->fromp();
        heldFromp->user1(false);
        const bool edited = editStateArraySel(heldp);
        UASSERT_OBJ(edited, nodep, "Held array select not read as state");
        VL_RESTORER(m_heldSelp);
        m_heldSelp = nodep;
        iterate(nodep);
        condp->dtypeSetString();  // Of its formatted arms
        if (!listed && !varp->isRandC()) m_constraintVarsp->erase(smtName);
        return true;
    }

    // Whether selp is the member select of a variable captured by captureRefByThis()
    static bool isCapturedThisSel(const AstMemberRef* selp) {
        return VN_IS(selp->fromp(), VarRef)
               && selp->fromp()->user1()  // Depending on a randomized variable
               && selp->user2p()  // Pointer to containing module
               && VN_AS(selp->user2p(), NodeModule) == selp->varp()->user2p();
    }

    // Element of a dynamic array or queue, counted from the front
    void visitElementSel(AstNodeSel* nodep) {
        if (editStateElementRead(nodep)) return;
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();
        if (nodep->bitp() == m_freshIndexp) {
            // The fresh index of an array 'inside', already an SMT term (see newFreshInsidep)
            iterateAndNextNull(nodep->fromp());
            nodep->replaceWith(createSolverArrDerefp(fl, nodep->fromp()->unlinkFrBack(),
                                                     nodep->bitp()->unlinkFrBack()));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }

        addStringNamePart(nodep->bitp(), "%x");
        const bool indexIsRand = isRandIndexOf(nodep->bitp(), nodep->fromp());
        // An index of a solved size is known only after the setup of the constraints
        if ((indexIsRand || isSizeIndex(nodep->bitp())) && m_structSel && nodep->fromp()->user1()
            && VN_IS(RandomizeUtil::arrayElementDTypep(nodep->dtypep()), ClassRefDType)) {
            unsupportedObjectRandIndex(nodep);
            return;
        }
        if (editHeldArraySel(nodep, nodep->fromp(), nodep->bitp())) return;
        if (nodep->fromp()->user1()) {
            // An element a foreach selects is of the array as it is when the constraints are
            // set up, so constrains the size solve only where that keeps the size (see
            // gateOnCurrentSize)
            if (nodep->bitp()->exists([&](const AstVarRef* refp) {
                    return m_foreachIdxVars.count(refp->varp()) != 0;
                })) {
                gateOnCurrentSize(nodep->fromp());
            }
            // Queue/dynamic element: pre-edit clone for the rand_mode hoist, non-rand index
            // only. A std::randomize() with-clause argument carries no rand qualifier of its
            // own but is still part of the solve.
            {
                const AstNode* const basep = nodep->baseFromp(true);
                if (basep->name() == "__Vthis"
                    && VN_AS(basep->backp(), MemberRef)->varp()->isRand()) {
                    nodep->fromp()->v3warn(E_UNSUPPORTED,
                                           "Unsupported: Complex expression captured from "
                                           "current scope with randomized variable");
                    return;
                }
            }
            AstNodeExpr* const origp = indexIsRand ? nullptr : nodep->cloneTree(false);
            const AstVarRef* const baseRefp
                = m_structSel ? VN_CAST(nodep->fromp()->baseFromp(true), VarRef) : nullptr;
            if (baseRefp && !m_stagingField && VN_IS(nodep->bitp(), Const)
                && VN_IS(baseRefp->varp()->dtypep()->skipRefp(), DynArrayDType)
                && m_prepareConstrainedArraysp) {
                AstNodeExpr* const indexp = nodep->bitp()->cloneTreePure(false);
                AstNodeExpr* const arrayp = nodep->fromp()->cloneTreePure(false);
                AstCMethodHard* const currentSizep
                    = new AstCMethodHard{fl, arrayp->cloneTreePure(false), VCMethod::DYN_SIZE};
                currentSizep->dtypeSetInt();
                AstNodeExpr* const inRangeRequiredp = new AstLogAnd{
                    fl,
                    new AstLteS{fl, new AstConst{fl, AstConst::WidthedValue{}, indexp->width(), 0},
                                indexp->cloneTreePure(false)},
                    new AstGteS{fl, indexp->cloneTreePure(false), currentSizep}};
                AstCMethodHard* const resizep = new AstCMethodHard{
                    fl, arrayp, VCMethod::DYN_RESIZE, new AstAdd{fl, indexp, new AstConst{fl, 1}}};
                resizep->dtypeSetVoid();
                m_prepareConstrainedArraysp->addStmtsp(
                    new AstIf{fl, inRangeRequiredp, resizep->makeStmt()});
            }
            AstCMethodHard* const sizep
                = m_structSel ? new AstCMethodHard{fl, nodep->fromp()->cloneTreePure(false),
                                                   VCMethod::DYN_SIZE}
                              : nullptr;
            // An element select out of range reads zero. The size of an array selected from
            // another, or reached through a class handle, is not known here.
            AstNodeExpr* smtGuardp = nullptr;
            AstNodeExpr* stateGuardp = nullptr;
            const bool guarded = !m_structSel && !m_nestedAccessp
                                 && nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                                 && boundableArray(nodep->fromp())
                                 && !isForeachElement(nodep->fromp(), nodep->bitp());
            AstNodeExpr* sizeTextp = nullptr;  // For a solved index, after translation
            AstNodeExpr* nullTextp = nullptr;  // Of the read through a null class handle
            std::string keyName;  // Bound to a solved index, see editLetBound
            if (guarded) {
                AstNodeExpr* const arrayp = nodep->fromp();
                AstNodeExpr* const indexp = nodep->bitp();
                const int guardWidth = guardedIndexWidth(indexp->width());
                AstNodeExpr* const solvedSizep = newSolvedSizeRefp(arrayp);
                if (indexIsRand || solvedSizep || !countableArray(arrayp)) {
                    // A solved size is a solver term, and the index may be one with it:
                    // below the size in the solver's 32-bit index sort, see newSmtIndexp.
                    // So is the size of an array selected by a random index.
                    sizeTextp
                        = newArraySizeTextp(arrayp, solvedSizep, guardedIndexWidth(VL_IDATASIZE));
                    if (!indexIsRand && indexp->width() > VL_IDATASIZE) {
                        // Not in that sort
                        AstConst* const limitp
                            = new AstConst{fl, AstConst::WidthedValue{}, guardWidth, 0};
                        limitp->num().setBit(VL_IDATASIZE, 1);
                        stateGuardp = new AstLt{fl, newGuardedIndexp(indexp->cloneTreePure(false)),
                                                limitp};
                    }
                } else {
                    stateGuardp = new AstLt{fl, newGuardedIndexp(indexp->cloneTreePure(false)),
                                            new AstExtend{fl, newArraySizep(arrayp), guardWidth}};
                }
                // No element of a fixed-size array exists at an out-of-range index, and
                // the size read above at it would be another element's
                if (AstNodeExpr* const outerInRangep = newOuterIndexInRangep(arrayp)) {
                    stateGuardp = stateGuardp ? new AstLogAnd{fl, outerInRangep, stateGuardp}
                                              : outerInRangep;
                }
                // A key that does not exist selects no array, checked before its size
                if (AstNodeExpr* const existp = newKeysExistp(arrayp)) {
                    stateGuardp = stateGuardp ? new AstLogAnd{fl, existp, stateGuardp} : existp;
                }
                // Checked first, as the checks above read through the handles
                if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                    nullTextp
                        = newNullReadTextp(handlesp->cloneTreePure(false), arrayp, nodep->width());
                    stateGuardp
                        = stateGuardp ? new AstLogAnd{fl, handlesp, stateGuardp} : handlesp;
                }
                // In the solver's 32-bit index sort, in range when selected
                if (!indexIsRand && indexp->width() > VL_IDATASIZE) {
                    nodep->bitp(new AstSel{fl, indexp->unlinkFrBack(), 0, VL_IDATASIZE});
                } else if (!indexIsRand && indexp->width() < VL_IDATASIZE) {
                    indexp->unlinkFrBack();
                    nodep->bitp(indexp->isSigned() ? static_cast<AstNodeExpr*>(
                                                         new AstExtendS{fl, indexp, VL_IDATASIZE})
                                                   : new AstExtend{fl, indexp, VL_IDATASIZE});
                }
            }
            const int elemWidth = nodep->width();
            // A copy, as formatting the index may replace and delete it
            AstNodeExpr* const originalBitp
                = m_structSel ? nodep->bitp()->cloneTreePure(false) : nullptr;
            if (indexIsRand) {
                // A negative index stays out of range when sign extended
                AstNodeExpr* const bitp = nodep->bitp()->unlinkFrBack();
                nodep->bitp(newSmtIndexp(bitp, bitp->isSigned()));
            }
            AstVar* const scalarVarp = scalarArrayVarp(nodep->fromp());
            // An index of solver terms, as q[$] of a queue whose size is solved has (see
            // visit(AstQueueSel)), selects through elemChain
            const bool solverIndex = indexIsRand || nodep->bitp()->user1();
            AstNodeExpr* scalarIndexp
                = scalarVarp && !solverIndex ? nodep->bitp()->cloneTreePure(false) : nullptr;
            iterateChildren(nodep);
            AstNodeExpr* bitp = nodep->bitp()->unlinkFrBack();
            AstSFormatF* newp;
            if (m_structSel && !indexIsRand) {
                // The value of a state index, as an expression is formatted as SMT terms
                VL_DO_DANGLING(bitp->deleteTree(), bitp);
                bitp = new AstSFormatF{fl, "%x", false, originalBitp->cloneTreePure(false)};
            }
            if (m_structSel) {
                if (AstSFormatF* const sformatfp = VN_CAST(bitp, SFormatF)) {
                    sformatfp->name("%x");
                }
                AstNodeExpr* const argsp = AstNode::addNext(nodep->fromp()->unlinkFrBack(), bitp);
                sizep->dtypeSetInt();
                const int rangeWidth = indexIsRand
                                           ? originalBitp->width()
                                           : std::max(originalBitp->width(), sizep->width());
                AstNodeExpr* const rangeIndexp
                    = indexIsRand
                          ? originalBitp->cloneTreePure(false)
                          : newFieldIndexWidthp(originalBitp->cloneTreePure(false), rangeWidth);
                AstNodeExpr* const rangeSizep
                    = indexIsRand ? sizep
                                  : adjustWidth(fl, sizep, rangeWidth, sizep->dtypep()->numeric());
                AstLogAnd* const condp = new AstLogAnd{
                    fl,
                    new AstLteS{fl, new AstConst{fl, AstConst::WidthedValue{}, rangeWidth, 0},
                                rangeIndexp->cloneTreePure(false)},
                    new AstLtS{fl, rangeIndexp, rangeSizep}};
                m_conditionp = m_conditionp ? new AstLogAnd{fl, m_conditionp, condp} : condp;
                VL_DO_DANGLING(originalBitp->deleteTree(), originalBitp);
                newp = new AstSFormatF{fl, "%s.%s", false, argsp};
            } else {
                AstNodeExpr* indexTextp = bitp;
                if (sizeTextp) {
                    // The index is bound once, as its text may be long, e.g. of a select by
                    // an index that is itself a guarded select
                    keyName = m_uniqueNames.get("__Vk");
                    indexTextp = new AstSFormatF{fl, keyName, false, nullptr};
                    smtGuardp = new AstSFormatF{
                        fl, "(bvult ((_ zero_extend 1) " + keyName + ") %s)", false, sizeTextp};
                }
                newp = createSolverArrDerefp(fl, nodep->fromp()->unlinkFrBack(), indexTextp);
            }
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            if (scalarVarp && !m_structSel && solverIndex) {
                newp = replaceWithElemChainp(newp, scalarVarp,
                                             smtGuardp ? bitp->cloneTreePure(false) : nullptr);
            } else if (scalarVarp && !m_structSel) {
                newp = replaceWithElemTermp(newp, scalarVarp, scalarIndexp);
                scalarIndexp = nullptr;
            }
            if (scalarIndexp) VL_DO_DANGLING(scalarIndexp->deleteTree(), scalarIndexp);
            // The state guard is outermost, as the solver guard reads the array's size
            AstSFormatF* guardedp = newp;
            if (smtGuardp) {
                guardedp = editSmtInRange(newp, smtGuardp, elemWidth);
                guardedp = editLetBound(guardedp, keyName, bitp);
            }
            if (stateGuardp) editStateInRange(guardedp, stateGuardp, elemWidth, nullTextp);
            if (origp && !hoistRandModeOverSelectAndMember(newp, origp)) {
                VL_DO_DANGLING(origp->deleteTree(), origp);
            }

        } else if (indexIsRand) {
            unsupportedStateArraySel(nodep);
        } else {
            nodep->user1(false);
            UASSERT_OBJ(editFormat(nodep), nodep,
                        "editFormat should return true when user1 is false");
        }
    }

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        AstVar* varp = nodep->varp();
        if (varp->user4p()) {
            bool isSizeRef = false;
            if (AstCMethodHard* const methodp = VN_CAST(nodep->backp(), CMethodHard)) {
                if (methodp->method() == VCMethod::DYN_SIZE) isSizeRef = true;
            }
            if (!isSizeRef && m_sizeConstrainedArraysp) { m_sizeConstrainedArraysp->insert(varp); }
        }

        // Check if this variable is marked as globally constrained
        const bool isGlobalConstrained = nodep->varp()->globalConstrained();

        AstMemberRef* memberRefp = nullptr;
        bool structSelOrCMeth = false;
        // Set below only when narrowing to one struct field/array element;
        // staying null means "check varp's own type" (see its use further down).
        AstNodeDType* selectedDtypep = nullptr;
        std::string smtName;
        if (m_nestedAccessp) {
            m_nestedAccessp->addVarNamePart(
                new AstSFormatF{varp->fileline(), nodep->name(), false, nullptr}, nodep->name());
            smtName = m_nestedAccessp->smtName();
            memberRefp = m_nestedAccessp->accessTree();
        } else if (VN_IS(nodep->backp(), MemberRef)) {
            // Build complete path from topmost MemberRef
            AstNode* topMemberRefp = nodep->backp();
            while (VN_IS(topMemberRefp->backp(), MemberRef)) {
                topMemberRefp = topMemberRefp->backp();
            }
            memberRefp = VN_AS(topMemberRefp, MemberRef)->cloneTree(false);
            smtName = buildMemberPath(memberRefp);
        } else if (isSelOrMethod(nodep->backp())) {
            // Build complete path for topmost StructSel, element select or CMethodHard
            AstNode* topNodep = nodep->backp();
            while (isSelOrMethod(topNodep->backp())) topNodep = topNodep->backp();

            structSelOrCMeth = true;
            selectedDtypep = VN_AS(topNodep, NodeExpr)->dtypep();

            memberRefp = VN_CAST(topNodep, MemberRef);
            if (memberRefp) smtName = buildMemberPath(memberRefp);

            // Above functions returned empty string, unrecognized node type,
            // so named as the variable referenced by itself
            if (smtName == "") smtName = SmtUtil::smtSymbol(solverVarName(nodep));
        } else {
            // No MemberRef, StructSel, element select or CMethodHard: just variable name
            smtName = SmtUtil::smtSymbol(solverVarName(nodep));
        }
        // Recorded so the runtime can tell constraints naming only randc variables apart
        // (#8058). A name matching no registered variable, as a nested access path formatted
        // at runtime does, must be taken as a non-randc variable, so its constraint is never
        // randc-only.
        UASSERT_OBJ(m_constraintVarsp, nodep,
                    "Variable reference outside a constraint expression");
        if (nodep->user1()) m_constraintVarsp->insert(smtName);

        if (memberRefp) varp = memberRefp->varp();
        // The SMT translation assumes bit-vector operands and does not
        // type-check; embedding a real value produces a malformed width.
        // Check the selected field/element's type, not the whole
        // struct/array's -- a real sibling field elsewhere is irrelevant.
        if (SmtUtil::dtypeContainsReal(structSelOrCMeth ? selectedDtypep : varp->dtypep())) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: real value in this constraint expression");
            return;
        }
        AstNodeModule* const classOrPackagep = nodep->classOrPackagep();
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        const bool foreignStatic = !memberRefp && isForeignStatic(varp);
        // Unless reached through rand class handles, a foreign static is a state variable
        // even when its rand_mode is used
        if ((!randMode.usesMode || foreignStatic) && editFormat(nodep)) return;
        (m_inFuncArg ? m_funcArgNames : m_itemVarNames).insert(smtName);

        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        AstNodeExpr* const exprp
            = createVarExprp(nodep, randMode, smtName, isGlobalConstrained, memberRefp, varp);
        relinker.relink(exprp);

        bool isClassRefArray = false;
        bool isUnpackedClassRefArray = false;
        AstClassRefDType* elemClassRefDtp = nullptr;
        {
            AstNodeDType* varDtp = varp->dtypep()->skipRefp();
            if (varDtp->isNonPackedArray()) {
                AstNodeDType* const elemDtp = varDtp->subDTypep()->skipRefp();
                elemClassRefDtp = VN_CAST(elemDtp, ClassRefDType);
                if (elemClassRefDtp) {
                    isClassRefArray = true;
                    isUnpackedClassRefArray = VN_IS(varDtp, UnpackArrayDType);
                }
            }
        }

        // Global / inline / class-level member-select refs key on the full path
        // (so same-type sub-objects c1.x, c2.x stay distinct), and a foreign static
        // is registered in each class using it; a plain class-level variable keys
        // on user3(). Inline 'with' dedups per function (own solver).
        // A member or struct select is registered in the setup of each constraint naming it,
        // as a derived class overriding one of them does not run its setup
        // The objects of a handle array are registered by each class's randomize().
        const bool perClass
            = isGlobalConstrained || memberRefp || foreignStatic || isClassRefArray;
        // A path through a runtime index is named by the index's expression, not the element,
        // so it is registered at each reference, in its own loop; write_var() ignores repeats
        const bool runtimeIndexPath = memberRefp && memberRefp->exists([](const AstNode* selp) {
            if (const AstArraySel* const arraySelp = VN_CAST(selp, ArraySel)) {
                return !VN_IS(arraySelp->bitp(), Const);
            }
            if (const AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel)) {
                return !VN_IS(assocSelp->bitp(), Const);
            }
            if (VN_IS(selp, DynArraySel) || VN_IS(selp, QueueSel)) {
                return !VN_IS(VN_AS(selp, NodeSel)->bitp(), Const);
            }
            return false;
        });
        // A select, handle array or foreign static is registered in the setup of each constraint
        // naming it, as a derived class overriding one of them does not run its setup
        const bool inSetup = memberRefp || structSelOrCMeth || isClassRefArray || foreignStatic;
        const bool alreadyWritten = m_inlineInitBlockp ? m_inlineWrittenVars.count(smtName) > 0
                                    : inSetup          ? m_setupWrittenVars.count(smtName) > 0
                                    : perClass         ? m_writtenVars.count(smtName) > 0
                                                       : varp->user3();
        const bool shouldWriteVar = runtimeIndexPath || !alreadyWritten;
        if (shouldWriteVar) {
            // Track this variable path as written
            if (m_inlineInitBlockp) {
                m_inlineWrittenVars.insert(smtName);
            } else {
                if (perClass) m_writtenVars.insert(smtName);
                if (inSetup) m_setupWrittenVars.insert(smtName);
            }
            // For global constraints, delete nodep after processing
            if (isGlobalConstrained && !nodep->backp()) VL_DO_DANGLING(pushDeletep(nodep), nodep);

            if (isClassRefArray && !m_nestedAccessp) {
                AstNodeExpr* arrayRefp = memberRefp;
                if (!arrayRefp) {
                    AstVarRef* const varRefp = new AstVarRef{
                        varp->fileline(), VN_AS(varp->user2p(), NodeModule), varp, VAccess::READ};
                    varRefp->classOrPackagep(classOrPackagep);
                    arrayRefp = varRefp;
                }
                createSolverArrayHandle(varp, elemClassRefDtp, arrayRefp, isUnpackedClassRefArray,
                                        smtName);
                return;
            }
            // Before the path's registration, see registerPathArray
            if (m_nestedAccessp && memberRefp) registerPathArray(memberRefp);
            // A foreign static is registered in this class's randomize(), where its rand_mode,
            // held by its own class, is applied on each call
            AstNodeModule* const classp
                = foreignStatic ? m_classp : getLeftmostVarModulep(memberRefp, varp);
            const bool inRandomize = memberRefp || structSelOrCMeth || foreignStatic;
            AstBegin* const initp = getInitp(varp, inRandomize, classp);
            if (m_nestedAccessp && holdsDynamicArray(varp->dtypep())) {
                // Freed with the path
                exprp->v3warn(E_UNSUPPORTED,
                              "Unsupported: Constraint reading a dynamic array, queue or"
                              " associative array through a multi-dimensional array of class"
                              " handles or a member object.");
            } else if (m_nestedAccessp) {
                AstStmtExpr* const writeVarStmtp = m_nestedAccessp->makeWriteVarStmt(varp, m_genp);
                // Written back as the rand_mode of the member, varp, in its object allows
                addMemberRefRegistration(writeVarStmtp, varp, memberRefp, smtName, randMode,
                                         initp);
                // If randc, also emit markRandc() for cyclic tracking
                if (varp->isRandC()) markRandc(varp, smtName, initp, false);
            } else if (isMultiDimHandleArray(varp->dtypep())) {
                exprp->v3warn(E_UNSUPPORTED, "Unsupported: Constraint referencing a"
                                             " multi-dimensional array of class handles");
                if (memberRefp) VL_DO_DANGLING(memberRefp->deleteTree(), memberRefp);
            } else {
                createSolverVarHandle(varp, structSelOrCMeth, isGlobalConstrained, foreignStatic,
                                      randMode, memberRefp, smtName, classOrPackagep, classp,
                                      initp);
                AstNodeDType* dtp = varp->dtypep()->skipRefp();
                const bool fixedArray = VN_IS(dtp, UnpackArrayDType);
                while (VN_IS(dtp, UnpackArrayDType)) dtp = dtp->subDTypep()->skipRefp();
                if ((VN_IS(dtp, AssocArrayDType)
                     || (fixedArray && SmtUtil::holdsResizableArray(dtp)))
                    && !inRandomize && !m_inlineInitBlockp) {
                    // Keys can be added to an associative array (also one in a fixed-size array),
                    // and the arrays of a fixed-size array, also those that are members of its
                    // structs, resized, after new(), so randomize() registers it again for its
                    // current elements.
                    // new() still registers it for a randomize() of a base class, which does not
                    // run this one.
                    createSolverVarHandle(varp, false, isGlobalConstrained, false, randMode,
                                          nullptr, smtName, classOrPackagep, classp,
                                          getInitp(varp, true, classp));
                }
            }
        } else {
            // Variable already written, clean up cloned memberRefp if any; a nested access
            // path's own is freed with it
            if (memberRefp && !m_nestedAccessp) {
                VL_DO_DANGLING(memberRefp->deleteTree(), memberRefp);
            }
            // Delete nodep if it's a global constraint (not deleted yet)
            if (isGlobalConstrained && !nodep->backp()) VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        if (m_nestedAccessp) { VL_DO_DANGLING(delete m_nestedAccessp, m_nestedAccessp); }
    }
    // Build the number of set bits of argp (consumed) as a narrow sum
    AstNodeExpr* buildCountOnesExpansion(FileLine* fl, AstNodeExpr* argp) {
        // Sum the bits pairwise in a balanced tree, each adder only as wide as its sum.
        // A chain of full-width adds is very slow to solve: z3 takes a minute on a
        // 128-bit $countones(x) inside {...}, against milliseconds for the tree.
        std::vector<AstNodeExpr*> sums;
        sums.reserve(argp->width());
        for (int i = 0; i < argp->width(); ++i) {
            sums.push_back(new AstSel{fl, i ? argp->cloneTreePure(false) : argp, i, 1});
            sums.back()->user1(true);
        }
        while (sums.size() > 1) {
            std::vector<AstNodeExpr*> nextSums;
            for (size_t i = 0; i + 1 < sums.size(); i += 2) {
                const int width = std::max(sums[i]->width(), sums[i + 1]->width()) + 1;
                AstNodeExpr* const lhsp = new AstExtend{fl, sums[i], width};
                AstNodeExpr* const rhsp = new AstExtend{fl, sums[i + 1], width};
                AstNodeExpr* const addp = new AstAdd{fl, lhsp, rhsp};
                lhsp->user1(true);
                rhsp->user1(true);
                addp->user1(true);
                nextSums.push_back(addp);
            }
            if (sums.size() % 2) nextSums.push_back(sums.back());
            sums.swap(nextSums);
        }
        return sums[0];
    }

    void visit(AstCountOnes* nodep) override {
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        AstNodeExpr* sump = buildCountOnesExpansion(fl, argp);
        sump = adjustWidth(fl, sump, nodep->width(), nodep->dtypep()->numeric());
        sump->user1(true);
        nodep->replaceWith(sump);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(sump);
    }
    // Lower $countones(x) == 1 as $onehot(x), and $countones(x) <= 1 as $onehot0(x)
    bool editOneHotCount(AstNodeBiop* nodep) {
        // IEEE 1800-2023 20.9 defines them so. Their lowering is a few nodes, while the count
        // is a sum over every bit of x, which is large and slow to solve when x is wide.
        if (!nodep->user1()) return false;
        const bool eq = VN_IS(nodep, Eq);
        const bool lte = VN_IS(nodep, Lte) || VN_IS(nodep, LteS);
        const bool gte = VN_IS(nodep, Gte) || VN_IS(nodep, GteS);
        AstCountOnes* countp = (eq || lte) ? VN_CAST(nodep->lhsp(), CountOnes) : nullptr;
        const AstConst* constp = VN_CAST(nodep->rhsp(), Const);
        if (!countp && (eq || gte)) {
            countp = VN_CAST(nodep->rhsp(), CountOnes);
            constp = VN_CAST(nodep->lhsp(), Const);
        }
        if (!countp || !constp || !constp->num().isEqOne()) return false;
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const argp = countp->lhsp()->unlinkFrBack();
        AstNodeExpr* const newp
            = eq ? static_cast<AstNodeExpr*>(new AstOneHot{flp, argp}) : new AstOneHot0{flp, argp};
        newp->user1(true);
        nodep->replaceWith(newp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(newp);
        return true;
    }
    void visit(AstRedXor* nodep) override {
        if (editFormat(nodep)) return;

        // Build popcount expansion: (extract x 1 1) ^ (extract x 2 2) ^ ...
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();

        AstNodeExpr* redxorp = new AstSel{fl, argp, 0, 1};
        redxorp->user1(true);
        for (int i = 1; i < argp->width(); i++) {
            AstSel* const selp = new AstSel{fl, argp->cloneTreePure(false), i, 1};
            selp->user1(true);

            redxorp = new AstXor{fl, redxorp, selp};
            redxorp->user1(true);
        }

        nodep->replaceWith(redxorp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(redxorp);
    }
    void visit(AstRedAnd* nodep) override {
        if (editFormat(nodep)) return;
        // Convert to (~x == 0)
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const V3Number numZero{fl, argp->width(), 0};
        AstNodeExpr* const negp = new AstNot{fl, argp};
        negp->user1(true);
        AstNodeExpr* const eqp = new AstEq{fl, negp, new AstConst{fl, numZero}};
        eqp->user1(true);
        nodep->replaceWith(eqp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(eqp);
    }
    void visit(AstRedOr* nodep) override {
        if (editFormat(nodep)) return;
        // Convert to (x != 0)
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const V3Number numZero{fl, argp->width(), 0};
        AstNodeExpr* const neqp = new AstNeq{fl, argp, new AstConst{fl, numZero}};
        neqp->user1(true);
        nodep->replaceWith(neqp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(neqp);
    }
    void visit(AstOneHot* nodep) override {
        if (editFormat(nodep)) return;
        // $onehot(x) = (x != 0) && ((x & (x-1)) == 0)
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const int w = argp->width();

        const V3Number numZero{fl, w, 0};
        AstNeq* const neZerop
            = new AstNeq{fl, argp->cloneTreePure(false), new AstConst{fl, numZero}};
        neZerop->user1(true);

        const V3Number numOne{fl, w, 1};
        AstSub* const subp = new AstSub{fl, argp->cloneTreePure(false), new AstConst{fl, numOne}};
        subp->user1(true);

        AstAnd* const andp = new AstAnd{fl, argp, subp};
        andp->user1(true);

        const V3Number numZero2{fl, w, 0};
        AstEq* const eqZerop = new AstEq{fl, andp, new AstConst{fl, numZero2}};
        eqZerop->user1(true);

        AstLogAnd* const resultp = new AstLogAnd{fl, neZerop, eqZerop};
        resultp->user1(true);

        nodep->replaceWith(resultp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(resultp);
    }
    void visit(AstOneHot0* nodep) override {
        if (editFormat(nodep)) return;
        // $onehot0(x) = (x & (x-1)) == 0
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const int w = argp->width();

        const V3Number numOne{fl, w, 1};
        AstSub* const subp = new AstSub{fl, argp->cloneTreePure(false), new AstConst{fl, numOne}};
        subp->dtypeFrom(argp);
        subp->user1(true);

        AstAnd* const andp = new AstAnd{fl, argp, subp};
        andp->dtypeFrom(argp);
        andp->user1(true);

        const V3Number numZero{fl, w, 0};
        AstEq* const eqp = new AstEq{fl, andp, new AstConst{fl, numZero}};
        eqp->user1(true);

        nodep->replaceWith(eqp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(eqp);
    }
    void visit(AstCountBits* nodep) override {
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();

        bool countOnes = false;
        bool countZeros = false;
        for (AstNodeExpr* ctrlp : {nodep->rhsp(), nodep->thsp(), nodep->fhsp()}) {
            const AstConst* const cp = VN_CAST(ctrlp, Const);
            if (!cp) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: non-constant control in $countbits inside constraint");
            } else if (cp->num().isAnyXZ()) {
                fourStateError(cp, cp, nullptr);
            }
            if (!cp || cp->num().isAnyXZ()) {
                AstConst* const zerop
                    = new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0U};
                nodep->replaceWith(zerop);
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                return;
            }
            if (cp->num().bitIs1(0) && !countOnes)
                countOnes = true;
            else if (cp->num().bitIs0(0) && !countZeros)
                countZeros = true;
        }

        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const int argWidth = argp->width();
        AstNodeExpr* sump = nullptr;
        if (countOnes && countZeros) {
            // ones + zeros = width for 2-state types
            sump = new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), (uint32_t)argWidth};
            VL_DO_DANGLING(argp->deleteTree(), argp);
        } else if (countOnes) {
            sump = buildCountOnesExpansion(fl, argp);
        } else if (countZeros) {
            // width - countones(x)
            AstNodeExpr* const onesCountp = buildCountOnesExpansion(fl, argp);
            const V3Number widthVal{nodep, onesCountp->width(), (uint32_t)argWidth};
            sump = new AstSub{fl, new AstConst{fl, widthVal}, onesCountp};
            sump->user1(true);
        } else {
            sump = new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0U};
            VL_DO_DANGLING(argp->deleteTree(), argp);
        }

        sump = adjustWidth(fl, sump, nodep->width(), nodep->dtypep()->numeric());
        // Counting every bit, or none, gives a constant (IEEE 1800-2023 20.9)
        sump->user1(countOnes != countZeros);

        nodep->replaceWith(sump);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(sump);
    }
    void visit(AstCLog2* nodep) override {
        if (editFormat(nodep)) return;
        // $clog2(x): ITE chain (x<=1)?0 : (x<=2)?1 : ... : argWidth
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const argp = nodep->lhsp()->unlinkFrBack();
        const int argWidth = argp->width();
        const int resultWidth = nodep->width();

        AstNodeExpr* resultp
            = new AstConst{fl, AstConst::WidthedValue{}, resultWidth, (uint32_t)argWidth};

        for (int k = argWidth - 1; k >= 0; k--) {
            V3Number threshold{fl, argWidth, 0};
            if (k < 32)
                threshold.setLong(1ULL << k);
            else
                threshold.setBit(k, 1);

            AstLte* const ltep
                = new AstLte{fl, argp->cloneTreePure(false), new AstConst{fl, threshold}};
            ltep->user1(true);

            AstConst* const valuep
                = new AstConst{fl, AstConst::WidthedValue{}, resultWidth, (uint32_t)k};

            resultp = new AstCond{fl, ltep, valuep, resultp};
            resultp->dtypeChgSigned(VSigning::SIGNED);
            resultp->user1(true);
        }

        VL_DO_DANGLING(argp->deleteTree(), argp);
        nodep->replaceWith(resultp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(resultp);
    }
    void visit(AstIsUnbounded* nodep) override {
        // Only true for the literal '$' token, never a real expression, so
        // this always folds to false. It has no runtime implementation of
        // its own, so it must be substituted now rather than left for later.
        nodep->v3warn(CONSTRAINTIGN,
                      "Unsupported: $isunbounded() in a constraint, treating as constant");
        AstConst* const zerop = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        nodep->replaceWith(zerop);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        // So the constant is rendered as an SMT literal like every other
        // folded constant here, instead of being left behind unconverted.
        iterate(zerop);
    }
    // The value of a negative power (IEEE 1800-2023 Table 11-4): 1 for a base of 1, for a base
    // of -1 then -1 for an odd exponent and 1 for an even one, else 0, as is the x for a base
    // of 0 as a 2-state value (11.3.4)
    static AstNodeExpr* newNegativePowp(AstNodeBiop* nodep, AstNodeExpr* basep, bool baseSigned,
                                        bool oddExponent) {
        FileLine* const fl = nodep->fileline();
        const int width = basep->width();
        const V3Number numOne{nodep, width, 1};
        AstNodeExpr* resultp = new AstConst{fl, AstConst::WidthedValue{}, width, 0};
        if (baseSigned) {
            V3Number numMinusOne{nodep, width};
            numMinusOne.setAllBits1();
            AstEq* const isMinusOnep
                = new AstEq{fl, basep->cloneTreePure(false), new AstConst{fl, numMinusOne}};
            isMinusOnep->user1(true);
            resultp = new AstCond{fl, isMinusOnep,
                                  new AstConst{fl, oddExponent ? numMinusOne : numOne}, resultp};
            resultp->dtypeFrom(nodep);
            resultp->user1(true);
        }
        AstEq* const isOnep = new AstEq{fl, basep->cloneTreePure(false), new AstConst{fl, numOne}};
        isOnep->user1(true);
        resultp = new AstCond{fl, isOnep, new AstConst{fl, numOne}, resultp};
        resultp->dtypeFrom(nodep);
        resultp->user1(true);
        return resultp;
    }
    // SMT-LIB literal of num, in hex if its width allows
    static std::string smtBits(const V3Number& num) {
        const int digitBits = (num.width() % 4) ? 1 : 4;
        std::string smt = (digitBits == 4) ? "#x" : "#b";
        for (int i = num.width() - digitBits; i >= 0; i -= digitBits) {
            int digit = 0;
            for (int bit = digitBits - 1; bit >= 0; --bit) {
                digit = (digit << 1) | num.bitIs1(i + bit);
            }
            smt += "0123456789abcdef"[digit];
        }
        return smt;
    }
    // Inverse of an odd value at its width, by Newton's iteration, doubling the right bits
    static V3Number oddInverse(AstNode* nodep, const V3Number& odd) {
        const int width = odd.width();
        const V3Number two{nodep, width, 2};
        V3Number inverse{nodep, width, 1};  // Right in bit 0, as odd is odd
        for (int right = 1; right < width; right *= 2) {
            V3Number product{nodep, width};
            product.opMul(odd, inverse);
            V3Number correction{nodep, width};
            correction.opSub(two, product);
            V3Number next{nodep, width};
            next.opMul(inverse, correction);
            inverse.opAssign(next);
        }
        return inverse;
    }
    // SMT-LIB of %l to the power of a positive exponent, which wraps at the width of the power
    // (IEEE 1800-2023 11.4.3). %l and the values made of it are bound by lets, so each is encoded
    // once, and no product is deeper than the width.
    static std::string positivePowSmt(AstNode* nodep, const V3Number& exponent, int width) {
        std::string smt = "(let ((__Vpow0 %l)) ";
        std::string closes = ")";
        const int bits = exponent.mostSetBitP1();
        if (bits < 32 && exponent.toUInt() < static_cast<uint32_t>(width)) {
            // Below the width, by squaring
            std::string product;
            for (int i = 0; i < bits; ++i) {
                const std::string name = "__Vpow" + cvtToStr(i);
                if (i) {
                    const std::string last = "__Vpow" + cvtToStr(i - 1);
                    smt += "(let ((" + name + " (bvmul " + last + " " + last + "))) ";
                    closes += ")";
                }
                if (exponent.bitIs1(i)) {
                    product = product.empty() ? name : "(bvmul " + product + " " + name + ")";
                }
            }
            return smt + product + closes;
        }
        // From the width up, an even %l gives 0. An odd %l is 2 * h + 1 for h = %l >> 1, so its
        // power e is the sum of C(e, i) * 2**i * h**i, whose terms from i = width on are 0.
        // C(e, i) is p / 2**t / f for p = e * (e - 1) * ... * (e - i + 1) and i! = 2**t * f with
        // f odd, so invertible at the width. As t < width, p is needed at twice the width only.
        // So the SMT-LIB has at most width terms, each one product at the width, and its text
        // grows as the width squared; the coefficients take a few products of up to twice the
        // width each, so verilating grows as its cube. That is little below a few hundred bits,
        // and a power of so wide a random value to so large an exponent is rare.
        std::string sum = smtBits(V3Number{nodep, width, 1});
        std::string halves;  // Lets binding h and its powers
        int powers = 0;
        V3Number product{nodep, 2 * width, 1};  // p
        V3Number odd{nodep, width, 1};  // f
        int twos = 0;  // t
        for (int i = 1; i < width; ++i) {
            V3Number factor{nodep, exponent.width()};
            factor.opSub(exponent,
                         V3Number{nodep, exponent.width(), static_cast<uint32_t>(i - 1)});
            V3Number next{nodep, 2 * width};
            next.opMul(product, V3Number{nodep, 2 * width, factor});
            product.opAssign(next);
            int divisor = i;
            for (; !(divisor & 1); divisor >>= 1) ++twos;
            V3Number nextOdd{nodep, width};
            nextOdd.opMul(odd, V3Number{nodep, width, static_cast<uint32_t>(divisor)});
            odd.opAssign(nextOdd);
            V3Number shifted{nodep, width};  // p / 2**t
            for (int bit = 0; bit < width; ++bit) shifted.setBit(bit, product.bitIs1(bit + twos));
            V3Number binomial{nodep, width};  // C(e, i)
            binomial.opMul(shifted, oddInverse(nodep, odd));
            V3Number coefficient{nodep, width};  // C(e, i) * 2**i
            for (int bit = i; bit < width; ++bit) {
                coefficient.setBit(bit, binomial.bitIs1(bit - i));
            }
            if (coefficient.isEqZero()) continue;
            for (; powers < i; ++powers) {
                const std::string name = "__Vhalf" + cvtToStr(powers + 1);
                halves
                    += "(let ((" + name + " "
                       + (powers ? "(bvmul __Vhalf" + cvtToStr(powers) + " __Vhalf1)"
                                 : "(bvlshr __Vpow0 " + smtBits(V3Number{nodep, width, 1}) + ")")
                       + ")) ";
            }
            sum = "(bvadd " + sum + " (bvmul " + smtBits(coefficient) + " __Vhalf" + cvtToStr(i)
                  + "))";
        }
        return smt + "(ite (= ((_ extract 0 0) __Vpow0) #b0) " + smtBits(V3Number{nodep, width, 0})
               + " " + halves + sum + std::string(powers, ')') + ")" + closes;
    }
    void handlePow(AstNodeBiop* nodep) {
        if (editFormat(nodep)) return;
        // A computable exponent, as a negated literal, is folded, and used folded only if it
        // gives a 2-state constant
        if (!VN_IS(nodep->rhsp(), Const) && !nodep->rhsp()->user1()) {
            AstNodeExpr* const foldedp
                = V3Const::constifyEdit(nodep->rhsp()->cloneTreePure(false));
            const AstConst* const foldedConstp = VN_CAST(foldedp, Const);
            if (foldedConstp && !foldedConstp->num().isAnyXZ()) {
                pushDeletep(nodep->rhsp()->unlinkFrBack());
                nodep->rhsp(foldedp);
            } else {
                VL_DO_DANGLING(pushDeletep(foldedp), foldedp);
            }
        }
        if (const AstConst* const exponentp = VN_CAST(nodep->rhsp(), Const)) {
            const V3Number& exponent = exponentp->num();
            const bool baseSigned = VN_IS(nodep, PowSS) || VN_IS(nodep, PowSU);
            // Only a signed exponent is negative; an unsigned one with its top bit set is large
            const bool negative = (VN_IS(nodep, PowSS) || VN_IS(nodep, PowUS))
                                  && exponent.bitIs1(exponent.width() - 1);
            if (negative || exponent.isEqZero()) {
                AstNodeExpr* const powerp
                    = negative
                          ? newNegativePowp(nodep, nodep->lhsp(), baseSigned, exponent.bitIs1(0))
                          : new AstConst{nodep->fileline(), AstConst::WidthedValue{},
                                         nodep->width(), 1};
                nodep->replaceWith(powerp);
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                iterate(powerp);
            } else {
                editSMT(nodep, nodep->lhsp(), nullptr, nullptr,
                        positivePowSmt(nodep, exponent, nodep->width()));
            }
        } else if (const AstConst* const basep = VN_CAST(nodep->lhsp(), Const)) {
            if (basep->num().toUInt() == 2) {
                // Non-constant exponent, base == 2: transform to shift-based SMT expression.
                // AstPow/AstPowSU (unsigned exponent): 2**n -> 1<<n
                // AstPowSS/AstPowUS (signed exponent): 2**n -> n>=0 ? 1<<n : 0
                // IEEE 1800-2023 ss11.4.3: integer base with negative exponent gives 0,
                // which ShiftL cannot represent; use SMT ite (AstCond -> bvsge + bvshl).
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
                const int width = nodep->width();
                const bool rhsDependent = rhsp->user1();
                AstConst* const onep = new AstConst{fl, AstConst::WidthedValue{}, width, 1};
                AstShiftL* const shiftp = new AstShiftL{fl, onep, rhsp, width};
                shiftp->dtypeFrom(nodep);
                shiftp->user1(rhsDependent);
                AstNodeExpr* resultp = shiftp;
                if (VN_IS(nodep, PowSS) || VN_IS(nodep, PowUS)) {
                    // Signed exponent: guard 1<<n with n>=0 check
                    AstNodeExpr* const nClonep = rhsp->cloneTreePure(false);
                    nClonep->user1(rhsDependent);
                    AstConst* const zeroNp
                        = new AstConst{fl, AstConst::WidthedValue{}, rhsp->width(), 0};
                    AstGteS* const condp = new AstGteS{fl, nClonep, zeroNp};
                    condp->user1(rhsDependent);
                    AstConst* const zeroRp = new AstConst{fl, AstConst::WidthedValue{}, width, 0};
                    resultp = new AstCond{fl, condp, shiftp, zeroRp};
                    resultp->dtypeFrom(nodep);
                    resultp->user1(nodep->user1());
                }
                nodep->replaceWith(resultp);
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                iterate(resultp);
            } else {
                nodep->v3warn(CONSTRAINTIGN,
                              "Unsupported: Power (**) expression with non-2 base in constraint");
                m_ignoreConstraint = true;
            }
        } else {
            nodep->v3warn(
                CONSTRAINTIGN,
                "Unsupported: Power (**) expression with non-constant exponent in constraint");
            m_ignoreConstraint = true;
        }
    }
    void visit(AstPow* nodep) override { handlePow(nodep); }
    void visit(AstPowSS* nodep) override { handlePow(nodep); }
    void visit(AstPowSU* nodep) override { handlePow(nodep); }
    void visit(AstPowUS* nodep) override { handlePow(nodep); }
    // SMT-LIB2 shift operations (bvshl/bvlshr/bvashr) require both operands
    // to have the same bitvector width. Extend the narrower operand, then
    // truncate the result if the value was widened. Never truncate the shift
    // amount, as large shifts must still shift out all of the original bits.
    void handleShift(AstNodeBiop* nodep) {
        if (editFormat(nodep)) return;
        const int lhsWidth = nodep->lhsp()->width();
        const int rhsWidth = nodep->rhsp()->width();
        if (rhsWidth < lhsWidth) {
            FileLine* const fl = nodep->fileline();
            AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
            AstExtend* const extendp = new AstExtend{fl, rhsp, lhsWidth};
            // Always visit the wrapper: a rand MemberRef can have user1 unset until its
            // own visitor translates it. Copying that flag would format the entire
            // extension from the pre-randomize value. Non-rand children are still
            // formatted as constants by their own visitors.
            extendp->user1(true);
            nodep->rhsp(extendp);
        } else if (rhsWidth > lhsWidth) {
            FileLine* const fl = nodep->fileline();
            AstNodeDType* const dtypep = nodep->dtypep();
            AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
            AstNodeExpr* const extendp
                = VN_IS(nodep, ShiftRS)
                      ? static_cast<AstNodeExpr*>(new AstExtendS{fl, lhsp, rhsWidth})
                      : static_cast<AstNodeExpr*>(new AstExtend{fl, lhsp, rhsWidth});
            // Likewise, visit the extension instead of prematurely formatting rand
            // member selections as constants.
            extendp->user1(true);
            nodep->lhsp(extendp);
            nodep->dtypeSetLogicSized(rhsWidth, dtypep->numeric());
            VNRelinker relinker;
            nodep->unlinkFrBack(&relinker);
            AstSel* const selp = new AstSel{fl, nodep, 0, lhsWidth};
            selp->dtypep(dtypep);
            selp->user1(nodep->user1());
            relinker.relink(selp);
            iterate(selp);
            return;
        }
        editSMT(nodep, nodep->lhsp(), nodep->rhsp());
    }
    void visit(AstShiftL* nodep) override { handleShift(nodep); }
    void visit(AstShiftR* nodep) override { handleShift(nodep); }
    void visit(AstShiftRS* nodep) override { handleShift(nodep); }
    // Division and modulus by zero give x (IEEE 1800-2023 11.4.3), which as a 2-state value is
    // 0 (11.3.4), as in procedural code, while SMT-LIB defines other results. The operands are
    // bound by a let, so the divisor is encoded once but read twice, and no operand is read in
    // the scope of the let's names.
    void handleDivMod(AstNodeBiop* nodep) {
        if (editFormat(nodep)) return;
        // A nonzero constant divisor needs no guard, and the plain operation stays linear. A
        // computable divisor, as a negated literal or a parameter, is folded first, and used
        // folded only if it gives a 2-state constant.
        if (!VN_IS(nodep->rhsp(), Const) && !nodep->rhsp()->user1()) {
            AstNodeExpr* const foldedp
                = V3Const::constifyEdit(nodep->rhsp()->cloneTreePure(false));
            const AstConst* const foldedConstp = VN_CAST(foldedp, Const);
            if (foldedConstp && !foldedConstp->num().isAnyXZ()) {
                pushDeletep(nodep->rhsp()->unlinkFrBack());
                nodep->rhsp(foldedp);
            } else {
                VL_DO_DANGLING(pushDeletep(foldedp), foldedp);
            }
        }
        const AstConst* const constp = VN_CAST(nodep->rhsp(), Const);
        if (constp && !constp->num().isEqZero()) {
            editSMT(nodep, nodep->lhsp(), nodep->rhsp());
            return;
        }
        const std::string zero = "(_ bv0 " + cvtToStr(nodep->width()) + ")";
        const std::string opExpr = VString::replaceSubstr(
            VString::replaceSubstr(nodep->emitSMT(), "%l", "__Vdividend"), "%r", "__Vdivisor");
        editSMT(nodep, nodep->lhsp(), nodep->rhsp(), nullptr,
                "(let ((__Vdividend %l) (__Vdivisor %r)) (ite (= __Vdivisor " + zero + ") " + zero
                    + " " + opExpr + "))");
    }
    void visit(AstDiv* nodep) override { handleDivMod(nodep); }
    void visit(AstDivS* nodep) override { handleDivMod(nodep); }
    void visit(AstModDiv* nodep) override { handleDivMod(nodep); }
    void visit(AstModDivS* nodep) override { handleDivMod(nodep); }
    AstNodeExpr* lowerLayoutOperand(AstNodeExpr* operandp) {
        VL_RESTORER(m_layoutRootp);
        VL_RESTORER(m_conditionp);
        m_layoutRootp = VN_IS(operandp, LogAnd) ? operandp : nullptr;
        m_conditionp = nullptr;
        m_sizeGatep = nullptr;
        const int width = operandp->width();
        operandp = VN_AS(iterateSubtreeReturnEdits(operandp->unlinkFrBack()), NodeExpr);
        m_layoutRootp = nullptr;
        if (m_conditionp) {
            // An already lowered text value must not be visited as a new STATE expression.
            operandp = new AstSFormatF{operandp->fileline(), "%s", false,
                                       wrapWithCond(operandp, m_conditionp, width)};
        }
        if (!m_sizeGatep) return operandp;
        AstLogIf* const gatedp = new AstLogIf{operandp->fileline(), m_sizeGatep, operandp};
        gatedp->dtypeSetBit();
        gatedp->user1(true);
        m_sizeGatep = nullptr;
        return VN_AS(iterateSubtreeReturnEdits(gatedp), NodeExpr);
    }
    void visit(AstLogAnd* nodep) override {
        if (nodep != m_layoutRootp || m_inSoftItem || m_inGuardPredicate) {
            visit(static_cast<AstNodeBiop*>(nodep));
            return;
        }
        if (editFormat(nodep)) return;
        // Defer only layout-dependent hard conjuncts, not their unrelated size terms.
        VL_RESTORER(m_sizeGatep);
        AstNodeExpr* const lhsp = lowerLayoutOperand(nodep->lhsp());
        AstNodeExpr* const rhsp = lowerLayoutOperand(nodep->rhsp());
        editSMT(nodep, lhsp, rhsp);
    }
    // Element at offset idxp of operand exprp, with its dependence on random variables
    AstNodeExpr* newElementSelp(AstNodeExpr* const exprp, AstNodeExpr* const idxp) {
        const bool isRand = exprp->user1();
        AstNodeExpr* const selp = newSel(exprp->fileline(), exprp, idxp);
        selp->user1(isRand);
        return selp;
    }
    // Operand exprp of a whole-array comparison, whose elements are read in a loop. A state value
    // other than a variable is evaluated once, into a temporary of blockp the operand is replaced
    // with, instead of again for each element.
    AstNodeExpr* makeArrayOperandp(AstBegin* const blockp, AstNodeExpr* const exprp) {
        if (exprp->user1()) return exprp;
        // Reading a variable's elements directly avoids copying it
        const AstNodeExpr* rootp = exprp;
        while (true) {
            if (const AstArraySel* const selp = VN_CAST(rootp, ArraySel)) {
                rootp = selp->fromp();
            } else if (const AstMemberRef* const memberRefp = VN_CAST(rootp, MemberRef)) {
                rootp = memberRefp->fromp();
            } else {
                break;
            }
        }
        if (VN_IS(rootp, NodeVarRef)) return exprp;
        FileLine* const fl = exprp->fileline();
        AstVar* const varp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VeqOperand"),
                                        exprp->dtypep()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        blockp->addDeclsp(varp);
        AstVarRef* const refp = new AstVarRef{fl, varp, VAccess::READ};
        exprp->replaceWith(refp);
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, exprp});
        return refp;
    }
    // Whether exprp is a row of integral elements, or of rows of them, of a non-random array
    // that a random index selects, also a row of such a row, as in 'frame == target[idx]'
    // with 'bit [7:0] target[8][2]' not randomized, or of a rand array whose rand_mode is used,
    // which may be state when the solver reads it, as with rand_mode(0) or when a
    // randomize(args) call leaves it out (IEEE 1800-2023 18.8, 18.11). A member of a struct
    // element is a term of its own, see lowerRandIndexedStructSel.
    static bool stateRowRandSel(const AstNodeExpr* const exprp) {
        const AstNodeDType* dtypep = exprp->dtypep()->skipRefp();
        if (!VN_IS(dtypep, UnpackArrayDType)) return false;
        while (const AstUnpackArrayDType* const rowDtp = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = rowDtp->subDTypep()->skipRefp();
        }
        if (!dtypep->isIntegralOrPacked()) return false;
        for (const AstArraySel* selp = VN_CAST(exprp, ArraySel); selp;
             selp = VN_CAST(selp->fromp(), ArraySel)) {
            if ((!selp->fromp()->user1() || isModeArray(selp->fromp()))
                && isRandIndex(selp->bitp())) {
                return true;
            }
        }
        return false;
    }
    // Whether exprp converts a fixed-size unpacked array of integral elements, read by the
    // solver, to the opposite range direction, as V3Width does for an operand of a comparison,
    // keeping the elements in place from the left bound (IEEE 1800-2023 7.6). A state array is
    // converted before solving, as any state value.
    static bool isReversingCvt(const AstNodeExpr* const exprp) {
        const AstCvtUnpackToUnpack* const cvtp = VN_CAST(exprp, CvtUnpackToUnpack);
        if (!cvtp || !cvtp->fromp()->user1()) return false;
        const AstUnpackArrayDType* const todtp
            = VN_CAST(cvtp->dtypep()->skipRefp(), UnpackArrayDType);
        const AstUnpackArrayDType* const fromdtp
            = VN_CAST(cvtp->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
        if (!todtp || !fromdtp || todtp->elementsConst() != fromdtp->elementsConst()) return false;
        const AstNodeDType* const tosubp = todtp->subDTypep()->skipRefp();
        const AstNodeDType* const fromsubp = fromdtp->subDTypep()->skipRefp();
        return tosubp->isIntegralOrPacked() && fromsubp->isIntegralOrPacked()
               && tosubp->width() == fromsubp->width();
    }
    // Replace the operands of comparison nodep that convert an array to the opposite range
    // direction (see isReversingCvt) by the arrays they convert, returning whether any was
    // replaced; lowerStateRowEq then pairs the elements from each array's left bound
    static bool stripReversingCvts(AstNodeBiop* const nodep) {
        bool stripped = false;
        for (AstNodeExpr* const opp : {nodep->lhsp(), nodep->rhsp()}) {
            if (!isReversingCvt(opp)) continue;
            AstCvtUnpackToUnpack* const cvtp = VN_AS(opp, CvtUnpackToUnpack);
            cvtp->replaceWith(cvtp->fromp()->unlinkFrBack());
            VL_DO_DANGLING(cvtp->deleteTree(), cvtp);
            stripped = true;
        }
        return stripped;
    }
    // Lower nodep, an equality or inequality of fixed-size unpacked arrays one of which is a
    // row of a non-random array a random index selects (see stateRowRandSel), or of arrays of
    // opposite range directions (see stripReversingCvts), to that of each pair of elements
    // (IEEE 1800-2023 7.6, 11.4.5). The solver reads an element of the row as any integral
    // element of a non-random array selected by a random index; it has no value for the row as
    // a whole. The elements correspond by their position from each operand's left bound, and
    // the terms are as many as the elements.
    void lowerStateRowEq(AstNodeBiop* const nodep) {
        FileLine* const fl = nodep->fileline();
        const bool eq = VN_IS(nodep, Eq);
        AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
        AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
        const AstUnpackArrayDType* const ldtypep
            = VN_AS(lhsp->dtypep()->skipRefp(), UnpackArrayDType);
        const AstUnpackArrayDType* const rdtypep
            = VN_AS(rhsp->dtypep()->skipRefp(), UnpackArrayDType);
        const uint32_t elements = static_cast<uint32_t>(ldtypep->elementsConst());
        UASSERT_OBJ(static_cast<uint32_t>(rdtypep->elementsConst()) == elements, nodep,
                    "Compared unpacked arrays of different sizes");
        std::vector<AstNodeExpr*> termps;
        // In the order of a foreach, from the left bound, as the elements of other arrays
        for (uint32_t i = 0; i < elements; ++i) {
            const uint32_t loffset = ldtypep->declRange().ascending() ? i : elements - 1 - i;
            const uint32_t roffset = rdtypep->declRange().ascending() ? i : elements - 1 - i;
            AstNodeExpr* const lselp
                = newElementSelp(lhsp->cloneTree(false), new AstConst{fl, loffset});
            AstNodeExpr* const rselp
                = newElementSelp(rhsp->cloneTree(false), new AstConst{fl, roffset});
            AstNodeBiop* const termp = eq ? static_cast<AstNodeBiop*>(new AstEq{fl, lselp, rselp})
                                          : new AstNeq{fl, lselp, rselp};
            termp->user1(true);
            termps.push_back(termp);
        }
        VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
        VL_DO_DANGLING(rhsp->deleteTree(), rhsp);
        AstNodeExpr* const newp = eq ? newBalancedp<AstLogAnd>(fl, termps, 0, termps.size())
                                     : newBalancedp<AstLogOr>(fl, termps, 0, termps.size());
        newp->foreach([](AstNodeExpr* const exprp) {
            if (VN_IS(exprp, LogAnd) || VN_IS(exprp, LogOr)) {
                exprp->dtypeSetBit();
                exprp->user1(true);
            }
        });
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        iterate(newp);
    }
    // Fixed-size unpacked arrays are equal when all their elements are
    // (IEEE 1800-2023 7.4.6, 11.2.2). Their solver arrays also have elements outside the
    // declared range, which are free, so an SMT array disequality could hold with every element
    // equal: compare the elements one by one instead. They correspond by their offset from the
    // low bound, as in ArraySel.
    void handleEq(AstNodeBiop* const nodep) {
        if (editRandIndexNullCheck(nodep)) return;
        if (editOneHotCount(nodep)) return;
        if (editFormat(nodep)) return;
        if (stripReversingCvts(nodep)) {
            lowerStateRowEq(nodep);
            return;
        }
        const AstUnpackArrayDType* const adtypep
            = VN_CAST(nodep->lhsp()->dtypep()->skipRefp(), UnpackArrayDType);
        if (adtypep && (stateRowRandSel(nodep->lhsp()) || stateRowRandSel(nodep->rhsp()))) {
            lowerStateRowEq(nodep);
            return;
        }
        // A member of an element at a random index is a whole term of its own, see
        // lowerRandIndexedStructSel
        if (!adtypep || randIndexedArraySel(nodep->lhsp()) || randIndexedArraySel(nodep->rhsp())) {
            editSMT(nodep, nodep->lhsp(), nodep->rhsp());
            return;
        }
        FileLine* const fl = nodep->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        AstNodeExpr* const lhsp = makeArrayOperandp(blockp, nodep->lhsp());
        AstNodeExpr* const rhsp = makeArrayOperandp(blockp, nodep->rhsp());
        // The offset of each element, in a loop that is not unrolled, so the size of the code
        // does not grow with the elements. The elements are visited in the order of a foreach,
        // from the left bound, which keeps the order of the solver terms.
        AstVar* const idxVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VeqIdx"),
                                           nodep->findUInt32DType()};
        idxVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        blockp->addDeclsp(idxVarp);
        const uint32_t elements = static_cast<uint32_t>(adtypep->elementsConst());
        AstNodeExpr* offsetp = new AstVarRef{fl, idxVarp, VAccess::READ};
        if (!adtypep->declRange().ascending()) {
            offsetp = new AstSub{fl, new AstConst{fl, elements - 1}, offsetp};
            offsetp->dtypeFrom(idxVarp);
        }
        AstNodeExpr* const lhsSelp = newElementSelp(lhsp, offsetp->cloneTreePure(false));
        AstNodeExpr* const rhsSelp = newElementSelp(rhsp, offsetp);
        AstEq* const itemp = new AstEq{fl, lhsSelp, rhsSelp};
        itemp->user1(true);
        AstVar* const textVarp = newTextVarp(nodep);
        AstNodeStmt* const appendp = newTermAppendp(
            fl, textVarp, nullptr, VN_AS(iterateSubtreeReturnEdits(itemp), NodeExpr));
        blockp->addDeclsp(textVarp);
        // Starting from the identity, bvand always has at least two operands
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                                        new AstConst{fl, AstConst::String{}, "#b1"}});
        blockp->addStmtsp(
            new AstAssign{fl, new AstVarRef{fl, idxVarp, VAccess::WRITE}, new AstConst{fl, 0U}});
        AstLoop* const loopp = new AstLoop{fl};
        loopp->unroll(VOptionBool::OPT_FALSE);
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp,
            new AstLt{fl, new AstVarRef{fl, idxVarp, VAccess::READ}, new AstConst{fl, elements}}});
        loopp->addStmtsp(appendp);
        loopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, idxVarp, VAccess::WRITE},
            new AstAdd{fl, new AstVarRef{fl, idxVarp, VAccess::READ}, new AstConst{fl, 1U}}});
        blockp->addStmtsp(loopp);
        AstNodeExpr* const allEqp
            = new AstConcatN{fl,
                             new AstConcatN{fl, new AstConst{fl, AstConst::String{}, "(bvand "},
                                            new AstVarRef{fl, textVarp, VAccess::READ}},
                             new AstConst{fl, AstConst::String{}, ")"}};
        AstSFormatF* newp = new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, allEqp}};
        if (VN_IS(nodep, Neq)) newp = new AstSFormatF{fl, "(bvnot %s)", false, newp};
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstEq* nodep) override { handleEq(nodep); }
    void visit(AstNeq* nodep) override { handleEq(nodep); }
    static int bitsFor(uint64_t value) {
        int bits = 1;
        while (bits < 64 && (value >> bits)) ++bits;
        return bits;
    }
    // The operands of the sum nodep, through the additions of its width, in order
    static void sumTerms(AstNodeExpr* nodep, int width, std::vector<AstNodeExpr*>& termsr) {
        AstAdd* const addp = VN_CAST(nodep, Add);
        if (!addp || addp->width() != width) {
            termsr.push_back(nodep);
            return;
        }
        sumTerms(addp->lhsp(), width, termsr);
        sumTerms(addp->rhsp(), width, termsr);
    }
    // The operation T_Op of two operands applied to termps[begin, end) in a balanced tree,
    // so that its depth is logarithmic
    template <typename T_Op>
    static AstNodeExpr* newBalancedp(FileLine* fl, const std::vector<AstNodeExpr*>& termps,
                                     size_t begin, size_t end) {
        if (end - begin == 1) return termps[begin];
        const size_t mid = begin + (end - begin) / 2;
        return new T_Op{fl, newBalancedp<T_Op>(fl, termps, begin, mid),
                        newBalancedp<T_Op>(fl, termps, mid, end)};
    }
    // A sum of many elements of one array, as V3Width expands 'a.sum()' to, each at most a
    // bound, made also of the elements' low bits at the width the largest total needs, which
    // solvers find far easier than the full width. It is that sum alone if the summed values
    // are zero extensions of the elements, else that sum if all values are at most the bound
    // hard constraints keep the elements at or below (see FastConstraintBuilder::elementBound),
    // and the full sum if not, so the same for any values, as a constraint may be turned off.
    bool editNarrowSum(AstAdd* nodep) {
        // Short of so many terms, solvers handle the full sum as fast
        static constexpr size_t minTerms = 32;
        if (m_inGuardPredicate || !nodep->user1()) return false;
        const int width = nodep->width();
        std::vector<AstNodeExpr*> valueps;
        sumTerms(nodep, width, valueps);
        if (valueps.size() < minTerms) return false;
        const AstNodeExpr* fromp = nullptr;
        int elemWidth = 0;
        for (const AstNodeExpr* const valuep : valueps) {
            const AstNodeExpr* elemp = valuep;
            while (const AstExtend* const extendp = VN_CAST(elemp, Extend)) {
                elemp = extendp->lhsp();
            }
            const AstArraySel* const selp = VN_CAST(elemp, ArraySel);
            if (!selp || !VN_IS(selp->bitp(), Const)) return false;
            if (!fromp) {
                fromp = selp->fromp();
                elemWidth = selp->width();
            } else if (!fromp->sameTree(selp->fromp())) {
                return false;
            }
        }
        if (elemWidth > 64) return false;
        uint64_t bound = elemWidth < 64 ? (uint64_t{1} << elemWidth) - 1
                                        : std::numeric_limits<uint64_t>::max();
        bool checked = false;
        const AstVar* arrayVarp = nullptr;
        if (const AstVarRef* const refp = VN_CAST(fromp, VarRef)) {
            arrayVarp = refp->varp();
        } else if (const AstMemberRef* const refp = VN_CAST(fromp, MemberRef)) {
            arrayVarp = refp->varp();
        }
        const auto it = m_elementBounds.find(arrayVarp);
        if (it != m_elementBounds.end() && it->second < bound) {
            bound = it->second;
            checked = true;
        }
        if (bound > std::numeric_limits<uint64_t>::max() / valueps.size()) return false;
        const int valueBits = bitsFor(bound);
        const int sumBits = bitsFor(bound * valueps.size());
        if (sumBits >= width) return false;
        FileLine* const fl = nodep->fileline();
        AstNodeDType* const dtypep = nodep->dtypep();
        V3Number boundNum{fl, width, 0};
        boundNum.setQuad(bound);
        std::vector<AstNodeExpr*> narrowps;
        std::vector<AstNodeExpr*> testps;
        for (AstNodeExpr* const valuep : valueps) {
            AstNodeExpr* termp = new AstSel{fl, valuep->cloneTreePure(false), 0, valueBits};
            if (sumBits > valueBits) termp = new AstExtend{fl, termp, sumBits};
            narrowps.push_back(termp);
            if (checked) {
                testps.push_back(
                    new AstLte{fl, valuep->cloneTreePure(false), new AstConst{fl, boundNum}});
            }
        }
        AstNodeExpr* newp
            = new AstExtend{fl, newBalancedp<AstAdd>(fl, narrowps, 0, narrowps.size()), width};
        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        if (checked) {
            newp = new AstCond{fl, newBalancedp<AstLogAnd>(fl, testps, 0, testps.size()), newp,
                               nodep};
        } else {
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        newp->dtypep(dtypep);
        relinker.relink(newp);
        markRandDependent(newp);
        V3Stats::addStatSum("Optimizations, Constraint sums of narrower values", 1);
        VL_RESTORER(m_inSum);
        m_inSum = true;
        iterate(newp);
        return true;
    }
    void visit(AstAdd* nodep) override {
        if (!m_inSum && editNarrowSum(nodep)) return;
        VL_RESTORER(m_inSum);
        m_inSum = true;
        visit(static_cast<AstNodeBiop*>(nodep));
    }
    void visit(AstNodeBiop* nodep) override {
        if (editOneHotCount(nodep)) return;
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->lhsp(), nodep->rhsp());
    }
    void visit(AstNodeUniop* nodep) override {
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->lhsp());
    }
    // A negation, or an operand of an equivalence, would let an invalid random object select
    // satisfy the constraint
    void visit(AstLogNot* nodep) override {
        VL_RESTORER(m_objIndexRejectp);
        m_objIndexRejectp = "in a negation";
        visit(static_cast<AstNodeUniop*>(nodep));
    }
    void visit(AstLogEq* nodep) override {
        VL_RESTORER(m_objIndexRejectp);
        m_objIndexRejectp = "in an equivalence";
        visit(static_cast<AstNodeBiop*>(nodep));
    }
    void visit(AstXor* nodep) override {
        VL_RESTORER(m_objIndexRejectp);
        if (nodep->width() == 1) m_objIndexRejectp = "in an exclusive or";
        visit(static_cast<AstNodeBiop*>(nodep));
    }
    void visit(AstNodeTriop* nodep) override {
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->lhsp(), nodep->rhsp(), nodep->thsp());
    }
    // State proofs of TRUE/FALSE/ERROR, all absent only when the predicate is RANDOM.
    struct GuardResult final {
        AstNodeExpr* truep;
        AstNodeExpr* falsep;
        AstNodeExpr* errorp;
    };
    AstVar* newGuardVarp(FileLine* const fl, AstBegin* const blockp, AstNodeDType* const dtypep) {
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vguard"), dtypep};
        varp->funcLocal(true);
        // Preserve the single stored branch/proof representation through later substitution.
        varp->noSubst(true);
        // A text, as of a branch, rather than a proof
        varp->solverText(dtypep->isString());
        blockp->addDeclsp(varp);
        return varp;
    }
    // Block holding expression exprp while its receivers are edited, as a declaration since it
    // is not a statement
    static AstBegin* newGuardReadWrapperp(FileLine* const fl, AstNodeExpr* const exprp) {
        AstBegin* const wrapperp = new AstBegin{fl, "[GuardRead]", nullptr, false};
        wrapperp->addDeclsp(exprp);
        return wrapperp;
    }
    static AstVarRef* newGuardRefp(AstVar* const varp, const VAccess access = VAccess::READ) {
        return new AstVarRef{varp->fileline(), varp, access};
    }
    struct GuardRead final {
        bool unresolved = false;  // Receiver value depends on an unsolved index/call
        bool sampled = false;  // Statements were emitted using the error status
        bool checked = false;  // A nullable receiver was checked
    };
    static AstNodeExpr* newNoGuardErrorp(AstVar* const errorVarp) {
        return new AstLogNot{errorVarp->fileline(), newGuardRefp(errorVarp)};
    }
    static bool isStateReductionWith(const AstCMethodHard* const nodep) {
        const VCMethod method = nodep->method();
        return !nodep->user1() && nodep->withp()
               && (method == VCMethod::ARRAY_R_SUM || method == VCMethod::ARRAY_R_PRODUCT
                   || method == VCMethod::ARRAY_R_AND || method == VCMethod::ARRAY_R_OR
                   || method == VCMethod::ARRAY_R_XOR);
    }
    // Native STATE reductions keep checks in the callback that binds their iterators.
    GuardRead sampleNativeGuardWith(AstWith* const withp, AstVar* const errorVarp) {
        FileLine* const fl = withp->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardWith"), nullptr, true};
        AstBegin* const wrapperp
            = newGuardReadWrapperp(fl, VN_AS(withp->exprp()->unlinkFrBack(), NodeExpr));
        const GuardRead read
            = editGuardReceivers(wrapperp->declsp(), blockp, errorVarp, true, true);
        AstNodeExpr* const exprp = VN_AS(wrapperp->declsp()->unlinkFrBack(), NodeExpr);
        VL_DO_DANGLING(wrapperp->deleteTree(), wrapperp);
        if (!read.sampled) {
            withp->addExprp(exprp);
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return read;
        }
        AstVar* const valueVarp = newGuardVarp(fl, blockp, withp->dtypep());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::DTyped{}, withp->dtypep()}});
        blockp->addStmtsp(
            new AstIf{fl, newNoGuardErrorp(errorVarp),
                      new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE), exprp}});
        withp->addExprp(new AstExprStmt{fl, blockp, newGuardRefp(valueVarp)});
        return read;
    }
    // Move receivers out of one cloned leaf in postorder. Every prefix is sampled once;
    // neither prefix scans nor cloning a prefix at every member selection are necessary.
    GuardRead editGuardReceivers(AstNode* const nodep, AstBegin* const blockp,
                                 AstVar* const errorVarp, const bool boundIterators = false,
                                 const bool nativeCallbacks = false) {
        FileLine* const fl = nodep->fileline();
        if (AstCond* const condp = VN_CAST(nodep, Cond)) {
            const bool stateCond = !condp->condp()->user1();
            const bool stateValue = !condp->user1();
            GuardRead result = editGuardReceivers(condp->condp(), blockp, errorVarp,
                                                  boundIterators, nativeCallbacks);
            if (!stateCond || result.unresolved) {
                // The selected arm cannot be sampled before the condition is bound/solved.
                result.unresolved = true;
                return result;
            }
            AstBegin* const thenBlockp
                = new AstBegin{fl, m_uniqueNames.get("__VguardThen"), nullptr, true};
            AstBegin* const elseBlockp
                = new AstBegin{fl, m_uniqueNames.get("__VguardElse"), nullptr, true};
            const GuardRead thenRead = editGuardReceivers(condp->thenp(), thenBlockp, errorVarp,
                                                          boundIterators, nativeCallbacks);
            const GuardRead elseRead = editGuardReceivers(condp->elsep(), elseBlockp, errorVarp,
                                                          boundIterators, nativeCallbacks);
            result.checked |= thenRead.checked || elseRead.checked;
            result.unresolved |= thenRead.unresolved || elseRead.unresolved;
            if (stateValue && !result.unresolved) {
                AstVar* const valueVarp = newGuardVarp(fl, blockp, condp->dtypep());
                thenBlockp->addStmtsp(
                    new AstIf{fl, newNoGuardErrorp(errorVarp),
                              new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE),
                                            condp->thenp()->unlinkFrBack()}});
                elseBlockp->addStmtsp(
                    new AstIf{fl, newNoGuardErrorp(errorVarp),
                              new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE),
                                            condp->elsep()->unlinkFrBack()}});
                blockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstIf{fl, condp->condp()->unlinkFrBack(), thenBlockp, elseBlockp}});
                condp->replaceWith(newGuardRefp(valueVarp));
                VL_DO_DANGLING(pushDeletep(condp), condp);
                result.sampled = true;
            } else if (thenRead.sampled || elseRead.sampled) {
                blockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstIf{fl, condp->condp()->cloneTree(false), thenBlockp, elseBlockp}});
                result.sampled = true;
            } else {
                VL_DO_DANGLING(thenBlockp->deleteTree(), thenBlockp);
                VL_DO_DANGLING(elseBlockp->deleteTree(), elseBlockp);
            }
            return result;
        }
        AstNodeBiop* const logicp = VN_CAST(nodep, NodeBiop);
        if (logicp && (VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr) || VN_IS(nodep, LogIf))
            && !logicp->lhsp()->user1()) {
            // The right operand is only read when the left one does not decide the result
            // (IEEE 1800-2023 11.4.7)
            GuardRead result = editGuardReceivers(logicp->lhsp(), blockp, errorVarp,
                                                  boundIterators, nativeCallbacks);
            if (result.unresolved) return result;
            AstBegin* const rhsBlockp
                = new AstBegin{fl, m_uniqueNames.get("__VguardRhs"), nullptr, true};
            const GuardRead rhsRead = editGuardReceivers(logicp->rhsp(), rhsBlockp, errorVarp,
                                                         boundIterators, nativeCallbacks);
            result.checked |= rhsRead.checked;
            result.unresolved |= rhsRead.unresolved;
            if (!rhsRead.sampled) {
                VL_DO_DANGLING(rhsBlockp->deleteTree(), rhsBlockp);
                return result;
            }
            // An || is decided by a true left operand, an && or -> by a false one
            const bool decidedByTrue = VN_IS(nodep, LogOr);
            const auto newNeedsRhsp = [&](AstNodeExpr* const lhsp) -> AstNodeExpr* {
                return decidedByTrue ? new AstLogNot{fl, lhsp} : lhsp;
            };
            if (!nodep->user1() && !result.unresolved) {
                AstVar* const lhsVarp = newGuardVarp(fl, blockp, nodep->findBitDType());
                AstVar* const valueVarp = newGuardVarp(fl, blockp, nodep->findBitDType());
                blockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstAssign{
                        fl, newGuardRefp(lhsVarp, VAccess::WRITE),
                        new AstLogNot{fl, new AstLogNot{fl, logicp->lhsp()->unlinkFrBack()}}}});
                rhsBlockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstAssign{
                        fl, newGuardRefp(valueVarp, VAccess::WRITE),
                        new AstLogNot{fl, new AstLogNot{fl, logicp->rhsp()->unlinkFrBack()}}}});
                // An && is false where its left operand is, an || or -> true
                AstConst* const decidedValuep = VN_IS(nodep, LogAnd)
                                                    ? new AstConst{fl, AstConst::BitFalse{}}
                                                    : new AstConst{fl, AstConst::BitTrue{}};
                AstNodeStmt* const decidedp
                    = new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE), decidedValuep};
                blockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstIf{fl, newNeedsRhsp(newGuardRefp(lhsVarp)), rhsBlockp, decidedp}});
                nodep->replaceWith(newGuardRefp(valueVarp));
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {
                blockp->addStmtsp(new AstIf{
                    fl, newNoGuardErrorp(errorVarp),
                    new AstIf{fl, newNeedsRhsp(logicp->lhsp()->cloneTree(false)), rhsBlockp}});
            }
            result.sampled = true;
            return result;
        }
        if (nativeCallbacks) {
            if (AstCMethodHard* const methodp = VN_CAST(nodep, CMethodHard)) {
                if (isStateReductionWith(methodp)) {
                    GuardRead result = editGuardReceivers(methodp->fromp(), blockp, errorVarp,
                                                          boundIterators, nativeCallbacks);
                    const GuardRead body = sampleNativeGuardWith(methodp->withp(), errorVarp);
                    result.unresolved |= body.unresolved;
                    result.sampled |= body.sampled;
                    result.checked |= body.checked;
                    return result;
                }
            }
        }
        AstNodeExpr* fromp = nullptr;
        if (AstMemberRef* const selp = VN_CAST(nodep, MemberRef)) {
            fromp = selp->fromp();
        } else if (AstMethodCall* const callp = VN_CAST(nodep, MethodCall)) {
            fromp = callp->fromp();
        }
        bool fromUnresolved = false;
        GuardRead result;
        for (AstNode* const opp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode *childp = opp, *nextp; childp; childp = nextp) {
                nextp = childp->nextp();
                const GuardRead child = editGuardReceivers(childp, blockp, errorVarp,
                                                           boundIterators, nativeCallbacks);
                if (childp == fromp) fromUnresolved = child.unresolved;
                result.unresolved |= child.unresolved;
                result.sampled |= child.sampled;
                result.checked |= child.checked;
            }
        }
        // An element at an invalid index or key is an evaluation error of the guard
        // (IEEE 1800-2023 18.5.12)
        if (AstNodeSel* const checkedSelp = VN_CAST(nodep, NodeSel)) {
            if (AstNodeExpr* const validp = newGuardSelValidp(checkedSelp)) {
                blockp->addStmtsp(
                    new AstIf{fl, newNoGuardErrorp(errorVarp),
                              new AstIf{fl, new AstLogNot{fl, validp},
                                        new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                                      new AstConst{fl, AstConst::BitTrue{}}}}});
                result.sampled = result.checked = true;
            }
        }
        // Propagate unsolved value dependencies once, not by rescanning each receiver prefix.
        if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            result.unresolved |= selp->bitp()->user1() != 0;
        } else if (const AstNodeFTaskRef* const callp = VN_CAST(nodep, NodeFTaskRef)) {
            result.unresolved |= callp->user1() != 0;
        } else if (VN_IS(nodep, LambdaArgRef)) {
            // Native with callbacks already bind iterators; SMT binding occurs later.
            result.unresolved |= !boundIterators;
        }
        // The child's root may have become a sampled conditional value.
        if (AstMemberRef* const selp = VN_CAST(nodep, MemberRef)) {
            fromp = selp->fromp();
        } else if (AstMethodCall* const callp = VN_CAST(nodep, MethodCall)) {
            fromp = callp->fromp();
        }
        if (fromp && fromp->isClassHandleValue() && !fromUnresolved) {
            AstVar* const receiverVarp = newGuardVarp(fl, blockp, fromp->dtypep());
            fromp->replaceWith(newGuardRefp(receiverVarp));
            AstNodeStmt* const samplep
                = new AstAssign{fl, newGuardRefp(receiverVarp, VAccess::WRITE), fromp};
            samplep->addNext(new AstIf{
                fl, new AstEq{fl, newGuardRefp(receiverVarp), new AstConst{fl, AstConst::Null{}}},
                new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                              new AstConst{fl, AstConst::BitTrue{}}}});
            blockp->addStmtsp(new AstIf{fl, newNoGuardErrorp(errorVarp), samplep});
            result.sampled = result.checked = true;
        }
        return result;
    }
    static AstNodeExpr* newGuardJoinp(FileLine* const fl, AstNodeExpr* const lhsp,
                                      AstNodeExpr* const rhsp, const bool both) {
        if (lhsp && rhsp) {
            if (both) return new AstLogAnd{fl, lhsp, rhsp};
            return new AstLogOr{fl, lhsp, rhsp};
        }
        if (!both) return lhsp ? lhsp : rhsp;
        if (lhsp) VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
        if (rhsp) VL_DO_DANGLING(rhsp->deleteTree(), rhsp);
        return nullptr;
    }
    AstNodeExpr* newGuardProofp(AstNodeExpr* const exprp, AstBegin* const blockp) {
        if (!exprp) return nullptr;
        AstVar* const varp = newGuardVarp(exprp->fileline(), blockp, blockp->findBitDType());
        blockp->addStmtsp(
            new AstAssign{exprp->fileline(), newGuardRefp(varp, VAccess::WRITE), exprp});
        return newGuardRefp(varp);
    }
    struct GuardFlags final {
        AstVar* trueVarp;
        AstVar* falseVarp;
        AstVar* errorVarp;
        bool state;
    };
    using GuardFlagsMap = std::map<const AstNodeExpr*, GuardFlags>;
    static void recordGuardFlags(const AstNodeExpr* const exprp, const GuardResult& result,
                                 GuardFlagsMap& flags) {
        const auto varp = [](AstNodeExpr* const refp) -> AstVar* {
            return refp ? VN_AS(refp, VarRef)->varp() : nullptr;
        };
        flags.emplace(exprp, GuardFlags{varp(result.truep), varp(result.falsep),
                                        varp(result.errorp), !exprp->user1()});
    }
    GuardResult newGuardResult(AstNodeExpr* const exprp, AstBegin* const blockp,
                               GuardFlagsMap& flags) {
        FileLine* const fl = exprp->fileline();
        // Recurse even for all-state predicates: FALSE && ERROR and TRUE || ERROR must sift
        // out the invalid leaf in either operand order (IEEE 1800-2023 18.5.12).
        if (const AstLogNot* const notp = VN_CAST(exprp, LogNot)) {
            const GuardResult child = newGuardResult(notp->lhsp(), blockp, flags);
            const GuardResult result{child.falsep, child.truep, child.errorp};
            recordGuardFlags(exprp, result, flags);
            return result;
        }
        const bool isAnd = VN_IS(exprp, LogAnd);
        const bool isIf = VN_IS(exprp, LogIf);
        if (isAnd || isIf || VN_IS(exprp, LogOr)) {
            const AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
            GuardResult lhs = newGuardResult(biopp->lhsp(), blockp, flags);
            // An implication is the disjunction of its negated antecedent and its consequent
            // (IEEE 1800-2023 11.4.7)
            if (isIf) std::swap(lhs.truep, lhs.falsep);
            const GuardResult rhs = newGuardResult(biopp->rhsp(), blockp, flags);
            AstNodeExpr* const truep
                = newGuardProofp(newGuardJoinp(fl, lhs.truep, rhs.truep, isAnd), blockp);
            AstNodeExpr* const falsep
                = newGuardProofp(newGuardJoinp(fl, lhs.falsep, rhs.falsep, !isAnd), blockp);
            AstNodeExpr* errorp = newGuardJoinp(fl, lhs.errorp, rhs.errorp, false);
            AstNodeExpr* const dominantp = isAnd ? falsep : truep;
            if (errorp && dominantp) {
                errorp = new AstLogAnd{fl, new AstLogNot{fl, dominantp->cloneTree(false)}, errorp};
            }
            const GuardResult result{truep, falsep, newGuardProofp(errorp, blockp)};
            recordGuardFlags(exprp, result, flags);
            return result;
        }
        AstVar* const errorVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        AstAssign* const initp = new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                               new AstConst{fl, AstConst::BitFalse{}}};
        blockp->addStmtsp(initp);
        // A single clone is edited by moving receiver paths, not cloning each path prefix.
        // Ordinary cloning also preserves legal state calls that are not classified pure.
        AstBegin* const wrapperp = newGuardReadWrapperp(fl, exprp->cloneTree(false));
        const GuardRead read
            = editGuardReceivers(wrapperp->declsp(), blockp, errorVarp, false, !exprp->user1());
        AstNodeExpr* const valuep = VN_AS(wrapperp->declsp()->unlinkFrBack(), NodeExpr);
        VL_DO_DANGLING(wrapperp->deleteTree(), wrapperp);
        AstNodeExpr* const errorp = read.checked ? newGuardRefp(errorVarp) : nullptr;
        if (!read.sampled) {
            VL_DO_DANGLING(initp->unlinkFrBack()->deleteTree(), initp);
            VL_DO_DANGLING(errorVarp->unlinkFrBack()->deleteTree(), errorVarp);
        }
        if (exprp->user1()) {
            VL_DO_DANGLING(valuep->deleteTree(), valuep);
            const GuardResult result{nullptr, nullptr, errorp};
            recordGuardFlags(exprp, result, flags);
            return result;
        }
        AstVar* const trueVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        AstVar* const falseVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(trueVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(falseVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        AstNodeExpr* sampledValuep = valuep;
        if (errorp) {
            // Native reductions may set ERROR during evaluation. Neither truth proof may be
            // assigned until the complete leaf has been evaluated and its status rechecked.
            AstVar* const valueVarp = newGuardVarp(fl, blockp, valuep->dtypep());
            blockp->addStmtsp(
                new AstIf{fl, newNoGuardErrorp(errorVarp),
                          new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE), valuep}});
            sampledValuep = newGuardRefp(valueVarp);
        }
        AstNodeStmt* samplep = new AstAssign{fl, newGuardRefp(trueVarp, VAccess::WRITE),
                                             new AstLogNot{fl, new AstLogNot{fl, sampledValuep}}};
        samplep->addNext(new AstAssign{fl, newGuardRefp(falseVarp, VAccess::WRITE),
                                       new AstLogNot{fl, newGuardRefp(trueVarp)}});
        if (errorp) samplep = new AstIf{fl, newNoGuardErrorp(errorVarp), samplep};
        blockp->addStmtsp(samplep);
        const GuardResult result{newGuardRefp(trueVarp), newGuardRefp(falseVarp), errorp};
        recordGuardFlags(exprp, result, flags);
        return result;
    }
    AstNodeStmt* newGuardErrorSetp(AstNode* const nodep) {
        UASSERT_OBJ(m_guardItemp, nodep, "Guard formatting outside a constraint item");
        FileLine* const fl = nodep->fileline();
        if (!m_guardItemp->errorVarp) {
            AstVar* const varp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VguardItemError"),
                             nodep->findBitDType()};
            varp->funcLocal(true);
            varp->noSubst(true);
            m_guardItemp->errorVarp = varp;
        }
        return new AstAssign{fl, newGuardRefp(m_guardItemp->errorVarp, VAccess::WRITE),
                             new AstConst{fl, AstConst::BitTrue{}}};
    }
    AstNodeStmt* newGuardErrorReturnp(AstNode* const nodep) {
        FileLine* const fl = nodep->fileline();
        AstNodeStmt* const reportp = newGuardErrorSetp(nodep);
        // The string is only transport. The item status forces a hard failure outside any
        // negation, soft constraint, or RANDOM guard that could otherwise mask this ERROR.
        reportp->addNext(new AstCReturn{fl, new AstSFormatF{fl, "#b0", false, nullptr}});
        return reportp;
    }
    // Move the declarations of each guard predicate block nested in another to the outermost
    // one, with unique names, as the names of nested declarations grow with the depth
    void hoistGuardPredicateDecls(AstNode* const nodesp, AstBegin* const outerp) {
        for (AstNode* nodep = nodesp; nodep; nodep = nodep->nextp()) {
            AstBegin* innerOuterp = outerp;
            AstBegin* const blockp = VN_CAST(nodep, Begin);
            if (blockp && m_guardPredicateBlocks.erase(blockp)) {
                if (!outerp) {
                    innerOuterp = blockp;
                } else if (blockp->declsp()) {
                    for (AstNode* const declp : VNList<AstNode>{blockp->declsp()}) {
                        AstVar* const varp = VN_AS(declp, Var);
                        varp->name(m_uniqueNames.get(varp->name()));
                    }
                    outerp->addDeclsp(blockp->declsp()->unlinkFrBackWithNext());
                }
            }
            if (nodep->op1p()) hoistGuardPredicateDecls(nodep->op1p(), innerOuterp);
            if (nodep->op2p()) hoistGuardPredicateDecls(nodep->op2p(), innerOuterp);
            if (nodep->op3p()) hoistGuardPredicateDecls(nodep->op3p(), innerOuterp);
            if (nodep->op4p()) hoistGuardPredicateDecls(nodep->op4p(), innerOuterp);
        }
    }
    AstNodeExpr* formatGuardPredicate(AstNodeExpr* const exprp, GuardFlagsMap& flags) {
        // A leaf may format another guard predicate, whose blocks are its own
        std::unordered_set<const AstBegin*> outerBlocks;
        outerBlocks.swap(m_guardPredicateBlocks);
        AstNodeExpr* const resultp = formatGuardPredicateLevel(exprp, flags);
        hoistGuardPredicateDecls(resultp, nullptr);
        UASSERT_OBJ(m_guardPredicateBlocks.empty(), resultp, "Guard predicate block not reached");
        m_guardPredicateBlocks.swap(outerBlocks);
        return resultp;
    }
    AstNodeExpr* formatGuardPredicateLevel(AstNodeExpr* const exprp, GuardFlagsMap& flags) {
        FileLine* const fl = exprp->fileline();
        const auto it = flags.find(exprp);
        UASSERT_OBJ(it != flags.end(), exprp, "Missing guard proofs for predicate");
        const GuardFlags proof = it->second;
        flags.erase(it);
        AstNodeExpr* smtp;
        if (AstLogNot* const notp = VN_CAST(exprp, LogNot)) {
            smtp = new AstSFormatF{fl, "(bvnot %s)", false,
                                   formatGuardPredicateLevel(notp->lhsp()->unlinkFrBack(), flags)};
            VL_DO_DANGLING(pushDeletep(exprp), exprp);
        } else if (VN_IS(exprp, LogAnd) || VN_IS(exprp, LogOr) || VN_IS(exprp, LogIf)) {
            AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
            AstNodeExpr* const lhsp
                = formatGuardPredicateLevel(biopp->lhsp()->unlinkFrBack(), flags);
            AstNodeExpr* const rhsp
                = formatGuardPredicateLevel(biopp->rhsp()->unlinkFrBack(), flags);
            const char* const formatp = VN_IS(exprp, LogAnd)  ? "(bvand %s %s)"
                                        : VN_IS(exprp, LogOr) ? "(bvor %s %s)"
                                                              : "(bvor (bvnot %s) %s)";
            smtp = new AstSFormatF{fl, formatp, false, AstNode::addNext(lhsp, rhsp)};
            VL_DO_DANGLING(pushDeletep(exprp), exprp);
        } else if (proof.state) {
            // State predicates use the sampled truth, not a repeated possibly invalid read.
            smtp = getConstFormat(newGuardRefp(proof.trueVarp));
            VL_DO_DANGLING(pushDeletep(exprp), exprp);
        } else {
            VL_RESTORER(m_inGuardPredicate);
            m_inGuardPredicate = true;
            smtp = VN_AS(iterateSubtreeReturnEdits(exprp), NodeExpr);
        }
        if (!proof.trueVarp && !proof.falseVarp && !proof.errorVarp) return smtp;
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardPredicate"), nullptr, true};
        m_guardPredicateBlocks.emplace(blockp);
        if (proof.errorVarp) {
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(proof.errorVarp), newGuardErrorReturnp(blockp)});
        }
        if (proof.trueVarp) {
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(proof.trueVarp),
                          new AstCReturn{fl, new AstSFormatF{fl, "#b1", false, nullptr}}});
        }
        if (proof.falseVarp) {
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(proof.falseVarp),
                          new AstCReturn{fl, new AstSFormatF{fl, "#b0", false, nullptr}}});
        }
        blockp->addStmtsp(new AstCReturn{fl, smtp});
        return newReturnedTextp(fl, blockp);
    }
    // Format a bound reduction element of a guard, carrying receiver ERROR to its item.
    AstNodeExpr* formatGuardElementValue(AstNodeExpr* const exprp) {
        FileLine* const fl = exprp->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardElement"), nullptr, true};
        AstVar* const errorVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        // Sampling can replace a root conditional; keep it owned until the walk is finished.
        AstBegin* const wrapperp = newGuardReadWrapperp(fl, exprp->cloneTree(false));
        const GuardRead read = editGuardReceivers(wrapperp->declsp(), blockp, errorVarp);
        AstNode* const sampledClonep = wrapperp->declsp()->unlinkFrBack();
        VL_DO_DANGLING(wrapperp->deleteTree(), wrapperp);
        VL_DO_DANGLING(sampledClonep->deleteTree(), sampledClonep);
        // Keep symbolic receiver paths intact for solver registration and member naming.
        if (!read.sampled) {
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return VN_AS(iterateSubtreeReturnEdits(exprp), NodeExpr);
        }
        if (read.checked) {
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(errorVarp), newGuardErrorReturnp(blockp)});
        }
        blockp->addStmtsp(new AstCReturn{fl, VN_AS(iterateSubtreeReturnEdits(exprp), NodeExpr)});
        return newReturnedTextp(fl, blockp);
    }
    // Validate a complete STATE subtree before it becomes a residual guard constant.
    AstNodeExpr* formatStateGuardValue(AstNodeExpr* const exprp) {
        // Leaves cannot dereference a receiver or contain a reduction callback.
        if (VN_IS(exprp, Const) || VN_IS(exprp, VarRef) || VN_IS(exprp, LambdaArgRef)) {
            return getConstFormat(exprp);
        }
        FileLine* const fl = exprp->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardNative"), nullptr, true};
        AstVar* const errorVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        AstBegin* const wrapperp = newGuardReadWrapperp(fl, exprp->cloneTree(false));
        const GuardRead read
            = editGuardReceivers(wrapperp->declsp(), blockp, errorVarp, false, true);
        AstNodeExpr* const valuep = VN_AS(wrapperp->declsp()->unlinkFrBack(), NodeExpr);
        VL_DO_DANGLING(wrapperp->deleteTree(), wrapperp);
        if (!read.sampled) {
            VL_DO_DANGLING(valuep->deleteTree(), valuep);
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return getConstFormat(exprp);
        }
        // The current visitor may still own exprp; edit only its fresh clone.
        VL_DO_DANGLING(pushDeletep(exprp), exprp);
        AstVar* const valueVarp = newGuardVarp(fl, blockp, valuep->dtypep());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::DTyped{}, valuep->dtypep()}});
        blockp->addStmtsp(
            new AstIf{fl, newNoGuardErrorp(errorVarp),
                      new AstAssign{fl, newGuardRefp(valueVarp, VAccess::WRITE), valuep}});
        if (read.checked) {
            blockp->addStmtsp(new AstIf{fl, newGuardRefp(errorVarp), newGuardErrorSetp(blockp)});
        }
        return getConstFormat(new AstExprStmt{fl, blockp, newGuardRefp(valueVarp)});
    }
    void visit(AstLogIf* nodep) override {
        // Like a conjunction or disjunction, an implication is a predicate of the constraint
        // only where it is not a value, so whether its consequent took the validity of an
        // object select passes on to its parent (see checkObjIndexValidated)
        const uint32_t validatedBefore = m_objIndexValidations;
        VL_RESTORER(m_inComparison);
        m_inComparison = false;
        // Its antecedent, unlike its consequent; one scan of the antecedent, whose own
        // implications scan only their antecedents again
        rejectRandObjIndex(nodep->lhsp(), "in an implication antecedent");
        // The caller knows this is a constraint implication, not a value conditional.
        FileLine* const fl = nodep->fileline();
        // Only of a constraint implication is the antecedent a guard condition whose index reads
        // are checked (see newGuardSelValidp), not of one in an expression
        VL_RESTORER(m_valueImplication);
        m_valueImplication = !nodep->user2();
        AstCond* const condp
            = new AstCond{fl, nodep->lhsp()->unlinkFrBack(), nodep->rhsp()->unlinkFrBack(),
                          new AstConst{fl, AstConst::BitTrue{}}};
        condp->dtypeSetBit();
        condp->user1(true);
        nodep->replaceWith(condp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        editConstraintGuard(condp);
        m_objIndexValidated = m_objIndexValidations != validatedBefore;
    }
    void editConstraintGuard(AstCond* const nodep) {
        FileLine* const fl = nodep->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        // A solver guard of each element of a foreach that does not depend on the element is
        // named once (see newTableTermp), else its text repeats for every element
        const bool elementInvariant = !m_foreachIdxVars.empty() && nodep->condp()->user1()
                                      && !referencesForeachIdx(nodep->condp());
        GuardFlagsMap flags;
        GuardResult result;
        {
            VL_RESTORER(m_allowFieldStaging);
            VL_RESTORER(m_inGuardCondition);
            m_allowFieldStaging = false;
            m_inGuardCondition = true;
            result = newGuardResult(nodep->condp(), blockp, flags);
            AstNodeExpr* const predicatep = nodep->condp()->unlinkFrBack();
            AstNodeExpr* const textp = formatGuardPredicate(predicatep, flags);
            if (elementInvariant) {
                ++m_statElemGuardNames;
                nodep->condp(newTableTermp(textp, 1));
            } else {
                nodep->condp(textp);
            }
        }
        UASSERT_OBJ(flags.empty(), nodep, "Unconsumed guard predicate proofs");
        AstNodeExpr* const thenTextp = formatValueRegion(nodep->thenp());
        AstNodeExpr* const elseTextp = formatValueRegion(nodep->elsep());
        AstSFormatF* const smtp = editSMT(nodep, nodep->condp(), thenTextp, elseTextp);
        // The predicate reads the proofs of its parts even if none decides the whole guard
        if (!blockp->stmtsp()) {
            VL_DO_DANGLING(blockp->deleteTree(), blockp);
            return;
        }
        AstVar* const trueVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        AstVar* const falseVarp = newGuardVarp(fl, blockp, blockp->findBitDType());
        AstVar* const errorVarp
            = result.errorp ? newGuardVarp(fl, blockp, blockp->findBitDType()) : nullptr;
        blockp->addStmtsp(
            new AstAssign{fl, newGuardRefp(trueVarp, VAccess::WRITE),
                          result.truep ? result.truep : new AstConst{fl, AstConst::BitFalse{}}});
        blockp->addStmtsp(
            new AstAssign{fl, newGuardRefp(falseVarp, VAccess::WRITE),
                          result.falsep ? result.falsep : new AstConst{fl, AstConst::BitFalse{}}});
        if (errorVarp) {
            blockp->addStmtsp(
                new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE), result.errorp});
            // ERROR is reported to the active item, not encoded as a boolean value.
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(errorVarp), newGuardErrorReturnp(blockp)});
        }
        AstVar* const thenVarp = newGuardVarp(fl, blockp, blockp->findStringDType());
        AstVar* const elseVarp = newGuardVarp(fl, blockp, blockp->findStringDType());
        // Each branch is lowered and stored exactly once, including nested guards. Cloning
        // either branch into a fast path would double the AST at every mixed-guard depth.
        AstNodeExpr* const thenp = VN_AS(smtp->exprsp()->nextp(), NodeExpr);
        AstNodeExpr* const elsep = VN_AS(thenp->nextp(), NodeExpr);
        thenp->replaceWith(newGuardRefp(thenVarp));
        elsep->replaceWith(newGuardRefp(elseVarp));
        blockp->addStmtsp(
            new AstIf{fl, new AstLogNot{fl, newGuardRefp(falseVarp)},
                      new AstAssign{fl, newGuardRefp(thenVarp, VAccess::WRITE), thenp}});
        blockp->addStmtsp(
            new AstIf{fl, new AstLogNot{fl, newGuardRefp(trueVarp)},
                      new AstAssign{fl, newGuardRefp(elseVarp, VAccess::WRITE), elsep}});
        blockp->addStmtsp(
            new AstIf{fl, newGuardRefp(trueVarp), new AstCReturn{fl, newGuardRefp(thenVarp)}});
        blockp->addStmtsp(
            new AstIf{fl, newGuardRefp(falseVarp), new AstCReturn{fl, newGuardRefp(elseVarp)}});
        VNRelinker relinker;
        smtp->unlinkFrBack(&relinker);
        blockp->addStmtsp(new AstCReturn{fl, smtp});
        relinker.relink(newReturnedTextp(fl, blockp));
    }
    // Lower one numeric arm, keeping its preparation and range default inside that arm.
    AstBegin* newValueConditionalArm(AstNodeExpr* exprp, AstVar* const valueVarp) {
        FileLine* const fl = exprp->fileline();
        const int width = exprp->width();
        AstBegin* const blockp = new AstBegin{fl, m_uniqueNames.get("__VvalueArm"), nullptr, true};
        VL_RESTORER(m_valuePreparationp);
        VL_RESTORER(m_conditionp);
        m_valuePreparationp = blockp;
        m_conditionp = nullptr;
        exprp = VN_AS(iterateSubtreeReturnEdits(exprp->unlinkFrBack()), NodeExpr);
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, valueVarp, VAccess::WRITE},
                                        wrapWithCond(exprp, m_conditionp, width)});
        return blockp;
    }
    // A native STATE selector is sampled once and prepares only its selected numeric arm.
    void editStateValueConditional(AstCond* const nodep) {
        FileLine* const fl = nodep->fileline();
        UASSERT_OBJ(m_valuePreparationp, nodep, "Value conditional outside an expression region");
        AstVar* const selectorp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VvalueSelector"),
                         nodep->condp()->dtypep()};
        AstVar* const valuep
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VselectedValue"),
                         nodep->findStringDType()};
        selectorp->funcLocal(true);
        valuep->funcLocal(true);
        valuep->solverText(true);
        selectorp->noSubst(true);
        valuep->noSubst(true);
        m_valuePreparationp->addDeclsp(selectorp);
        m_valuePreparationp->addDeclsp(valuep);
        m_valuePreparationp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, selectorp, VAccess::WRITE}, nodep->condp()->unlinkFrBack()});
        AstBegin* const thenp = newValueConditionalArm(nodep->thenp(), valuep);
        AstBegin* const elsep = newValueConditionalArm(nodep->elsep(), valuep);
        m_valuePreparationp->addStmtsp(
            new AstIf{fl, new AstVarRef{fl, selectorp, VAccess::READ}, thenp, elsep});
        nodep->replaceWith(
            new AstSFormatF{fl, "%s", false, new AstVarRef{fl, valuep, VAccess::READ}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstCond* nodep) override {
        // Neither its condition nor the value of an arm, whose validity would not be selected
        VL_RESTORER(m_objIndexRejectp);
        m_objIndexRejectp = "in a conditional expression";
        // Native selectors sample once; pure symbolic scalar selectors build a value ite.
        // Receiver-bearing selectors retain their baseline path.
        if (m_allowFieldStaging && m_valuePreparationp && nodep->user1() && nodep->condp()->user1()
            && !isRandModeChoice(nodep->condp())
            && !nodep->condp()->exists([](const AstNodeExpr* exprp) {
                   return VN_IS(exprp, MemberRef) || VN_IS(exprp, StructSel)
                          || VN_IS(exprp, NodeSel) || VN_IS(exprp, CMethodHard)
                          || VN_IS(exprp, NodeFTaskRef);
               })) {
            // Keep arm preparation in this VALUE region without materializing every ite suffix.
            editSMT(nodep, nodep->condp(), nodep->thenp(), nodep->elsep());
            return;
        }
        if (m_allowFieldStaging && m_valuePreparationp && nodep->user1()
            && !nodep->condp()->user1() && !isRandModeChoice(nodep->condp())) {
            editStateValueConditional(nodep);
            return;
        }
        // Value conditionals retain ordinary value semantics. In particular, an invalid value
        // arm must not become boolean FALSE merely because constraint guards use that status.
        VL_RESTORER(m_allowFieldStaging);
        m_allowFieldStaging = false;
        if (editFormat(nodep)) return;
        if (nodep->condp()->user1()) {
            editSMT(nodep, nodep->condp(), nodep->thenp(), nodep->elsep());
            return;
        }
        if (isRandModeChoice(nodep->condp())) {
            // A generated mode gate may still be an SMT-name prefix. Keep its typed Cond
            // until hoistRandModeOverSelectAndMember lifts it around the complete access.
            iterate(nodep->thenp());
            iterate(nodep->elsep());
            nodep->dtypeSetString();
            return;
        }
        iterate(nodep->thenp());
        iterate(nodep->elsep());
        UASSERT_OBJ(nodep->thenp()->isString() && nodep->elsep()->isString(), nodep,
                    "Value conditional arms not converted to strings");
        FileLine* const fl = nodep->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VvalueConditional"),
                           new AstIf{fl, nodep->condp()->unlinkFrBack(),
                                     new AstCReturn{fl, nodep->thenp()->unlinkFrBack()},
                                     new AstCReturn{fl, nodep->elsep()->unlinkFrBack()}},
                           true};
        nodep->replaceWith(newReturnedTextp(fl, blockp));
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstReplicate* nodep) override {
        // Biop, but RHS is harmful
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->srcp());
    }
    void visit(AstCvtUnpackToUnpack* nodep) override {
        if (editFormat(nodep)) return;
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: Conversion of a randomized unpacked array to "
                                     "the opposite range direction in a constraint.");
        // Continue with the unconverted operand, so the enclosing expression still lowers;
        // under --bbox-unsup the elements are then not reversed
        iterateChildren(nodep);
        nodep->replaceWith(nodep->fromp()->unlinkFrBack());
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // An x or z in index or key indexp of a select, written or of a 4-state parameter, is an
    // error (IEEE 1800-2023 18.3); the index is then 0, so it is formatted as a value
    void checkTwoStateIndex(AstNodeExpr* indexp) {
        if (checkTwoState(indexp)) return;
        AstConst* const zerop
            = new AstConst{indexp->fileline(), AstConst::WidthedValue{}, indexp->width(), 0};
        zerop->dtypeFrom(indexp);
        indexp->replaceWith(zerop);
        VL_DO_DANGLING(pushDeletep(indexp), indexp);
    }
    void visit(AstSel* nodep) override {
        if (editFormat(nodep)) return;
        checkTwoStateIndex(nodep->lsbp());
        FileLine* const fl = nodep->fileline();
        const int width = nodep->widthConst();
        const int fromWidth = nodep->fromp()->width();
        const AstConst* const lsbConstp = VN_CAST(nodep->lsbp(), Const);
        if (lsbConstp && lsbConstp->num().fitsInUInt()
            && static_cast<uint64_t>(lsbConstp->toUInt()) + width
                   <= static_cast<uint64_t>(fromWidth)) {
            const uint32_t lsb = lsbConstp->toUInt();
            editSMT(nodep, nodep->fromp(), new AstSFormatF{fl, cvtToStr(lsb), false, nullptr},
                    new AstSFormatF{fl, cvtToStr(lsb + width - 1), false, nullptr});
            return;
        }
        AstNodeExpr* const lsbp = nodep->lsbp();
        if (!lsbConstp && lsbp->width() <= VL_QUADSIZE && !isRandIndex(lsbp) && lsbp->isPure()) {
            // A position computed when randomize() is called is a plain extract where all the
            // bits are in range, whose size does not grow with the width as a shift's does. It
            // is read several times, so one with side effects is the shift below, reading it
            // once (IEEE 1800-2023 18.5.12).
            AstNodeExpr* const posp
                = lsbp->isSigned() ? static_cast<AstNodeExpr*>(new AstExtendS{
                                         fl, lsbp->cloneTreePure(false), VL_QUADSIZE})
                                   : new AstExtend{fl, lsbp->cloneTreePure(false), VL_QUADSIZE};
            AstNodeExpr* const inRangep = new AstLogAnd{
                fl,
                new AstGteS{fl, posp->cloneTreePure(false),
                            new AstConst{fl, AstConst::WidthedValue{}, VL_QUADSIZE, 0}},
                new AstLteS{fl, posp,
                            new AstConst{fl, AstConst::Unsized64{},
                                         static_cast<uint64_t>(fromWidth - width)}}};
            AstNodeExpr* const shiftp = newShiftedSelp(fl, nodep->fromp()->cloneTreePure(false),
                                                       lsbp->cloneTreePure(false), width);
            AstNodeExpr* const hip = new AstAdd{
                fl, new AstExtend{fl, lsbp->cloneTreePure(false), VL_QUADSIZE},
                new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(width - 1)}};
            AstSFormatF* const extractp = editSMT(
                nodep, nodep->fromp(), new AstSFormatF{fl, "%0d", false, lsbp->unlinkFrBack()},
                new AstSFormatF{fl, "%0d", false, hip});
            AstNodeExpr* const otherwisep = VN_AS(iterateSubtreeReturnEdits(shiftp), NodeExpr);
            editStateInRange(extractp, inRangep, width, otherwisep);
            return;
        }
        AstSel* const selp = newShiftedSelp(fl, nodep->fromp()->unlinkFrBack(),
                                            nodep->lsbp()->unlinkFrBack(), width);
        nodep->replaceWith(selp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        iterate(selp);
    }
    // The 'width' bits of 'fromp' from 'lsbp' on, as a shift right by the position, as bits out
    // of range read zero (IEEE 1800-2023 11.5.1), over zeros appended below for a part-select
    // starting below the value. The extension is wide enough that neither the position nor the
    // shift wraps.
    static AstSel* newShiftedSelp(FileLine* fl, AstNodeExpr* fromp, AstNodeExpr* lsbp, int width) {
        const int padWidth = width - 1;
        const int extWidth = std::max(fromp->width() + padWidth, lsbp->width()) + 1;
        if (padWidth) {
            fromp = new AstConcat{fl, fromp,
                                  new AstConst{fl, AstConst::WidthedValue{}, padWidth, 0}};
            fromp->user1(true);
        }
        fromp = new AstExtend{fl, fromp, extWidth};
        fromp->user1(true);
        // V3Width narrows a position to the bits that address the value, keeping its
        // signedness, so only a full-width position may be negative
        if (lsbp->isSigned() && lsbp->width() >= VL_IDATASIZE) {
            lsbp = new AstExtendS{fl, lsbp, extWidth};
        } else {
            lsbp = new AstExtend{fl, lsbp, extWidth};
        }
        lsbp->user1(true);
        if (padWidth) {
            lsbp = new AstAdd{fl, lsbp,
                              new AstConst{fl, AstConst::WidthedValue{}, extWidth,
                                           static_cast<uint32_t>(padWidth)}};
            lsbp->user1(true);
        }
        AstShiftR* const shiftp = new AstShiftR{fl, fromp, lsbp, extWidth};
        shiftp->user1(true);
        AstSel* const selp = new AstSel{fl, shiftp, 0, width};
        selp->user1(true);
        return selp;
    }
    // A constrained mark is not a rand qualifier. Only owned scalar STATE-index reads
    // have a stable canonical name and a storage type this staging path can preserve.
    AstMemberDType* canonicalStateMemberp(const AstStructSel* const selp) {
        const AstNodeSel* const atp = frontElemSelp(selp->fromp());
        if (!atp || isRandIndex(atp->bitp())) return nullptr;
        const AstVarRef* const arrp = VN_CAST(atp->fromp(), VarRef);
        if (!arrp || !isSizeBackedStructContainer(arrp->varp())
            || arrp->varp()->rand() != VRandAttr::RAND || arrp->varp()->lifetime().isStatic())
            return nullptr;
        if (atp->bitp()->exists([](const AstNodeExpr* const exprp) {
                if (const AstVarRef* const refp = VN_CAST(exprp, VarRef))
                    return !refp->varp()->isClassMember();
                return VN_IS(exprp, NodeSel) || VN_IS(exprp, MemberRef)
                       || VN_IS(exprp, NodeFTaskRef) || VN_IS(exprp, CMethodHard);
            }))
            return nullptr;
        const AstStructDType* const dtypep
            = VN_AS(atp->fromp()->dtypep()->skipRefp()->subDTypep()->skipRefp(), StructDType);
        AstMemberDType* const memberp
            = VN_AS(m_memberMap.findMember(dtypep, selp->name()), MemberDType);
        const AstBasicDType* const basicp = VN_CAST(memberp->dtypeSkipRefp(), BasicDType);
        if (memberp->rand() != VRandAttr::RAND || !basicp || basicp->isOpaque()
            || !basicp->isIntegralOrPacked()
            || VN_IS(memberp->subDTypep()->skipRefToEnump(), EnumDType))
            return nullptr;
        return memberp;
    }

    AstMemberDType* stageableMemberp(const AstStructSel* const selp) {
        if (!m_stagedFieldsp || m_stagingField || !m_allowFieldStaging || !m_classp
            || !m_valuePreparationp)
            return nullptr;
        return canonicalStateMemberp(selp);
    }

    // Bounds use the original STATE index's value; name normalization is separate.
    static AstNodeExpr* newFieldIndexWidthp(AstNodeExpr* const indexp, const int width) {
        UASSERT_OBJ(width >= indexp->width(), indexp, "Field index bounds must not truncate");
        if (width == indexp->width()) return indexp;
        FileLine* const fl = indexp->fileline();
        AstNodeExpr* const resultp
            = indexp->isSigned() ? static_cast<AstNodeExpr*>(new AstExtendS{fl, indexp, width})
                                 : new AstExtend{fl, indexp, width};
        resultp->dtypeChgSigned(indexp->dtypep()->skipRefp()->numeric());
        return resultp;
    }

    // The nonnegative signed-int size proxy cannot select an index at or above INT_MAX.
    // Keep the full index for this test; narrowing is only for a guarded canonical name.
    static AstNodeExpr* newPossibleFieldIndexp(AstNodeExpr* indexp) {
        FileLine* const fl = indexp->fileline();
        const int width = std::max(32, indexp->width());
        indexp = newFieldIndexWidthp(indexp, width);
        return new AstLogAnd{
            fl,
            new AstLteS{fl, new AstConst{fl, AstConst::WidthedValue{}, width, 0},
                        indexp->cloneTreePure(false)},
            new AstLtS{fl, indexp, new AstConst{fl, AstConst::WidthedValue{}, width, 0x7fffffff}}};
    }

    // record_struct_arr names every dynamic-array/queue index with eight hex digits.
    static void normalizeFieldNameIndex(AstSFormatF* const namep) {
        AstSFormatF* const indexp = VN_AS(namep->exprsp()->nextp(), SFormatF);
        AstNodeExpr* const valuep = indexp->exprsp()->unlinkFrBack();
        indexp->addExprsp(new AstCCast{valuep->fileline(), valuep, 32});
    }

    void editStagedMember(AstStructSel* const nodep, AstMemberDType* const memberp) {
        StagedFieldGroup& group = *m_stagedFieldsp;
        StagedFieldGroup& phaseGroup = group.parentp ? *group.parentp : group;
        FileLine* const fl = nodep->fileline();
        if (!phaseGroup.phasep) {
            phaseGroup.phasep = newStagedMemberp(phaseGroup, m_memberMap, m_uniqueNames,
                                                 "__Vfield_size_phase", nodep->findBitDType());
        }
        group.phasep = phaseGroup.phasep;
        if (!group.resetp)
            group.resetp
                = newStagedTaskp(group, m_memberMap, m_uniqueNames, "__Vreset_staged_fields");
        if (!group.registrationsp)
            group.registrationsp = new AstBegin{fl, "__Vstaged_registrations", nullptr, true};
        // The element select (see canonicalStateMemberp)
        const AstNodeSel* const atp = VN_AS(nodep->fromp(), NodeSel);
        AstVar* const arrVarp = VN_AS(atp->fromp(), VarRef)->varp();
        AstVar* const sizeVarp = VN_AS(arrVarp->user4p(), Var);
        AstNodeExpr* const indexp = atp->bitp()->cloneTreePure(false);
        AstVar* const savedIndexp = newStagedMemberp(group, m_memberMap, m_uniqueNames,
                                                     "__Vstaged_index", indexp->dtypep());
        AstVar* const namep = newStagedMemberp(group, m_memberMap, m_uniqueNames, "__Vstaged_name",
                                               nodep->findStringDType());
        namep->solverText(true);
        AstVar* const storagep = newStagedMemberp(group, m_memberMap, m_uniqueNames,
                                                  "__Vstaged_value", memberp->subDTypep());
        AstVar* const neededp = newStagedMemberp(group, m_memberMap, m_uniqueNames,
                                                 "__Vstaged_needed", nodep->findBitDType());
        group.resetp->addStmtsp(new AstAssign{fl, newStagedRefp(fl, neededp, VAccess::WRITE),
                                              new AstConst{fl, AstConst::BitFalse{}}});
        // The original accessor is used only by the alternative native rand-mode branch,
        // as in the normal StructSel path. It is not duplicated as a pure solver value.
        AstNodeExpr* const origp = nodep->cloneTree(false);
        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        VL_RESTORER(m_stagingField);
        VL_RESTORER(m_deferRandModeHoist);
        VL_RESTORER(m_conditionp);
        VL_RESTORER(m_allowFieldStaging);
        m_stagingField = true;
        m_deferRandModeHoist = true;
        m_conditionp = nullptr;
        AstSFormatF* const canonicalp = VN_AS(iterateSubtreeReturnEdits(nodep), SFormatF);
        AstNodeExpr* const actualRangep = m_conditionp;
        m_conditionp = nullptr;
        // Lift the existing array-mode choice while its typed prefix is still visible.
        // The frozen value is the selected member, never the zero-width array prefix.
        AstNodeExpr* modeChoicep = nullptr;
        if (AstCond* const modep = VN_CAST(canonicalp->exprsp(), Cond)) {
            if (isRandModeChoice(modep->condp())) {
                modeChoicep = modep->condp()->unlinkFrBack();
                AstNodeExpr* const activep = modep->thenp()->unlinkFrBack();
                modep->replaceWith(activep);
                VL_DO_DANGLING(pushDeletep(modep), modep);
            }
        }
        AstSFormatF* const savedNamep = canonicalp->cloneTreePure(false);
        AstSFormatF* const indexFormatp = VN_AS(savedNamep->exprsp()->nextp(), SFormatF);
        AstNodeExpr* oldIndexp = indexFormatp->exprsp()->unlinkFrBackWithNext();
        VL_DO_DANGLING(oldIndexp->deleteTree(), oldIndexp);
        indexFormatp->addExprsp(newStagedRefp(fl, savedIndexp, VAccess::READ));
        normalizeFieldNameIndex(savedNamep);
        const int width = std::max(indexp->width(), sizeVarp->width());
        AstNodeExpr* const indexTermp
            = newFieldIndexWidthp(newStagedRefp(fl, savedIndexp, VAccess::READ), width);
        AstVarRef* const sizeRefp
            = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule), sizeVarp, VAccess::READ};
        sizeRefp->user1(true);
        AstNodeExpr* const sizeTermp
            = adjustWidth(fl, sizeRefp, width, sizeVarp->dtypep()->numeric());
        sizeTermp->user1(true);
        AstNodeExpr* const prospectivep
            = new AstLogAnd{fl,
                            new AstLteS{fl, new AstConst{fl, AstConst::WidthedValue{}, width, 0},
                                        indexTermp->cloneTreePure(false)},
                            new AstLtS{fl, indexTermp, sizeTermp}};
        prospectivep->user1(true);
        VN_AS(prospectivep, LogAnd)->rhsp()->user1(true);
        std::set<std::string> guardVars;
        m_allowFieldStaging = false;
        AstNodeExpr* guardp;
        {
            VL_RESTORER(m_constraintVarsp);
            m_constraintVarsp = &guardVars;
            guardp = VN_AS(iterateSubtreeReturnEdits(prospectivep), NodeExpr);
        }
        guardp->user1(true);
        UASSERT_OBJ(m_sizeGuardVarsp, canonicalp, "Staged read outside constraint");
        m_sizeGuardVarsp->insert(guardVars.begin(), guardVars.end());
        AstCond* const valuep = new AstCond{
            fl, guardp, new AstSFormatF{fl, "%s", false, newStagedRefp(fl, namep, VAccess::READ)},
            getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, memberp->width(), 0})};
        valuep->dtypep(memberp->subDTypep());
        valuep->user1(true);
        AstNodeExpr* const textp = VN_AS(iterateSubtreeReturnEdits(valuep), NodeExpr);
        AstNodeExpr* const currentIndexp
            = newFieldIndexWidthp(newStagedRefp(fl, savedIndexp, VAccess::READ), width);
        AstCMethodHard* const currentSizep = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(arrVarp->user2p(), NodeModule), arrVarp, VAccess::READ},
            VCMethod::DYN_SIZE};
        currentSizep->dtypeSetInt();
        AstNodeExpr* const currentLengthp
            = adjustWidth(fl, currentSizep, width, currentSizep->dtypep()->numeric());
        AstNodeExpr* const nativeAvailablep
            = new AstLogAnd{fl,
                            new AstLteS{fl, new AstConst{fl, AstConst::WidthedValue{}, width, 0},
                                        currentIndexp->cloneTreePure(false)},
                            new AstLtS{fl, currentIndexp, currentLengthp}};
        AstNodeExpr* needp = new AstLogNot{fl, nativeAvailablep};
        const RandomizeMode mode = {.asUQuad = arrVarp->user1()};
        if (mode.usesMode) {
            UASSERT_OBJ(m_randModeVarp, canonicalp, "Missing mode owner for staged field");
            AstDynArraySel* const modep
                = new AstDynArraySel{fl, newStagedRefp(fl, m_randModeVarp, VAccess::READ),
                                     new AstConst{fl, mode.index}};
            modep->dtypeSetUInt32();
            needp = new AstLogAnd{fl, needp, modep};
        }
        AstCMethodHard* const writep = new AstCMethodHard{
            fl,
            new AstVarRef{fl, VN_CAST(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_WRITE_VAR};
        writep->dtypeSetVoid();
        writep->addPinsp(newStagedRefp(fl, storagep, VAccess::WRITE));
        writep->addPinsp(
            new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(memberp->width())});
        writep->addPinsp(newStagedRefp(fl, namep, VAccess::READ));
        writep->addPinsp(new AstConst{fl, 0});
        if (mode.usesMode) writep->addPinsp(new AstConst{fl, mode.index});
        AstIf* const registrationp
            = new AstIf{fl, newStagedRefp(fl, neededp, VAccess::READ), writep->makeStmt()};
        group.registrationsp->addStmtsp(registrationp);
        if (group.registerp) {
            AstNodeStmt* const copyp = registrationp->cloneTree(false);
            copyp->foreach([&](AstCMethodHard* const methodp) {
                if (methodp->method() != VCMethod::RANDOMIZER_WRITE_VAR) return;
                AstNodeExpr* const oldp = methodp->fromp()->unlinkFrBack();
                methodp->fromp(newStagedRefp(fl, group.registerGenp, VAccess::READWRITE));
                VL_DO_DANGLING(oldp->deleteTree(), oldp);
            });
            group.registerp->addStmtsp(copyp);
        }
        AstNodeStmt* const preparep
            = new AstAssign{fl, newStagedRefp(fl, savedIndexp, VAccess::WRITE), indexp};
        preparep->addNext(new AstAssign{fl, newStagedRefp(fl, neededp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        AstNodeStmt* const validp
            = new AstAssign{fl, newStagedRefp(fl, namep, VAccess::WRITE), savedNamep};
        validp->addNext(new AstAssign{fl, newStagedRefp(fl, neededp, VAccess::WRITE), needp});
        preparep->addNext(new AstIf{
            fl, newPossibleFieldIndexp(newStagedRefp(fl, savedIndexp, VAccess::READ)), validp});
        AstNodeExpr* const prepareActivep
            = modeChoicep ? static_cast<AstNodeExpr*>(
                                new AstLogAnd{fl, newStagedRefp(fl, group.phasep, VAccess::READ),
                                              modeChoicep->cloneTreePure(false)})
                          : newStagedRefp(fl, group.phasep, VAccess::READ);
        m_valuePreparationp->addStmtsp(new AstIf{fl, prepareActivep, preparep});
        AstNodeExpr* const possibleTextp = new AstCond{
            fl, newPossibleFieldIndexp(newStagedRefp(fl, savedIndexp, VAccess::READ)), textp,
            getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, memberp->width(), 0})};
        AstNodeExpr* const frozenp
            = modeChoicep ? wrapWithCond(getConstFormat(origp), actualRangep->cloneTreePure(false),
                                         memberp->width())
                          : nullptr;
        AstNodeStmt* const phaseChoicep = new AstIf{
            fl, newStagedRefp(fl, group.phasep, VAccess::READ), new AstCReturn{fl, possibleTextp},
            new AstCReturn{fl, wrapWithCond(canonicalp, actualRangep, memberp->width())}};
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__Vstaged_read"), phaseChoicep, true};
        AstSFormatF* const returnedp = newReturnedTextp(fl, blockp);
        AstNodeExpr* resultp = returnedp;
        if (modeChoicep) {
            // Both operands already carry formatted SMT text. Keep the native mode
            // choice outside the returned-text block's single conditional-return shape.
            AstCond* const modep = new AstCond{fl, modeChoicep, returnedp, frozenp};
            modep->user1(true);
            resultp = modep;
        }
        relinker.relink(resultp);
        if (!modeChoicep) VL_DO_DANGLING(pushDeletep(origp), origp);
        if (m_sizeConstrainedArraysp) m_sizeConstrainedArraysp->insert(arrVarp);
    }

    // Array and index of an array element select
    static AstNodeExpr* arraySelFromp(AstNodeExpr* selp) { return VN_AS(selp, NodeSel)->fromp(); }
    static bool isArraySel(const AstNode* nodep) {
        return VN_IS(nodep, ArraySel) || frontElemSelp(nodep);
    }
    // Return the outermost random element select on the from-chain, or nullptr.
    // Binding it first makes an inner dynamic row use that row's actual size.
    static AstNodeExpr* randIndexedArraySel(AstNodeExpr* fromp) {
        AstNodeExpr* randSelp = nullptr;
        for (AstNodeExpr* selp = fromp; selp && (isArraySel(selp) || VN_IS(selp, StructSel));
             selp = V3Const::selectionFromp(selp)) {
            if (isArraySel(selp) && isRandIndex(selIndexp(selp))) randSelp = selp;
        }
        return randSelp;
    }
    AstNodeExpr* newStructArrayDefaultp(AstNodeExpr* nodep) {
        AstNodeExpr* aggregateSelp = nullptr;
        for (AstNodeExpr* selp = V3Const::selectionFromp(nodep);
             selp && (isArraySel(selp) || VN_IS(selp, StructSel));
             selp = V3Const::selectionFromp(selp)) {
            if (isArraySel(selp) && VN_IS(selp->dtypep()->skipRefp(), StructDType))
                aggregateSelp = selp;
        }
        UASSERT_OBJ(aggregateSelp, nodep, "Struct array projection without an aggregate element");
        AstNodeExpr* const defaultp = newIndexedDefaultp(nodep, aggregateSelp);
        // An unpacked array member of integral elements is an SMT array, so is its default
        AstConsArray* const consp = VN_CAST(defaultp, ConsArray);
        if (consp && hasSmtArrayLeaf(consp->dtypep())) {
            AstNodeExpr* const arrayp = newConsArrayFormatp(consp);
            VL_DO_DANGLING(consp->deleteTree(), consp);
            return arrayp;
        }
        return VN_AS(iterateSubtreeReturnEdits(defaultp), NodeExpr);
    }
    // Whether integral element select 'nodep' reads a fixed-size unpacked array member of a
    // struct array element chosen by a random index, which is lowered with the element select,
    // so the value of an element that does not exist is an integral default, not an SMT array
    static bool randIndexedMemberElement(AstArraySel* nodep) {
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked()) return false;
        AstNodeExpr* fromp = nodep->fromp();
        while (AstArraySel* const selp = VN_CAST(fromp, ArraySel)) fromp = selp->fromp();
        const AstStructSel* const structSelp = VN_CAST(fromp, StructSel);
        return structSelp && randIndexedArraySel(structSelp->fromp());
    }
    // Whether the elements of an unpacked array, through all its dimensions, are integral, as
    // VlRandomizer declares the solver variable of an array of them
    static bool hasSmtArrayLeaf(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType))
            return hasSmtArrayLeaf(adtypep->subDTypep());
        return dtypep->isIntegralOrPacked();
    }
    // SMT sort of the solver variable of such an array, see VlRandomArrayVar::emitType
    static std::string smtArraySort(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(dtypep, UnpackArrayDType))
            return "(Array (_ BitVec 32) " + smtArraySort(adtypep->subDTypep()) + ")";
        return "(_ BitVec " + cvtToStr(dtypep->width()) + ")";
    }
    // SMT array with the elements of a constant unpacked array value of such a type
    static AstNodeExpr* newConsArrayFormatp(const AstConsArray* const consp) {
        // VlRandomizer indexes each dimension with 32 bits, from the low bound as items are
        static constexpr int IDX_WIDTH = 32;
        FileLine* const fl = consp->fileline();
        const auto elemFormatp = [](AstNodeExpr* const valuep) -> AstNodeExpr* {
            if (const AstConsArray* const subp = VN_CAST(valuep, ConsArray))
                return newConsArrayFormatp(subp);
            return getConstFormat(valuep->cloneTree(false));
        };
        // Without a default, every element has an item
        AstNodeExpr* const defaultp
            = consp->defaultp() ? consp->defaultp() : consp->itemsp()->valuep();
        AstSFormatF* resultp
            = new AstSFormatF{fl, "((as const " + smtArraySort(consp->dtypep()) + ") %s)", false,
                              elemFormatp(defaultp)};
        for (const AstConsArrayItem* itemp = consp->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), ConsArrayItem)) {
            resultp = new AstSFormatF{fl, "(store %s %s %s)", false, resultp};
            resultp->addExprsp(getConstFormat(new AstConst{
                fl, AstConst::WidthedValue{}, IDX_WIDTH, static_cast<uint32_t>(itemp->index())}));
            resultp->addExprsp(elemFormatp(itemp->valuep()));
        }
        return resultp;
    }
    // Offset of the element of foreach variable loopVarp in an array with lower bound lo, at
    // the given width, as V3WidthSel computes from an index
    static AstNodeExpr* newElementOffsetp(FileLine* fl, AstVar* loopVarp, int lo, int width) {
        AstNodeExpr* offsetp = new AstVarRef{fl, loopVarp, VAccess::READ};
        if (lo) offsetp = new AstSub{fl, offsetp, new AstConst{fl, static_cast<uint32_t>(lo)}};
        if (width < offsetp->width()) return new AstSel{fl, offsetp, 0, width};
        if (width > offsetp->width()) return new AstExtend{fl, offsetp, width};
        return offsetp;
    }
    // The element select of a rand class handle array variable at a random index whose integral
    // member refp reads, rand or state, or nullptr
    static AstNodeExpr* randObjIndexSelp(const AstMemberRef* const refp) {
        AstNodeExpr* const selp = refp->fromp();
        if (!VN_IS(selp, ArraySel) && !VN_IS(selp, AssocSel) && !frontElemSelp(selp)) {
            return nullptr;
        }
        const AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel);
        const AstNodeExpr* const arrayp = assocSelp ? assocSelp->fromp() : arraySelFromp(selp);
        // An associative array by an integral key, which is compared as a bit vector
        if (assocSelp
            && !VN_AS(arrayp->dtypep()->skipRefp(), AssocArrayDType)
                    ->keyDTypep()
                    ->skipRefp()
                    ->isIntegralOrPacked()) {
            return nullptr;
        }
        const AstNodeDType* const memberDtp = refp->varp()->dtypep()->skipRefp();
        const AstVarRef* const arrayRefp = VN_CAST(arrayp, VarRef);
        // Not by an index of a size the solve gives, known only after the constraints are set
        // up (see visitElementSel)
        if (!VN_IS(selp->dtypep()->skipRefp(), ClassRefDType) || !arrayRefp
            || !arrayRefp->varp()->rand().isRandomizable() || !isRandIndex(selIndexp(selp))
            || isSizeIndex(selIndexp(selp)) || !memberDtp->isIntegralOrPacked()) {
            return nullptr;
        }
        return selp;
    }
    // Whether refp reads a state member of an object reached from an element selected at a
    // random index of a rand array, which the mark pass marks as depending on the index (by the
    // same walk, RandomizeUtil::randArrayIndexSelp)
    static bool isRandArrayStateMember(const AstMemberRef* const refp) {
        if (refp->varp()->rand().isRandomizable()) return false;
        return RandomizeUtil::randArrayIndexSelp(refp->fromp(), isRandIndex) != nullptr;
    }
    // Whether refp reads such a member in a constraint, depending on the random index
    static bool isRandObjIndexRead(const AstMemberRef* const refp) {
        const AstNodeExpr* const selp = randObjIndexSelp(refp);
        return selp && selp->user1();
    }
    // Report the members nodep reads through random object selects in a context where the
    // validity of the select cannot be required
    void rejectRandObjIndex(AstNode* const nodep, const char* const contextp,
                            const bool formatted = false) {
        std::vector<AstMemberRef*> refps;
        // A read being formatted is reported alone: what it reads is replaced with it
        if (formatted) {
            refps.push_back(VN_AS(nodep, MemberRef));
        } else {
            nodep->foreach([&](AstMemberRef* const refp) {
                if (isRandObjIndexRead(refp)) refps.push_back(refp);
            });
        }
        for (AstMemberRef* const refp : refps) {
            refp->v3warn(E_UNSUPPORTED, "Unsupported: Randomized index into an array of class "
                                        "objects selecting a member "
                                            << contextp << ".");
            // Replaced by a value; formatted as one when its constraint is being formatted
            AstNodeExpr* valuep
                = new AstConst{refp->fileline(), AstConst::WidthedValue{}, refp->width(), 0};
            if (formatted) valuep = getConstFormat(valuep);
            refp->replaceWith(valuep);
            VL_DO_DANGLING(pushDeletep(refp), refp);
        }
    }
    // A random object select, as lowerRandIndexedObjectMember loops over its array
    struct ObjIndexSel final {
        FileLine* flp;  // Of the member read
        AstNodeExpr* arrayp;  // Array selected from, cloned for each loop
        AstNodeExpr* indexp;  // Random index, cloned for each loop
        AstNodeDType* loopDtp;  // Of the loop variable: int, or the key
        bool assoc;  // Associative array, selected by key
        bool unpacked;  // Fixed-size unpacked array, indexed by element offset
        int lo;  // Low bound of an unpacked array, else 0
        int selWidth;  // Width of the element index
        int cmpWidth;  // Width at which the index and the element index are compared
    };
    // One iteration of such a loop, for a non-null object
    struct ObjIndexIter final {
        AstNodeStmt* loopp;  // The loop
        AstIf* ifp;  // Its body, taken for a non-null object, with no statements yet
        AstNodeExpr* elemSelp;  // Select of the iteration's object
        AstSFormatF* eqp;  // (= k e), formatted
    };
    // The index of such a select, formatted once into a text variable of blockp, as it is
    // compared with each element's. Its text is still repeated once per element in the
    // solver input: O(elements x index text), for an index reading a state array by a random
    // index O(elements x its size), as a chain over the elements of a struct array is.
    AstVar* newObjIndexTextp(const ObjIndexSel& sel, AstBegin* const blockp) {
        FileLine* const fl = sel.flp;
        AstVar* const textVarp = newTextVarp(sel.indexp);
        textVarp->name(m_uniqueNames.get("__VindexText"));
        blockp->addDeclsp(textVarp);
        // An unpacked array index is the unsigned offset of the element; a dynamic array or
        // queue index, or a key, as signed as declared
        AstNodeExpr* const indexp
            = newSmtIndexp(sel.indexp->cloneTreePure(false),
                           !sel.unpacked && sel.indexp->isSigned(), sel.cmpWidth);
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                                        formatValueRegion(indexp)});
        return textVarp;
    }
    ObjIndexIter makeObjIndexLoop(const ObjIndexSel& sel, AstVar* const indexTextVarp) {
        FileLine* const fl = sel.flp;
        AstVar* const loopVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vindex"), sel.loopDtp};
        AstForeachHeader* const headerp
            = new AstForeachHeader{fl, sel.arrayp->cloneTreePure(false), loopVarp};
        AstNodeExpr* const elemIndexp
            = sel.assoc ? static_cast<AstNodeExpr*>(new AstVarRef{fl, loopVarp, VAccess::READ})
                        : newElementOffsetp(fl, loopVarp, sel.lo, sel.selWidth);
        AstNodeExpr* const elemSelp = newSel(fl, sel.arrayp->cloneTreePure(false), elemIndexp);
        AstNodeExpr* const nonNullp
            = new AstNeq{fl, elemSelp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
        AstNodeExpr* const loopIndexp
            = sel.assoc ? newSmtIndexp(new AstVarRef{fl, loopVarp, VAccess::READ},
                                       loopVarp->isSigned(), sel.cmpWidth)
                        : newElementOffsetp(fl, loopVarp, sel.lo, sel.cmpWidth);
        AstSFormatF* const eqp = new AstSFormatF{fl, "(__Vbv (= %s %s))", false,
                                                 new AstVarRef{fl, indexTextVarp, VAccess::READ}};
        eqp->addExprsp(VN_AS(iterateSubtreeReturnEdits(loopIndexp), NodeExpr));
        AstIf* const ifp = new AstIf{fl, nonNullp};
        return {new AstForeach{fl, headerp, ifp}, ifp, elemSelp, eqp};
    }
    // A member of the object at random index k of a rand class handle array is a chain over the
    // current non-null objects, built at runtime: (ite (= k 0) arr.0.member (ite (= k 1) ...
    // 0)), as each object's member is a solver variable of its own (arr.<index>.member). A
    // member read through a null handle or out of range is an error, not a default value, so
    // the comparison reading it also requires k to select an object: (or (= k 0) ...).
    void lowerRandIndexedObjectMember(AstMemberRef* const nodep) {
        VL_RESTORER(m_inRandIndexElems);
        m_inRandIndexElems = true;
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const selp = nodep->fromp();
        AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel);
        const bool assoc = assocSelp;
        AstNodeExpr* const arrayp = assocSelp ? assocSelp->fromp() : arraySelFromp(selp);
        gateOnCurrentSize(arrayp);
        AstNodeExpr* const indexp = selIndexp(selp);
        const AstUnpackArrayDType* const unpackDtp
            = VN_CAST(arrayp->dtypep()->skipRefp(), UnpackArrayDType);
        AstNodeDType* const loopDtp
            = assoc ? VN_AS(arrayp->dtypep()->skipRefp(), AssocArrayDType)->keyDTypep()
                    : nodep->findIntDType();
        // An unpacked array is indexed at the width V3WidthSel gave the index, other arrays
        // with an int, or the key
        const int selWidth = unpackDtp ? indexp->width() : loopDtp->width();
        const ObjIndexSel sel{fl,
                              arrayp,
                              indexp,
                              loopDtp,
                              assoc,
                              unpackDtp != nullptr,
                              unpackDtp ? unpackDtp->lo() : 0,
                              selWidth,
                              std::max(indexp->width(), selWidth)};
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        AstVar* const textVarp = newTextVarp(nodep);
        AstVar* const closeVarp = newTextVarp(nodep);
        closeVarp->name(m_uniqueNames.get("__Vclose"));
        for (AstVar* const varp : {textVarp, closeVarp}) {
            blockp->addDeclsp(varp);
            blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                            new AstConst{fl, AstConst::String{}, ""}});
        }
        // Not yet an index that itself selects through a random index, as a struct or object
        // select, found as the index is formatted: such a lowering of a struct select here can
        // generate C++ that does not compile, and one of an object select would need its own
        // validity required with this one's (other lowerings, as of state arrays, are fine)
        const uint32_t loweringsBefore = m_randIndexLowerings;
        AstVar* chainIndexTextp;
        {
            VL_RESTORER(m_objIndexValidp);
            m_objIndexValidp = nullptr;
            chainIndexTextp = newObjIndexTextp(sel, blockp);
            if (m_objIndexValidp) VL_DO_DANGLING(pushDeletep(m_objIndexValidp), m_objIndexValidp);
        }
        if (m_randIndexLowerings != loweringsBefore) {
            VL_DO_DANGLING(pushDeletep(blockp), blockp);
            rejectRandObjIndex(nodep, "by an index that selects through a random index too", true);
            return;
        }
        ++m_randIndexLowerings;
        // Named as the member of any object of the array, which a disable soft of the member of
        // one of them removes (see buildDisableSoftCallStmt)
        {
            std::string fmt;
            AstNodeExpr* argsp = nullptr;
            // Nothing is formatted below a part not named
            if (addSolverPathFormat(nodep, fmt, argsp, selp)) {
                AstSFormatF* const namep = new AstSFormatF{fl, fmt, false, argsp};
                namep->dtypeSetString();
                addElemName(nodep, namep);
                VL_DO_DANGLING(namep->deleteTree(), namep);
            }
        }
        const ObjIndexIter chain = makeObjIndexLoop(sel, chainIndexTextp);
        AstMemberRef* const elemp = new AstMemberRef{fl, chain.elemSelp, nodep->varp()};
        elemp->dtypeFrom(nodep);
        // A state member of each object is its value
        elemp->user1(nodep->varp()->rand().isRandomizable());
        chain.elemSelp->user1(true);
        AstSFormatF* const prefixp
            = new AstSFormatF{fl, "(ite (__Vbool %s) %s ", false, chain.eqp};
        // A member with rand_mode is formatted as a choice of its name or its value
        prefixp->addExprsp(VN_AS(iterateSubtreeReturnEdits(elemp), NodeExpr));
        chain.ifp->addThensp(newTextAppendp(fl, textVarp, prefixp));
        chain.ifp->addThensp(
            newTextAppendp(fl, closeVarp, new AstConst{fl, AstConst::String{}, ")"}));
        blockp->addStmtsp(chain.loopp);
        // Never the value read: the comparison requires k to select an object
        blockp->addStmtsp(newTextAppendp(
            fl, textVarp,
            getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0})));
        blockp->addStmtsp(
            newTextAppendp(fl, textVarp, new AstVarRef{fl, closeVarp, VAccess::READ}));
        // The validity, in a block of its own, for the comparison
        AstBegin* const validBlockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        AstVar* const validVarp = newTextVarp(nodep);
        validVarp->name(m_uniqueNames.get("__Vvalid"));
        validBlockp->addDeclsp(validVarp);
        validBlockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, validVarp, VAccess::WRITE},
                                             new AstConst{fl, AstConst::String{}, "(or false"}});
        const ObjIndexIter valid = makeObjIndexLoop(sel, newObjIndexTextp(sel, validBlockp));
        VL_DO_DANGLING(pushDeletep(valid.elemSelp), valid.elemSelp);
        valid.ifp->addThensp(
            newTextAppendp(fl, validVarp, new AstSFormatF{fl, " (__Vbool %s)", false, valid.eqp}));
        validBlockp->addStmtsp(valid.loopp);
        validBlockp->addStmtsp(
            newTextAppendp(fl, validVarp, new AstConst{fl, AstConst::String{}, ")"}));
        AstSFormatF* const validp = new AstSFormatF{
            fl, "%s", false,
            new AstExprStmt{fl, validBlockp, new AstVarRef{fl, validVarp, VAccess::READ}}};
        if (m_objIndexValidp) {
            AstSFormatF* const bothp = new AstSFormatF{fl, "(and %s %s)", false, m_objIndexValidp};
            bothp->addExprsp(validp);
            m_objIndexValidp = bothp;
        } else {
            m_objIndexValidp = validp;
        }
        nodep->replaceWith(new AstSFormatF{
            fl, "%s", false,
            new AstExprStmt{fl, blockp, new AstVarRef{fl, textVarp, VAccess::READ}}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // Each struct array element member is a solver variable of its own (arr.<index>.member),
    // so the member of the element at random index e becomes a chain over the current
    // elements, built at runtime: (ite (= e 0) arr.0.member (ite (= e 1) arr.1.member ... 0)).
    // The tail represents the selected member's type/declaration default on an invalid read.
    void lowerRandIndexedStructSel(AstNodeExpr* nodep) {
        ++m_randIndexLowerings;
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const defaultp = newStructArrayDefaultp(nodep);
        AstNodeExpr* const elemp = nodep->cloneTree(false);
        AstNodeExpr* const arraySelp = randIndexedArraySel(V3Const::selectionFromp(elemp));
        AstNodeExpr* const arrayp = arraySelFromp(arraySelp);
        gateOnCurrentSize(arrayp);
        AstNodeExpr* const indexp = selIndexp(arraySelp)->unlinkFrBack();
        const bool arrayIsRand = arrayp->user1();
        AstVar* const loopVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vindex"),
                                            nodep->findIntDType()};
        AstForeachHeader* const headerp
            = new AstForeachHeader{fl, arrayp->cloneTreePure(false), loopVarp};
        const AstUnpackArrayDType* const unpackDtp
            = VN_CAST(arrayp->dtypep()->skipRefp(), UnpackArrayDType);
        const int lo = unpackDtp ? unpackDtp->lo() : 0;
        // The member of the iteration's element; a member of a non-random element is state.
        // An unpacked array is indexed at the width V3WidthSel gave the index, other arrays
        // with an int.
        const int selWidth = unpackDtp ? indexp->width() : loopVarp->width();
        AstNodeExpr* const loopSelp
            = newSel(fl, arrayp, newElementOffsetp(fl, loopVarp, lo, selWidth));
        loopSelp->user1(arrayIsRand);
        arraySelp->replaceWith(loopSelp);
        VL_DO_DANGLING(pushDeletep(arraySelp), arraySelp);
        elemp->user1(arrayIsRand);
        const int cmpWidth = std::max(indexp->width(), selWidth);
        AstNodeExpr* const cmpIndexp
            = newSmtIndexp(indexp, !unpackDtp && indexp->isSigned(), cmpWidth);
        AstEq* const eqp = new AstEq{fl, cmpIndexp, newElementOffsetp(fl, loopVarp, lo, cmpWidth)};
        eqp->dtypeSetBit();
        eqp->user1(true);
        // The chain built by the previous iterations
        AstVar* const textVarp = newTextVarp(nodep);
        AstSFormatF* const prevFmtp
            = new AstSFormatF{fl, "%s", false, new AstVarRef{fl, textVarp, VAccess::READ}};
        prevFmtp->user1(true);
        AstCond* const condp = new AstCond{fl, eqp, elemp, prevFmtp};
        condp->dtypeFrom(nodep);
        condp->user1(true);
        AstSFormatF* const termp = VN_AS(iterateSubtreeReturnEdits(condp), SFormatF);
        // Keep normal operand formatting, including its range/mode conditions, but append
        // only this element's prefix rather than copying the accumulated chain each time.
        AstNode* const previousp = termp->exprsp()->nextp()->nextp()->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(previousp), previousp);
        termp->name("(ite (__Vbool %s) %s ");
        AstVar* const closeVarp = newTextVarp(nodep);
        closeVarp->name(m_uniqueNames.get("__Vclose"));
        AstNodeStmt* const bodyp = newTextAppendp(fl, textVarp, termp);
        bodyp->addNext(newTextAppendp(fl, closeVarp, new AstConst{fl, AstConst::String{}, ")"}));
        // One closing parenthesis for each emitted prefix, after the absent-entry value.
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        blockp->addDeclsp(textVarp);
        blockp->addDeclsp(closeVarp);
        for (AstVar* const varp : {textVarp, closeVarp}) {
            blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE},
                                            new AstConst{fl, AstConst::String{}, ""}});
        }
        blockp->addStmtsp(new AstForeach{fl, headerp, bodyp});
        blockp->addStmtsp(newTextAppendp(fl, textVarp, defaultp));
        blockp->addStmtsp(
            newTextAppendp(fl, textVarp, new AstVarRef{fl, closeVarp, VAccess::READ}));
        nodep->replaceWith(new AstSFormatF{
            fl, "%s", false,
            new AstExprStmt{fl, blockp, new AstVarRef{fl, textVarp, VAccess::READ}}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstStructSel* nodep) override {
        if (AstMemberDType* const memberp = stageableMemberp(nodep)) {
            editStagedMember(nodep, memberp);
            return;
        }
        const bool normalizeName = canonicalStateMemberp(nodep) != nullptr;
        // Fields without a staged representation retain baseline preparation.
        VL_RESTORER(m_allowFieldStaging);
        m_allowFieldStaging = m_allowFieldStaging && normalizeName;
        if (editFormat(nodep)) return;
        if (randIndexedArraySel(nodep->fromp())) {
            lowerRandIndexedStructSel(nodep);
            return;
        }
        const bool outermost = !m_deferRandModeHoist;
        AstNodeExpr* const origp = outermost ? nodep->cloneTree(false) : nullptr;
        VL_RESTORER(m_structSel);
        m_structSel = true;
        AstNodeUOrStructDType* const structp = nodep->memberp()->parentp();
        if (VN_IS(structp, StructDType)) {
            AstNodeExpr* const fromp = nodep->fromp();
            // The directly-referenced member must reach the solver even when it carries no rand
            // qualifier (the constraint refers to it), but for a class handle
            if (!isClassHandleMember(nodep->memberp()))
                nodep->memberp()->markConstrainedRand(true);
            if (isRandQualifiedPath(fromp)) {
                markStructConstrainedRandRecurse(fromp->dtypep());
            } else {
                structp->markConstrainedRand(true);
            }
        }
        // Mark Random for structArray
        if (VN_IS(nodep->fromp(), ArraySel) || VN_IS(nodep->fromp(), DynArraySel)
            || VN_IS(nodep->fromp(), QueueSel)) {
            AstNodeExpr* const fromp = VN_AS(nodep->fromp(), NodeSel)->fromp();
            if (isRandQualifiedPath(fromp)) {
                markStructConstrainedRandRecurse(fromp->dtypep()->skipRefp()->subDTypep());
            } else {
                structp->markConstrainedRand(true);
            }
        }
        {
            VL_RESTORER(m_deferRandModeHoist);
            m_deferRandModeHoist = true;
            iterateChildren(nodep);
        }
        FileLine* const fl = nodep->fileline();
        AstSFormatF* newp = nullptr;
        AstSFormatF* const fromFormatp = VN_CAST(nodep->fromp(), SFormatF);
        if (!fromFormatp) {
            // A rand_mode gate of the struct, which the outermost select hoists
            UASSERT_OBJ(VN_IS(nodep->fromp(), Cond), nodep, "Unexpected struct select source");
            newp = new AstSFormatF{fl, "%s." + nodep->name(), false,
                                   nodep->fromp()->unlinkFrBack()};
        } else if (VN_IS(fromFormatp->exprsp(), Cond)) {
            // A select of a gated struct's member
            newp = new AstSFormatF{fl, fromFormatp->name() + "." + nodep->name(), false,
                                   fromFormatp->exprsp()->unlinkFrBackWithNext()};
        } else if (fromFormatp->name().rfind("%s.%s", 0) == 0) {
            // Array element name, possibly already extended by an outer struct member
            newp = new AstSFormatF{fl, fromFormatp->name() + "." + nodep->name(), false,
                                   fromFormatp->exprsp()->cloneTreePure(true)};
            if (newp->exprsp()->nextp()->name().rfind("#x", 0) == 0)
                newp->exprsp()->nextp()->name("%x");  //  for #x%x to %x
        } else {
            AstNodeExpr* const argsp = fromFormatp->exprsp();
            newp = new AstSFormatF{fl, fromFormatp->name() + "." + nodep->name(), false,
                                   argsp ? argsp->cloneTreePure(true) : nullptr};
        }
        if (normalizeName) normalizeFieldNameIndex(newp);
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        if (origp && !hoistRandModeOverSelectAndMember(newp, origp)) {
            VL_DO_DANGLING(pushDeletep(origp), origp);
        }
    }
    // The default element of associative array 'arrayp', read when randomize() is called
    static AstNodeExpr* newAssocDefaultp(AstNodeExpr* arrayp) {
        AstCMethodHard* const defaultp = new AstCMethodHard{
            arrayp->fileline(), arrayp->cloneTreePure(false), VCMethod::ARRAY_AT_DEFAULT};
        defaultp->dtypep(VN_AS(arrayp->dtypep()->skipRefp(), AssocArrayDType)->subDTypep());
        return defaultp;
    }
    // Width of an integral array index or key in the solver, that of its C++ type
    static int keySmtWidth(const AstNodeDType* const keyDtp) {
        if (!keyDtp->isIntegralOrPacked()) return 64;  // String key, by newKeyp
        const int width = keyDtp->width();
        if (width <= 8) return 8;
        if (width <= 16) return 16;
        return VL_WORDS_I(width) * VL_EDATASIZE;
    }
    // Key of index or key indexp in the name of a variable of a nested access path: the index
    // as written, so variables of different indices have different names, with the characters
    // other than identifier characters in hex, as the name is emitted in a C string
    static std::string indexKey(const AstNode* indexp) {
        std::ostringstream os;
        V3EmitV::verilogForTree(indexp, os);
        std::string key;
        for (const char c : os.str()) {
            if (std::isalnum(static_cast<unsigned char>(c)) || c == '_') {
                key += c;
            } else {
                key += "%" + cvtToHex(static_cast<uint32_t>(static_cast<unsigned char>(c)));
            }
        }
        return key;
    }
    // Format of an array index or key in SMT names, normalized to standard bit widths
    static std::string keyHexFormat(const AstNodeDType* const keyDtp) {
        return "%" + std::to_string(keySmtWidth(keyDtp) / 4) + "x";
    }
    // The key of an associative array as formatted in SMT names: a string key by the 64-bit
    // ordinal the randomizer numbers it with, as its characters, however many, are no name.
    // Numbering a key again gives the same ordinal, so this has no effect a caller can see.
    AstNodeExpr* newKeyp(AstNodeExpr* const keyp) const {
        if (keyp->dtypep()->skipRefp()->isIntegralOrPacked()) return keyp;
        FileLine* const fl = keyp->fileline();
        AstCExpr* const ordinalp = new AstCExpr{fl, AstCExpr::Pure{}};
        // Written, as numbering a new key adds it, so also not cast as a read value would be
        ordinalp->add(
            new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE});
        ordinalp->add(".stringKeyOrdinal(");
        ordinalp->add(keyp);
        ordinalp->add(")");
        ordinalp->dtypeSetUInt64();
        return ordinalp;
    }
    void addStringNamePart(AstNodeExpr* const indexp, const std::string& fmt = "%16x") {
        if (m_nestedAccessp) {
            AstNodeExpr* const bitp = newKeyp(indexp->cloneTreePure(false));
            AstNodeExpr* const bitFormatp = new AstSFormatF{bitp->fileline(), fmt, false, bitp};
            AstSFormatF* const herep
                = new AstSFormatF{indexp->fileline(), "%s.%s", false, bitFormatp};
            m_nestedAccessp->addVarNamePart(herep, indexKey(indexp));
        }
    }
    void visit(AstAssocSel* nodep) override {
        if (editFormat(nodep)) return;
        checkTwoStateIndex(nodep->bitp());
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const bitp = nodep->bitp();
        const AstNodeDType* const keyDtp = bitp->dtypep()->skipRefp();
        const bool keyIsPackedString = VN_IS(bitp, CvtPackString);
        const bool keyIsString = !keyIsPackedString && keyDtp->isString();
        const bool keyIsIntegral = keyDtp->isIntegralOrPacked();
        const bool elemMemberRef = VN_IS(nodep->backp(), MemberRef);
        AstAssocArrayDType* const assocDtp
            = VN_AS(nodep->fromp()->dtypep()->skipRefp(), AssocArrayDType);
        const bool keyIsRand = keyIsIntegral && isRandIndex(bitp);
        if (keyIsRand && !nodep->fromp()->user1()) {
            // Not an integral value, which editFormat reads through editStateArraySel
            unsupportedStateArraySel(nodep);
            return;
        } else if (keyIsRand && !assocDtp->subDTypep()->skipRefp()->isIntegralOrPacked()) {
            // Such elements, or their members, are solver variables named by the key's value
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: Randomized key into an associative array "
                                         "of non-integral elements");
        }
        // Keep a pre-edit clone for the rand_mode hoist below.
        AstNodeExpr* const origp = nodep->cloneTree(false);
        if (VN_IS(assocDtp->subDTypep()->skipRefp(), ClassRefDType)
            && (keyIsString || keyIsPackedString || keyIsIntegral) && !elemMemberRef) {
            VNRelinker relinker;
            nodep->unlinkFrBack(&relinker);
            AstCExpr* const handlep = new AstCExpr{fl, ""};
            handlep->add(nodep);
            handlep->add(".operator->()");
            handlep->dtypep(nodep->findUInt64DType());
            relinker.relink(getConstFormat(new AstCCast{fl, handlep, 64}));
            VL_DO_DANGLING(origp->deleteTree(), origp);
            return;
        }
        AstSFormatF* newp = nullptr;
        if (keyIsString || keyIsPackedString) {
            addStringNamePart(bitp);
            VNRelinker handle;
            AstNodeExpr* const idxp
                = new AstSFormatF{fl, (m_structSel ? "%16x" : "#x%16x"), false,
                                  newKeyp(nodep->bitp()->unlinkFrBack(&handle))};
            handle.relink(idxp);
            newp = editSMT(nodep, nodep->fromp(), idxp);
        } else {
            if (keyIsRand) {
                // A random key stays an SMT expression, in the solver's key width
                VNRelinker handle;
                AstNodeExpr* const idxp = newSmtIndexp(nodep->bitp()->unlinkFrBack(&handle), false,
                                                       keySmtWidth(keyDtp));
                handle.relink(idxp);
                newp = editSMT(nodep, nodep->fromp(), idxp);
            } else if (keyIsIntegral) {
                const std::string fmt = (m_structSel ? "" : "#x") + keyHexFormat(keyDtp);
                if (m_nestedAccessp) addStringNamePart(nodep->bitp(), fmt);
                VNRelinker handle;
                AstNodeExpr* const idxp
                    = new AstSFormatF{fl, fmt, false, nodep->bitp()->unlinkFrBack(&handle)};
                handle.relink(idxp);
                newp = editSMT(nodep, nodep->fromp(), idxp);
            } else {
                nodep->bitp()->v3error(
                    "Illegal non-integral expression or subexpression in random constraint."
                    " (IEEE 1800-2023 18.3)");
                if (m_nestedAccessp) m_nestedAccessp->error();
            }
        }
        if (newp && m_structSel && newp->name() == "(select %s %s)") { newp->name("%s.%s"); }
        if (newp && !keyIsRand && origp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            // Randomization creates no key, so an element whose key does not exist reads as the
            // array's default (IEEE 1800-2023 7.8.6, 18.4)
            const AstAssocSel* const selp = VN_AS(origp, AssocSel);
            AstCMethodHard* const existsp
                = new AstCMethodHard{fl, selp->fromp()->cloneTreePure(false),
                                     VCMethod::ASSOC_EXISTS, selp->bitp()->cloneTreePure(false)};
            existsp->dtypeSetInt();
            VNRelinker handle;
            newp->unlinkFrBack(&handle);
            handle.relink(
                new AstSFormatF{fl, "%s", false,
                                new AstCond{fl, new AstNeq{fl, existsp, new AstConst{fl, 0}}, newp,
                                            getConstFormat(newAssocDefaultp(selp->fromp()))}});
        }
        // The element a random key selects has no current value to hold, as for DynArraySel
        if (!newp || keyIsRand || !hoistRandModeOverSelectAndMember(newp, origp)) {
            VL_DO_DANGLING(origp->deleteTree(), origp);
        }
    }
    // Fixed struct-array element names use the same rounded key width as record_struct_arr.
    static std::string structArrayIndexFormat(const AstUnpackArrayDType* const dtypep) {
        const uint32_t extent = dtypep->elementsConst();
        const int bits = extent > 1 ? V3Number::log2b(extent - 1) + 1 : 0;
        // bits is at most 32, so the shift is at most six, not the array's extent.
        const int roundedWidth = 1 << (bits ? V3Number::log2b(bits) + 1 : 0);
        return "%" + std::to_string(std::max(1, roundedWidth / 4)) + "x";
    }
    // Name an element of an array of structs or objects the way the solver registers it
    void renameArrayExpr(AstSFormatF* const newp, const bool objectElem,
                         const std::string& elemFormat = "%x") const {
        if (m_structSel) {
            newp->name("%s.%s");
            // Objects are registered with an unpadded index (createWriteVarForClassFields)
            newp->exprsp()->nextp()->name(objectElem ? "%0x" : elemFormat);
        }
    }
    // True if the element of 'fromp' at 'indexp' is one an enclosing constraint-foreach visits,
    // which it expands over as the elements are when randomized, so is in range
    bool isForeachElement(const AstNodeExpr* fromp, const AstNodeExpr* indexp) const {
        const AstVarRef* const refp = VN_CAST(indexp, VarRef);
        if (!refp || !m_foreachDims.count(refp->varp())) return false;
        const ForeachDim& foreachDim = m_foreachDims.at(refp->varp());
        for (int dim = foreachDim.dim; dim > 0; --dim) {
            if (const AstNodeSel* const selp = VN_CAST(fromp, NodeSel)) {
                fromp = selp->fromp();
            } else {
                return false;
            }
        }
        return fromp->sameTree(foreachDim.arrayp);
    }
    // Whether the elements of queue or dynamic array 'arrayp' can be counted where its element
    // select is checked: it is a variable, a member through class handles, or an element of
    // such an array selected by non-random indices or integral keys
    static bool countableArray(const AstNodeExpr* arrayp) {
        if (VN_IS(arrayp, VarRef)) return true;
        if (const AstMemberRef* const refp = VN_CAST(arrayp, MemberRef)) {
            return countableArray(refp->fromp());
        }
        const AstNodeExpr* indexp = nullptr;
        const AstNodeExpr* fromp = nullptr;
        if (const AstArraySel* const selp = VN_CAST(arrayp, ArraySel)) {
            indexp = selp->bitp();
            fromp = selp->fromp();
        } else if (const AstAssocSel* const selp = VN_CAST(arrayp, AssocSel)) {
            if (!selp->bitp()->dtypep()->skipRefp()->isIntegralOrPacked()) return false;
            indexp = selp->bitp();
            fromp = selp->fromp();
        } else if (const AstDynArraySel* const selp = VN_CAST(arrayp, DynArraySel)) {
            indexp = selp->bitp();
            fromp = selp->fromp();
        } else if (const AstQueueSel* const selp = VN_CAST(arrayp, QueueSel)) {
            if (selp->fromBack()) return false;
            indexp = selp->bitp();
            fromp = selp->fromp();
        } else {
            return false;
        }
        return !isRandIndex(indexp) && countableArray(fromp);
    }
    // Whether the elements of queue or dynamic array 'arrayp' can be counted as a solver term: it
    // is countable, or an element of a fixed-size array of such arrays, also selected by a random
    // index
    static bool boundableArray(const AstNodeExpr* arrayp) {
        if (countableArray(arrayp)) return true;
        const AstArraySel* const selp = VN_CAST(arrayp, ArraySel);
        return selp && boundableArray(selp->fromp());
    }
    // The solver size variable of queue or dynamic array 'arrayp' if this solve solves its size,
    // a member array's only for the instances it resizes (see gateOnCurrentSize), else nullptr
    AstNodeExpr* newSolvedSizeRefp(AstNodeExpr* arrayp) const {
        FileLine* const fl = arrayp->fileline();
        if (const AstVarRef* const varRefp = VN_CAST(arrayp, VarRef)) {
            AstVar* const sizeVarp = VN_CAST(varRefp->varp()->user4p(), Var);
            if (!sizeVarp) return nullptr;
            return new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule), sizeVarp,
                                 VAccess::READ};
        }
        const AstMemberRef* const memberRefp = VN_CAST(arrayp, MemberRef);
        if (!memberRefp) return nullptr;
        // Only a member select chain from a variable has a solver path
        const AstNodeExpr* rootp = memberRefp;
        while (const AstMemberRef* const ownerp = VN_CAST(rootp, MemberRef))
            rootp = ownerp->fromp();
        if (!VN_IS(rootp, VarRef)) return nullptr;
        const AstVar* const varp = memberRefp->varp();
        if (!m_memberSizeVars.count(varp)
            || !m_sizedMemberPaths.count(buildMemberPath(memberRefp)))
            return nullptr;
        AstNodeExpr* const ownerp = memberRefp->fromp()->cloneTreePure(false);
        AstMemberRef* const refp = new AstMemberRef{fl, ownerp, m_memberSizeVars.at(varp)};
        refp->access(VAccess::READ);
        return refp;
    }
    // Condition that no class handle on the path to array 'arrayp' is null, from the variable
    // outwards, so no member of a null handle is read; nullptr if the path has no handle
    static AstNodeExpr* newHandlesNonNullp(const AstNodeExpr* arrayp) {
        AstNodeExpr* condp = nullptr;
        for (const AstNodeExpr* pathp = arrayp; pathp && !VN_IS(pathp, VarRef);) {
            if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
                FileLine* const fl = refp->fileline();
                AstNodeExpr* const neqp = new AstNeq{fl, refp->fromp()->cloneTreePure(false),
                                                     new AstConst{fl, AstConst::Null{}}};
                condp = condp ? new AstLogAnd{fl, neqp, condp} : neqp;
                pathp = refp->fromp();
            } else {
                pathp = V3Const::selectionFromp(pathp);
            }
        }
        return condp;
    }
    // Condition that every key of an associative array on the path to array 'arrayp' exists,
    // from the variable outwards, as a key that does not exist has no elements, and is not
    // read; nullptr if the path selects no such key
    static AstNodeExpr* newKeysExistp(const AstNodeExpr* arrayp) {
        AstNodeExpr* condp = nullptr;
        for (const AstNodeExpr* pathp = arrayp; pathp && !VN_IS(pathp, VarRef);) {
            if (const AstAssocSel* const selp = VN_CAST(pathp, AssocSel)) {
                FileLine* const fl = selp->fileline();
                AstCMethodHard* const existsp = new AstCMethodHard{
                    fl, selp->fromp()->cloneTreePure(false), VCMethod::ASSOC_EXISTS,
                    selp->bitp()->cloneTreePure(false)};
                existsp->dtypeSetBit();
                condp = condp ? new AstLogAnd{fl, existsp, condp}
                              : static_cast<AstNodeExpr*>(existsp);
                pathp = selp->fromp();
            } else if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
                pathp = refp->fromp();
            } else {
                pathp = V3Const::selectionFromp(pathp);
            }
        }
        return condp;
    }
    // Number of elements of queue or dynamic array 'arrayp' when randomize() is called, read
    // when no class handle on the path to it is null (see newHandlesNonNullp)
    static AstNodeExpr* newArraySizep(AstNodeExpr* arrayp) {
        AstCMethodHard* const sizep = new AstCMethodHard{
            arrayp->fileline(), arrayp->cloneTreePure(false), VCMethod::DYN_SIZE};
        sizep->dtypeSetInt();
        return sizep;
    }
    // Call recording, for the runtime, a read of 'pathp' through a null class handle: a
    // constraint whose text has the name it returns is an evaluation error that fails
    // randomize() (IEEE 1800-2023 18.5.12, see VlRandomizer::null_read)
    AstCMethodHard* newNullReadp(AstNodeExpr* pathp) {
        FileLine* const fl = pathp->fileline();
        std::string fmt;
        AstNodeExpr* argsp = nullptr;
        addPathName(pathp, fmt, argsp);
        AstSFormatF* const namep = new AstSFormatF{fl, fmt, false, argsp};
        namep->dtypeSetString();
        AstCMethodHard* const readp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_NULL_READ, namep};
        // A name standing in for the read, which only the text of that constraint has
        readp->addPinsp(new AstConst{fl, AstConst::String{}, m_uniqueNames.get("__Vnull")});
        readp->dtypeSetString();
        return readp;
    }
    // Text of a 'width' bit read of 'pathp' when the class handles on its path, 'handlesp', are
    // null: zero, but an evaluation error if a constraint has the read, not kept out by a guard
    // (see newNullReadp and newNullCheckedReadp)
    AstNodeExpr* newNullReadTextp(AstNodeExpr* handlesp, AstNodeExpr* pathp, int width) {
        FileLine* const fl = handlesp->fileline();
        AstNodeExpr* const zerop
            = getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, 0});
        if (!m_valuePreparationp || m_inGuardCondition || m_inRandIndexElems) {
            VL_DO_DANGLING(handlesp->deleteTree(), handlesp);
            return zerop;
        }
        AstCMethodHard* const readp = newNullReadp(pathp);
        AstNodeExpr* const tokenp = VN_AS(readp->pinsp()->nextp(), NodeExpr)->cloneTree(false);
        // Only the text of a constraint having the read has its name, so the read of a
        // nonexistent element, which is not in it (see m_conditionp), is not an error
        m_valuePreparationp->addStmtsp(
            new AstIf{fl, new AstLogNot{fl, handlesp->cloneTreePure(false)}, readp->makeStmt()});
        AstCond* const condp = new AstCond{fl, handlesp, zerop, tokenp};
        condp->dtypeSetString();
        return condp;
    }
    // Statement making randomize() fail as an evaluation error, as a constraint at 'fl' reads
    // 'pathp' through a null class handle (see newNullReadp)
    AstNodeStmt* newNullReadFailp(FileLine* fl, AstNodeExpr* pathp) {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_HARD, newNullReadp(pathp)};
        callp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
        callp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "\"" + fl->filename() + "\""});
        callp->addPinsp(new AstConst{fl, static_cast<uint32_t>(fl->lineno())});
        callp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "\"\""});
        callp->addPinsp(new AstConst{fl, 0U});  // Implicit
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Number of elements of queue or dynamic array 'arrayp', as a 'width' bit solver term: its
    // size variable 'solvedSizep' if not nullptr, as that is solved with the elements
    AstNodeExpr* newArraySizeTextp(AstNodeExpr* arrayp, AstNodeExpr* solvedSizep, int width) {
        FileLine* const fl = arrayp->fileline();
        if (!countableArray(arrayp)) return newSelectedSizeTextp(arrayp, width);
        if (solvedSizep) {
            solvedSizep->user1(true);
            AstExtend* const extendp = new AstExtend{fl, solvedSizep, width};
            extendp->user1(true);
            return VN_AS(iterateSubtreeReturnEdits(extendp), NodeExpr);
        }
        return getConstFormat(new AstExtend{fl, newArraySizep(arrayp), width});
    }
    // Append to 'fmt' a test of the bits of '?o' from 'bit' down, choosing among positions 'lo'
    // and above, below 'elements'. Each position chosen is a '%s', recorded in 'leavesr'.
    static void appendBitTests(std::string& fmt, std::vector<uint32_t>& leavesr, uint32_t lo,
                               int bit, uint32_t elements) {
        while (bit >= 0 && lo + (1U << bit) >= elements) --bit;  // No upper half
        if (bit < 0) {
            fmt += "%s";
            leavesr.push_back(lo);
            return;
        }
        fmt += "(ite (= ((_ extract " + cvtToStr(bit) + " " + cvtToStr(bit) + ") ?o) #b1) ";
        appendBitTests(fmt, leavesr, lo + (1U << bit), bit - 1, elements);
        fmt += ' ';
        appendBitTests(fmt, leavesr, lo, bit - 1, elements);
        fmt += ')';
    }
    // Number of elements of the queue or dynamic array 'arrayp' selected from fixed-size arrays of
    // them by a random index, as a 'width' bit solver term: a lookup, by the first such index
    // from the variable on, of the number of elements of each array it may select. The lookup
    // tests the bits of the index, so a solve splits on those rather than on each position.
    AstNodeExpr* newSelectedSizeTextp(AstNodeExpr* arrayp, int width) {
        FileLine* const fl = arrayp->fileline();
        // The select by that index, and its depth below 'arrayp'
        int depth = 0;
        AstArraySel* selp = nullptr;
        for (AstNodeExpr* pathp = arrayp; !countableArray(pathp); ++depth) {
            selp = VN_AS(pathp, ArraySel);
            pathp = selp->fromp();
        }
        --depth;
        const uint32_t elements
            = VN_AS(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
        const int indexWidth = guardedIndexWidth(selp->bitp()->width());
        AstNodeExpr* const indexp = newGuardedIndexp(selp->bitp()->cloneTree(false));
        indexp->user1(true);
        int bits = 0;
        while ((uint64_t{1} << bits) < elements) ++bits;
        // The index, bound once as '?o'
        std::string fmt = "(let ((?o %s)) (ite (bvult ?o (_ bv" + cvtToStr(elements) + " "
                          + cvtToStr(indexWidth) + ")) ";
        std::vector<uint32_t> leaves;
        appendBitTests(fmt, leaves, 0, bits - 1, elements);
        fmt += " (_ bv0 " + cvtToStr(width) + ")))";
        AstNodeExpr* const argsp = VN_AS(iterateSubtreeReturnEdits(indexp), NodeExpr);
        for (size_t leaf = 0; leaf < leaves.size(); ++leaf) {
            const uint32_t i = leaves[leaf];
            // The array with the index replaced by the element's
            AstNodeExpr* const elemArrayp = arrayp->cloneTree(false);
            AstNode* levelp = elemArrayp;
            for (int level = 0; level < depth; ++level) {
                levelp = VN_AS(levelp, NodeExpr)->op1p();
            }
            AstNodeExpr* const oldIndexp = VN_AS(levelp, ArraySel)->bitp()->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(oldIndexp), oldIndexp);
            VN_AS(levelp, ArraySel)->bitp(new AstConst{fl, i});
            argsp->addNext(newArraySizeTextp(elemArrayp, newSolvedSizeRefp(elemArrayp), width));
            VL_DO_DANGLING(pushDeletep(elemArrayp), elemArrayp);
        }
        return new AstSFormatF{fl, fmt, false, argsp};
    }
    // Bind 'name' to the solver term 'valuep' in the translated term 'termp'
    static AstSFormatF* editLetBound(AstSFormatF* termp, const std::string& name,
                                     AstNodeExpr* valuep) {
        FileLine* const fl = termp->fileline();
        VNRelinker handle;
        termp->unlinkFrBack(&handle);
        AstSFormatF* const newp
            = new AstSFormatF{fl, "(let ((" + name + " %s)) %s)", false, valuep};
        newp->addExprsp(termp);
        handle.relink(newp);
        return newp;
    }
    // Make the translated element select 'selp' of 'width' bits read zero unless 'guardp', a
    // solver term, holds
    AstSFormatF* editSmtInRange(AstSFormatF* selp, AstNodeExpr* guardp, int width) {
        FileLine* const fl = selp->fileline();
        VNRelinker handle;
        selp->unlinkFrBack(&handle);
        AstSFormatF* const newp = new AstSFormatF{fl, "(ite %s %s %s)", false, guardp};
        newp->addExprsp(selp);
        newp->addExprsp(getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, 0}));
        handle.relink(newp);
        return newp;
    }
    // Make the translated element select 'selp' of 'width' bits read zero, or 'otherwisep' if not
    // nullptr, unless 'condp', evaluated when randomize() is called, holds
    void editStateInRange(AstSFormatF* selp, AstNodeExpr* condp, int width,
                          AstNodeExpr* otherwisep = nullptr) {
        FileLine* const fl = selp->fileline();
        if (!otherwisep) {
            otherwisep = getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, 0});
        }
        VNRelinker handle;
        selp->unlinkFrBack(&handle);
        handle.relink(new AstSFormatF{fl, "%s", false, new AstCond{fl, condp, selp, otherwisep}});
    }
    // Condition, evaluated when randomize() is called, that the non-random indices of select
    // chain 'nodep' are in range, or nullptr
    AstNodeExpr* newStateIndexInRangep(const AstArraySel* nodep) const {
        AstNodeExpr* condp = nullptr;
        for (const AstArraySel* selp = nodep; selp; selp = VN_CAST(selp->fromp(), ArraySel)) {
            AstNodeExpr* const bitp = selp->bitp();
            const uint32_t elements
                = VN_AS(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
            const int width = bitp->width();
            const AstConst* const constp = VN_CAST(bitp, Const);
            // A constant index in range, or a narrow unsigned one, is always in range
            if (isRandIndex(bitp)
                || (constp && width <= VL_IDATASIZE && constp->toUInt() < elements)
                || isForeachElement(selp->fromp(), bitp)
                || (!bitp->isSigned() && width < VL_IDATASIZE && (1ULL << width) <= elements)) {
                continue;
            }
            FileLine* const fl = selp->fileline();
            AstNodeExpr* const ltp = new AstLt{
                fl, newGuardedIndexp(bitp->cloneTreePure(false)),
                new AstConst{fl, AstConst::WidthedValue{}, guardedIndexWidth(width), elements}};
            condp = condp ? new AstLogAnd{fl, condp, ltp} : ltp;
        }
        return condp;
    }
    // Return condition that the indices of the fixed-size arrays on the path of countable array
    // 'arrayp' (see countableArray) are in range, or nullptr if they always are
    AstNodeExpr* newOuterIndexInRangep(const AstNodeExpr* arrayp) const {
        AstNodeExpr* condp = nullptr;
        for (const AstNodeExpr* pathp = arrayp; !VN_IS(pathp, VarRef);) {
            if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
                pathp = refp->fromp();
                continue;
            }
            const AstArraySel* const selp = VN_CAST(pathp, ArraySel);
            if (!selp) {
                pathp = V3Const::selectionFromp(pathp);
                continue;
            }
            if (AstNodeExpr* const inRangep = newStateIndexInRangep(selp)) {
                condp = condp ? new AstLogAnd{selp->fileline(), condp, inRangep} : inRangep;
            }
            // newStateIndexInRangep checked the whole chain of fixed-size array selects
            while (const AstArraySel* const chainp = VN_CAST(pathp, ArraySel)) {
                pathp = chainp->fromp();
            }
        }
        return condp;
    }
    // Whether the random index of the select 'selp' may be out of range
    static bool isGuardedRandIndex(const AstArraySel* selp) {
        const uint32_t elements
            = VN_AS(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
        const int width = selp->bitp()->width();
        return isRandIndex(selp->bitp()) && (width >= 32 || (1U << width) > elements);
    }
    // Whether 'fromp', an array a random index selects from, can have rand_mode() off, which
    // editHeldArraySel then reads as state
    static bool isModeArray(const AstNodeExpr* fromp) {
        const AstMemberRef* const memberRefp = VN_CAST(fromp, MemberRef);
        const AstNodeVarRef* const varRefp = VN_CAST(fromp, NodeVarRef);
        if (!(memberRefp && VN_IS(memberRefp->fromp(), NodeVarRef)) && !varRefp) return false;
        const AstVar* const varp = memberRefp ? memberRefp->varp() : varRefp->varp();
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        return randMode.usesMode;
    }
    // Condition, evaluated when randomize() is called, that the select 'selp' a guard reads,
    // also through a member or an element of the selected element, is at a valid index or key
    // (see newGuardSelInRangep), or nullptr where not checked: an element of a random array,
    // or at a random index, a random operand of the guard (IEEE 1800-2023 18.5.12), also in an
    // element an index the solver picks may select, which reads as zero where invalid, and in
    // the antecedent of an implication in an expression, which is no guard condition
    AstNodeExpr* newGuardSelValidp(AstNodeSel* selp) const {
        if (m_valueImplication || m_inRandIndexElems || selp->fromp()->user1()
            || selp->bitp()->user1()) {
            return nullptr;
        }
        return newGuardSelInRangep(selp);
    }
    // Return SMT condition that the rand indices of select chain 'nodep' are in range, or nullptr
    static AstNodeExpr* newIndexInRangep(const AstArraySel* nodep) {
        AstNodeExpr* condp = nullptr;
        for (const AstArraySel* selp = nodep; selp; selp = VN_CAST(selp->fromp(), ArraySel)) {
            const uint32_t elements
                = VN_AS(selp->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
            const int width = selp->bitp()->width();
            if (!isGuardedRandIndex(selp)) continue;
            FileLine* const fl = selp->fileline();
            AstNodeExpr* const gtep
                = new AstGte{fl, new AstConst{fl, AstConst::WidthedValue{}, width, elements - 1},
                             selp->bitp()->cloneTreePure(false)};
            gtep->user1(true);
            condp = condp ? new AstLogAnd{fl, condp, gtep} : gtep;
            condp->user1(true);
        }
        return condp;
    }
    void visit(AstArraySel* nodep) override {
        if (editStateElementRead(nodep)) return;
        if (editFormat(nodep)) return;
        checkTwoStateIndex(nodep->bitp());
        if (nodep->bitp() == m_freshIndexp) {
            // The fresh index of an array 'inside', already an SMT term (see newFreshInsidep)
            editSMT(nodep, nodep->fromp(), nodep->bitp());
            return;
        }
        if (randIndexedMemberElement(nodep)) {
            lowerRandIndexedStructSel(nodep);
            return;
        }
        FileLine* const fl = nodep->fileline();
        // Of an array of objects, or of arrays of them
        const bool objectElem
            = VN_IS(RandomizeUtil::arrayElementDTypep(nodep->dtypep()), ClassRefDType);
        // An element selected by an out-of-range index reads the default value
        // (IEEE 1800-2023 7.4.6); only an integral element has one to read instead. The random
        // index of a select of a solved array is bound once then, as its text may be long, e.g.
        // of a select by an index that is itself such a select (see editLetBound).
        const bool inRangeSel
            = nodep != m_inRangeSelp && nodep->dtypep()->skipRefp()->isIntegralOrPacked();
        const bool letBound = inRangeSel && !m_structSel && !m_nestedAccessp && !objectElem
                              && nodep->fromp()->user1() && !VN_IS(nodep->fromp(), ArraySel)
                              && !isModeArray(nodep->fromp()) && isGuardedRandIndex(nodep);
        if (inRangeSel && !letBound) {
            if (AstNodeExpr* const inRangep = newIndexInRangep(nodep)) {
                VNRelinker condHandle;
                nodep->unlinkFrBack(&condHandle);
                AstCond* const condp
                    = new AstCond{fl, inRangep, nodep,
                                  new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0}};
                condp->user1(true);
                condHandle.relink(condp);
                VL_RESTORER(m_inRangeSelp);
                m_inRangeSelp = nodep;
                iterate(condp);
                return;
            }
        }
        if (editHeldArraySel(nodep, nodep->fromp(), nodep->bitp())) return;
        const bool indexIsRand = isRandIndexOf(nodep->bitp(), nodep->fromp());
        // The range check of the non-random indices of a translated select, before they are
        // truncated below. An unpacked array has no zero to read instead, nor a named element.
        const int elemWidth = nodep->width();
        AstNodeExpr* const stateInRangep
            = !m_structSel && !m_nestedAccessp && nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                      && (!indexIsRand || nodep->fromp()->user1())
                  ? newStateIndexInRangep(nodep)
                  : nullptr;
        VNRelinker handle;
        const std::string elemFormat
            = m_structSel && !objectElem && !indexIsRand
                  ? structArrayIndexFormat(
                        VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType))
                  : "%x";
        if (!indexIsRand || m_structSel) {
            // V3Width keeps all index bits; truncate to the array's select width, which the
            // names of struct and class array elements require, also for a random index. A
            // random index into a struct array was already projected before its member select,
            // and an out-of-range integral index was already guarded above, so truncating
            // cannot alias an element
            const int selWidth
                = V3Number::log2b(VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType)
                                      ->declRange()
                                      .hiMaxSelect())
                  + 1;
            if (nodep->bitp()->width() > selWidth) {
                VNRelinker indexHandle;
                AstNodeExpr* const bitp = nodep->bitp()->unlinkFrBack(&indexHandle);
                indexHandle.relink(new AstSel{bitp->fileline(), bitp, 0, selWidth});
            }
        }
        if (m_nestedAccessp) {
            AstNodeExpr* const bitp = nodep->bitp()->cloneTreePure(false);
            AstNodeExpr* const bitFormatp
                = indexIsRand ? new AstSFormatF{bitp->fileline(), bitp->name(), false, nullptr}
                              : new AstSFormatF{bitp->fileline(), objectElem ? "%0x" : elemFormat,
                                                false, bitp};
            AstSFormatF* const herep
                = new AstSFormatF{nodep->fileline(), "%s.%s", false, bitFormatp};
            m_nestedAccessp->addVarNamePart(herep, indexKey(bitp));
            if (indexIsRand) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: Randomized index in complex expression");
                m_nestedAccessp->error();
                VL_DO_DANGLING(bitp->deleteTree(), bitp);
                return;
            }
        }
        if (indexIsRand && !nodep->fromp()->user1()) {
            unsupportedStateArraySel(nodep);
        } else if (indexIsRand && objectElem && m_structSel) {
            unsupportedObjectRandIndex(nodep);
        } else if (indexIsRand && letBound) {
            // As below, an element read with the array's rand_mode off goes through the hoist
            AstNodeExpr* const origp = VN_IS(nodep->fromp(), NodeSel)
                                               && nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                                           ? nodep->cloneTree(false)
                                           : nullptr;
            // The index, bound to a name, reads zero above the last element; a narrower index
            // is zero extended into the index sort, and a wider one is in range in it there
            const int width = nodep->bitp()->width();
            const uint32_t elements
                = VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
            AstNodeExpr* const indexTextp
                = VN_AS(iterateSubtreeReturnEdits(nodep->bitp()->unlinkFrBack(&handle)), NodeExpr);
            const std::string keyName = m_uniqueNames.get("__Vk");
            const std::string sortName
                = width < VL_IDATASIZE
                      ? "((_ zero_extend " + cvtToStr(VL_IDATASIZE - width) + ") " + keyName + ")"
                  : width > VL_IDATASIZE ? "((_ extract 31 0) " + keyName + ")"
                                         : keyName;
            handle.relink(new AstSFormatF{fl, sortName, false, nullptr});
            AstSFormatF* const newp = editSMT(nodep, nodep->fromp(), nodep->bitp());
            renameArrayExpr(newp, objectElem);
            AstSFormatF* const lastp
                = getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, elements - 1});
            AstSFormatF* const guardedp = editSmtInRange(
                newp, new AstSFormatF{fl, "(bvuge %s " + keyName + ")", false, lastp}, elemWidth);
            AstSFormatF* const boundp = editLetBound(guardedp, keyName, indexTextp);
            if (stateInRangep) editStateInRange(boundp, stateInRangep, elemWidth);
            if (origp && !(newp && hoistRandModeOverSelectAndMember(newp, origp))) {
                VL_DO_DANGLING(origp->deleteTree(), origp);
            }
        } else if (indexIsRand) {
            // Index depends on rand variable -- keep as SMT symbol.
            // An element of a rand array of more dimensions may be read with its rand_mode off,
            // through the rand_mode hoist below
            AstNodeExpr* const origp = VN_IS(nodep->fromp(), NodeSel)
                                               && nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                                           ? nodep->cloneTree(false)
                                           : nullptr;
            // The offset from the low bound is unsigned, even when computed as signed
            AstNodeExpr* const indexp = newSmtIndexp(nodep->bitp()->unlinkFrBack(&handle), false);
            handle.relink(indexp);
            AstSFormatF* const newp = editSMT(nodep, nodep->fromp(), indexp);
            renameArrayExpr(newp, objectElem);
            if (newp && stateInRangep) editStateInRange(newp, stateInRangep, elemWidth);
            if (origp && !(newp && hoistRandModeOverSelectAndMember(newp, origp))) {
                VL_DO_DANGLING(origp->deleteTree(), origp);
            }
        } else {
            // Index is constant or non-rand -- format as hex literal.
            // Keep a pre-edit clone for the rand_mode hoist below.
            AstNodeExpr* const origp = nodep->cloneTree(false);
            AstVar* const scalarVarp = objectElem ? nullptr : scalarArrayVarp(nodep->fromp());
            AstNodeExpr* const scalarIndexp
                = scalarVarp ? nodep->bitp()->cloneTreePure(false) : nullptr;
            AstNodeExpr* const indexp
                = new AstSFormatF{fl, "#x%8x", false, nodep->bitp()->unlinkFrBack(&handle)};
            handle.relink(indexp);
            AstSFormatF* newp = editSMT(nodep, nodep->fromp(), indexp);
            if (scalarVarp) {
                UASSERT_OBJ(newp, nodep, "A select has an SMT form");
                newp = replaceWithElemTermp(newp, scalarVarp, scalarIndexp);
            }
            if (!scalarVarp) renameArrayExpr(newp, objectElem, elemFormat);
            if (newp && stateInRangep) editStateInRange(newp, stateInRangep, elemWidth);
            if (!newp || !hoistRandModeOverSelectAndMember(newp, origp)) {
                VL_DO_DANGLING(origp->deleteTree(), origp);
            }
        }
    }
    // True iff exprp is an element of a class's instance or static rand-mode array.
    bool isRandModeGate(const AstNodeExpr* exprp) const {
        // Also one guarded by the handles on the path of its member (see newRandModeOnp)
        if (const AstLogOr* const orp = VN_CAST(exprp, LogOr)) {
            if (VN_IS(orp->lhsp(), LogNot)) exprp = orp->rhsp();
        }
        const AstDynArraySel* const atp = VN_CAST(exprp, DynArraySel);
        if (!atp) return false;
        const AstVar* varp = nullptr;
        if (const AstVarRef* const refp = VN_CAST(atp->fromp(), VarRef)) {
            varp = refp->varp();
        } else if (const AstMemberRef* const memberRefp = VN_CAST(atp->fromp(), MemberRef)) {
            varp = memberRefp->varp();
        }
        if (!varp) return false;
        AstClass* const classp = VN_CAST(varp->user2p(), Class);
        // The rand_mode array of the class, or its static one
        return classp
               && (classp->user2p() == varp || findStaticRandModeVar(m_memberMap, classp) == varp);
    }
    // Whether exprp is a rand_mode gate, or a conjunction of them, as of a member read through
    // handles with a rand_mode too (IEEE 1800-2023 18.8)
    bool isRandModeChoice(const AstNodeExpr* exprp) const {
        if (const AstLogAnd* const andp = VN_CAST(exprp, LogAnd)) {
            return isRandModeChoice(andp->lhsp()) && isRandModeChoice(andp->rhsp());
        }
        return isRandModeGate(exprp);
    }
    // Lift a rand_mode Cond above the (select ...) chain of a frozen array element.
    bool hoistRandModeOverSelectAndMember(AstSFormatF* newp, AstNodeExpr* origp) {
        if (m_deferRandModeHoist) return false;
        // Only for selects yielding a non-array element (full chains)
        if (VN_IS(origp->dtypep()->skipRefp(), UnpackArrayDType)) return false;
        // Walk nested "(select %s %s)" frames down to a mode-gating AstCond
        std::vector<AstSFormatF*> frames;
        AstCond* modeCondp = nullptr;
        for (AstSFormatF* curp = newp;
             curp
             && (curp->name() == "(select %s %s)" || curp->name() == "%s.%s"
                 || curp->name().rfind("%s.", 0) == 0);) {
            AstNodeExpr* const firstp = curp->exprsp();
            frames.push_back(curp);
            if (AstCond* const condp = VN_CAST(firstp, Cond)) {
                if (isRandModeChoice(condp->condp())) modeCondp = condp;
                break;
            }
            curp = VN_CAST(firstp, SFormatF);
        }
        if (!modeCondp) return false;
        FileLine* const fl = newp->fileline();
        AstNodeExpr* const modep = modeCondp->condp()->unlinkFrBack();
        AstNodeExpr* activep = modeCondp->thenp()->unlinkFrBack();
        // Rebuild the select chain text around the SMT name, innermost first
        for (auto it = frames.rbegin(); it != frames.rend(); ++it) {
            AstNodeExpr* const remainingArgsp = VN_CAST((*it)->exprsp()->nextp(), NodeExpr);
            if (remainingArgsp) { remainingArgsp->unlinkFrBackWithNext(); }
            activep = new AstSFormatF{fl, (*it)->name(), false,
                                      AstNode::addNext(activep, remainingArgsp)};
        }
        // With rand_mode off the array is state, read at the solved value of a random index
        // as a non-random array is, from a table of its elements, not at the index's current
        // value
        AstNodeExpr* const randSelp = RandomizeUtil::randArrayIndexSelp(origp, isRandIndex);
        AstNodeExpr* const statep = randSelp ? origp : getConstFormat(origp);
        AstCond* const hoistp = new AstCond{fl, modep, activep, statep};
        hoistp->user1(true);  // Mark as formatted
        newp->replaceWith(hoistp);
        VL_DO_DANGLING(pushDeletep(newp), newp);
        if (randSelp) {
            VL_RESTORER(m_deferRandModeHoist);
            m_deferRandModeHoist = true;
            // The array reads as state, its selects by random indices through tables, also
            // that of each further random index (see newIndexedArrayp)
            std::vector<AstNodeSel*> selps;
            AstNode* rootp = randSelp;
            for (; VN_IS(rootp, NodeSel); rootp = VN_AS(rootp, NodeSel)->fromp()) {
                selps.push_back(VN_AS(rootp, NodeSel));
            }
            rootp->user1(false);
            for (auto it = selps.rbegin(); it != selps.rend(); ++it) {
                (*it)->user1((*it)->fromp()->user1() || isRandIndex((*it)->bitp()));
            }
            UASSERT_OBJ(editStateArraySel(statep), origp,
                        "Integral select by a random index without its table");
        }
        return true;
    }
    // Append to fmtr and argspr the source name of the object objp selects, for a message
    static void addPathName(AstNodeExpr* objp, std::string& fmtr, AstNodeExpr*& argspr) {
        AstNodeExpr* fromp = nullptr;
        AstNodeExpr* idxp = nullptr;
        if (AstMemberRef* const selp = VN_CAST(objp, MemberRef)) {
            addPathName(selp->fromp(), fmtr, argspr);
            fmtr += "." + selp->prettyName();
            return;
        } else if (AstNodeSel* const nodeSelp = VN_CAST(objp, NodeSel)) {
            fromp = nodeSelp->fromp();
            idxp = nodeSelp->bitp();
        }
        if (!fromp) {
            fmtr += objp->prettyName();
            return;
        }
        addPathName(fromp, fmtr, argspr);
        if (idxp && idxp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            fmtr += "[%0d]";
            argspr = AstNode::addNext(argspr, idxp->cloneTreePure(false));
        } else {
            fmtr += "[]";
        }
    }
    // Text of a read of member nodep, whose text is textp, through handles that are null unless
    // nonNullp: recorded where the value region prepares the read, so the text stays a pure
    // expression, as an evaluation error that fails randomize() if a constraint has the read,
    // not kept out by a guard (IEEE 1800-2023 18.5.12)
    AstNodeExpr* newNullCheckedReadp(AstMemberRef* nodep, AstNodeExpr* nonNullp,
                                     AstNodeExpr* textp, const AstVar* sizeOfp = nullptr) {
        if (!nonNullp) return textp;
        // An object handle is read by the read of its member, which checks it. Guards sift
        // their reads themselves, and an array of a null object reads as empty.
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked() || !m_valuePreparationp
            || m_inGuardCondition || m_inRandIndexElems) {
            VL_DO_DANGLING(nonNullp->deleteTree(), nonNullp);
            return textp;
        }
        FileLine* const fl = nodep->fileline();
        std::string fmt;
        AstNodeExpr* argsp = nullptr;
        // Of the size variable of array sizeOfp, named as the array's size
        addPathName(sizeOfp ? nodep->fromp() : nodep, fmt, argsp);
        if (sizeOfp) fmt += "." + sizeOfp->prettyName() + ".size()";
        AstSFormatF* const namep = new AstSFormatF{fl, fmt, false, argsp};
        namep->dtypeSetString();
        AstCMethodHard* const readp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_NULL_READ, namep};
        // The solver name, also of a field of an inactive handle's object
        const AstCond* const activeCondp = VN_CAST(textp, Cond);
        AstNodeExpr* const solverNamep = activeCondp ? activeCondp->thenp() : textp;
        readp->addPinsp(newSolverNamep(solverNamep));
        readp->dtypeSetString();
        // A text choosing by the object, as by the member's rand_mode, reads the object, so
        // through a null handle the text is the solver name
        if (textp->exists([](const AstCond*) { return true; })) {
            AstCond* const condp
                = new AstCond{fl, nonNullp->cloneTree(false), textp, newSolverNamep(solverNamep)};
            condp->user1(true);  // Mark as formatted
            textp = condp;
        }
        AstNodeExpr* nullp = new AstLogNot{fl, nonNullp};
        // A nonexistent element, like an index out of bounds, is not read, see m_conditionp
        if (m_conditionp) nullp = new AstLogAnd{fl, m_conditionp->cloneTree(false), nullp};
        m_valuePreparationp->addStmtsp(new AstIf{fl, nullp, readp->makeStmt()});
        return textp;
    }
    // A clone of the text textp of a member read without its rand_mode choices, which read the
    // object holding the member: the member's solver name, read also through a null handle
    AstNodeExpr* newSolverNamep(AstNodeExpr* textp) const {
        AstNodeExpr* namep = textp->cloneTree(false);
        std::vector<AstCond*> gatesp;
        namep->foreach([&](AstCond* condp) {
            // Any choice by a rand_mode, which reads the object holding it
            if (condp->condp()->exists(
                    [this](const AstDynArraySel* selp) { return isRandModeGate(selp); })) {
                gatesp.push_back(condp);
            }
        });
        // Inner choices first, as an outer one's branches may hold them
        for (auto it = gatesp.rbegin(); it != gatesp.rend(); ++it) {
            AstCond* const condp = *it;
            AstNodeExpr* const thenp = condp->thenp()->unlinkFrBack();
            if (condp == namep) {
                namep = thenp;
            } else {
                condp->replaceWith(thenp);
            }
            VL_DO_DANGLING(condp->deleteTree(), condp);
        }
        return namep;
    }
    // Select the objects of queues of handles that the path of nodep selects counting back
    // from the last element, as 'q[$ - k]', by their position from the front, as their fields
    // are registered by; not of a queue of a solved size, known only after the setup of the
    // constraints (see lastObjectMember)
    static void selectFromFront(AstMemberRef* nodep) {
        for (AstNodeExpr* exprp = nodep->fromp(); exprp;) {
            AstQueueSel* const selp = VN_CAST(exprp, QueueSel);
            const AstNodeVarRef* const arrayRefp
                = selp ? VN_CAST(selp->fromp(), NodeVarRef) : nullptr;
            if (selp && isLastObjectSel(selp)
                && !(arrayRefp && VN_IS(arrayRefp->varp()->user4p(), Var))) {
                FileLine* const fl = selp->fileline();
                AstCMethodHard* const sizep = new AstCMethodHard{
                    fl, selp->fromp()->cloneTreePure(false), VCMethod::DYN_SIZE};
                sizep->dtypeSetUInt32();
                AstNodeExpr* indexp = selp->bitp()->unlinkFrBack();
                if (indexp->width() != VL_IDATASIZE) {
                    indexp = new AstExtend{fl, indexp, VL_IDATASIZE};
                }
                AstQueueSel* const frontp = new AstQueueSel{
                    fl, selp->fromp()->unlinkFrBack(),
                    new AstSub{fl, new AstSub{fl, sizep, new AstConst{fl, 1}}, indexp}};
                frontp->dtypeFrom(selp);
                frontp->user1(selp->user1());
                selp->replaceWith(frontp);
                VL_DO_DANGLING(selp->deleteTree(), selp);
                exprp = frontp->fromp();
            } else if (AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
                exprp = refp->fromp();
            } else if (AstNodeSel* const nselp = VN_CAST(exprp, NodeSel)) {
                exprp = nselp->fromp();
            } else {
                exprp = nullptr;
            }
        }
    }
    void visit(AstMemberRef* nodep) override {
        selectFromFront(nodep);
        if (isRandObjIndexRead(nodep)) {
            // The validity of k is required with the comparison, so it is relaxed with a soft
            // constraint, which never makes randomize() fail (IEEE 1800-2023 18.5.13)
            const char* const whyp = m_objIndexRejectp ? m_objIndexRejectp
                                     : !m_inComparison ? "outside a comparison"
                                                       : nullptr;
            if (whyp) {
                rejectRandObjIndex(nodep, whyp, true);
            } else {
                lowerRandIndexedObjectMember(nodep);
            }
            return;
        }
        if (nodep->user1() && isRandArrayStateMember(nodep)) {
            // Not lowered above: not integral, or of an object not named directly
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: State member "
                                             << nodep->prettyNameQ()
                                             << " read through a randomized index, other than "
                                                "as an integral member of an object selected "
                                                "from a rand array variable.");
            nodep->replaceWith(getConstFormat(new AstConst{
                nodep->fileline(), AstConst::WidthedValue{}, std::max(nodep->width(), 1), 0}));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        if (nodep->user1() && editStateArraySel(nodep)) return;
        // Check if rootVar is globalConstrained
        if (nodep->user1() && nodep->varp()->rand().isRandomizable() && nodep->fromp()) {
            FileLine* const fl = nodep->fileline();
            if (m_nestedAccessp) {
                AstSFormatF* const formatp = new AstSFormatF{fl, nodep->name(), false, nullptr};
                m_nestedAccessp->addVarNamePart(new AstSFormatF{fl, "%s.%s", false, formatp},
                                                nodep->name());
            }
            AstNode* rootNodep = nodep->fromp();
            while (const AstMemberRef* const memberRefp = VN_CAST(rootNodep, MemberRef)) {
                rootNodep = memberRefp->fromp();
            }

            // A direct dynamic-array or queue element is handled below.
            AstNodeSel* arraySelp = VN_CAST(rootNodep, ArraySel);
            if (!arraySelp) arraySelp = VN_CAST(rootNodep, AssocSel);
            if (!arraySelp && isFrontElementSel(rootNodep) && nodep->fromp() != rootNodep) {
                arraySelp = VN_AS(rootNodep, NodeSel);
            }

            if (arraySelp) {
                AstNodeExpr* const selArrayp = arraySelp->fromp();
                AstNodeDType* const arrayDtp = selArrayp->dtypep()->skipRefp();
                AstNodeDType* const elemDtp
                    = arrayDtp->subDTypep() ? arrayDtp->subDTypep()->skipRefp() : nullptr;
                if (elemDtp && VN_IS(elemDtp, ClassRefDType)) {
                    const bool isSimple = nodep->fromp() == rootNodep && VN_IS(selArrayp, VarRef);
                    if (!isSimple && !m_nestedAccessp) {
                        m_nestedAccessp = new NestedAccessPath{nodep->cloneTree(false)};
                        AstSFormatF* const formatp
                            = new AstSFormatF{fl, nodep->name(), false, nullptr};
                        m_nestedAccessp->addVarNamePart(
                            new AstSFormatF{fl, "%s.%s", false, formatp}, nodep->name());
                    }
                    VL_RESTORER(m_structSel);
                    m_structSel = true;
                    nodep->user1(true);
                    arraySelp->user1(true);
                    AstNodeExpr* const origp = nodep->cloneTree(false);
                    // The fields of the objects of an inactive array are state variables
                    AstNodeExpr* const activep
                        = isSimple
                              ? newHandlesActivep(m_memberMap, arraySelp->fromp(), true, false)
                              : nullptr;
                    const bool stateField = isStateElemField(nodep);  // Before formatting
                    AstNodeExpr* const nonNullp
                        = newHandlesActivep(m_memberMap, nodep->fromp(), false, true);
                    AstMemberRef* const namep = nodep->cloneTree(false);
                    iterateChildren(nodep);
                    AstSFormatF* const newp = new AstSFormatF{fl, "%s." + nodep->name(), false,
                                                              nodep->fromp()->unlinkFrBack()};
                    if (stateField) addElemName(nodep, newp);
                    if (activep) {
                        AstCond* const condp
                            = new AstCond{fl, activep, newp, getConstFormat(origp)};
                        condp->user1(true);  // Mark as formatted
                        nodep->replaceWith(newNullCheckedReadp(namep, nonNullp, condp));
                    } else {
                        nodep->replaceWith(newNullCheckedReadp(namep, nonNullp, newp));
                        if (!hoistRandModeOverSelectAndMember(newp, origp))
                            VL_DO_DANGLING(origp->deleteTree(), origp);
                    }
                    VL_DO_DANGLING(namep->deleteTree(), namep);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    VL_DO_DANGLING(delete m_nestedAccessp, m_nestedAccessp);
                    return;
                }
            }
            // Check if the root variable participates in global constraints
            if (const AstVarRef* const varRefp = VN_CAST(rootNodep, VarRef)) {
                AstVar* const constrainedVarp = varRefp->varp();
                if (constrainedVarp->globalConstrained()) {
                    bool const beforeIterate = m_nestedAccessp;
                    AstNodeExpr* const nonNullp
                        = newHandlesActivep(m_memberMap, nodep->fromp(), false, true);
                    AstMemberRef* const namep = nodep->cloneTree(false);
                    // Global constraint - unwrap the MemberRef
                    iterateChildren(nodep);
                    if (beforeIterate) {
                        nodep->replaceWith(
                            newNullCheckedReadp(namep, nonNullp,
                                                new AstSFormatF{fl, "%s." + nodep->name(), false,
                                                                nodep->fromp()->unlinkFrBack()}));
                    } else {
                        nodep->replaceWith(
                            newNullCheckedReadp(namep, nonNullp, nodep->fromp()->unlinkFrBack()));
                    }
                    VL_DO_DANGLING(namep->deleteTree(), namep);
                    VL_DO_DANGLING(nodep->deleteTree(), nodep);
                    return;
                }
            }
        }
        // Handle MemberRef references created by captureRefByThis()
        if (isCapturedThisSel(nodep)) {
            // Convert to VarRef
            AstVarRef* const varRefp
                = new AstVarRef{nodep->fileline(), nodep->varp(), VAccess::READ};
            varRefp->user1(nodep->varp()->rand().isRandomizable());
            varRefp->classOrPackagep(VN_AS(nodep->user2p(), NodeModule));
            nodep->replaceWith(varRefp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            visit(varRefp);
        } else if (nodep->user1() && isLastObjectSel(nodep->fromp())) {
            lastObjectMember(nodep);
        } else if (nodep->user1() && isFrontElementSel(nodep->fromp())) {
            // Class ref array element member access (e.g., items[i].val)
            const AstNodeSel* const selp = VN_AS(nodep->fromp(), NodeSel);
            AstNodeDType* const arrayDtp = selp->fromp()->dtypep()->skipRefp();
            AstNodeDType* const elemDtp = arrayDtp->subDTypep()->skipRefp();
            if (VN_IS(elemDtp, ClassRefDType)) {
                AstNodeExpr* const origp = nodep->cloneTree(false);
                VL_RESTORER(m_structSel);
                m_structSel = true;
                // The fields of the objects of an inactive array are state variables
                AstNodeExpr* const activep
                    = newHandlesActivep(m_memberMap, selp->fromp(), true, false);
                const bool stateField = isStateElemField(nodep);  // Before formatting
                AstNodeExpr* const nonNullp
                    = newHandlesActivep(m_memberMap, nodep->fromp(), false, true);
                AstMemberRef* const namep = nodep->cloneTree(false);
                {
                    VL_RESTORER(m_deferRandModeHoist);
                    m_deferRandModeHoist = true;
                    iterateChildren(nodep);
                }
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* newp = nullptr;
                if (AstSFormatF* const fromp = VN_CAST(nodep->fromp(), SFormatF)) {
                    if (fromp->name() == "%s.%s") {
                        newp = new AstSFormatF{fl, "%s.%s." + nodep->name(), false,
                                               fromp->exprsp()->cloneTreePure(true)};
                    } else {
                        newp = new AstSFormatF{fl, fromp->name() + "." + nodep->name(), false,
                                               nullptr};
                    }
                    if (stateField) addElemName(nodep, newp);
                } else {
                    newp = new AstSFormatF{fl, nodep->name(), false, nullptr};
                }
                if (activep) {
                    newp = new AstCond{fl, activep, newp, getConstFormat(origp->cloneTree(false))};
                    newp->user1(true);  // Mark as formatted
                }
                nodep->replaceWith(newNullCheckedReadp(namep, nonNullp, newp));
                VL_DO_DANGLING(namep->deleteTree(), namep);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                AstSFormatF* const formatp = VN_CAST(newp, SFormatF);
                if (!formatp || !hoistRandModeOverSelectAndMember(formatp, origp)) {
                    VL_DO_DANGLING(pushDeletep(origp), origp);
                }
                return;
            }
            // Not a class ref element, fall through to normal handling
            iterateChildren(nodep);
            nodep->replaceWith(nodep->fromp()->unlinkFrBack());
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        } else if (nodep->user1()) {
            iterateChildren(nodep);
            nodep->replaceWith(nodep->fromp()->unlinkFrBack());
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        } else {
            editStateMemberRead(nodep);
        }
    }
    // The objects the solve of the class being processed randomizes, itself and those of its
    // globally constrained rand class handles (RandomizeUtil::holderPaths), that may be the
    // object of the non-rand class handle through which nodep reads a rand integral member, or
    // if 'element' an array of them (see coupleStateReads in V3Randomize), the first
    // RandomizeUtil::RAND_HOLDERS_MAX of them; or nullptr if not such a read, or if no class is
    // processed, as for std::randomize()
    const RandHolders* randHoldersp(const AstMemberRef* nodep, bool element = false) {
        const AstNodeDType* const dtypep = nodep->dtypep()->skipRefp();
        if (!m_classp || !nodep->varp()->rand().isRandomizable()
            || !(element ? dtypep->isNonPackedArray()
                               && RandomizeUtil::arrayElementDTypep(nodep->dtypep())
                                      ->isIntegralOrPacked()
                         : dtypep->isIntegralOrPacked())) {
            return nullptr;
        }
        const AstClass* const readClassp = RandomizeUtil::nonRandHandleClassp(nodep->fromp());
        if (!readClassp) return nullptr;
        // An object read through a variable of the scope randomize() with is called from (IEEE
        // 1800-2023 18.7.1), not a member, is compared only with the objects of the rand class
        // handles of the object randomized, as is one read in a constraint of an object not
        // coupled for it (m_ownHolders), so a class cloning many constraints compares no more
        const AstNodeVarRef* const baseRefp
            = VN_CAST(const_cast<AstNodeExpr*>(nodep->fromp())->baseFromp(true), NodeVarRef);
        const bool own = m_ownHolders || (baseRefp && !baseRefp->varp()->isClassMember());
        const auto pair
            = (own ? m_callerHolderps : m_randHolderps).emplace(readClassp, RandHolders{});
        RandHolders& holders = pair.first->second;
        if (pair.second) {
            holders.pathps
                = RandomizeUtil::holderPaths(m_classp, readClassp, true, holders.candidates, own);
        }
        return &holders;
    }
    // Whether nodep, an operator above a read that randHoldersp() returns handles for,
    // formats its operands as solver terms when depending on a random variable. Not an array
    // element select, whose index selects a state array element.
    static bool isRandHolderOperator(const AstNode* nodep) {
        return (VN_IS(nodep, NodeBiop) && !VN_IS(nodep, NodeSel)) || VN_IS(nodep, NodeUniop)
               || VN_IS(nodep, Cond) || VN_IS(nodep, Inside) || VN_IS(nodep, InsideRange);
    }
    // The read of an array, of a rand member through a non-rand class handle, of which nodep
    // selects an element at a state index, if randHoldersp() returns holders for it
    AstMemberRef* holderElementReadp(const AstNode* nodep) {
        if (nodep->user1()) return nullptr;
        const AstQueueSel* const queueSelp = VN_CAST(nodep, QueueSel);
        if (!VN_IS(nodep, ArraySel) && !VN_IS(nodep, DynArraySel)
            && !(queueSelp && !queueSelp->fromBack())) {
            return nullptr;
        }
        const AstNodeSel* const selp = VN_AS(nodep, NodeSel);
        AstMemberRef* const refp = VN_CAST(selp->fromp(), MemberRef);
        if (!refp || refp->user1() || selp->bitp()->user1()
            || !selp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            return nullptr;
        }
        const RandHolders* const holdersp = randHoldersp(refp, true);
        return holdersp && !holdersp->pathps.empty() ? refp : nullptr;
    }
    // Whether nodep, a state expression, reads through a chain of isRandHolderOperator() nodes
    // a rand member that randHoldersp() returns handles for
    bool readsRandHolder(const AstNode* nodep) {
        if (holderElementReadp(nodep)) return true;
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
            if (refp->user1()) return false;
            if (isCandidateRead(refp)) return true;
            const RandHolders* const holdersp = randHoldersp(refp);
            return holdersp && !holdersp->pathps.empty();
        }
        if (!isRandHolderOperator(nodep)) return false;
        for (const AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* itemp = childp; itemp; itemp = itemp->nextp()) {
                if (readsRandHolder(itemp)) return true;
            }
        }
        return false;
    }
    // Whether nodep reads through a chain of isRandHolderOperator() nodes a rand member that
    // randHoldersp() returns handles for, which is formatted as a random variable when one holds
    // its object; marks the chain's operators as depending on one, so they are formatted as
    // solver terms, not as a value. Under other nodes such a read is a state value. In a guard
    // (IEEE 1800-2023 18.5.12), its logical operators keep evaluation errors out. Elsewhere,
    // '&&' and '||' with a state left operand are made a conditional expression, so that
    // operand still decides whether the other is evaluated, as where it compares a handle with
    // null; so does the condition of a state '?:'.
    bool markRandHolderReads(AstNode* nodep, bool guard) {
        if (holderElementReadp(nodep)) return true;
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
            if (refp->user1()) return false;
            if (isCandidateRead(refp)) return true;
            const RandHolders* const holdersp = randHoldersp(refp);
            return holdersp && !holdersp->pathps.empty();
        }
        if (!isRandHolderOperator(nodep)) return false;
        if (!nodep->user1() && !guard
            && (VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr) || VN_IS(nodep, Cond))) {
            return markShortCircuitHolderReads(VN_AS(nodep, NodeExpr));
        }
        const bool logic = VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr) || VN_IS(nodep, LogNot);
        AstLogIf* const ifp = VN_CAST(nodep, LogIf);
        bool found = false;
        for (AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            // An antecedent is a guard, as are the operands of a guard's logical operators
            const bool childGuard = (guard && logic) || (ifp && childp == ifp->lhsp());
            for (AstNode* itemp = childp; itemp; itemp = itemp->nextp()) {
                if (markRandHolderReads(itemp, childGuard)) found = true;
            }
        }
        if (found) nodep->user1(true);
        return found;
    }
    // markRandHolderReads of nodep, a state '&&', '||' or '?:' outside a guard. Every one of
    // its operands is marked, not only those a short circuit would evaluate.
    bool markShortCircuitHolderReads(AstNodeExpr* nodep) {
        if (AstCond* const condp = VN_CAST(nodep, Cond)) {
            if (readsRandHolder(condp->condp())) {
                // Its condition is random too: a solver term
                const bool condFound = markRandHolderReads(condp->condp(), false);
                const bool thenFound = markRandHolderReads(condp->thenp(), false);
                const bool elseFound = markRandHolderReads(condp->elsep(), false);
                const bool found = condFound || thenFound || elseFound;
                if (found) condp->user1(true);
                return found;
            }
            // Its state condition selects the text of a branch (see visit(AstCond))
            const bool thenFound = markRandHolderReads(condp->thenp(), false);
            const bool elseFound = markRandHolderReads(condp->elsep(), false);
            const bool found = thenFound || elseFound;
            if (found) condp->user1(true);
            return found;
        }
        AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
        if (readsRandHolder(biopp->lhsp())) {
            const bool lhsFound = markRandHolderReads(biopp->lhsp(), false);
            const bool rhsFound = markRandHolderReads(biopp->rhsp(), false);
            const bool found = lhsFound || rhsFound;
            if (found) biopp->user1(true);
            return found;
        }
        if (!markRandHolderReads(biopp->rhsp(), false)) return false;
        // 'a && b' is 'a ? b : 0', and 'a || b' is 'a ? 1 : b'
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const lhsp = biopp->lhsp()->unlinkFrBack();
        AstNodeExpr* const rhsp = biopp->rhsp()->unlinkFrBack();
        AstNodeExpr* const constp = VN_IS(nodep, LogAnd) ? new AstConst{fl, AstConst::BitFalse{}}
                                                         : new AstConst{fl, AstConst::BitTrue{}};
        AstCond* const newp = VN_IS(nodep, LogAnd) ? new AstCond{fl, lhsp, rhsp, constp}
                                                   : new AstCond{fl, lhsp, constp, rhsp};
        newp->dtypeFrom(nodep);
        newp->user1(true);
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // Format nodep, a state read, as a value, unless reading a rand member through a non-rand
    // class handle holding an object the solve randomizes (randHoldersp), when it reads the
    // random variable of that object (IEEE 1800-2023 18.4), so its value satisfies the
    // constraint (18.6.1). The read is compared with each such holder: the code is
    // O(reads * holders), RandomizeUtil::RAND_HOLDERS_MAX bounding holders. Past it, only
    // the class's own rand class handles are warned about, any other holder is state.
    void editStateMemberRead(AstMemberRef* nodep) {
        const RandHolders* const holdersp = randHoldersp(nodep);
        if (isCandidateRead(nodep) && (!holdersp || holdersp->pathps.empty())) {
            editCandidateRead(nodep);
            return;
        }
        if (!holdersp || holdersp->pathps.empty()) {
            editFormat(nodep);
            return;
        }
        editHolderRead(nodep, nodep, holdersp);
    }
    // Whether nodep reads a rand integral member of at most VL_QUADSIZE bits through a non-rand
    // class handle, in a constraint read as candidates (m_candidates)
    bool isCandidateRead(const AstMemberRef* nodep) const {
        return m_candidates && m_genp && nodep->varp()->rand().isRandomizable()
               && nodep->dtypep()->skipRefp()->isIntegralOrPacked()
               && nodep->width() <= VL_QUADSIZE
               && RandomizeUtil::nonRandHandleClassp(nodep->fromp());
    }
    // Format nodep, isCandidateRead(), as the name VlRandomizer::candidate() gives the read, of
    // the variable of the same storage the solve randomizes when its constraints are set up,
    // also of an object merged into another's randomizer, or of its value; unless a handle it
    // is read through is null, when it is the value read, as of editFormat
    void editCandidateRead(AstMemberRef* nodep) {
        FileLine* const fl = nodep->fileline();
        AstMemberRef* const storagep = nodep->cloneTreePure(false);
        AstNodeExpr* pathp = nullptr;
        AstNodeExpr* const nonNullp = newReadHandlesNonNullp(nodep, pathp);
        UASSERT_OBJ(nonNullp, nodep, "Member read through no class handle");
        // The value, as a state read
        AstSFormatF* const textp = new AstSFormatF{fl, "%s", false, nullptr};
        textp->dtypeSetString();
        nodep->replaceWith(textp);
        textp->addExprsp(nodep);
        editFormat(nodep);
        AstNodeExpr* const valuep = textp->exprsp()->unlinkFrBack();
        textp->addExprsp(newCandidatep(storagep, nonNullp, valuep));
    }
    // The text of the read of storagep, a candidate (see isCandidateRead) where nonNullp, the
    // handles it is read through are not null, else valuep, its state text. That text is
    // evaluated once, into a temporary, as it may declare the guards of its reads (see
    // formatStateGuardValue), which a copy would declare again.
    AstNodeExpr* newCandidatep(AstMemberRef* storagep, AstNodeExpr* nonNullp,
                               AstNodeExpr* valuep) {
        FileLine* const fl = storagep->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardCandidate"), nullptr, true};
        AstVar* const textVarp = newGuardVarp(fl, blockp, valuep->dtypep());
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(textVarp, VAccess::WRITE), valuep});
        AstCMethodHard* const candp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_CANDIDATE, storagep};
        candp->addPinsp(
            new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(storagep->width())});
        candp->addPinsp(newGuardRefp(textVarp));
        candp->dtypeSetString();
        candp->user1(true);  // Formatted
        AstCond* const condp = new AstCond{fl, nonNullp, candp, newGuardRefp(textVarp)};
        condp->dtypeSetString();
        condp->user1(true);  // Formatted
        AstExprStmt* const exprp = new AstExprStmt{fl, blockp, condp};
        exprp->dtypeSetString();
        exprp->user1(true);  // Formatted
        ++m_statCandidateReads;
        return exprp;
    }
    // As editStateMemberRead, of nodep, an element select at a state index of an array of a
    // rand member read through a non-rand class handle (holderElementReadp); false if not one
    bool editStateElementRead(AstNodeSel* nodep) {
        AstMemberRef* const arrayp = holderElementReadp(nodep);
        if (!arrayp) return false;
        editHolderRead(nodep, arrayp, randHoldersp(arrayp, true));
        return true;
    }
    // Format nodep, reading refp, a rand member through a non-rand class handle, or an element
    // of it, as the random variable of each holder of holdersp holding its object, else as a
    // value (see editStateMemberRead)
    void editHolderRead(AstNodeExpr* nodep, AstMemberRef* refp, const RandHolders* holdersp) {
        // Read of none of the holders compared, a candidate (see isCandidateRead), else state
        const bool candidate = nodep == refp && isCandidateRead(refp);
        if (holdersp->candidates > RandomizeUtil::RAND_HOLDERS_MAX && !candidate) {
            ++m_statHolderLimitReads;
            nodep->v3warn(CONSTRAINTIGN, "Constraint read of "
                                             << refp->prettyNameQ()
                                             << " through a non-rand class handle compared with "
                                                "the objects of the first "
                                             << RandomizeUtil::RAND_HOLDERS_MAX << " of "
                                             << holdersp->candidates
                                             << " rand class handles that may hold its object,"
                                                " treating it as state for the others.");
        }
        FileLine* const fl = nodep->fileline();
        AstVar* const memberVarp = refp->varp();
        AstNodeExpr* const handlep = refp->fromp()->cloneTreePure(false);
        AstNodeExpr* pathp = nullptr;
        AstNodeExpr* const nonNullp = newReadHandlesNonNullp(refp, pathp);
        UASSERT_OBJ(nonNullp, nodep, "Member read through no class handle");
        // The element select, its array replaced for each holder
        AstNodeSel* const elemSelp = nodep == refp ? nullptr : VN_AS(nodep, NodeSel);
        AstNodeSel* const elemTmplp = elemSelp ? elemSelp->cloneTree(false) : nullptr;
        // Holds each text while formatted
        AstSFormatF* const textp = new AstSFormatF{fl, "%s", false, nullptr};
        textp->dtypeSetString();
        nodep->replaceWith(textp);
        textp->addExprsp(nodep);
        AstMemberRef* const storagep = candidate ? refp->cloneTreePure(false) : nullptr;
        editFormat(nodep);
        AstNodeExpr* exprp = textp->exprsp()->unlinkFrBack();
        if (candidate) exprp = newCandidatep(storagep, nonNullp->cloneTreePure(false), exprp);
        for (auto it = holdersp->pathps.rbegin(); it != holdersp->pathps.rend(); ++it) {
            const RandomizeUtil::HolderPath& path = *it;
            // The random object, and the holder compared with the handle, not null where every
            // handle to it is not
            AstNodeExpr* randObjp = nullptr;
            AstNodeExpr* holderp = nullptr;
            AstNodeExpr* holderNonNullp = nullptr;
            for (AstVar* const holderVarp : path) {
                AstNodeModule* const holderClassp = VN_AS(holderVarp->user2p(), NodeModule);
                if (holderp) {
                    AstNodeExpr* const nonNullHerep = new AstNeq{
                        fl, holderp->cloneTreePure(false), new AstConst{fl, AstConst::Null{}}};
                    holderNonNullp = holderNonNullp
                                         ? new AstLogAnd{fl, holderNonNullp, nonNullHerep}
                                         : nonNullHerep;
                    AstMemberRef* const randRefp = new AstMemberRef{fl, randObjp, holderVarp};
                    randRefp->dtypep(holderVarp->dtypep());
                    randObjp = randRefp;
                    AstMemberRef* const holderRefp = new AstMemberRef{fl, holderp, holderVarp};
                    holderRefp->dtypep(holderVarp->dtypep());
                    holderp = holderRefp;
                } else {
                    randObjp = new AstVarRef{fl, holderClassp, holderVarp, VAccess::READ};
                    holderp = new AstVarRef{fl, holderClassp, holderVarp, VAccess::READ};
                }
                randObjp->user1(true);
            }
            AstNodeExpr* readp;
            if (randObjp) {
                AstMemberRef* const memberReadp = new AstMemberRef{fl, randObjp, memberVarp};
                memberReadp->dtypep(memberVarp->dtypep());
                readp = memberReadp;
            } else {
                // The object randomized itself
                readp = new AstVarRef{fl, VN_AS(memberVarp->user2p(), NodeModule), memberVarp,
                                      VAccess::READ};
                if (!m_thisDTypep) {
                    m_thisDTypep = new AstClassRefDType{fl, m_classp, nullptr};
                    v3Global.rootp()->typeTablep()->addTypesp(m_thisDTypep);
                }
                holderp = new AstThisRef{fl, m_thisDTypep};
            }
            readp->user1(true);
            if (elemTmplp) {
                AstNodeSel* const selp = elemTmplp->cloneTree(false);
                AstNodeExpr* const oldp = selp->fromp();
                oldp->replaceWith(readp);
                VL_DO_DANGLING(oldp->deleteTree(), oldp);
                selp->user1(true);
                readp = selp;
            }
            textp->addExprsp(readp);
            iterateAndNextNull(readp);
            AstNodeExpr* const randTextp = textp->exprsp()->unlinkFrBack();
            // The handle is not null, so neither is a holder equal to it
            AstNodeExpr* condp
                = new AstLogAnd{fl, nonNullp->cloneTreePure(false),
                                new AstEq{fl, handlep->cloneTreePure(false), holderp}};
            if (holderNonNullp) condp = new AstLogAnd{fl, holderNonNullp, condp};
            exprp = new AstCond{fl, condp, randTextp, exprp};
            exprp->dtypeSetString();
            exprp->user1(true);  // Formatted
        }
        textp->addExprsp(exprp);
        if (elemTmplp) VL_DO_DANGLING(elemTmplp->deleteTree(), elemTmplp);
        VL_DO_DANGLING(handlep->deleteTree(), handlep);
        VL_DO_DANGLING(nonNullp->deleteTree(), nonNullp);
    }
    void visit(AstSFormatF* nodep) override {}
    // The member nodep of the last element of an array of objects of a solved size: not
    // selected from the front (see selectFromFront), as its index is known only after the setup
    // of the constraints
    void lastObjectMember(AstMemberRef* nodep) { unsupportedObjectRandIndex(nodep); }
    // Move soft items of a constraint 'if' out to guarded soft constraints after 'lastp'
    void hoistGuardedSofts(AstNode*& lastp, AstConstraintIf* ifp, AstNodeExpr* outerCondp) {
        // The 'if' folds into one hard expression, so each soft item needs its own
        // 'if (guard) soft item' (IEEE 1800-2023 18.5.14). Order is kept, as later soft
        // constraints have priority.
        if (!ifp->exists([](const AstConstraintExpr* const exprp) {
                return exprp->isSoft() || exprp->isDisableSoft();
            })) {
            return;
        }
        hoistGuardedSoftItems(lastp, ifp->thensp(),
                              newGuardAnd(outerCondp, ifp->condp()->cloneTreePure(false)));
        if (ifp->elsesp()) {
            hoistGuardedSoftItems(lastp, ifp->elsesp(), newGuardAnd(outerCondp, newNotCond(ifp)));
        }
    }
    // Move soft items of a constraint 'if' branch out to guarded soft constraints
    void hoistGuardedSoftItems(AstNode*& lastp, AstNodeConstraintItem* itemsp,
                               AstNodeExpr* condp) {
        for (AstNodeConstraintItem* const itemp : VNList<AstNodeConstraintItem>{itemsp}) {
            if (AstConstraintIf* const ifp = VN_CAST(itemp, ConstraintIf)) {
                hoistGuardedSofts(lastp, ifp, condp);
                continue;
            }
            AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
            AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach);
            if (!(exprp && (exprp->isSoft() || exprp->isDisableSoft()))
                && !(foreachp && foreachp->exists([](const AstConstraintExpr* const softp) {
                       return softp->isSoft() || softp->isDisableSoft();
                   }))) {
                continue;
            }
            FileLine* const fl = itemp->fileline();
            itemp->replaceWith(new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitTrue{}}});
            AstNode* hoistp;
            if (exprp && exprp->isDisableSoft()) {
                // Runs in the setup task in its place among the soft constraints, so it
                // removes only those registered before it (IEEE 1800-2023 18.5.13.2)
                hoistp = newGuardedDisableSoftp(condp, exprp);
                VL_DO_DANGLING(pushDeletep(exprp), exprp);
                if (!hoistp) continue;  // Reported unsupported
                if (m_disableCarrierp) {
                    // The carrier of the guard's text follows, see newGuardedDisableSoftp
                    lastp->addNextHere(hoistp);
                    hoistp->addNextHere(m_disableCarrierp);
                    lastp = m_disableCarrierp;
                    m_disableCarrierp = nullptr;
                    continue;
                }
            } else if (foreachp) {
                // 'if (c) foreach (...) body' is 'foreach (...) if (c) body'
                foreachp->addBodyp(new AstConstraintIf{fl, condp->cloneTreePure(false),
                                                       foreachp->bodyp()->unlinkFrBackWithNext(),
                                                       nullptr});
                hoistp = foreachp;
            } else {
                hoistp = new AstConstraintIf{fl, condp->cloneTreePure(false), itemp, nullptr};
            }
            lastp->addNextHere(hoistp);
            lastp = hoistp;
        }
        VL_DO_DANGLING(condp->deleteTree(), condp);
    }
    // Setup statements applying a 'disable soft' under guard condp, which is sampled like a
    // constraint guard (IEEE 1800-2023 18.5.12): ERROR fails randomize(), TRUE applies the
    // directive and FALSE drops it. With random variables in the guard and neither proven, the
    // solve decides the guard (see m_disableCarrierp). Return nullptr if the directive is
    // unsupported.
    AstBegin* newGuardedDisableSoftp(AstNodeExpr* const condp, AstConstraintExpr* const exprp) {
        FileLine* const fl = exprp->fileline();
        AstNodeStmt* const disablep = buildDisableSoftCallStmt(exprp);
        if (!disablep) return nullptr;
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardDisable"), nullptr, true};
        GuardFlagsMap flags;
        GuardResult result = newGuardResult(condp, blockp, flags);
        AstNodeStmt* stmtp = nullptr;
        if (condp->user1()) {
            // A guard reading random variables is decided in the solve (IEEE 1800-2023
            // 18.5.13.2, see VlRandomizerState::disable_soft_guarded). These calls pass the text
            // of 'if (guard) soft 0', true where the guard is not, formatted as a soft item under
            // the guard is, with the proofs of its state parts: from a carrier placed after this
            // block
            stmtp = disablep->cloneTree(false);
            AstConstraintExpr* const keepp
                = new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitFalse{}}};
            keepp->isSoft(true);
            m_disableCarrierp
                = new AstConstraintIf{fl, condp->cloneTreePure(false), keepp, nullptr};
            m_disableCarriers.emplace(keepp, stmtp);
            if (result.falsep) stmtp = new AstIf{fl, new AstLogNot{fl, result.falsep}, stmtp};
        } else {
            VL_DO_DANGLING(result.falsep->deleteTree(), result.falsep);
        }
        if (result.truep) {
            stmtp = new AstIf{fl, result.truep, disablep, stmtp};
        } else {
            VL_DO_DANGLING(disablep->deleteTree(), disablep);
        }
        if (result.errorp) {
            AstCMethodHard* const failp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_HARD, new AstSFormatF{fl, "#b0", false, nullptr}};
            failp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
            failp->dtypeSetVoid();
            stmtp = new AstIf{fl, result.errorp, failp->makeStmt(), stmtp};
        }
        blockp->addStmtsp(stmtp);
        return blockp;
    }
    // Negated condition of a constraint 'if'
    static AstNodeExpr* newNotCond(const AstConstraintIf* ifp) {
        AstNodeExpr* const notp = new AstLogNot{ifp->fileline(), ifp->condp()->cloneTree(false)};
        notp->user1(ifp->condp()->user1());
        return notp;
    }
    // Condition 'outerCondp && condp', taking ownership of condp
    static AstNodeExpr* newGuardAnd(AstNodeExpr* outerCondp, AstNodeExpr* condp) {
        if (!outerCondp) return condp;
        AstNodeExpr* const andp
            = new AstLogAnd{condp->fileline(), outerCondp->cloneTreePure(false), condp};
        andp->user1(outerCondp->user1() || condp->user1());
        return andp;
    }
    void visit(AstConstraintIf* nodep) override {
        // A scan of the condition only, which holds no constraint if
        rejectRandObjIndex(nodep->condp(), "in an if condition");
        // Outside a fold, this if's branches are folded here and m_constraintVars collects
        // their names for the constraint replacing it; a nested if adds to its parent's fold
        const bool foldOwner = !m_wantSingle;
        VL_RESTORER(m_guardItemp);
        GuardItem item;
        if (foldOwner) m_guardItemp = &item;
        UASSERT_OBJ(!foldOwner
                        || (m_constraintVars.empty() && m_foldElemNames.namesp.empty()
                            && m_foldSizeGuardVars.empty()),
                    nodep, "Constraint names of an earlier fold were not taken over");
        AstNodeExpr* newp = nullptr;
        FileLine* const fl = nodep->fileline();
        // A single soft item under 'if' without 'else' stays soft, as made by hoistGuardedSofts
        const AstConstraintExpr* const softp = VN_CAST(nodep->thensp(), ConstraintExpr);
        const bool isSoft = softp && softp->isSoft() && !softp->nextp() && !nodep->elsesp();
        // As the gate of a dist's picks makes (see gateFrozenDist)
        const bool isDistPick = isSoft && softp->isDistPick();
        const bool isSoftDistPick = isSoft && softp->isSoftDistPick();
        // The calls of a 'disable soft' whose guard this is the carrier of, made to pass the
        // text of the item replacing it (see newGuardedDisableSoftp)
        AstNodeStmt* disablesp = nullptr;
        if (isSoft) {
            const auto it = m_disableCarriers.find(softp);
            if (it != m_disableCarriers.end()) {
                disablesp = it->second;
                m_disableCarriers.erase(it);
            }
        }
        if (foldOwner && !isSoft) {
            AstNode* lastp = nodep;
            hoistGuardedSofts(lastp, nodep, nullptr);
        }
        AstNodeExpr* const thenp = editSingle(fl, nodep->thensp());
        AstNodeExpr* const elsep = editSingle(fl, nodep->elsesp());
        if (thenp && elsep) {
            // Keep guard origin explicit: both arms are constraint implications, not a value
            // conditional whose ERROR handling could change an enclosing value expression.
            AstNodeExpr* const condp = nodep->condp()->unlinkFrBack();
            AstLogNot* const notp = new AstLogNot{fl, condp->cloneTree(false)};
            notp->user1(condp->user1());
            AstLogIf* const thenGuardp = new AstLogIf{fl, condp, thenp};
            AstLogIf* const elseGuardp = new AstLogIf{fl, notp, elsep};
            thenGuardp->user1(true);
            elseGuardp->user1(true);
            thenGuardp->user2(true);
            elseGuardp->user2(true);
            newp = new AstLogAnd{fl, thenGuardp, elseGuardp};
        } else if (thenp) {
            newp = new AstLogIf{fl, nodep->condp()->unlinkFrBack(), thenp};
            newp->user2(true);  // A constraint implication
        } else if (elsep) {
            AstNodeExpr* const condp = nodep->condp()->unlinkFrBack();
            AstNodeExpr* const notp = new AstLogNot{fl, condp};
            notp->user1(condp->user1());  // Solver-dependent exactly when the condition is.
            newp = new AstLogIf{fl, notp, elsep};
            newp->user2(true);  // A constraint implication
        }
        if (newp) {
            newp->dtypeSetBit();  // Result is boolean (prevents bare-var != 0 wrapping)
            newp->user1(true);  // Assume result-dependent
            AstConstraintExpr* const exprp = new AstConstraintExpr{fl, newp};
            exprp->isSoft(isSoft);
            exprp->isDistPick(isDistPick);
            exprp->isSoftDistPick(isSoftDistPick);
            if (disablesp) m_disableCarriers.emplace(exprp, disablesp);
            nodep->replaceWith(exprp);
            // Iterated next (AstNode::iterateAndNext), and takes over the folded names
            if (foldOwner) {
                m_foldTakerp = exprp;
                m_foldErrorVarp = item.errorVarp;
            }
        } else {
            nodep->unlinkFrBack();
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstGenBlock* nodep) override {
        // Dubious but this is what we used to do. Does that mean no randomzie
        // methods work under a generage block?
    }
    // Whether a uniqueness constraint of the class or its bases names the whole array 'varp',
    // lowered or not; of std::randomize() with, one of the constraints it sets up
    bool isUniqueArray(const AstVar* varp) const {
        const auto namesp = [&](const AstNode* nodep) {
            if (const AstConstraintUnique* const uniquep = VN_CAST(nodep, ConstraintUnique)) {
                for (const AstNode* itemp = uniquep->rangesp(); itemp; itemp = itemp->nextp()) {
                    const AstVarRef* const refp = VN_CAST(itemp, VarRef);
                    if (refp && refp->varp() == varp) return true;
                }
            } else if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
                const AstConst* const namep = VN_CAST(callp->pinsp(), Const);
                return callp->method() == VCMethod::RANDOMIZER_UNIQUE && namep
                       && namep->num().toString() == SmtUtil::smtSymbol(varp->name());
            }
            return false;
        };
        if (!m_classp) return m_inlineInitBlockp && m_inlineInitBlockp->exists(namesp);
        for (const AstClass* classp = m_classp; classp;
             classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
            if (classp->exists(namesp)) return true;
        }
        return false;
    }
    // Registration of the values an unconditional foreach item allows every element of a
    // whole random array, before the item's own constraints, nullptr if unknown
    AstNodeStmt* newUniqueDomainp(const AstConstraintForeach* nodep) const {
        const AstVarRef* const arrRefp = VN_CAST(nodep->headerp()->fromp(), VarRef);
        const AstNode* const idxp = nodep->headerp()->elementsp();
        const AstConstraintExpr* const itemp = VN_CAST(nodep->bodyp(), ConstraintExpr);
        if (!arrRefp || !VN_IS(idxp, Var) || idxp->nextp() || !itemp || itemp->nextp()
            || itemp->isSoft() || itemp->isDisableSoft()
            || !(arrRefp->varp()->rand().isRandomizable()
                 || arrRefp->varp()->isStdRandomizeArg())) {
            return nullptr;
        }
        const AstNodeDType* const dtypep = arrRefp->varp()->dtypep()->skipRefp();
        if (!VN_IS(dtypep, QueueDType) && !VN_IS(dtypep, DynArrayDType)
            && !VN_IS(dtypep, UnpackArrayDType)) {
            return nullptr;
        }
        const AstNodeDType* const elemp = dtypep->subDTypep()->skipRefp();
        if (!elemp->isIntegralOrPacked() || elemp->width() < 1 || elemp->width() > 64
            || !isUniqueArray(arrRefp->varp())) {
            return nullptr;
        }
        const UniqueDomainBuilder builder{arrRefp->varp(), VN_AS(idxp, Var), elemp->width(),
                                          elemp->isSigned()};
        UniqueDomainBuilder::Ranges ranges;
        if (!builder.ranges(itemp->exprp(), ranges)) return nullptr;
        FileLine* const fl = nodep->fileline();
        AstNodeModule* const genModp = VN_AS(m_genp->user2p(), NodeModule);
        AstCMethodHard* const domainp = new AstCMethodHard{
            fl, new AstVarRef{fl, genModp, m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_UNIQUE_DOMAIN,
            new AstConst{fl, AstConst::String{}, SmtUtil::smtSymbol(arrRefp->varp()->name())}};
        domainp->addPinsp(new AstConst{fl, static_cast<uint32_t>(elemp->width())});
        domainp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, elemp->isSigned()});
        domainp->dtypeSetVoid();
        AstNodeStmt* stmtsp = domainp->makeStmt();
        for (size_t i = 0; i < ranges.size(); ++i) {
            AstCMethodHard* const rangep
                = new AstCMethodHard{fl, new AstVarRef{fl, genModp, m_genp, VAccess::READWRITE},
                                     VCMethod::RANDOMIZER_UNIQUE_RANGE,
                                     new AstConst{fl, AstConst::Unsized64{}, ranges[i].first}};
            rangep->addPinsp(new AstConst{fl, AstConst::Unsized64{}, ranges[i].second});
            rangep->dtypeSetVoid();
            stmtsp = AstNode::addNext(stmtsp, rangep->makeStmt());
        }
        return stmtsp;
    }
    void visit(AstConstraintForeach* nodep) override {
        // Convert to plain foreach
        FileLine* const fl = nodep->fileline();
        if (!m_wantSingle) {
            if (AstNodeStmt* const domainp = newUniqueDomainp(nodep)) {
                nodep->addHereThisAsNext(domainp);
            }
        }
        // Registrations referencing the index are appended to the holder of the body
        VL_RESTORER(m_foreachBodyp);
        VL_RESTORER_COPY(m_foreachIdxVars);
        VL_RESTORER_COPY(m_foreachDims);
        int dim = 0;
        for (AstNode* const elemp : nodep->headerp()->elementspList()) {
            if (const AstVar* const varp = VN_CAST(elemp, Var)) {
                m_foreachIdxVars.insert(varp);
                m_foreachDims.emplace(varp, ForeachDim{nodep->headerp()->fromp(), dim});
            }
            ++dim;
        }

        // An array through a null class handle is not iterated: reading it is an evaluation
        // error (see newNullReadp)
        AstNodeExpr* const arrayp = nodep->headerp()->fromp();
        if (!nodep->bodyp()) {
            nodep->unlinkFrBack();
        } else if (m_wantSingle) {
            // editSingle moves the items out to the fold, leaving the registrations
            AstBegin* const regsHolderp = SmtUtil::newItemsHolderp(fl, nullptr);
            m_foreachBodyp = regsHolderp;
            AstNodeExpr* const itemp = editSingle(fl, nodep->bodyp());
            if (!itemp) {  // All items were ignored with a warning
                VL_DO_DANGLING(regsHolderp->deleteTree(), regsHolderp);
                VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
                return;
            }
            AstVar* const textVarp = newTextVarp(nodep);
            AstVar* const countVarp = newTermCountVarp(nodep);
            AstNodeStmt* bodyp
                = prependDistPreamble(nodep, newTermAppendp(fl, textVarp, countVarp, itemp));
            if (AstNode* const regsp = regsHolderp->declsp()) {
                bodyp = AstNode::addNext(VN_AS(regsp->unlinkFrBackWithNext(), NodeStmt), bodyp);
            }
            VL_DO_DANGLING(regsHolderp->deleteTree(), regsHolderp);
            AstNodeStmt* loopp = new AstForeach{fl, nodep->headerp()->unlinkFrBack(), bodyp};
            if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                loopp = new AstIf{fl, handlesp, loopp,
                                  newTermAppendp(fl, textVarp, countVarp, newNullReadp(arrayp))};
            }
            nodep->replaceWith(
                newTextBuildp(fl, textVarp, "", loopp,
                              newTextApplyp(fl, textVarp, countVarp, "bvand", "#b1"), countVarp));
        } else {
            AstBegin* const holderp
                = SmtUtil::newItemsHolderp(fl, nodep->bodyp()->unlinkFrBackWithNext());
            m_foreachBodyp = holderp;
            AstNodeStmt* const bodyp = prependDistPreamble(nodep, holderp);
            AstNodeStmt* loopp = new AstForeach{fl, nodep->headerp()->unlinkFrBack(), bodyp};
            if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                loopp = new AstIf{fl, handlesp, loopp, newNullReadFailp(fl, arrayp)};
            }
            const AstNodeVarRef* const arrayRefp = VN_CAST(arrayp, NodeVarRef);
            if (arrayRefp && arrayRefp->varp()->solverNative()) {
                // Solved only if not sampled, see FastConstraintBuilder::applyNative
                AstCMethodHard* const nativep = new AstCMethodHard{
                    fl,
                    new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp,
                                  VAccess::READWRITE},
                    VCMethod::RANDOMIZER_NATIVE_ON, arrayp->cloneTreePure(false)};
                nativep->dtypeSetBit();
                loopp = new AstIf{fl, new AstLogNot{fl, nativep}, loopp};
            }
            AstBegin* const blockp
                = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), loopp, true};
            nodep->replaceWith(blockp);
            iterateAndNextNull(holderp->declsp());
            if (!holderp->declsp()) {  // All items were ignored with a warning
                VL_DO_DANGLING(pushDeletep(blockp->unlinkFrBack()), blockp);
            } else {
                SmtUtil::replaceWithLowered(holderp);
            }
        }
        UASSERT_OBJ(!nodep->user3p(), nodep, "Dist bucket preamble not injected into foreach");
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstConstraintBefore* nodep) override {
        // Generate solveBefore() calls for each (lhs, rhs) variable pair.
        // Do NOT iterate children -- these are variable references, not constraint expressions.
        if (m_wantSingle) {
            // IEEE 1800-2023 A.1.10 allows solve-before only as a constraint_block_item.
            // Some simulators accept it nested, Verilator inside foreach, but a conditional
            // is lowered to a single expression with no place for the ordering. Ignoring it
            // only changes the distribution of solutions (18.5.9).
            nodep->v3warn(CONSTRAINTIGN, "Ignoring solve-before inside conditional constraint;"
                                         " IEEE 1800-2023 A.1.10 allows it only directly in"
                                         " a constraint block");
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }
        FileLine* const fl = nodep->fileline();
        AstNodeModule* const genModp = VN_AS(m_genp->user2p(), NodeModule);

        for (AstNodeExpr* const lhsp : nodep->lhsspList()) {
            if (const AstCMethodHard* const methodp = VN_CAST(lhsp, CMethodHard)) {
                if (methodp->method() == VCMethod::ASSOC_SIZE) continue;
            }
            for (AstNodeExpr* const rhsp : nodep->rhsspList()) {
                if (const AstCMethodHard* const methodp = VN_CAST(rhsp, CMethodHard)) {
                    if (methodp->method() == VCMethod::ASSOC_SIZE) continue;
                }
                AstCMethodHard* const callp = new AstCMethodHard{
                    fl, new AstVarRef{fl, genModp, m_genp, VAccess::READWRITE},
                    VCMethod::RANDOMIZER_SOLVE_BEFORE};
                callp->dtypeSetVoid();
                if (!addSolveBeforePins(callp, lhsp)) {
                    lhsp->v3warn(E_UNSUPPORTED,
                                 "Unsupported: solve...before of this selection of a"
                                 " variable or its size.");
                    VL_DO_DANGLING(callp->deleteTree(), callp);
                    break;
                }
                if (!addSolveBeforePins(callp, rhsp)) {
                    rhsp->v3warn(E_UNSUPPORTED, "Unsupported: solve...before of this selection"
                                                " of a variable or its size.");
                    VL_DO_DANGLING(callp->deleteTree(), callp);
                    continue;
                }
                nodep->addHereThisAsNext(callp->makeStmt());
            }
        }
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    // Whether 'dtypep' is an unpacked array of any kind, whose elements are members of a
    // uniqueness constraint naming it
    static bool isUniqueArrayDType(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        return VN_IS(dtypep, UnpackArrayDType) || VN_IS(dtypep, DynArrayDType)
               || VN_IS(dtypep, QueueDType) || VN_IS(dtypep, AssocArrayDType)
               || VN_IS(dtypep, WildcardArrayDType);
    }
    // Whether every member of 'nodep' is a whole one-dimensional random array, not associative,
    // of the class or of a member object reached through member selects, whose rand_mode is not
    // used; these the runtime makes distinct together, from the elements they hold at solve time
    static bool isWholeArrayGroup(const AstConstraintUnique* nodep) {
        for (const AstNodeExpr* const itemp : nodep->rangespList()) {
            const AstNode* rootp = itemp;
            while (const AstMemberRef* const selp = VN_CAST(rootp, MemberRef)) {
                rootp = selp->fromp();
            }
            if (!VN_IS(rootp, VarRef) || !itemp->user1()) return false;
            const AstVar* const varp = VN_IS(itemp, MemberRef) ? VN_AS(itemp, MemberRef)->varp()
                                                               : VN_AS(itemp, VarRef)->varp();
            const RandomizeMode randMode = {.asUQuad = varp->user1()};
            const AstNodeDType* const dtypep = itemp->dtypep()->skipRefp();
            if (randMode.usesMode || VN_IS(dtypep, AssocArrayDType)
                || VN_IS(dtypep, WildcardArrayDType) || !isUniqueArrayDType(dtypep)
                || isUniqueArrayDType(dtypep->subDTypep())) {
                return false;
            }
        }
        return true;
    }
    // The size variable of 'exprp' if it is a dynamic array or queue whose size is solved: of
    // the class, or of a member object that this solve resizes (see memberSizeVarp)
    AstVar* solvedSizeVarp(const AstNodeExpr* exprp) const {
        if (VN_IS(exprp->dtypep()->skipRefp(), AssocArrayDType)) return nullptr;
        if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            return VN_CAST(refp->varp()->user4p(), Var);
        }
        const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef);
        return memberRefp ? memberSizeVarp(memberRefp) : nullptr;
    }
    // The text of the size of 'exprp', whose size variable is 'sizeVarp' (see
    // solvedSizeVarp), in the solver; the array is then resized between the solves, even if
    // it has no element yet
    AstNodeExpr* newSolvedSizeTextp(const AstNodeExpr* exprp, AstVar* sizeVarp) {
        AstNodeExpr* sizeRefp;
        if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            sizeRefp = newMemberSizeRefp(memberRefp, sizeVarp);
        } else {
            if (m_sizeConstrainedArraysp) {
                m_sizeConstrainedArraysp->insert(VN_AS(exprp, VarRef)->varp());
            }
            sizeRefp = new AstVarRef{exprp->fileline(), VN_AS(sizeVarp->user2p(), NodeModule),
                                     sizeVarp, VAccess::READ};
        }
        sizeRefp->user1(true);
        return VN_AS(iterateSubtreeReturnEdits(sizeRefp), NodeExpr);
    }
    // A number of members, in the hexadecimal digits of the 96-bit sum counting them, which
    // no sum of products of 32-bit sizes and such numbers can overflow
    static std::string countHex(uint64_t value) {
        std::ostringstream os;
        os << std::hex << std::setw(24) << std::setfill('0') << value;
        return os.str();
    }
    // Listing of the leaf elements of a uniqueness constraint
    struct UniqueLeaves final {
        AstVar* const textVarp;  // Terms listed
        AstVar* const countVarp;  // Number of terms listed
        // When a member's size is solved, every term is tagged to this width plus one bit, so
        // that an element beyond the solved size is replaced by a value no other term can take
        int tagWidth = 0;
        AstVar* fixedVarp = nullptr;  // If tagged, number of terms not beyond a solved size
    };
    // Statements appending the SMT terms of the leaf elements of 'exprp', a member of a
    // uniqueness constraint, to 'leaves'; 'inRangep' is the text of the condition for them to
    // be within the solved size of the array they are in, if any
    AstNodeStmt* newUniqueLeafAppendsp(AstNodeExpr* exprp, const UniqueLeaves& leaves,
                                       AstNodeExpr* inRangep = nullptr) {
        FileLine* const fl = exprp->fileline();
        const AstNodeDType* const dtypep = exprp->dtypep()->skipRefp();
        if (VN_IS(dtypep, WildcardArrayDType)) {
            exprp->v3warn(CONSTRAINTIGN,
                          "Unsupported: Unique constraint on " << dtypep->prettyDTypeName(false));
            VL_DO_DANGLING(pushDeletep(exprp), exprp);
            return nullptr;
        }
        if (isUniqueArrayDType(dtypep)) {
            AstVar* const sizeVarp = leaves.tagWidth ? solvedSizeVarp(exprp) : nullptr;
            if (!sizeVarp) gateOnCurrentSize(exprp);
            const AstAssocArrayDType* const adtypep = VN_CAST(dtypep, AssocArrayDType);
            AstNodeDType* const idxDtypep = adtypep ? adtypep->keyDTypep() : exprp->findIntDType();
            AstVar* const idxVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vunique"), idxDtypep};
            AstForeachHeader* const headerp
                = new AstForeachHeader{fl, exprp->cloneTreePure(false), idxVarp};
            const bool randArray = exprp->user1();
            AstNodeExpr* selp;
            if (AstSliceSel* const slicep = VN_CAST(exprp, SliceSel)) {
                // A slice's loop goes over its positions in the array it selects from
                selp = new AstArraySel{fl, slicep->fromp()->unlinkFrBack(),
                                       new AstVarRef{fl, idxVarp, VAccess::READ}};
                selp->dtypep(dtypep->subDTypep());
                VL_DO_DANGLING(pushDeletep(slicep), slicep);
            } else {
                // A fixed-size array's loop goes over its declared indices
                const AstUnpackArrayDType* const udtypep = VN_CAST(dtypep, UnpackArrayDType);
                AstNodeExpr* const idxp
                    = adtypep ? new AstVarRef{fl, idxVarp, VAccess::READ}
                              : newElementOffsetp(fl, idxVarp, udtypep ? udtypep->lo() : 0,
                                                  idxVarp->width());
                selp = newSel(fl, exprp, idxp);
            }
            selp->user1(randArray);
            if (sizeVarp) {
                inRangep = new AstSFormatF{fl, "(bvult #x%8x %s)", false,
                                           AstNode::addNext<AstNodeExpr, AstNodeExpr>(
                                               new AstVarRef{fl, idxVarp, VAccess::READ},
                                               newSolvedSizeTextp(exprp, sizeVarp))};
            }
            return new AstForeach{fl, headerp, newUniqueLeafAppendsp(selp, leaves, inRangep)};
        }
        ++m_statUniqueTerms;
        const int width = exprp->width();
        AstNodeExpr* termp = formatValueRegion(exprp);
        AstNodeStmt* fixedIncp = nullptr;
        if (leaves.tagWidth) {
            const std::string valueFmt = "(concat #b0 ((_ zero_extend "
                                         + std::to_string(leaves.tagWidth - width) + ") %s))";
            if (inRangep) {
                // Beyond the solved size the term is the tagged number of the term
                const std::string otherFmt = "(concat #b1 ((_ zero_extend "
                                             + std::to_string(leaves.tagWidth - 32) + ") #x%8x))";
                termp = new AstSFormatF{
                    fl, "(ite %s " + valueFmt + " " + otherFmt + ")", false,
                    AstNode::addNext<AstNodeExpr, AstNodeExpr>(
                        AstNode::addNext<AstNodeExpr, AstNodeExpr>(inRangep, termp),
                        new AstVarRef{fl, leaves.countVarp, VAccess::READ})};
            } else {
                termp = new AstSFormatF{fl, valueFmt, false, termp};
                if (leaves.fixedVarp) {
                    fixedIncp = new AstAssign{
                        fl, new AstVarRef{fl, leaves.fixedVarp, VAccess::WRITE},
                        new AstAdd{fl, new AstConst{fl, 1},
                                   new AstVarRef{fl, leaves.fixedVarp, VAccess::READ}}};
                }
            }
        }
        AstNodeStmt* const appendp = newTermAppendp(fl, leaves.textVarp, leaves.countVarp, termp);
        if (fixedIncp) appendp->addNext(fixedIncp);
        return appendp;
    }
    // Lower 'nodep' to one SMT 'distinct' over the leaf elements of its members, listed when
    // the constraint is set up; fewer than two members are trivially distinct. Outside a fold
    // it is folded here, like the branches of an if, and the constraint replacing it takes
    // over the recorded names (see visit(AstConstraintIf*)).
    void lowerUniqueLeaves(AstConstraintUnique* nodep) {
        FileLine* const fl = nodep->fileline();
        const bool foldOwner = !m_wantSingle;
        VL_RESTORER(m_guardItemp);
        GuardItem item;
        if (foldOwner) m_guardItemp = &item;
        VL_RESTORER(m_constraintVarsp);
        m_constraintVarsp = &m_constraintVars;
        VL_RESTORER(m_sizeGuardVarsp);
        m_sizeGuardVarsp = &m_foldSizeGuardVars;
        VL_RESTORER(m_elemNamesp);
        m_elemNamesp = &m_foldElemNames;
        VL_RESTORER(m_sizeGatep);
        m_sizeGatep = nullptr;
        UniqueLeaves leaves{newTextVarp(nodep), newTermCountVarp(nodep)};
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        blockp->addDeclsp(leaves.textVarp);
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, leaves.textVarp, VAccess::WRITE},
                                        new AstConst{fl, AstConst::String{}, ""}});
        // A dynamic array or queue with a size constraint is solved first for its new size
        // while it still holds its previous elements, then resized and solved with the size
        // pinned (IEEE 1800-2023 18.5.8.1). Its elements listed here are members only within
        // the solved size, and its elements beyond those listed, which have no constraint
        // in the first solve, are only counted: the members are distinct when the listed
        // ones are, and the leaf type has a value for each member.
        AstNodeExpr* sizeSump = nullptr;
        uint64_t leafValues = 0;  // Number of values of the leaf type
        for (const AstNodeExpr* const itemp : nodep->rangespList()) {
            AstVar* const sizeVarp = solvedSizeVarp(itemp);
            if (!sizeVarp) continue;
            if (!leaves.tagWidth) {
                const AstNodeDType* leafDtp = itemp->dtypep()->skipRefToEnump();
                while (leafDtp->isNonPackedArray()) {
                    leafDtp = leafDtp->subDTypep()->skipRefToEnump();
                }
                leaves.tagWidth = std::max(leafDtp->width(), 32);
                // An enum has its named values; for another type all its values are counted,
                // even if other constraints exclude some of them
                if (const AstEnumDType* const enump = VN_CAST(leafDtp, EnumDType)) {
                    for (const AstNode* enumItemp = enump->itemsp(); enumItemp;
                         enumItemp = enumItemp->nextp()) {
                        ++leafValues;
                    }
                } else if (leafDtp->width() < 32) {
                    leafValues = 1ULL << leafDtp->width();
                } else {
                    break;  // Too many values for any size to exhaust
                }
                leaves.fixedVarp
                    = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfixed", nodep->findIntDType()};
                leaves.fixedVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                sizeSump = new AstSFormatF{fl, "#x0000000000000000%8x", false,
                                           new AstVarRef{fl, leaves.fixedVarp, VAccess::READ}};
            }
            // Each element of the array holds the leaves of its element type, none if that
            // is dynamically sized: an element it gains has none. A count above the number
            // of values is as good as that number plus one.
            uint64_t perElement = 1;
            for (const AstNodeDType* subp = itemp->dtypep()->skipRefp()->subDTypep()->skipRefp();
                 subp->isNonPackedArray(); subp = subp->subDTypep()->skipRefp()) {
                const AstUnpackArrayDType* const adtypep = VN_CAST(subp, UnpackArrayDType);
                if (!adtypep) {
                    perElement = 0;
                    break;
                }
                perElement = std::min(perElement * adtypep->elementsConst(), leafValues + 1);
            }
            if (!perElement) continue;
            AstNodeExpr* termp = new AstSFormatF{fl, "((_ zero_extend 64) %s)", false,
                                                 newSolvedSizeTextp(itemp, sizeVarp)};
            if (perElement > 1) {
                termp = new AstSFormatF{fl, "(bvmul %s #x" + countHex(perElement) + ")", false,
                                        termp};
            }
            sizeSump
                = new AstSFormatF{fl, "(bvadd %s %s)", false, AstNode::addNext(sizeSump, termp)};
        }
        for (AstVar* const varp : {leaves.countVarp, leaves.fixedVarp}) {
            if (!varp) continue;
            blockp->addDeclsp(varp);
            blockp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, varp, VAccess::WRITE}, new AstConst{fl, 0}});
        }
        while (AstNodeExpr* const itemp = nodep->rangesp()) {
            itemp->unlinkFrBack();
            // An array of an object that is not a variable, e.g. of an element of an array
            // of objects, has no solver variable path, but for a fixed-size array of values of
            // an element (see V3Randomize::isSolverElemArray): a variable of the solve where it
            // randomizes the elements, and their state otherwise
            const AstNode* rootp = itemp;
            while (const AstMemberRef* const selp = VN_CAST(rootp, MemberRef)) {
                rootp = selp->fromp();
            }
            const AstMemberRef* const memberp = VN_CAST(itemp, MemberRef);
            const AstNodeSel* const elemSelp
                = memberp ? VN_CAST(memberp->fromp(), NodeSel) : nullptr;
            const bool elemArray = elemSelp && VN_IS(elemSelp->dtypep()->skipRefp(), ClassRefDType)
                                   && V3Randomize::isSolverElemArray(itemp->dtypep());
            if (rootp != itemp && !VN_IS(rootp, VarRef) && !elemArray
                && isUniqueArrayDType(itemp->dtypep())) {
                itemp->v3warn(CONSTRAINTIGN, "Unsupported: Unique constraint on this expression");
                VL_DO_DANGLING(pushDeletep(itemp), itemp);
                continue;
            }
            blockp->addStmtsp(newUniqueLeafAppendsp(itemp, leaves));
        }
        AstNodeExpr* fewp;
        AstNodeExpr* distinctp;
        if (sizeSump) {
            // At most one member for each value of the leaf type
            AstSFormatF* const countp = new AstSFormatF{
                fl, "(bvule %s #x" + countHex(leafValues) + ")", false, sizeSump};
            fewp = new AstSFormatF{fl, "(__Vbv %s)", false, countp->cloneTreePure(false)};
            distinctp
                = new AstSFormatF{fl, "(__Vbv (and (distinct%s) %s))", false,
                                  AstNode::addNext<AstNodeExpr, AstNodeExpr>(
                                      new AstVarRef{fl, leaves.textVarp, VAccess::READ}, countp)};
        } else {
            fewp = new AstConst{fl, AstConst::String{}, "#b1"};
            distinctp
                = new AstConcatN{fl, new AstConst{fl, AstConst::String{}, "(__Vbv (distinct"},
                                 new AstVarRef{fl, leaves.textVarp, VAccess::READ}};
            distinctp = new AstConcatN{fl, distinctp, new AstConst{fl, AstConst::String{}, "))"}};
        }
        AstNodeExpr* const resultp = new AstCond{
            fl,
            new AstLt{fl, new AstVarRef{fl, leaves.countVarp, VAccess::READ}, new AstConst{fl, 2}},
            fewp, distinctp};
        AstNodeExpr* newp = new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, resultp}};
        if (m_sizeGatep) {
            AstLogIf* const gatedp = new AstLogIf{fl, m_sizeGatep, newp};
            gatedp->dtypeSetBit();
            gatedp->user1(true);
            m_sizeGatep = nullptr;
            newp = VN_AS(iterateSubtreeReturnEdits(gatedp), NodeExpr);
        }
        newp->dtypeSetBit();  // The text of a boolean
        if (!foldOwner) {
            nodep->replaceWith(newp);
        } else {
            // Iterated next, and takes over the recorded names
            AstConstraintExpr* const exprp = new AstConstraintExpr{fl, newp};
            nodep->replaceWith(exprp);
            m_foldTakerp = exprp;
            m_foldErrorVarp = item.errorVarp;
        }
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstConstraintUnique* nodep) override {
        // IEEE 1800-2023 18.5.4: the members are the singular variables and the leaf elements
        // of the arrays named. Under a condition the distinctness is part of the guarded
        // expression, which needs the members listed when the constraint is set up.
        if (m_wantSingle || !isWholeArrayGroup(nodep)) {
            lowerUniqueLeaves(nodep);
            return;
        }
        FileLine* const fl = nodep->fileline();

        AstBegin* initp;
        AstVar* genVarp;
        AstNodeModule* genModp = nullptr;
        if (m_inlineInitBlockp) {
            // A randomize() with {} inline block's own per-invocation
            // function/generator, as every other write_var call site in this
            // visitor already uses. Registering there instead of unconditionally
            // into the class's constructor/persistent generator lets the
            // registration re-run on every call, seeing the array's current
            // (possibly just-resolved-this-call) size, rather than freezing it at
            // construction time. Its generator is a function-local var referenced
            // directly, with no module qualifier (genModp stays null).
            initp = m_inlineInitBlockp;
            genVarp = m_genp;
        } else {
            initp = newInitBlockp(VN_AS(m_memberMap.findMember(m_classp, "new"), NodeFTask));
            genVarp = SmtUtil::getRandomGenerator(m_classp);
            UASSERT_OBJ(genVarp, nodep, "No generator variable");
            genModp = VN_AS(genVarp->user2p(), NodeModule);
            UASSERT_OBJ(genModp, nodep, "genVarp has no NodeModule set");
        }
        // Every remaining ConstraintExprVisitor construction site passes a non-null
        // genp whenever m_classp is set (class-level: only reached inside
        // `if (genp) {...}` in visit(AstClass*); with{}-block: always a freshly
        // created local generator var), so genVarp can no longer be null here.
        UASSERT_OBJ(genVarp, nodep, "No generator variable");
        const auto genVarRefp = [&](VAccess access) -> AstVarRef* {
            return genModp ? new AstVarRef{fl, genModp, genVarp, access}
                           : new AstVarRef{fl, genVarp, access};
        };

        // Registration calls emitted where the unique statement stood, so they end up
        // in the constraint setup task and re-run on every randomize()
        AstNodeStmt* setupStmtsp = nullptr;
        for (AstNode* const itemp : nodep->rangespList()) {
            // An array of the class, or of a member object reached through member selects
            AstMemberRef* memberRefp = VN_CAST(itemp, MemberRef);
            // A variable of the class itself, captured as this.x in a randomize() with
            if (memberRefp && isCapturedThisSel(memberRefp)) memberRefp = nullptr;
            AstVar* const varp = VN_IS(itemp, MemberRef) ? VN_AS(itemp, MemberRef)->varp()
                                                         : VN_AS(itemp, VarRef)->varp();
            const std::string smtName
                = memberRefp ? buildMemberPath(memberRefp)
                             : SmtUtil::smtSymbol(SmtUtil::solverVarName(m_classp, varp));
            AstNodeModule* const varModp = VN_AS(varp->user2p(), NodeModule);
            UASSERT_OBJ(varModp, nodep, "varp has no NodeModule set");
            AstNodeDType* const dtypep = varp->dtypep()->skipRefp();

            uint64_t elemWidth;
            if (const AstUnpackArrayDType* const up = VN_CAST(dtypep, UnpackArrayDType)) {
                const AstRange* const rangep = up->rangep();
                UASSERT_OBJ(rangep && VN_IS(rangep->leftp(), Const)
                                && VN_IS(rangep->rightp(), Const),
                            nodep, "Unpack array does not have a constant range");
                elemWidth = static_cast<uint64_t>(varp->dtypep()->width());
            } else {
                elemWidth = static_cast<uint64_t>(dtypep->subDTypep()->width());
            }

            // A with{}-block's own registration must use the per-instance
            // m_inlineWrittenVars (fresh for each ConstraintExprVisitor pass), not
            // the permanent, compile-time-once AstVar::user3() -- otherwise a
            // unique{} target that isn't itself size-constrained (so the two-phase
            // solve's manual refresh loop doesn't cover it) never gets write_var'd
            // again on the second pass, once the class generator copy in between
            // has dropped its first-pass registration. This mirrors the general
            // (non-unique) write_var dedup a few hundred lines up, which already
            // makes exactly this distinction.
            const bool alreadyWritten
                = m_inlineInitBlockp ? m_inlineWrittenVars.count(varp->name()) > 0 : varp->user3();
            if (memberRefp) {
                // Registered as by a member select in any other constraint
                // Only a hard() constraint lists names, and a fold gets the name below only
                // when its text constrains the array
                std::set<std::string> names;
                {
                    VL_RESTORER(m_constraintVarsp);
                    m_constraintVarsp = &names;
                    iterate(itemp);
                }
            } else if (isForeignStatic(varp)) {
                // Registered in this class's solve with the rand_mode of its own class, as its
                // other references are (see visit(AstNodeVarRef))
                if ((m_inlineInitBlockp ? m_inlineWrittenVars : m_setupWrittenVars)
                        .insert(smtName)
                        .second) {
                    createSolverVarHandle(varp, false, false, true, {.asUQuad = varp->user1()},
                                          nullptr, smtName,
                                          VN_AS(itemp, VarRef)->classOrPackagep(), m_classp,
                                          getInitp(varp, true, m_classp));
                }
            } else {
                // Registration of the array, which also lists the elements it holds
                const auto newWriteVarp = [&]() -> AstNodeStmt* {
                    AstNodeExpr* const varnamep = new AstCExpr{
                        fl, AstCExpr::Pure{}, "\"" + SmtUtil::smtSymbol(varp->name()) + "\"",
                        varp->width()};
                    AstCMethodHard* const writeVarCallp = new AstCMethodHard{
                        fl, genVarRefp(VAccess::READ), VCMethod::RANDOMIZER_WRITE_VAR};
                    AstVarRef* const argVarRefp = new AstVarRef{fl, varp, VAccess::READ};
                    if (m_classp) argVarRefp->classOrPackagep(varModp);
                    writeVarCallp->addPinsp(argVarRefp);
                    writeVarCallp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, elemWidth});
                    writeVarCallp->addPinsp(varnamep);
                    writeVarCallp->addPinsp(new AstConst{fl, 1});  // Dimension
                    writeVarCallp->dtypeSetVoid();
                    return new AstStmtExpr{fl, writeVarCallp};
                };
                if (!alreadyWritten) {
                    varp->user3(true);  // Solver owns it; __VBasicRand must not overwrite
                    if (m_inlineInitBlockp) m_inlineWrittenVars.insert(varp->name());
                    initp->addStmtsp(newWriteVarp());
                }
                // The runtime makes distinct the elements listed when the array was
                // registered, so an array whose elements can change since it was registered,
                // as set after the object was constructed, is registered again when the
                // constraints are set up
                if (!VN_IS(dtypep, UnpackArrayDType)) {
                    setupStmtsp = AstNode::addNext(setupStmtsp, newWriteVarp());
                }
            }

            // A solver-sized container is resized between solve passes; joining the
            // size-constrained set gets its element table refreshed in between
            if (!memberRefp && varp->user4p() && m_sizeConstrainedArraysp) {
                m_sizeConstrainedArraysp->insert(varp);
            }

            AstNodeExpr* const namep = new AstConst{fl, AstConst::String{}, smtName};
            AstCMethodHard* const randUniqueCallp = new AstCMethodHard{
                fl, genVarRefp(VAccess::READ), VCMethod::RANDOMIZER_UNIQUE, namep};
            randUniqueCallp->dtypep(nodep->findVoidDType());
            randUniqueCallp->addPinsp(new AstConst{fl, *m_uniqueConstraintIdp});
            setupStmtsp = AstNode::addNext(setupStmtsp, new AstStmtExpr{fl, randUniqueCallp});
        }
        ++(*m_uniqueConstraintIdp);
        if (setupStmtsp) nodep->addHereThisAsNext(setupStmtsp);
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    AstNodeStmt* wrapGuardItemCall(AstCMethodHard* const callp, AstNodeStmt* const stmtp,
                                   AstVar* const errorVarp) {
        FileLine* const fl = callp->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VguardItem"), nullptr, true};
        blockp->addDeclsp(errorVarp);
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                        new AstConst{fl, AstConst::BitFalse{}}});
        AstVar* const textVarp = newGuardVarp(fl, blockp, blockp->findStringDType());
        AstNodeExpr* const textp = callp->pinsp();
        textp->replaceWith(newGuardRefp(textVarp));
        blockp->addStmtsp(new AstAssign{fl, newGuardRefp(textVarp, VAccess::WRITE), textp});
        // ERROR is always a hard failure, including a soft item or an expression that negates
        // the guard's boolean payload. Evaluate all needed formatting before testing status.
        AstCMethodHard* const failp = callp->cloneTree(false);
        const bool wasSoft = failp->method() == VCMethod::RANDOMIZER_SOFT
                             || failp->method() == VCMethod::RANDOMIZER_SOFT_DIST;
        failp->method(VCMethod::RANDOMIZER_HARD);
        AstNodeExpr* const oldTextp = failp->pinsp();
        oldTextp->replaceWith(new AstSFormatF{fl, "#b0", false, nullptr});
        VL_DO_DANGLING(pushDeletep(oldTextp), oldTextp);
        if (wasSoft) {
            // A soft's list is what disable soft removes it by, not solver dependencies
            AstNode* const oldNamesp = failp->pinsp()->nextp();
            oldNamesp->replaceWith(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
            VL_DO_DANGLING(pushDeletep(oldNamesp), oldNamesp);
        }
        blockp->addStmtsp(new AstIf{fl, newGuardRefp(errorVarp), failp->makeStmt(), stmtp});
        return blockp;
    }
    // Replace the item nodep of a carrier of the guard of a 'disable soft' (see
    // newGuardedDisableSoftp), its expression the text of the carrier, by nothing, making the
    // calls disablesp of the directive pass the text. A guard that cannot be read, as of a null
    // handle, fails randomize(), as in wrapGuardItemCall.
    void lowerDisableCarrier(AstConstraintExpr* nodep, AstNodeStmt* disablesp, AstVar* errorVarp) {
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* textp = nodep->exprp()->unlinkFrBack();
        AstBegin* blockp = nullptr;
        if (errorVarp) {
            blockp = new AstBegin{fl, m_uniqueNames.get("__VguardItem"), nullptr, true};
            blockp->addDeclsp(errorVarp);
            blockp->addStmtsp(new AstAssign{fl, newGuardRefp(errorVarp, VAccess::WRITE),
                                            new AstConst{fl, AstConst::BitFalse{}}});
            AstVar* const textVarp = newGuardVarp(fl, blockp, blockp->findStringDType());
            blockp->addStmtsp(new AstAssign{fl, newGuardRefp(textVarp, VAccess::WRITE), textp});
            textp = newGuardRefp(textVarp);
        }
        disablesp->foreachAndNext([&](AstCMethodHard* const callp) {
            if (callp->method() != VCMethod::RANDOMIZER_DISABLE_SOFT) return;
            callp->method(VCMethod::RANDOMIZER_DISABLE_SOFT_GUARDED);
            callp->addPinsp(textp->cloneTree(false));
        });
        VL_DO_DANGLING(pushDeletep(textp), textp);
        if (blockp) {
            AstCMethodHard* const failp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_HARD, new AstSFormatF{fl, "#b0", false, nullptr}};
            failp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
            failp->dtypeSetVoid();
            VNRelinker relinker;
            disablesp->unlinkFrBack(&relinker);
            blockp->addStmtsp(
                new AstIf{fl, newGuardRefp(errorVarp), failp->makeStmt(), disablesp});
            relinker.relink(blockp);
        }
        m_funcArgNames.clear();
        m_itemVarNames.clear();
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstDist* nodep) override {
        // An independent dist (see lowerIndependentDist): the text of its membership, after
        // registering its buckets and the solver term of its expression for the weighted draw
        UASSERT_OBJ(nodep->drawsp() && nodep->membershipp(), nodep,
                    "Dist not lowered before its constraint");
        FileLine* const fl = nodep->fileline();
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__Vdist_draw"), nullptr, true};
        AstVar* const targetVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vdist_target"),
                         blockp->findStringDType()};
        targetVarp->funcLocal(true);
        targetVarp->noSubst(true);
        targetVarp->solverText(true);
        blockp->addDeclsp(targetVarp);
        const int width = nodep->exprp()->width();
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, targetVarp, VAccess::WRITE},
                                        formatValueRegion(nodep->exprp()->unlinkFrBack())});
        AstCMethodHard* const addp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_DIST_ADD, new AstConst{fl, AstConst::BitTrue{}, m_inSoftItem}};
        addp->addPinsp(new AstVarRef{fl, targetVarp, VAccess::READ});
        // The filename is pin 2, protected by EmitCFunc
        addp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "\"" + fl->filename() + "\""});
        addp->addPinsp(new AstConst{fl, static_cast<uint32_t>(fl->lineno())});
        addp->addPinsp(new AstConst{fl, static_cast<uint32_t>(width)});
        addp->addPinsp(new AstConst{fl, AstConst::BitTrue{}, rangeMass(nodep)});
        addp->dtypeSetVoid();
        // The dist, then its buckets; a draw gated on rand_mode is one 'if' of them
        AstNodeStmt* drawsp = nodep->drawsp()->unlinkFrBackWithNext();
        AstIf* const ifp = VN_CAST(drawsp, If);
        if (ifp) drawsp = ifp->thensp()->unlinkFrBackWithNext();
        AstNodeStmt* const addStmtp = addp->makeStmt();
        drawsp = AstNode::addNext(addStmtp, drawsp);
        if (ifp) {
            ifp->addThensp(drawsp);
            drawsp = ifp;
        }
        blockp->addStmtsp(drawsp);
        AstNodeExpr* membershipp = nodep->membershipp()->unlinkFrBack();
        nodep->replaceWith(membershipp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        membershipp = VN_AS(iterateSubtreeReturnEdits(membershipp), NodeExpr);
        VNRelinker relinker;
        membershipp->unlinkFrBack(&relinker);
        relinker.relink(finishValuePreparation(membershipp, blockp));
    }
    void visit(AstConstraintExpr* nodep) override {
        // IEEE 1800-2023 18.5.13: 'disable soft' is a meta-level directive on
        // the constraint graph, lowered to a void RANDOMIZER_DISABLE_SOFT
        // call.  Conditional occurrences (if / foreach / implication body)
        // are rewritten by extractConditionalDisableSofts() before this
        // visitor runs, so anything we see here is unconditional.
        VL_RESTORER(m_guardItemp);
        VL_RESTORER(m_inSoftItem);
        m_inSoftItem = nodep->isSoft();
        // An implication this constraint is, and one its consequent is, recursively, are
        // constraint implications (IEEE 1800-2023 18.5.5). Not of a soft constraint, an
        // expression, whose implications are operators (IEEE 1800-2023 A.1.10, 11.4.7); an if
        // holding soft constraints is marked where it is lowered (see visit(AstConstraintIf)).
        if (!nodep->isSoft()) {
            for (AstLogIf* ifp = VN_CAST(nodep->exprp(), LogIf); ifp;
                 ifp = VN_CAST(ifp->rhsp(), LogIf)) {
                ifp->user2(true);
            }
        }
        GuardItem item;
        if (!m_wantSingle) m_guardItemp = &item;
        // Outside a fold this constraint is emitted here with only its own names: those it
        // records, plus the folded names when it replaces an if (see visit(AstConstraintIf*))
        std::set<std::string> vars;
        // Solver variables directly in a soft payload, which 'disable soft' removes it by
        // (IEEE 1800-2023 18.5.13.2). Not those of a guard folded around it.
        std::set<std::string> softVars;
        std::set<std::string> sizeGuardVars;
        ElemNames elemNames;  // Like vars
        ElemNames softElemNames;  // Like softVars
        const bool foldTaker = nodep == m_foldTakerp;
        if (!m_wantSingle) {
            if (foldTaker) {
                vars.swap(m_constraintVars);
                sizeGuardVars.swap(m_foldSizeGuardVars);
                std::swap(elemNames, m_foldElemNames);
                // A soft fold has only its payload's names so far; its guard is formatted
                // below
                if (nodep->isSoft()) {
                    softVars = vars;
                    std::swap(softElemNames, elemNames);
                }
                item.errorVarp = m_foldErrorVarp;
                m_foldErrorVarp = nullptr;
                m_foldTakerp = nullptr;
            }
            UASSERT_OBJ(m_constraintVars.empty() && m_foldElemNames.namesp.empty(), nodep,
                        "Constraint names carried over from another constraint");
        }
        VL_RESTORER(m_constraintVarsp);
        m_constraintVarsp = m_wantSingle ? &m_constraintVars : &vars;
        VL_RESTORER(m_sizeGuardVarsp);
        m_sizeGuardVarsp = m_wantSingle ? &m_foldSizeGuardVars : &sizeGuardVars;
        VL_RESTORER(m_elemNamesp);
        m_elemNamesp = m_wantSingle ? &m_foldElemNames : &elemNames;
        if (nodep->isDisableSoft()) {
            if (AstNodeStmt* const stmtp = buildDisableSoftCallStmt(nodep)) {
                nodep->replaceWith(stmtp);
            } else {
                nodep->unlinkFrBack();
            }
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        markRandHolderReads(nodep->exprp(), false);
        // A conjunction holding an element a foreach selects of an array solved for its size is
        // split, so only the conjuncts holding the element are gated (see gateOnCurrentSize)
        if (!m_wantSingle && nodep != m_foldTakerp && !nodep->isSoft()) {
            AstLogAnd* const andp = VN_CAST(nodep->exprp(), LogAnd);
            if (andp && hasGatedElement(andp)) {
                andp->unlinkFrBack();
                nodep->addNextHere(
                    new AstConstraintExpr{nodep->fileline(), andp->rhsp()->unlinkFrBack()});
                nodep->exprp(andp->lhsp()->unlinkFrBack());
                VL_DO_DANGLING(pushDeletep(andp), andp);
            }
        }
        // IEEE 1800-2023 18.5.1: A bare expression used as a constraint is
        // implicitly treated as "expr != 0" when wider than 1 bit.
        // Must wrap before iterateChildren, which converts to SMT format.
        {
            AstNodeExpr* const exprp = nodep->exprp();
            if (exprp->width() > 1) {
                FileLine* const fl = exprp->fileline();
                const V3Number numZero{fl, exprp->width(), 0};
                AstNodeExpr* const neqp
                    = new AstNeq{fl, exprp->unlinkFrBack(), new AstConst{fl, numZero}};
                neqp->user1(true);  // Mark as rand-dependent for SMT path
                nodep->exprp(neqp);
            }
        }
        VL_RESTORER_CLEAR(m_positiveInsides);
        markPositiveInsides(nodep->exprp());
        VL_RESTORER(m_sizeGatep);
        VL_RESTORER(m_layoutRootp);
        VL_RESTORER(m_ignoreConstraint);
        m_sizeGatep = nullptr;
        m_layoutRootp = nodep->isSoft() ? nullptr : nodep->exprp();
        m_ignoreConstraint = false;
        nodep->exprp(formatValueRegion(nodep->exprp()));
        m_layoutRootp = nullptr;
        if (m_ignoreConstraint) {
            if (!m_wantSingle) {
                m_funcArgNames.clear();
                m_itemVarNames.clear();
            }
            // The 'disable soft' of an ignored guard is ignored with it
            const auto carrierIt = m_disableCarriers.find(nodep);
            if (carrierIt != m_disableCarriers.end()) {
                VL_DO_DANGLING(pushDeletep(carrierIt->second->unlinkFrBack()), carrierIt->second);
                m_disableCarriers.erase(carrierIt);
            }
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        // Before any size gate is added around the payload
        if (!foldTaker && nodep->isSoft()) {
            softVars = vars;
            std::swap(softElemNames, elemNames);
        }
        if (m_sizeGatep) {
            AstLogIf* const gatedp
                = new AstLogIf{nodep->fileline(), m_sizeGatep, nodep->exprp()->unlinkFrBack()};
            gatedp->dtypeSetBit();
            gatedp->user1(true);
            nodep->exprp(gatedp);
            iterate(gatedp);
        }
        vars.insert(sizeGuardVars.begin(), sizeGuardVars.end());
        if (m_wantSingle) {
            nodep->replaceWith(nodep->exprp()->unlinkFrBack());
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        const auto carrierIt = m_disableCarriers.find(nodep);
        if (carrierIt != m_disableCarriers.end()) {
            lowerDisableCarrier(nodep, carrierIt->second, item.errorVarp);
            m_disableCarriers.erase(carrierIt);
            return;
        }
        // Emit as soft or hard constraint per IEEE 1800-2023 18.5.13. The picks of a dist, whose
        // weights constrain nothing, yield to every other soft constraint, and are not removed
        // by a disable soft, as a dist is not a soft constraint (IEEE 1800-2023 18.5.13.2).
        const VCMethod method = !nodep->isSoft()      ? VCMethod::RANDOMIZER_HARD
                                : nodep->isDistPick() ? VCMethod::RANDOMIZER_SOFT_DIST
                                                      : VCMethod::RANDOMIZER_SOFT;
        AstCMethodHard* const callp = new AstCMethodHard{
            nodep->fileline(),
            new AstVarRef{nodep->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            method, nodep->exprp()->unlinkFrBack()};
        callp->dtypeSetVoid();
        // The variable list is always pin 2 (EmitCFunc locates the filename after it): a hard
        // constraint's solver dependencies, or the solver variables a soft payload names, which
        // disable soft removes it by (IEEE 1800-2023 18.5.13.2)
        // A dist's picks name nothing a disable soft removes them by, but those of a soft dist,
        // which is a soft constraint (IEEE 1800-2023 18.5.13.2)
        if (nodep->isDistPick() && !nodep->isSoftDistPick()) {
            softVars.clear();
            softElemNames.clear();
        }
        callp->addPinsp(
            nodep->isSoft()
                ? newSoftVarsListp(nodep->fileline(), softVars, softElemNames)
                : new AstCExpr{nodep->fileline(), AstCExpr::Pure{}, constraintVarsList(vars)});
        elemNames.clear();
        // Pass filename, lineno, and source as separate arguments
        // This allows EmitC to call protect() on filename, similar to VL_STOP
        // Add filename parameter
        callp->addPinsp(new AstCExpr{nodep->fileline(), AstCExpr::Pure{},
                                     "\"" + nodep->fileline()->filename() + "\""});
        // Add line number parameter
        const uint32_t lineno = static_cast<uint32_t>(nodep->fileline()->lineno());
        callp->addPinsp(new AstConst{nodep->fileline(), lineno});
        // Add source text parameter (empty if --protect-ids to avoid source leakage)
        std::string prettyText;
        if (!v3Global.opt.protectIds()) {
            // Escape each quote and backslash, as of a constant string key, for the C++ literal
            prettyText = V3OutFormatter::quoteNameControls(nodep->fileline()->prettySource());
        }
        callp->addPinsp(
            new AstCExpr{nodep->fileline(), AstCExpr::Pure{}, "\"" + prettyText + "\""});
        // Add the column of the item, shared by its copies, as for the elements of a foreach,
        // or 0 if implicit
        callp->addPinsp(new AstConst{nodep->fileline(),
                                     static_cast<uint32_t>(nodep->fileline()->firstColumn())});
        AstNodeStmt* stmtp = callp->makeStmt();
        if (item.errorVarp) stmtp = wrapGuardItemCall(callp, stmtp, item.errorVarp);
        if (!m_funcArgNames.empty()) {
            // Add the constraint once the arguments of its function calls are solved
            m_funcCalls.push_back({nodep->fileline(), m_funcArgNames, m_itemVarNames});
            AstCMethodHard* const readyp = new AstCMethodHard{
                nodep->fileline(),
                new AstVarRef{nodep->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                              VAccess::READ},
                VCMethod::RANDOMIZER_FUNC_ARGS_READY, newNameListp(nodep->fileline())};
            readyp->dtypeSetBit();
            stmtp = new AstIf{nodep->fileline(), readyp, stmtp};
        }
        m_funcArgNames.clear();
        m_itemVarNames.clear();
        nodep->replaceWith(stmtp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    // C++ initializer list of the current item's function argument names
    AstCExpr* newNameListp(FileLine* fl) const {
        std::string list;
        for (const std::string& name : m_funcArgNames) {
            list += (list.empty() ? "{\"" : ", \"") + name + "\"";
        }
        return new AstCExpr{fl, AstCExpr::Pure{}, list + "}"};
    }
    // The offset k of q[$ - k] in the 32 bits of an index. A wider one is saturated to the
    // int range, past which it reaches no element of a queue either way, as a wide dynamic
    // array index does.
    static AstNodeExpr* newBackOffsetp(AstNodeExpr* offsetp) {
        FileLine* const fl = offsetp->fileline();
        const int width = offsetp->width();
        const bool isSigned = offsetp->isSigned();
        const bool rand = offsetp->user1();
        AstNodeExpr* newp;
        if (width < VL_IDATASIZE) {
            newp = isSigned ? static_cast<AstNodeExpr*>(new AstExtendS{fl, offsetp, VL_IDATASIZE})
                            : new AstExtend{fl, offsetp, VL_IDATASIZE};
        } else if (width > VL_IDATASIZE) {
            V3Number maxNum{offsetp, width};
            maxNum.setQuad(0x7fffffffULL);
            AstNodeExpr* const abovep
                = isSigned
                      ? static_cast<AstNodeExpr*>(new AstGtS{fl, offsetp->cloneTreePure(false),
                                                             new AstConst{fl, maxNum}})
                      : new AstGt{fl, offsetp->cloneTreePure(false), new AstConst{fl, maxNum}};
            AstNodeExpr* const lowp
                = new AstSel{fl, offsetp->cloneTreePure(false), 0, VL_IDATASIZE};
            abovep->user1(rand);
            lowp->user1(rand);
            newp = new AstCond{
                fl, abovep, new AstConst{fl, AstConst::WidthedValue{}, VL_IDATASIZE, 0x7fffffffU},
                lowp};
            if (isSigned) {
                V3Number minNum{offsetp, width};
                minNum.opNegate(V3Number{offsetp, width}.setQuad(0x80000000ULL));
                AstNodeExpr* const belowp = new AstLtS{fl, offsetp, new AstConst{fl, minNum}};
                belowp->user1(rand);
                newp->user1(rand);
                newp->dtypeSetBitSized(VL_IDATASIZE, VSigning::SIGNED);
                newp = new AstCond{
                    fl, belowp,
                    new AstConst{fl, AstConst::WidthedValue{}, VL_IDATASIZE, 0x80000000U}, newp};
            } else {
                VL_DO_DANGLING(offsetp->deleteTree(), offsetp);
            }
        } else {
            return offsetp;
        }
        newp->dtypeSetBitSized(VL_IDATASIZE, VSigning::SIGNED);
        newp->user1(rand);
        return newp;
    }
    void visit(AstDynArraySel* nodep) override { visitElementSel(nodep); }
    void visit(AstQueueSel* nodep) override {
        if (!nodep->fromBack()) {
            visitElementSel(nodep);
            return;
        }
        if ((nodep->fromp()->user1() || nodep->bitp()->user1()) && !isLastObjectSel(nodep)) {
            // q[$ - k] of a random queue, or at a random k, the element k before its last: at
            // the size this solve gives the queue if it solves it, else at the size it has
            FileLine* const fl = nodep->fileline();
            AstNodeExpr* const arrayp = nodep->fromp()->unlinkFrBack();
            AstNodeExpr* sizep = newSolvedSizeRefp(arrayp);
            const bool solved = sizep;
            if (!solved) {
                sizep = new AstCMethodHard{fl, arrayp->cloneTreePure(false), VCMethod::DYN_SIZE};
                sizep->dtypeSetInt();
            }
            AstNodeExpr* const offsetp = newBackOffsetp(nodep->bitp()->unlinkFrBack());
            AstNodeExpr* const lastp = new AstSub{fl, sizep, new AstConst{fl, 1}};
            AstNodeExpr* const indexp = new AstSub{fl, lastp, offsetp};
            lastp->dtypeFrom(sizep);
            indexp->dtypeFrom(sizep);
            // A solved size is a solver term, and the index with it, as with a random offset
            sizep->user1(solved);
            lastp->user1(solved);
            indexp->user1(solved || offsetp->user1());
            AstQueueSel* const selp = new AstQueueSel{fl, arrayp, indexp};
            selp->dtypeFrom(nodep);
            selp->user1(nodep->user1());
            nodep->replaceWith(selp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            iterate(selp);
            return;
        }
        // As for the other methods of an array (see visit(AstCMethodHard))
        VL_RESTORER(m_objIndexRejectp);
        if (!m_objIndexRejectp) m_objIndexRejectp = "in an array method";
        if (nodep->user1()) {
            nodep->v3warn(CONSTRAINTIGN,
                          "Unsupported: randomizing this expression, treating as state");
            nodep->user1(false);
        }
        editFormat(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        const bool positiveInside = m_positiveInsides.erase(nodep);
        // An array method formats its items in loops of its own, which the validity of a
        // random object select would not be required in
        VL_RESTORER(m_objIndexRejectp);
        if (!m_objIndexRejectp) m_objIndexRejectp = "in an array method";
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();

        if (nodep->method() == VCMethod::ARRAY_INSIDE) {
            const bool randArr = nodep->fromp()->user1();
            gateOnCurrentSize(nodep->fromp());
            if (positiveInside) {
                if (AstSFormatF* const newp = newFreshInsidep(nodep)) {
                    ++m_statFreshInsides;
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }

            const AstNodeDType* const arrDtp = nodep->fromp()->dtypep()->skipRefp();
            AstNodeDType* idxDtp;
            if (const AstAssocArrayDType* const adtp = VN_CAST(arrDtp, AssocArrayDType)) {
                idxDtp = adtp->keyDTypep();
            } else if (VN_IS(arrDtp, WildcardArrayDType)) {
                idxDtp = nodep->findStringDType();
            } else {
                idxDtp = nodep->findIntDType();
            }
            AstVar* const newVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vinside", idxDtp};
            // A fixed-size array's loop goes over its declared indices
            const AstUnpackArrayDType* const adtypep = VN_CAST(arrDtp, UnpackArrayDType);
            AstNodeExpr* const idxRefp
                = newElementOffsetp(fl, newVarp, adtypep ? adtypep->lo() : 0, newVarp->width());
            AstForeachHeader* const headerp
                = new AstForeachHeader{fl, nodep->fromp()->cloneTreePure(false), newVarp};
            AstNodeExpr* const selp
                = newSel(nodep->fileline(), nodep->fromp()->unlinkFrBack(), idxRefp);
            selp->user1(randArr);
            AstNode* const itemp = newElementEqp(fl, selp, nodep->pinsp()->unlinkFrBack());

            AstVar* const textVarp = newTextVarp(nodep);
            AstVar* const countVarp = newTermCountVarp(nodep);
            AstNodeStmt* const appendp = newTermAppendp(
                fl, textVarp, countVarp, VN_AS(iterateSubtreeReturnEdits(itemp), NodeExpr));
            nodep->replaceWith(
                newTextBuildp(fl, textVarp, "", new AstForeach{fl, headerp, appendp},
                              newTextApplyp(fl, textVarp, countVarp, "bvor", "#b0"), countVarp));
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }

        // Array reduction methods (sum, product, and, or, xor)
        if (nodep->method() == VCMethod::ARRAY_R_SUM
            || nodep->method() == VCMethod::ARRAY_R_PRODUCT
            || nodep->method() == VCMethod::ARRAY_R_AND || nodep->method() == VCMethod::ARRAY_R_OR
            || nodep->method() == VCMethod::ARRAY_R_XOR) {

            AstWith* const withp = nodep->withp();

            // For 'with' clause: check array size limit and item.index support
            if (withp) {
                if (AstUnpackArrayDType* const adtypep
                    = VN_CAST(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType)) {
                    const int arraySize = adtypep->elementsConst();
                    if (arraySize > v3Global.opt.constraintArrayLimit()) {
                        nodep->v3warn(CONSTRAINTIGN,
                                      "Constraint array reduction ignored (array size "
                                          << arraySize << " exceeds --constraint-array-limit of "
                                          << v3Global.opt.constraintArrayLimit()
                                          << "), treating as state, so randomize() fails unless "
                                             "the array's values satisfy the constraint.\n"
                                          << nodep->warnMore()
                                          << "... Suggest raise --constraint-array-limit.");
                        nodep->user1(false);
                        if (editFormat(nodep)) return;
                        nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
                        return;
                    }
                }
            }

            // For without 'with' clause: need random array for variable registration
            const bool hasRandomArray = nodep->fromp()->user1();
            if (!withp && !hasRandomArray) {
                // No 'with' clause and not a random array - can't handle
                nodep->v3warn(CONSTRAINTIGN,
                              "Unsupported: randomizing this expression, treating as state");
                nodep->user1(false);
                if (editFormat(nodep)) return;
                nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
                return;
            }
            if (unsupportedRowSel(nodep->fromp())) {
                nodep->v3warn(CONSTRAINTIGN,
                              "Unsupported: Array reduction constraint on array selected from a "
                              "non-fixed-size array or by a random index, treating as state");
                nodep->user1(false);
                if (editFormat(nodep)) return;
                nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
                return;
            }
            // Without 'with', a dynamic subarray or member array (V3Width expands fixed-size
            // ones) is reduced like 'with (item)'; only an array variable is registered whole
            const bool perElem = withp || !VN_IS(nodep->fromp(), VarRef);

            // Keep nested indices distinct when compared before scoping in constifyEdit.
            AstVar* const loopVarp = new AstVar{
                fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vreduce"), nodep->findIntDType()};
            AstForeachHeader* const headerp
                = new AstForeachHeader{fl, nodep->fromp()->cloneTreePure(false), loopVarp};

            gateOnCurrentSize(nodep->fromp());

            // Determine SMT operation and its identity element, of the result's width (that of
            // the 'with' expression or, without one, of an array element)
            const char* smtOp = nullptr;
            std::string identity;
            const int width = nodep->dtypep()->width();
            if (nodep->method() == VCMethod::ARRAY_R_SUM) {
                smtOp = "bvadd";
                identity = "#b" + std::string(width, '0');
            } else if (nodep->method() == VCMethod::ARRAY_R_PRODUCT) {
                smtOp = "bvmul";
                identity = "#b" + std::string(width - 1, '0') + "1";
            } else if (nodep->method() == VCMethod::ARRAY_R_AND) {
                smtOp = "bvand";
                identity = "#b" + std::string(width, '1');
            } else if (nodep->method() == VCMethod::ARRAY_R_OR) {
                smtOp = "bvor";
                identity = "#b" + std::string(width, '0');
            } else {  // ARRAY_R_XOR
                smtOp = "bvxor";
                identity = "#b" + std::string(width, '0');
            }

            // Build loop body based on whether the reduction is per element
            AstVar* const textVarp = newTextVarp(nodep);
            AstVar* const countVarp = perElem ? nullptr : newTermCountVarp(nodep);
            AstNodeStmt* bodyp;
            if (perElem) {
                // Per element: evaluate the 'with' expression or the element
                // The loop variable is the declared index, ArraySel and the lambda's index
                // argument use the storage index
                AstNodeExpr* idxRefp = new AstVarRef{fl, loopVarp, VAccess::READ};
                const AstUnpackArrayDType* const unpackp
                    = VN_CAST(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
                if (unpackp && unpackp->lo()) {
                    idxRefp = new AstSub{fl, idxRefp,
                                         new AstConst{fl, AstConst::WidthedValue{}, 32,
                                                      static_cast<uint32_t>(unpackp->lo())}};
                    idxRefp->dtypeSetInt();
                }
                AstNodeExpr* const elemSelp = newSel(fl, nodep->fromp(), idxRefp);

                AstNode* perElemExprp = withp ? withp->exprp()->cloneTreePure(false)
                                              : elemSelp->cloneTreePure(false);
                if (AstLambdaArgRef* const rootRefp = VN_CAST(perElemExprp, LambdaArgRef)) {
                    if (rootRefp->index()) {
                        // item.index at root -> replace with storage index, adjust width
                        perElemExprp
                            = adjustWidth(fl, idxRefp->cloneTree(false), rootRefp->width(),
                                          rootRefp->dtypep()->numeric());
                    } else {
                        // item at root -> replace with array element
                        perElemExprp = elemSelp->cloneTreePure(false);
                    }
                    VL_DO_DANGLING(rootRefp->deleteTree(), rootRefp);
                } else {
                    // Arguments of a nested reduction's 'with' are left to that reduction
                    std::unordered_set<const AstLambdaArgRef*> nestedArgRefs;
                    perElemExprp->foreach([&](const AstWith* nestedp) {
                        nestedp->foreach([&](const AstLambdaArgRef* refp) {
                            if (refp->name() == nestedp->valueArgRefp()->name()
                                || refp->name() == nestedp->indexArgRefp()->name()) {
                                nestedArgRefs.insert(refp);
                            }
                        });
                    });
                    perElemExprp->foreach([&](AstLambdaArgRef* refp) {
                        if (nestedArgRefs.count(refp)) return;
                        if (refp->index()) {
                            // item.index -> replace with storage index, adjust to the
                            // index width the parent expression was sized for
                            AstNode* const replacementp
                                = adjustWidth(fl, idxRefp->cloneTree(false), refp->width(),
                                              refp->dtypep()->numeric());
                            refp->replaceWith(replacementp);
                        } else {
                            // item -> replace with array element
                            refp->replaceWith(elemSelp->cloneTreePure(false));
                        }
                        VL_DO_DANGLING(pushDeletep(refp), refp);
                    });
                }
                VL_DO_DANGLING(elemSelp->deleteTree(), elemSelp);

                // enum-literal folding pass already ran -- re-fold the literals.
                perElemExprp = V3Const::constifyEdit(perElemExprp);

                markRandDependent(perElemExprp);

                // Apply the operator to the text so far and the element's term
                AstNodeExpr* const openp = new AstConcatN{
                    fl, new AstConst{fl, AstConst::String{}, "(" + std::string{smtOp} + " "},
                    new AstVarRef{fl, textVarp, VAccess::READ}};
                bodyp = new AstAssign{
                    fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                    new AstConcatN{fl, openp, new AstConst{fl, AstConst::String{}, " "}}};
                AstNodeExpr* const termp = VN_AS(perElemExprp, NodeExpr);
                bodyp->addNext(newTextAppendp(fl, textVarp,
                                              m_inGuardPredicate ? formatGuardElementValue(termp)
                                                                 : formatCarrierValue(termp)));
                bodyp->addNext(
                    newTextAppendp(fl, textVarp, new AstConst{fl, AstConst::String{}, ")"}));
            } else {
                // Whole array variable: register each element as solver variable
                AstVarRef* const arrRefp = VN_CAST(nodep->fromp(), VarRef);
                AstVar* const arrVarp = arrRefp->varp();
                const std::string smtArrayName = SmtUtil::smtSymbol(arrVarp->name());
                AstNodeDType* const elemDtp = arrVarp->dtypep()->skipRefp()->subDTypep();
                const int elemWidth = elemDtp->width();
                AstNodeModule* const arrModulep = VN_AS(arrVarp->user2p(), NodeModule);
                AstNodeModule* const genModulep = VN_AS(m_genp->user2p(), NodeModule);
                arrVarp->user3(true);

                // Add write_var call to init task
                AstNodeExpr* const arrVarNamep
                    = new AstCExpr{fl, AstCExpr::Pure{}, "\"" + smtArrayName + "\"", elemWidth};
                AstCMethodHard* const writeVarCallp
                    = new AstCMethodHard{fl, new AstVarRef{fl, genModulep, m_genp, VAccess::READ},
                                         VCMethod::RANDOMIZER_WRITE_VAR};
                writeVarCallp->addPinsp(new AstVarRef{fl, arrModulep, arrVarp, VAccess::READ});
                writeVarCallp->addPinsp(
                    new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(elemWidth)});
                writeVarCallp->addPinsp(arrVarNamep);
                const uint32_t unpackedDims = arrVarp->dtypep()->dimensions(false).second;
                UASSERT_OBJ(unpackedDims == 1, arrVarp, "Array isn't 1-D");
                writeVarCallp->addPinsp(new AstConst{fl, 1});  // Dimension

                const RandomizeMode randMode = {.asUQuad = arrVarp->user1()};
                if (randMode.usesMode) {
                    writeVarCallp->addPinsp(
                        new AstConst{fl, AstConst::Unsized64{}, randMode.index});
                }
                writeVarCallp->dtypeSetVoid();
                AstBegin* initp = m_inlineInitBlockp;
                if (!initp) {
                    AstNodeFTask* const taskp
                        = VN_AS(m_memberMap.findMember(arrModulep, "new"), NodeFTask);
                    UASSERT_OBJ(taskp, arrModulep, "No new() in class");
                    initp = newInitBlockp(taskp);
                }
                initp->addStmtsp(writeVarCallp->makeStmt());

                // Create solver constraints
                AstSFormatF* const idxFormatp = new AstSFormatF{
                    fl, "#x%08x", false, new AstVarRef{fl, loopVarp, VAccess::READ}};
                iterateChildren(nodep);
                AstSFormatF* const varNamep
                    = createSolverArrDerefp(fl, nodep->fromp()->unlinkFrBack(), idxFormatp);

                bodyp = newTermAppendp(fl, textVarp, countVarp, varNamep);
            }

            // Build final expression
            AstForeach* const foreachp = new AstForeach{fl, headerp, bodyp};
            if (perElem) {
                // Per element: the nested operator terms, built from the identity
                nodep->replaceWith(newTextBuildp(fl, textVarp, identity, foreachp,
                                                 new AstVarRef{fl, textVarp, VAccess::READ}));
            } else {
                // Whole array variable: the operator applied to the element terms
                nodep->replaceWith(newTextBuildp(
                    fl, textVarp, "", foreachp,
                    newTextApplyp(fl, textVarp, countVarp, smtOp, identity), countVarp));
            }
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }

        // We've handled DYN_SIZE already if they should be randomized
        if (nodep->method() == VCMethod::DYN_SIZE || nodep->method() == VCMethod::ASSOC_SIZE) {
            AstNodeExpr* nodeExprp = nodep->fromp();
            // Check if it is a pure chain of MemberRef ended with VarRef
            // if not throw warning
            while (VN_IS(nodeExprp, MemberRef)) {
                nodeExprp = VN_AS(nodeExprp, MemberRef)->fromp();
            }
            if (VN_IS(nodeExprp, VarRef)) {
                nodep->replaceWith(getConstFormat(nodep->cloneTreePure(false)));
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                return;
            }
            // The size of an element of an array is not solved, so the constraints on it hold
            // only if the element has a size satisfying them. They are set up again for the
            // elements the array has after it is resized, so it is solved for its size apart.
            if (AstVar* const arrVarp = elementArrayVarp(nodep->fromp())) {
                nodep->v3warn(CONSTRAINTIGN,
                              "Unsupported: size of an element of an array in a constraint, "
                              "treating as state, so randomize() fails unless the element's "
                              "size satisfies the constraint.");
                if (arrVarp->user4p() && m_sizeConstrainedArraysp) {
                    m_sizeConstrainedArraysp->insert(arrVarp);
                }
                nodep->user1(false);
                if (editFormat(nodep)) return;
                nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
            }
        }

        nodep->v3warn(CONSTRAINTIGN,
                      "Unsupported: randomizing this expression, treating as state");
        nodep->user1(false);

        if (editFormat(nodep)) return;
        nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        VL_RESTORER(m_valuePreparationp);
        VL_RESTORER(m_allowFieldStaging);
        m_valuePreparationp = nullptr;
        m_allowFieldStaging = false;
        if (editFormat(nodep)) return;

        AstFunc* const funcp = VN_CAST(nodep->taskp(), Func);
        if (!funcp) {
            // Tasks have no return value and can't appear in expressions.
            // Parser rejects this, so reaching here indicates a compiler bug.
            nodep->v3fatalSrc("Unexpected task call in constraint expression");
            return;
        }

        AstNodeExpr* const retExprp = extractReturnExpr(nodep, funcp);
        if (!retExprp) {
            // IEEE 1800-2023 18.5.11: The random arguments are solved before the constraint,
            // which then uses the call's result as state
            if (!addFuncArgVars(nodep)) {
                nodep->v3warn(CONSTRAINTIGN,
                              "Unsupported: function argument in constraint using a random "
                              "variable of non-integral type, treating as state");
            }
            nodep->user1(false);
            editFormat(nodep);
            return;
        }

        // Map formal parameters to actual arguments using V3Task infrastructure
        const V3TaskConnects tconnects
            = V3Task::taskConnects(nodep, funcp->declsp(), nullptr, false);

        // Clone return expression, substitute params with args.
        // Track the root via a local pointer: when the root itself is a VarRef to a port
        // (e.g. body `F = d;`), the cloned root has no back pointer, so foreach's
        // replaceWith would trip the "no back" assertion -- substitute the root pointer
        // directly instead.
        AstNodeExpr* inlinedp = retExprp->cloneTreePure(false);
        for (const auto& tconnect : tconnects) {
            const AstVar* const portp = tconnect.first;
            AstArg* const argp = tconnect.second;
            if (!argp || !argp->exprp()) continue;
            if (AstVarRef* const rootRefp = VN_CAST(inlinedp, VarRef)) {
                if (rootRefp->varp() == portp) {
                    inlinedp = argp->exprp()->cloneTreePure(false);
                    VL_DO_DANGLING(rootRefp->deleteTree(), rootRefp);
                    continue;
                }
            }
            inlinedp->foreach([&](AstVarRef* refp) {
                if (refp->varp() == portp) {
                    refp->replaceWith(argp->exprp()->cloneTreePure(false));
                    VL_DO_DANGLING(refp->deleteTree(), refp);
                }
            });
        }

        inlinedp->dtypep(nodep->dtypep());
        propagateUser1InlineRecurse(inlinedp);
        nodep->replaceWith(inlinedp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        iterate(inlinedp);
    }
    // Statements among the items need no lowering: the hoisted conditional disable-softs, the
    // registrations of a foreach body, and those that earlier items were lowered to
    void visit(AstNodeStmt* nodep) override {}
    void visit(AstNodeExpr* nodep) override {
        if (editFormat(nodep)) return;
        nodep->v3fatalSrc(
            "Visit function missing? Constraint function missing for math node: " << nodep);
    }
    void visit(AstNode* nodep) override {
        nodep->v3fatalSrc(
            "Visit function missing? Constraint function missing for node: " << nodep);
    }

    // Build the runtime statement that calls RANDOMIZER_DISABLE_SOFT on the
    // variable referenced by the given AstConstraintExpr, or nullptr if unsupported.
    // V3Width enforces the constraint_primary operand (IEEE 1800-2023 18.5.13).
    AstNodeStmt* buildDisableSoftCallStmt(AstConstraintExpr* nodep) {
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* keyp = nullptr;
        std::vector<AstNodeExpr*> starKeyps;  // Names of the member of any object of an array
        if (const AstNodeVarRef* const vrefp = VN_CAST(nodep->exprp(), NodeVarRef)) {
            keyp = new AstConst{fl, AstConst::String{}, SmtUtil::smtSymbol(vrefp->name())};
        } else if (const AstMemberRef* const mselp = VN_CAST(nodep->exprp(), MemberRef)) {
            // The name of its registration and of the soft constraints it appears in
            std::string fmt;
            AstNodeExpr* argsp = nullptr;
            bool randIndex = false;
            // V3Width rejects a call on the path of a disable soft operand
            UASSERT_OBJ(!findSelCallp(mselp, randIndex), mselp,
                        "Call on the path of a disable soft operand");
            if (randIndex) {
                // The soft constraints are removed at setup, before the solver picks the
                // object, so its field has no name yet
                mselp->v3warn(E_UNSUPPORTED, "Unsupported: 'disable soft' of "
                                                 << mselp->prettyNameQ()
                                                 << " of an object selected by a random index");
                keyp = new AstConst{fl, AstConst::String{}, ""};  // Not run: compiling stops
            } else if (addSolverPathFormat(mselp, fmt, argsp)) {
                keyp = argsp ? static_cast<AstNodeExpr*>(new AstSFormatF{fl, fmt, false, argsp})
                             : new AstConst{fl, AstConst::String{}, fmt};
                // A soft constraint on the member of an object of an array selected by a random
                // index may name it, and goes with it (see lowerRandIndexedObjectMember)
                for (const AstNodeExpr* pathp = mselp; !VN_IS(pathp, VarRef);) {
                    if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
                        if (isCapturedThisSel(refp)) break;
                        pathp = refp->fromp();
                        continue;
                    }
                    const AstNodeSel* const selp = VN_AS(pathp, NodeSel);
                    std::string starFmt;
                    AstNodeExpr* starArgsp = nullptr;
                    UASSERT_OBJ(addSolverPathFormat(mselp, starFmt, starArgsp, selp), selp,
                                "Element of a named path not named");
                    AstSFormatF* const starp = new AstSFormatF{fl, starFmt, false, starArgsp};
                    starp->dtypeSetString();
                    starKeyps.push_back(starp);
                    pathp = selp->fromp();
                }
            } else {
                // Nothing was formatted below the part not named
                UASSERT_OBJ(!argsp, mselp, "Indices formatted for an unnamed object");
                mselp->v3warn(E_UNSUPPORTED, "Unsupported: 'disable soft' of "
                                                 << mselp->prettyNameQ()
                                                 << " of an object not selected only by"
                                                    " members and array elements");
                keyp = new AstConst{fl, AstConst::String{}, ""};  // Not run: compiling stops
            }
        } else {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: disable soft of other than a variable, an"
                                         " object member or the size() of a random dynamic"
                                         " array or queue.");
            return nullptr;
        }
        starKeyps.insert(starKeyps.begin(), keyp);
        AstNodeStmt* stmtsp = nullptr;
        for (AstNodeExpr* const namep : starKeyps) {
            AstCMethodHard* const callp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_DISABLE_SOFT, namep};
            callp->dtypeSetVoid();
            stmtsp = AstNode::addNext(stmtsp, callp->makeStmt());
        }
        return stmtsp->nextp()
                   ? new AstBegin{fl, m_uniqueNames.get("__VdisableSoft"), stmtsp, true}
                   : stmtsp;
    }

    // Pre-pass: for every AstConstraintExpr(isDisableSoft) nested inside an
    // AstConstraintIf subtree (any depth), return a list of runtime AstIf
    // statements `if (accumulated_cond) randomizer.disable_soft(var);` where
    // accumulated_cond AND-folds the enclosing then/else branch conditions.
    // The original ConstraintExpr is replaced with `1'b1` so editSingle()
    // folds the surrounding boolean cleanly.  Caller appends the returned
    // list to the constraint-items chain; that chain becomes the setup task
    // body, which runs before the solver on every randomize() call -- giving
    // disable-soft real conditional semantics per IEEE 1800-2023 18.5.13.
    AstNode* extractConditionalDisableSofts(AstNode* itemsp, AstNodeExpr* outerCondp) {
        AstNode* hoistListp = nullptr;
        for (AstNode* const stmtp : VNList<AstNode>{itemsp}) {
            if (AstConstraintIf* const ifp = VN_CAST(stmtp, ConstraintIf)) {
                // then branch: accumulated = outer && this.cond
                AstNodeExpr* const thenCondp
                    = newGuardAnd(outerCondp, ifp->condp()->cloneTreePure(false));
                if (AstNode* const thenHoistp
                    = extractConditionalDisableSofts(ifp->thensp(), thenCondp)) {
                    hoistListp
                        = hoistListp ? AstNode::addNext(hoistListp, thenHoistp) : thenHoistp;
                }
                VL_DO_DANGLING(thenCondp->deleteTree(), thenCondp);
                if (ifp->elsesp()) {
                    // else branch: accumulated = outer && !this.cond
                    AstNodeExpr* const elseCondp = newGuardAnd(outerCondp, newNotCond(ifp));
                    if (AstNode* const elseHoistp
                        = extractConditionalDisableSofts(ifp->elsesp(), elseCondp)) {
                        hoistListp
                            = hoistListp ? AstNode::addNext(hoistListp, elseHoistp) : elseHoistp;
                    }
                    VL_DO_DANGLING(elseCondp->deleteTree(), elseCondp);
                }
            } else if (AstConstraintExpr* const exprp = VN_CAST(stmtp, ConstraintExpr)) {
                if (exprp->isDisableSoft() && outerCondp) {
                    FileLine* const fl = exprp->fileline();
                    if (AstNodeStmt* const callp = buildDisableSoftCallStmt(exprp)) {
                        AstIf* const hoistIfp
                            = new AstIf{fl, outerCondp->cloneTreePure(false), callp, nullptr};
                        hoistListp = hoistListp ? AstNode::addNext(hoistListp,
                                                                   static_cast<AstNode*>(hoistIfp))
                                                : static_cast<AstNode*>(hoistIfp);
                    }
                    // Replace in-tree disable-soft with a no-op boolean
                    // constraint so editSingle() folds cleanly.
                    AstConstraintExpr* const truep
                        = new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitTrue{}}};
                    exprp->replaceWith(truep);
                    VL_DO_DANGLING(exprp->deleteTree(), exprp);
                }
            }
            // foreach/unique bodies are left untouched: disable-soft inside
            // a foreach would need per-iteration condition support, and
            // unique cannot legally contain disable-soft.
        }
        return hoistListp;
    }

public:
    // CONSTRUCTORS
    explicit ConstraintExprVisitor(
        AstClass* classp, VMemberMap& memberMap, StaticReachFuncs& staticReaches,
        const ElementBounds& elementBounds, const MemberSizeBindings& memberSizes, AstNode* nodep,
        AstBegin* inlineInitp, AstVar* genp, AstVar* randModeVarp,
        std::set<std::string>& writtenVars, uint32_t* uniqueConstraintIdp,
        V3UniqueNames& uniqueNames, AstNodeFTask* memberrefInitTaskp = nullptr,
        VInsertionSet<AstVar*>* sizeConstrainedArraysp = nullptr,
        AstNodeFTask* prepareConstrainedArraysp = nullptr,
        std::set<const AstVar*>* newWrittenVarsp = nullptr,
        StagedFieldGroup* stagedFieldsp = nullptr, bool ownHolders = false,
        bool candidates = false,
        const std::unordered_set<const AstVar*>* constraintReadps = nullptr)
        : m_classp{classp}
        , m_ownHolders{ownHolders}
        , m_candidates{candidates}
        , m_inlineInitBlockp{inlineInitp}
        , m_memberrefInitTaskp{memberrefInitTaskp}
        , m_genp{genp}
        , m_randModeVarp{randModeVarp}
        , m_memberMap{memberMap}
        , m_staticReaches{staticReaches}
        , m_elementBounds{elementBounds}
        , m_constraintReadps{constraintReadps}
        , m_memberSizeVars{memberSizes.vars}
        , m_sizedMemberPaths{memberSizes.paths}
        , m_gatedMemberPathsp{memberSizes.gatedp}
        , m_elemSizesVarsp{memberSizes.elemSizesp}
        , m_writtenVars{writtenVars}
        , m_sizeConstrainedArraysp{sizeConstrainedArraysp}
        , m_prepareConstrainedArraysp{prepareConstrainedArraysp}
        , m_uniqueConstraintIdp{uniqueConstraintIdp}
        , m_uniqueNames{uniqueNames}
        , m_stagedFieldsp{stagedFieldsp} {
        // Pre-pass before SMT lowering: extract conditional disable-soft
        // directives as runtime AstIf statements and append them to the
        // constraint-items chain so they reach the setup task body.  The SMT
        // visitor skips these via visit(AstNodeStmt) above.
        if (AstNode* const hoistListp
            = nodep ? extractConditionalDisableSofts(nodep, nullptr) : nullptr) {
            nodep->addNext(hoistListp);
        }
        iterateAndNextNull(nodep);
    }
    ~ConstraintExprVisitor() override {
        V3Stats::addStatSum("Randomize, Unique constraint term appends", m_statUniqueTerms);
        V3Stats::addStatSum("Randomize, State reads of more rand class handles than compared",
                            m_statHolderLimitReads);
        V3Stats::addStatSum("Randomize, Reads through non-rand handles as candidates",
                            m_statCandidateReads);
        V3Stats::addStatSum("Optimizations, Constraint inside over a fresh index",
                            m_statFreshInsides);
        V3Stats::addStatSum("Optimizations, Constraint guards named for all elements",
                            m_statElemGuardNames);
    }
    // Constraint items calling functions with random arguments
    const std::vector<ConstraintFuncCall>& funcCalls() const { return m_funcCalls; }
};

//######################################################################
// Classes whose constraint setup is reused by phased solves

// The random size of a dynamic array or queue is solved in a phase of its own
static const AstVar* randomSizeArrayp(const AstNode* const nodep) {
    const AstCMethodHard* const methodp = VN_CAST(nodep, CMethodHard);
    if (!methodp || methodp->method() != VCMethod::DYN_SIZE || !methodp->fromp()->user1()
        || SmtUtil::isSolveBeforeItem(methodp)) {
        return nullptr;
    }
    if (const AstMemberRef* const refp = VN_CAST(methodp->fromp(), MemberRef)) return refp->varp();
    const AstVarRef* const refp = VN_CAST(methodp->fromp(), VarRef);
    return refp ? refp->varp() : nullptr;
}

// Whether constraint items solve in one phase: no solve before, random array size, or
// function call with random arguments. A scan of the items, done once for each with-clause
// lowered (see SolverSmtDistSetupVisitor for class constraints).
static bool distSetupUnphased(const AstNode* const itemsp) {
    return !itemsp || !itemsp->existsAndNext([](const AstNode* const nodep) {
        if (VN_IS(nodep, ConstraintBefore) || randomSizeArrayp(nodep)) return true;
        const AstNodeFTaskRef* const callp = VN_CAST(nodep, NodeFTaskRef);
        return callp && callp->user1();
    });
}

// Into 'phased', the classes whose constraints solve in phases, or that read an array a
// constraint sizes at random, with their ancestors, which own setup the phases reuse, and
// their descendants, which run those phases
class SolverSmtDistSetupVisitor final : public VNVisitorConst {
public:
    using ClassChildren = std::map<AstClass*, std::vector<AstClass*>>;
    using ClassSet = std::unordered_set<AstClass*>;

private:
    const ClassChildren& m_derivedClasses;  // Direct inheritance edges
    ClassSet m_roots;  // Classes requiring phases, without the ancestors added for them
    AstClass* m_classp = nullptr;  // Enclosing class, if any
    AstClass* m_readerp = nullptr;  // Class whose constraint or with-clause is being visited
    std::unordered_set<const AstVar*> m_sizedArrays;  // Arrays with a random size anywhere
    // Variables each class's constraints read; a sized array is resized in a size phase
    std::unordered_map<AstClass*, std::unordered_set<const AstVar*>> m_readVars;

    void visit(AstClass* nodep) override {
        VL_RESTORER(m_classp);
        m_classp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraint* nodep) override {
        VL_RESTORER(m_readerp);
        m_readerp = m_classp;
        iterateChildrenConst(nodep);
    }
    // As distSetupUnphased, of the items visited
    void visit(AstConstraintBefore* nodep) override {
        if (m_readerp) m_roots.insert(m_readerp);
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        if (const AstVar* const varp = randomSizeArrayp(nodep)) {
            m_sizedArrays.insert(varp);
            if (m_readerp) m_roots.insert(m_readerp);
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (m_readerp) m_readVars[m_readerp].insert(nodep->varp());
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (m_readerp && nodep->user1()) m_roots.insert(m_readerp);
        if (nodep->name() != "randomize" || !nodep->withp()) {
            iterateChildrenConst(nodep);
            return;
        }
        AstClass* classp = VN_CAST(nodep->classOrPackagep(), Class);
        if (const AstMethodCall* const methodp = VN_CAST(nodep, MethodCall)) {
            const AstClassRefDType* const dtypep
                = VN_CAST(methodp->fromp()->dtypep()->skipRefp(), ClassRefDType);
            if (dtypep) classp = dtypep->classp();
        }
        VL_RESTORER(m_readerp);
        if (classp) m_readerp = classp;
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    SolverSmtDistSetupVisitor(AstNetlist* const rootp, const ClassChildren& derivedClasses,
                              ClassSet& phasedr)
        : m_derivedClasses{derivedClasses} {
        iterateConst(rootp);
        for (const auto& entry : m_readVars) {
            for (const AstVar* const varp : entry.second) {
                if (!m_sizedArrays.count(varp)) continue;
                m_roots.insert(entry.first);
                break;
            }
        }
        for (AstClass* const rootClassp : m_roots) {
            for (AstClass* classp = rootClassp; classp && phasedr.insert(classp).second;
                 classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {}
        }
        std::vector<AstClass*> pending{m_roots.begin(), m_roots.end()};
        for (size_t i = 0; i < pending.size(); ++i) {
            const auto it = m_derivedClasses.find(pending[i]);
            if (it == m_derivedClasses.end()) continue;
            for (AstClass* const derivedp : it->second) {
                if (m_roots.insert(derivedp).second) {
                    phasedr.insert(derivedp);
                    pending.push_back(derivedp);
                }
            }
        }
    }

public:
    static void apply(AstNetlist* const rootp, const ClassChildren& derivedClasses,
                      ClassSet& phasedr) {
        SolverSmtDistSetupVisitor{rootp, derivedClasses, phasedr};
    }
};

//######################################################################
// SMT-LIB solver back-end

//######################################################################
// Rand arrays the solver can declare element by element
//
// z3 answers the incremental checks of the solution spreading on arrays with its SMT core,
// far slower than its bit-blasting SAT solver on bit-vectors alone, which a problem without
// arrays gets (see solverLogic() in the runtime). A rand array that the constraints read only
// element by element, each at an index known before the solve, is declared as one bit-vector
// constant per element instead, named <array>__Vs<8 hex digits of the index>, a name no user
// identifier has, as Verilator encodes "__" in those. Any other use keeps the array an SMT
// array: a whole-array use (an equality, unique, inside, a method), a select at an index the
// solver chooses or whose value needs one (a rand variable, an array size, a method call), a
// select through another object, solve-before, rand_mode on the array or its elements, or an
// explicit randomize() argument.

class SolverScalarArrayVisitor final : public VNVisitorConst {
    // STATE
    std::unordered_set<AstVar*> m_candidates;  // Rand array members of a scalarizable shape
    std::unordered_set<AstVar*> m_randArgs;  // Variables randomize() is called with
    std::unordered_set<const AstNode*> m_selectedRefs;  // References selected at known indices
    std::vector<std::pair<AstVar*, const AstNodeExpr*>> m_indices;  // Select indices to check
    std::vector<std::pair<AstVar*, const AstNodeExpr*>> m_offsets;  // Offsets from '$' to check
    // The classes whose constraints reference each array other than as a select of a
    // non-random array, which the solver reads as a value
    std::unordered_map<AstVar*, std::vector<AstClass*>> m_arrayRefs;
    std::unordered_set<const AstNode*> m_stateSelRefs;  // References selected from as values
    std::unordered_map<const AstVar*, AstClass*> m_ownerps;  // Class of each member
    std::unordered_map<AstClass*, std::vector<AstVar*>> m_classCandidates;  // By class
    std::unordered_map<AstClass*, std::vector<AstClass*>> m_derivedps;  // Directly derived
    std::vector<AstClass*> m_mergeHolderps;  // Classes with a rand handle of a merged class
    AstClass* m_classp = nullptr;  // Current class
    // Native arrays: candidates whose constraints read their elements only as the item of a
    // foreach over them, each element against constants (see FastConstraintBuilder::
    // nativeSupported); their elements are sampled, not solved
    std::unordered_set<const AstVar*> m_notNatives;  // Candidates read otherwise
    // The items of the foreachs over each candidate, with the foreach's index
    std::unordered_map<AstVar*, std::vector<std::pair<AstConstraintExpr*, const AstVar*>>>
        m_nativeItems;
    std::unordered_map<AstVar*, AstNodeExpr*> m_nativeRefps;  // A header reference of each
    const AstVar* m_foreachArrayp = nullptr;  // Array of the foreach the items are of
    const AstVar* m_foreachIdxp = nullptr;  // Its index
    bool m_inCondItem = false;  // Under a conditional constraint item
    bool m_inWith = false;  // Under a 'with' constraint
    bool m_randWith = false;  // Under the 'with' constraint of a randomize() of an object
    // Candidates a 'with' constraint of randomize() references, which stay candidates only if
    // sampled natively, as the lowering of such a constraint declares the others whole
    std::unordered_set<AstVar*> m_withRefs;
    bool m_collecting = true;  // First walk: candidates and randomize() arguments
    bool m_inConstraint = false;  // Under a constraint, or a 'with' of one
    const ElemRandModes& m_elemModes;  // Arrays with per-element rand_mode()
    const RandDispatch& m_dispatch;  // Classes whose objects merge their constraints

    // METHODS
    // Whether varp is a rand array member the solver could declare element by element
    bool candidateShape(AstVar* varp) const {
        if (!varp->isRand() || varp->isRandC() || varp->globalConstrained()) return false;
        if (varp->lifetime().isStatic()) return false;
        if (m_elemModes.hasModes(varp)) return false;
        if (RandomizeMode{.asUQuad = varp->user1()}.usesMode) return false;
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        if (!VN_IS(dtypep, DynArrayDType) && !VN_IS(dtypep, QueueDType)
            && !VN_IS(dtypep, UnpackArrayDType)) {
            return false;
        }
        if (dtypep->dimensions(false).second != 1) return false;
        const AstNodeDType* const elemp = dtypep->subDTypep()->skipRefp();
        return elemp->isIntegralOrPacked() && elemp->width() <= VL_QUADSIZE;
    }
    // Whether an index's value is known before the solve, or if 'solved', is an expression of
    // variables the solver may give
    bool knownIndex(const AstNodeExpr* indexp, bool solved = false) const {
        return indexp->forall([this, solved](const AstNode* np) {
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                return solved || (!refp->varp()->isRand() && !m_randArgs.count(refp->varp()));
            }
            return VN_IS(np, NodeExpr) && !VN_IS(np, NodeFTaskRef) && !VN_IS(np, CMethodHard)
                   && !VN_IS(np, DynArraySel) && !VN_IS(np, QueueSel) && !VN_IS(np, MethodCall)
                   && !VN_IS(np, MemberRef) && !VN_IS(np, LambdaArgRef);
        });
    }
    void exclude(AstVar* varp) { m_candidates.erase(varp); }
    // The variable a reference in a constraint is of: a member the 'with' constraint of a
    // randomize() names through the object is one of the object's class
    AstVar* refVarp(const AstNode* exprp) const {
        if (!m_randWith && VN_IS(exprp, MemberRef)) return nullptr;
        return withMemberVarp(exprp);
    }
    static bool isArray(const AstVar* varp) {
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        return dtypep->isNonPackedArray() || VN_IS(dtypep, WildcardArrayDType);
    }
    // Record an array reference in a constraint, of the current class, or else of the class
    // the array is a member of. Any reference not recognized as a select of a non-random array
    // counts as declaring the array whole, which at worst keeps arrays whole needlessly
    void addArrayRef(AstVar* varp, const AstNode* refp) {
        if (!isArray(varp) || m_stateSelRefs.count(refp)) return;
        AstClass* classp = m_classp;
        if (!classp) {
            const auto it = m_ownerps.find(varp);
            if (it == m_ownerps.end()) return;
            classp = it->second;
        }
        m_arrayRefs[varp].push_back(classp);
    }
    // A randomizer declaring any array whole solves with arrays, where elements of their own
    // gain nothing, so it keeps whole the arrays of every class it solves: its object's class
    // and that class's bases, and if merging objects, the holders' too. A class's constraints
    // are solved by its own randomizer and by those of derived classes, so a class whose
    // constraints declare an array whole keeps whole the arrays of its bases, of itself and of
    // its derived classes. That excludes candidates, whose referencing classes then declare
    // them whole in turn. Each such class is handled once, so this is linear in the
    // references and candidates, times the classes related by inheritance to one class.
    void excludeMixed() {
        std::vector<AstClass*> pending;  // Classes declaring an array whole, to handle
        std::unordered_set<AstClass*> mixedps;  // Those found so far
        const auto addMixed = [&](AstClass* classp) {
            if (mixedps.insert(classp).second) pending.push_back(classp);
        };
        for (const auto& pair : m_arrayRefs) {
            if (m_candidates.count(pair.first)) continue;
            for (AstClass* const classp : pair.second) addMixed(classp);
        }
        bool holdersMixed = false;
        while (!pending.empty()) {
            AstClass* const classp = pending.back();
            pending.pop_back();
            if (!holdersMixed && m_dispatch.isMerged(classp)) {
                holdersMixed = true;
                for (AstClass* const holderp : m_mergeHolderps) addMixed(holderp);
            }
            std::vector<AstClass*> relatedps;  // Bases, itself, and derived classes
            for (AstClass* basep = classp->extendsp() ? classp->extendsp()->classp() : nullptr;
                 basep; basep = basep->extendsp() ? basep->extendsp()->classp() : nullptr) {
                relatedps.push_back(basep);
            }
            std::vector<AstClass*> derivedps{classp};
            while (!derivedps.empty()) {
                AstClass* const derivedp = derivedps.back();
                derivedps.pop_back();
                relatedps.push_back(derivedp);
                const auto it = m_derivedps.find(derivedp);
                if (it != m_derivedps.end()) {
                    derivedps.insert(derivedps.end(), it->second.begin(), it->second.end());
                }
            }
            for (AstClass* const relatedp : relatedps) {
                const auto it = m_classCandidates.find(relatedp);
                if (it == m_classCandidates.end()) continue;
                for (AstVar* const varp : it->second) {
                    if (!m_candidates.erase(varp)) continue;
                    const auto refIt = m_arrayRefs.find(varp);
                    if (refIt == m_arrayRefs.end()) continue;
                    for (AstClass* const refClassp : refIt->second) addMixed(refClassp);
                }
            }
        }
    }

    // VISITORS
    void visit(AstClass* nodep) override {
        VL_RESTORER(m_classp);
        m_classp = nodep;
        if (m_collecting) {
            if (nodep->extendsp()) m_derivedps[nodep->extendsp()->classp()].push_back(nodep);
            bool mergeHolder = false;
            for (AstNode* itemp = nodep->membersp(); itemp; itemp = itemp->nextp()) {
                AstVar* const varp = VN_CAST(itemp, Var);
                if (!varp) continue;
                m_ownerps.emplace(varp, nodep);
                // An object merged into another's solve has its variables renamed there
                if (!m_dispatch.isMerged(nodep) && candidateShape(varp)) {
                    m_candidates.insert(varp);
                    m_classCandidates[nodep].push_back(varp);
                }
                const AstClass* const handleClassp = RandDispatch::randHandleClassp(varp);
                if (handleClassp && m_dispatch.isMerged(handleClassp)) mergeHolder = true;
            }
            if (mergeHolder) m_mergeHolderps.push_back(nodep);
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraint* nodep) override {
        VL_RESTORER(m_inConstraint);
        m_inConstraint = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstWith* nodep) override {
        VL_RESTORER(m_inConstraint);
        VL_RESTORER(m_inWith);
        VL_RESTORER(m_randWith);
        m_inConstraint = true;
        m_inWith = true;
        const AstMethodCall* const callp = VN_CAST(nodep->backp(), MethodCall);
        m_randWith = callp && callp->name() == "randomize";
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraintIf* nodep) override {
        VL_RESTORER(m_inCondItem);
        m_inCondItem = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraintForeach* nodep) override {
        VL_RESTORER(m_foreachArrayp);
        VL_RESTORER(m_foreachIdxp);
        AstVar* const arrayVarp = refVarp(nodep->headerp()->fromp());
        const AstVar* const idxVarp = VN_CAST(nodep->headerp()->elementsp(), Var);
        if (!m_collecting && arrayVarp && m_candidates.count(arrayVarp)) {
            // Each item a constraint of the element alone, under no condition
            if (m_inCondItem || (m_inWith && !m_randWith) || m_foreachArrayp || !idxVarp
                || nodep->isSoft() || nodep->headerp()->elementsp()->nextp()) {
                m_notNatives.insert(arrayVarp);
            }
            m_nativeRefps.emplace(arrayVarp, nodep->headerp()->fromp());
            for (AstNode* const itemp : VNList<AstNode>{nodep->bodyp()}) {
                AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
                if (!exprp) {
                    m_notNatives.insert(arrayVarp);
                    continue;
                }
                m_nativeItems[arrayVarp].emplace_back(exprp, idxVarp);
            }
        }
        m_foreachArrayp = arrayVarp;
        m_foreachIdxp = idxVarp;
        iterateChildrenConst(nodep);
    }
    // A select of a candidate at idxp is of a native array only as the element of each
    // iteration of a foreach over it
    void checkNativeSelect(const AstVar* varp, const AstNodeExpr* idxp) {
        if (varp != m_foreachArrayp || (m_inWith && !m_randWith) || !idxp
            || !isForeachIndex(idxp, m_foreachIdxp)) {
            m_notNatives.insert(varp);
        }
    }
    void visit(AstConstraintBefore* nodep) override {
        // Solve-before pins elements by their select terms
        nodep->foreach([this](const AstNodeVarRef* refp) {
            exclude(refp->varp());
            if (!m_collecting) addArrayRef(refp->varp(), refp);
        });
    }
    void visit(AstNodeFTaskRef* nodep) override {
        // Arguments of randomize() are random however declared, and arrays given as such stay
        // whole
        if (m_collecting && nodep->name() == "randomize") {
            for (const AstNode* argp = nodep->argsp(); argp; argp = argp->nextp()) {
                argp->foreach([this](const AstNodeVarRef* refp) {
                    m_randArgs.insert(refp->varp());
                    exclude(refp->varp());
                });
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstArraySel* nodep) override {
        if (!m_collecting && m_inConstraint) {
            if (AstVar* const varp = refVarp(nodep->fromp())) {
                if (m_candidates.count(varp)) {
                    m_selectedRefs.insert(nodep->fromp());
                    m_indices.emplace_back(varp, nodep->bitp());
                    checkNativeSelect(varp, nodep->bitp());
                }
                if (!varp->isRand()) m_stateSelRefs.insert(nodep->fromp());
            }
        }
        iterateChildrenConst(nodep);
    }
    // An element of a dynamic array or queue, also q[$ - k] if 'fromBack'
    void visitDynElement(AstNodeSel* nodep, bool fromBack) {
        if (!m_collecting && m_inConstraint) {
            if (AstVar* const varp = refVarp(nodep->fromp())) {
                if (m_candidates.count(varp)) {
                    m_selectedRefs.insert(nodep->fromp());
                    if (fromBack) {
                        // At an index the solver may give, see elemChain
                        m_offsets.emplace_back(varp, nodep->bitp());
                        m_notNatives.insert(varp);
                    } else {
                        m_indices.emplace_back(varp, nodep->bitp());
                        checkNativeSelect(varp, nodep->bitp());
                    }
                }
                if (!varp->isRand()) m_stateSelRefs.insert(nodep->fromp());
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstDynArraySel* nodep) override { visitDynElement(nodep, false); }
    void visit(AstQueueSel* nodep) override { visitDynElement(nodep, nodep->fromBack()); }
    void visit(AstCMethodHard* nodep) override {
        if (!m_collecting && m_inConstraint) {
            if (AstVar* const varp = refVarp(nodep->fromp())) {
                if (m_candidates.count(varp)) {
                    if (nodep->method() == VCMethod::DYN_SIZE) {
                        m_selectedRefs.insert(
                            nodep->fromp());  // The size is a variable of its own
                    }
                }
                // A method of a non-random array is a value, but for 'inside' its elements
                if (!varp->isRand() && nodep->method() != VCMethod::ARRAY_INSIDE) {
                    m_stateSelRefs.insert(nodep->fromp());
                }
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstForeachHeader* nodep) override {
        // A constraint foreach iterates the array's elements, by index
        if (!m_collecting && m_inConstraint && refVarp(nodep->fromp())) {
            m_selectedRefs.insert(nodep->fromp());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (m_collecting || !m_inConstraint) return;
        if (m_candidates.count(nodep->varp()) && !m_selectedRefs.count(nodep)) {
            exclude(nodep->varp());
        }
        addArrayRef(nodep->varp(), nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (!m_collecting && m_inConstraint && refVarp(nodep)) {
            // A member the 'with' constraint of a randomize() names through the object, as a
            // reference to a variable of the object's class
            if (m_candidates.count(nodep->varp()) && !m_selectedRefs.count(nodep)) {
                exclude(nodep->varp());
            }
            m_withRefs.insert(nodep->varp());
            addArrayRef(nodep->varp(), nodep);
        } else if (!m_collecting && m_inConstraint) {
            // A select through another object is merged under a path; see merge_nested
            exclude(nodep->varp());
            addArrayRef(nodep->varp(), nodep);
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    SolverScalarArrayVisitor(AstNetlist* netlistp, const ElemRandModes& elemModes,
                             const RandDispatch& dispatch)
        : m_elemModes{elemModes}
        , m_dispatch{dispatch} {
        iterateConst(netlistp);
        m_collecting = false;
        iterateConst(netlistp);
        // The candidates whose elements can be sampled natively, see FastConstraintBuilder::
        // nativeSupported
        std::unordered_set<const AstVar*> nativeps;
        for (AstVar* const varp : m_candidates) {
            const auto itemsIt = m_nativeItems.find(varp);
            if (!v3Global.opt.fConstraintFast() || v3Global.opt.fourstate()
                || itemsIt == m_nativeItems.end() || m_notNatives.count(varp)
                || VN_IS(varp->dtypep()->skipRefp()->subDTypep()->skipRefToEnump(), EnumDType)
                || !FastConstraintBuilder::nativeSupported(m_nativeRefps.at(varp),
                                                           itemsIt->second)) {
                continue;
            }
            nativeps.insert(varp);
        }
        for (AstVar* const varp : m_withRefs) {
            if (m_candidates.count(varp) && !nativeps.count(varp)) exclude(varp);
        }
        for (const auto& pair : m_indices) {
            if (!knownIndex(pair.second)) exclude(pair.first);
        }
        for (const auto& pair : m_offsets) {
            if (!knownIndex(pair.second, true)) exclude(pair.first);
        }
        excludeMixed();
        size_t natives = 0;
        for (AstVar* const varp : m_candidates) {
            varp->solverScalar(true);
            if (!nativeps.count(varp)) continue;
            varp->solverNative(true);
            ++natives;
        }
        V3Stats::addStat("Randomize, natively sampled arrays", natives);
        V3Stats::addStat("Randomize, scalarized arrays", m_candidates.size());
    }
    ~SolverScalarArrayVisitor() override = default;
};

class SolverSmtLowering final : public V3SolverLowering {
    // STATE
    StaticReachFuncs m_staticReaches{m_memberMap, m_uniqueNames};
    ElementBounds m_elementBounds;  // Found before any constraint is lowered
    FastDistGens m_fastDistGens;  // Original eligible dist -> generator recording its draw
    int m_distNum = 0;  // Dist bucket variable counter within a class for var naming
    std::unordered_set<AstClass*> m_phasedDistClasses;  // See SolverSmtDistSetupVisitor
    std::set<std::string> m_writtenVars;  // Track write_var calls per class to avoid duplicates
    bool m_scalarsDecided = false;  // SolverScalarArrayVisitor ran, see prepareClass
    // m_writtenVars of each class, with those of its base classes
    std::map<const AstClass*, std::set<std::string>> m_classWrittenVars;
    // Classes whose randomization may randomize a randc variable
    std::unordered_set<const AstClass*> m_randcClasses;
    std::unordered_set<const AstClass*> m_randcStaticClasses;  // Classes with a static randc
    std::map<AstClass*, VInsertionSet<AstVar*>> m_sizeConstrainedArrays;  // Per-class arrays
    // Per constraint sizing arrays, the task checking their solved sizes
    std::map<const AstConstraint*, AstTask*> m_constraintCheckTasks;
    std::map<const AstVar*, AstVar*> m_memberSizeVars;  // Size variables of member arrays
    // Of each array of arrays the size of whose elements a constraint reads, as a[i].size(),
    // the variable holding those sizes for the solver, see lowerElemSize; and the inverse
    std::unordered_map<const AstVar*, AstVar*> m_elemSizesVars;
    std::unordered_map<const AstVar*, AstVar*> m_elemSizesArrays;
    // Of each such array, the variable of the sizes of its elements before randomize()
    std::unordered_map<const AstVar*, AstVar*> m_elemSizesStartVars;
    // Of each element sizes variable, a variable standing for the index of an element in the
    // guards of the reads of its sizes (ElemSizeSite::guardp); owned, never in the tree
    std::unordered_map<const AstVar*, AstVar*> m_elemSizesIdxVars;
    // A constraint's read of the size of an element of an array of arrays, see lowerElemSize
    struct ElemSizeSite final {
        AstVar* sizesVarp;  // Variable of the sizes of the elements of the array
        // Conjunction of the conditions the read is under, for the element at index
        // m_elemSizesIdxVars of sizesVarp; nullptr if none; owned
        AstNodeExpr* guardp;
        bool always;  // In force where its constraint is, as a condition cannot be copied
    };
    // The reads of sizes of elements in each constraint, in order
    std::unordered_map<const AstConstraint*, std::vector<ElemSizeSite>> m_elemSizeSites;
    // Of each such array, the tasks setting its sizes variables, the second the start one
    std::unordered_map<const AstVar*, std::pair<AstTask*, AstTask*>> m_elemSizesSyncTasks;
    // The arrays of arrays the sizes of whose elements each constraint reads, in order
    std::unordered_map<const AstConstraint*, VInsertionSet<AstVar*>> m_constraintElemSizes;
    // Member array paths the constraints declared in a class are gated on, each with a member
    // select of it (owned)
    std::map<AstClass*, std::map<std::string, AstMemberRef*>> m_gatedMemberPaths;
    // Arrays of member objects, by SMT name, each with its member select
    using MemberArrays = std::map<std::string, const AstMemberRef*>;
    uint32_t m_uniqueConstraintId = 0;  // current ID of unique call
    AstClass* m_solveClassp = nullptr;  // Class whose solve is lowered, naming foreign statics
    // Array size references of each class constraint, in order
    std::unordered_map<const AstConstraint*, std::vector<ConstraintSizeRef>> m_sizeRefs;
    // Of each array with size references, whether one is always in force, else the
    // conditions under which each is
    struct SizeTerms final {
        bool always = false;
        std::vector<AstNodeExpr*> termps;
    };
    // The size references of the constraints of a randomize(), by array
    struct SizeRefTerms final {
        VInsertionSet<AstVar*> arrVars;  // Arrays whose size is referenced, in order
        std::unordered_map<const AstVar*, SizeTerms> terms;  // Their terms
    };
    // Constraint items keeping the sizes of arrays, made by newSizeDefaults()
    struct SizeDefaults final {
        AstNode* itemsp = nullptr;  // The constraint items, nullptr if none needed
        AstNodeStmt* snapshotsp = nullptr;  // Statements saving the sizes they keep
        AstTask* taskp = nullptr;  // Task adding the items, for a class's randomize()
    };
    std::map<AstClass*, std::vector<AstClass*>> m_derivedClasses;  // Directly derived classes
    std::map<const AstConstraint*, std::vector<ConstraintFuncCall>>
        m_constraintFuncCalls;  // Items of each constraint calling functions with random args
    std::set<const AstVar*> m_newWrittenVars;  // Variables registered in new() of their class
    std::unordered_set<const AstClass*> m_elemModePinPath;  // Classes newClassElemModePinsp is in
    V3UniqueNames m_randArrayUniqueNames{"__Vrandarr"};  // Array element loop indices
    // SMT names of the arrays each constraint sizes
    std::map<const AstConstraint*, std::set<std::string>> m_constraintSizedArrays;
    // How lowerClassRandomize solved a class
    struct ClassSolve final {
        bool sizePhase = false;  // Sizes are solved and arrays resized before the final solve
        AstNodeStmt* roundsFirstp = nullptr;  // First statement of the solve, if any
        AstVar* genp = nullptr;  // Randomizer of the class
        AstNodeStmt* undoResizep = nullptr;  // Undoes the size phase of a failed call
        bool keepSolution = false;  // See lowerClassRandomize
    };
    std::map<const AstClass*, ClassSolve> m_classSolves;  // Per class
    std::unordered_map<AstClass*, StagedFieldGroup> m_stagedFields;  // Not yet filled
    // The last statement of the setup of the class's constraints in a randomize() function, in
    // the class's randomizer, where the setup runs once, see addSetupMerges
    struct SetupEnd final {
        AstNodeStmt* setupEndp;
        AstVar* genp;
    };
    std::unordered_map<const AstFunc*, SetupEnd> m_setupEnds;
    // The solve lowerStdRandomizeWith added, for finishStdRandomizeWith
    struct StdFuncRounds final {
        AstNodeStmt* firstp = nullptr;  // First statement of the solve
        std::vector<ConstraintFuncCall> calls;  // Items calling functions with random args
    };
    std::map<const AstFunc*, StdFuncRounds> m_stdFuncRounds;  // Per std::randomize() function
    // Calls in the constraints of derived classes, from prepareInlineRandomize
    std::map<const AstClass*, std::vector<ConstraintFuncCall>> m_inlineDerivedCalls;

    StagedFieldGroup& stagedFields(AstClass* const classp) {
        AstClass* const ownerp = stagedFieldOwner(classp);
        StagedFieldGroup& group = m_stagedFields[ownerp];
        group.ownerp = ownerp;
        return group;
    }

    static void setStagedPhase(AstFunc* const funcp, StagedFieldGroup& group,
                               AstVar* const savedp) {
        if (!savedp) return;
        AstNodeExpr* const valuep
            = savedp == group.phasep ? static_cast<AstNodeExpr*>(
                                           new AstConst{funcp->fileline(), AstConst::BitFalse{}})
                                     : new AstVarRef{funcp->fileline(), savedp, VAccess::READ};
        funcp->addStmtsp(
            new AstAssign{funcp->fileline(),
                          newStagedRefp(funcp->fileline(), group.phasep, VAccess::WRITE), valuep});
    }
    VDouble0 m_statNestedMerges;  // Statistic tracking
    VDouble0 m_statElemSizes;  // Statistic tracking, sizes of elements of arrays solved
    VDouble0 m_statJointSolves;  // Statistic tracking
    VDouble0 m_statOwnJoins;  // Statistic tracking
    // The task merging an object of a class into a randomizer (see addNestedMergeBody)
    struct NestedMergeTask final {
        AstTask* taskp = nullptr;  // The task
        AstVar* intop = nullptr;  // Its port of the randomizer merged into
        AstVar* pathp = nullptr;  // Its port of the path of the handle to the object
    };
    std::unordered_map<const AstClass*, NestedMergeTask> m_nestedMergeTasks;

    // METHODS
    AstVar* getStaticRandModeVar(AstClass* const classp) {
        return m_modeVars.staticRandModeVarp(classp);
    }
    AstVar* getStaticConstraintModeVar(const AstConstraint* const constrp) {
        return m_modeVars.staticConstraintModeVarp(constrp);
    }
    static AstVar* getConstraintModeVar(AstClass* const classp) {
        return RandModeVars::constraintModeVarp(classp);
    }

    void createRandomGenerator(AstClass* const classp) {
        if (classp->user3p()) return;
        // The generator is shared with the base class
        if (AstClass* const basep = classp->baseClassp()) {
            createRandomGenerator(basep);
            return;
        }
        AstVar* const genp = new AstVar{classp->fileline(), VVarType::MEMBER, "constraint",
                                        classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        genp->user2p(classp);
        classp->addMembersp(genp);
        classp->user3p(genp);
    }
    AstTask* createPrepareConstrainedArraysTask(AstClass* const classp) {
        static const char* const name = "__Vprepare_constrained_arrays";
        AstTask* const taskp = new AstTask{classp->fileline(), name};
        taskp->classMethod(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        return taskp;
    }
    AstTask* getCreateAggrResizeTask(AstClass* const classp) {
        static constexpr const char* const name = "__Vresize_constrained_arrays";
        AstTask* resizeTaskp = VN_AS(m_memberMap.findMember(classp, name), Task);
        if (resizeTaskp) return resizeTaskp;
        resizeTaskp = new AstTask{classp->fileline(), name};
        resizeTaskp->classMethod(true);
        resizeTaskp->isVirtual(true);
        classp->addMembersp(resizeTaskp);
        m_memberMap.insert(classp, resizeTaskp);
        return resizeTaskp;
    }
    static void addSetRandMode(AstNodeFTask* const ftaskp, AstVar* const genp,
                               AstVar* const randModeVarp) {
        FileLine* const fl = ftaskp->fileline();
        AstCMethodHard* const setRandModep = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::WRITE},
            VCMethod::CLASS_SET_RANDMODE,
            new AstVarRef{fl, VN_AS(randModeVarp->user2p(), NodeModule), randModeVarp,
                          VAccess::READ}};
        setRandModep->dtypeSetVoid();
        ftaskp->addStmtsp(setRandModep->makeStmt());
    }
    static void addSetStaticRandMode(AstNodeFTask* const ftaskp, AstVar* const genp,
                                     AstVar* const staticRandModeVarp) {
        FileLine* const fl = ftaskp->fileline();
        AstCMethodHard* const setp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::WRITE},
            VCMethod::RANDOMIZER_SET_STATIC_RANDMODE,
            new AstVarRef{fl, VN_AS(staticRandModeVarp->user2p(), NodeModule), staticRandModeVarp,
                          VAccess::READ}};
        setp->dtypeSetVoid();
        ftaskp->addStmtsp(setp->makeStmt());
    }
    // Element at offset offsetp of array arrVarp of objp, or of 'this' if objp is nullptr
    static AstNodeExpr* newElemp(FileLine* const fl, AstNodeExpr* const objp,
                                 AstVar* const arrVarp, AstNodeExpr* const offsetp) {
        AstNodeExpr* const arrp = RandomizeUtil::newMemberRefp(fl, objp, arrVarp);
        const AstNodeDType* const arrDtp = arrVarp->dtypep()->skipRefp();
        if (VN_IS(arrDtp, UnpackArrayDType)) return new AstArraySel{fl, arrp, offsetp};
        if (VN_IS(arrDtp, QueueDType)) return new AstQueueSel{fl, arrp, offsetp};
        return new AstDynArraySel{fl, arrp, offsetp};
    }
    // Skip the elements without a randomized object in a constraint cloned for an array
    void skipInactiveElems(AstConstraint* const constrp, AstBegin* const holderp) {
        // A null element has no object (IEEE 1800-2023 18.4), and the object of an element
        // with rand_mode off is not randomized (18.8), so their constraints do not apply. Such a
        // clone is a foreach over the array, already lowered to setup statements in holderp,
        // which are skipped for those elements.
        const auto it = m_cloneObjps.find(constrp);
        if (it == m_cloneObjps.end()) return;
        AstMemberRef* const selp = VN_CAST(it->second.objp, MemberRef);
        AstVar* const arrVarp = selp ? selp->varp() : VN_AS(it->second.objp, VarRef)->varp();
        if (VN_IS(arrVarp->dtypep()->skipRefp(), ClassRefDType)) return;  // Cloned for an object
        AstNodeExpr* const objp = selp ? selp->fromp() : nullptr;
        AstNode* loopp = VN_AS(holderp->declsp(), Begin)->stmtsp();
        // Under a check of the handles to the array, see visit(AstConstraintForeach)
        if (AstIf* const ifp = VN_CAST(loopp, If)) loopp = ifp->thensp();
        AstForeach* const foreachp = VN_AS(loopp, Foreach);
        FileLine* const fl = foreachp->fileline();
        std::vector<AstVar*> idxVarps;
        for (AstNode* nodep = foreachp->headerp()->elementsp(); nodep; nodep = nodep->nextp()) {
            idxVarps.push_back(VN_AS(nodep, Var));
        }
        AstNodeExpr* const elemp = RandomizeUtil::newElemSelp(
            fl, RandomizeUtil::newMemberRefp(fl, objp, arrVarp), idxVarps);
        AstNodeExpr* condp
            = new AstNeq{fl, elemp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
        if (AstVar* const modeVarp = m_elemModes.modeVarp(arrVarp)) {
            // Only the elements of a one-dimensional array have their own rand_mode()
            AstNodeExpr* const offsetp = RandomizeUtil::newElemOffsetp(
                fl, arrVarp->dtypep(), new AstVarRef{fl, idxVarps[0], VAccess::READ});
            condp = new AstLogAnd{
                fl, condp,
                new AstNot{fl, RandomizeUtil::newElemModeOffp(
                                   RandomizeUtil::newMemberRefp(fl, objp, modeVarp), offsetp)}};
            VL_DO_DANGLING(offsetp->deleteTree(), offsetp);
        }
        if (AstNodeExpr* const modep = newElemConstraintModep(elemp, it->second.origp)) {
            condp = new AstLogAnd{fl, condp, modep};
        }
        VL_DO_DANGLING(elemp->deleteTree(), elemp);
        AstNodeStmt* const bodyp = foreachp->bodyp()->unlinkFrBackWithNext();
        foreachp->addBodyp(new AstIf{fl, condp, bodyp});
    }
    // Statements making the solver keep the array's elements with rand_mode off unchanged
    AstNodeStmt* newElemModePinsp(AstVar* const arrVarp, AstVar* const modeVarp,
                                  AstVar* const genp, AstNodeExpr* const objp,
                                  const std::string& prefix) {
        FileLine* const fl = arrVarp->fileline();
        const std::string name = prefix + arrVarp->name();
        AstVar* const idxVarp = new AstVar{fl, VVarType::VAR, m_randArrayUniqueNames.get(""),
                                           arrVarp->findUInt32DType()};
        // Offset of the element, as used by the solver
        AstNodeExpr* const offsetp = RandomizeUtil::newElemOffsetp(
            fl, arrVarp->dtypep(), new AstVarRef{fl, idxVarp, VAccess::READ});
        AstNodeExpr* const elemp = newElemp(fl, objp, arrVarp, offsetp->cloneTree(false));
        const bool unpacked = VN_IS(arrVarp->dtypep()->skipRefp(), UnpackArrayDType);
        // Pin solver term termFmt (formatted with the offset) of variable varFmt to valuep
        const auto newPinp = [&](const std::string& varFmt, const std::string& termFmt,
                                 AstNodeExpr* valuep) {
            AstCMethodHard* const pinp = new AstCMethodHard{
                fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_PIN_FROZEN,
                new AstSFormatF{fl, varFmt, false,
                                varFmt == name ? nullptr : offsetp->cloneTree(false)}};
            pinp->addPinsp(new AstSFormatF{
                fl, "(__Vbv (= " + termFmt + " %s))", false,
                AstNode::addNext(offsetp->cloneTree(false), getConstFormat(valuep))});
            pinp->dtypeSetVoid();
            return pinp->makeStmt();
        };
        AstNodeStmt* pinsp = nullptr;
        if (const AstClassRefDType* const classRefp
            = VN_CAST(elemp->dtypep()->skipRefp(), ClassRefDType)) {
            // Each field registered by createWriteVarForClassFields
            const std::string elemFmt = name + "." + (unpacked ? "%0x" : "%8x") + ".";
            foreachSolverElemField(classRefp->classp(), [&](AstVar* const memberVarp) {
                const std::string fieldFmt = elemFmt + memberVarp->name();
                pinsp = AstNode::addNextNull(
                    pinsp, newPinp(fieldFmt, fieldFmt,
                                   new AstMemberRef{fl, elemp->cloneTree(false), memberVarp}));
            });
            pinsp
                = new AstIf{fl, new AstNeq{fl, elemp, new AstConst{fl, AstConst::Null{}}}, pinsp};
        } else {
            pinsp = newPinp(name, "(select " + name + " #x%8x)", elemp);
        }
        AstIf* const ifp
            = new AstIf{fl,
                        RandomizeUtil::newElemModeOffp(
                            RandomizeUtil::newMemberRefp(fl, objp, modeVarp), offsetp),
                        pinsp};
        VL_DO_DANGLING(offsetp->deleteTree(), offsetp);
        // In a block, so the loop variable is moved out of an enclosing 'if'
        return new AstBegin{
            fl, m_uniqueNames.get("__VrandBlock"),
            new AstForeach{
                fl,
                new AstForeachHeader{fl, RandomizeUtil::newMemberRefp(fl, objp, arrVarp), idxVarp},
                ifp},
            false};
    }
    // Statements pinning the elements with rand_mode off in the arrays of classp
    AstNodeStmt* newClassElemModePinsp(AstClass* const classp, AstVar* const genp,
                                       AstNodeExpr* const objp = nullptr,
                                       const std::string& prefix = "") {
        // Also those of its rand objects, as their constraints may be solved together with
        // classp's (IEEE 1800-2023 18.5.9). objp reaches classp, nullptr for 'this', and
        // prefix is classp's solver variable name prefix.
        if (m_elemModes.empty()) return nullptr;
        AstNodeStmt* stmtsp = nullptr;
        m_elemModePinPath.insert(classp);  // Against cycles of rand objects
        classp->foreachMember([&](AstClass*, AstVar* const varp) {
            if (AstVar* const modeVarp = m_elemModes.modeVarp(varp)) {
                stmtsp = AstNode::addNextNull(
                    stmtsp, newElemModePinsp(varp, modeVarp, genp, objp, prefix));
            }
            if (!varp->isRand()) return;
            const AstClassRefDType* const classRefp
                = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
            if (!classRefp || m_elemModePinPath.count(classRefp->classp())) return;
            FileLine* const fl = varp->fileline();
            AstNodeExpr* const subObjp = RandomizeUtil::newMemberRefp(fl, objp, varp);
            if (AstNodeStmt* const subStmtsp = newClassElemModePinsp(
                    classRefp->classp(), genp, subObjp, prefix + varp->name() + ".")) {
                stmtsp = AstNode::addNextNull(
                    stmtsp, new AstIf{fl,
                                      new AstNeq{fl, subObjp->cloneTree(false),
                                                 new AstConst{fl, AstConst::Null{}}},
                                      subStmtsp});
            }
            VL_DO_DANGLING(subObjp->deleteTree(), subObjp);
        });
        m_elemModePinPath.erase(classp);
        return stmtsp;
    }
    // Read of the constraint_mode() of constraint constrp of array element elemp, nullptr if never
    // set. A constraint the element's class cloned from one of its own objects is that object's
    // (IEEE 1800-2023 18.9), in force where the object is not null, as its items are (see
    // guardMemberObjects in V3Randomize).
    AstNodeExpr* newElemConstraintModep(AstNodeExpr* const elemp, AstConstraint* const constrp) {
        const auto it = m_cloneObjps.find(constrp);
        if (it == m_cloneObjps.end()) return newObjConstraintModep(elemp, constrp);
        const AstNodeExpr* pathp = it->second.objp;
        if (!VN_IS(pathp->dtypep()->skipRefp(), ClassRefDType)) return nullptr;  // Of an array
        // The handles from the element to the object, innermost first
        std::vector<AstVar*> handleps;
        while (const AstMemberRef* const selp = VN_CAST(pathp, MemberRef)) {
            handleps.push_back(selp->varp());
            pathp = selp->fromp();
        }
        handleps.push_back(VN_AS(pathp, NodeVarRef)->varp());
        FileLine* const fl = elemp->fileline();
        AstNodeExpr* objp = elemp->cloneTree(false);
        AstNodeExpr* nonNullp = nullptr;
        for (auto handleIt = handleps.rbegin(); handleIt != handleps.rend(); ++handleIt) {
            AstNodeExpr* const memberp = RandomizeUtil::newMemberRefp(fl, objp, *handleIt);
            VL_DO_DANGLING(objp->deleteTree(), objp);
            objp = memberp;
            AstNodeExpr* const neqp
                = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
            nonNullp = nonNullp ? new AstLogAnd{fl, nonNullp, neqp} : neqp;
        }
        AstNodeExpr* const modep = newObjConstraintModep(objp, it->second.origp);
        VL_DO_DANGLING(objp->deleteTree(), objp);
        if (!modep) {
            VL_DO_DANGLING(nonNullp->deleteTree(), nonNullp);
            return nullptr;
        }
        return new AstLogOr{fl, new AstLogNot{fl, nonNullp}, modep};
    }
    // Read of the constraint_mode() of constraint constrp of objp, nullptr if never set
    AstNodeExpr* newObjConstraintModep(AstNodeExpr* const objp, AstConstraint* const constrp) {
        const RandomizeMode mode = {.asUQuad = constrp->user1()};
        if (!mode.usesMode) return nullptr;
        FileLine* const fl = objp->fileline();
        AstClass* const classp = VN_AS(objp->dtypep()->skipRefp(), ClassRefDType)->classp();
        if (constrp->isStatic()) {
            return RandModeVars::newStaticModeReadp(fl, getStaticConstraintModeVar(constrp),
                                                    mode.index);
        }
        AstVar* const modeVarp = getConstraintModeVar(classp);
        AstNodeExpr* const modesp = new AstMemberRef{fl, objp->cloneTree(false), modeVarp};
        AstDynArraySel* const atp = new AstDynArraySel{fl, modesp, new AstConst{fl, mode.index}};
        atp->dtypeSetUInt32();
        return atp;
    }
    AstNodeStmt* wrapIfConstraintMode(AstClass* classp, AstConstraint* const constrp,
                                      AstNodeStmt* stmtp) {
        const auto it = m_cloneObjps.find(constrp);
        if (it != m_cloneObjps.end()) {
            // The constraint of an object can be off in that object (IEEE 1800-2023 18.9), but
            // not in the object constraining it. skipInactiveElems checks the objects of an
            // array.
            AstNodeExpr* const objp = it->second.objp;
            if (!VN_IS(objp->dtypep()->skipRefp(), ClassRefDType)) return stmtp;
            AstNodeExpr* const modep = newObjConstraintModep(objp, it->second.origp);
            if (!modep) return stmtp;
            AstNodeStmt* const resultp = new AstIf{stmtp->fileline(), modep, stmtp};
            // The mode is stored in the object, so it is read only where the constraint
            // applies, as checked around the constraint's setup
            AstNodeExpr* const activep = newHandlesActivep(m_memberMap, objp, true, true);
            return activep ? new AstIf{stmtp->fileline(), activep, resultp} : resultp;
        }
        const RandomizeMode rmode = {.asUQuad = constrp->user1()};
        if (constrp->isStatic() && rmode.usesMode) {
            return new AstIf{stmtp->fileline(),
                             RandModeVars::newStaticModeReadp(stmtp->fileline(),
                                                              getStaticConstraintModeVar(constrp),
                                                              rmode.index),
                             stmtp};
        }
        return RandModeVars::wrapIfMode(rmode, getConstraintModeVar(classp), stmtp);
    }
    AstTask* newSetupConstraintTask(AstClass* const nodep, const std::string& name) {
        AstTask* const taskp = new AstTask{nodep->fileline(), name + "_setup_constraint"};
        taskp->classMethod(true);
        nodep->addMembersp(taskp);
        return taskp;
    }
    AstTask* newResizeConstrainedArrayTask(AstClass* const nodep, const std::string& name) {
        AstTask* const taskp = new AstTask{nodep->fileline(), name + "_resize_constrained_array"};
        taskp->classMethod(true);
        nodep->addMembersp(taskp);
        return taskp;
    }
    AstNodeStmt* implementConstraintsClear(FileLine* const fileline, AstVar* const genp) {
        AstCMethodHard* const clearp = new AstCMethodHard{
            fileline,
            new AstVarRef{fileline, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_CLEARCONSTRAINTS};
        clearp->dtypeSetVoid();
        return clearp->makeStmt();
    }
    // Statement continuing the randc cycles of fromGenp in toGenp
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
    // Find m_randcClasses: the classes with a randc variable, and, from those, the classes with
    // a rand handle to one, or extending one
    void findRandcClasses(AstNetlist* const nodep) {
        // Classes with a rand handle to, or extending, each class
        std::unordered_map<const AstClass*, std::vector<const AstClass*>> reachingClasses;
        std::vector<const AstClass*> worklist;  // Classes found, whose reaching classes are next
        nodep->foreach([&](const AstClass* const classp) {
            if (classp->extendsp()) {
                reachingClasses[classp->extendsp()->classp()].push_back(classp);
            }
            for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                const AstVar* const varp = VN_CAST(itemp, Var);
                if (!varp || !varp->isRand()) continue;
                if (varp->isRandC()) worklist.push_back(classp);
                if (varp->isRandC() && varp->lifetime().isStatic()) {
                    m_randcStaticClasses.insert(classp);
                }
                const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
                while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
                if (const AstClassRefDType* const refp = VN_CAST(dtypep, ClassRefDType)) {
                    reachingClasses[refp->classp()].push_back(classp);
                }
            }
        });
        while (!worklist.empty()) {
            const AstClass* const classp = worklist.back();
            worklist.pop_back();
            if (!m_randcClasses.insert(classp).second) continue;
            const auto it = reachingClasses.find(classp);
            if (it == reachingClasses.end()) continue;
            worklist.insert(worklist.end(), it->second.begin(), it->second.end());
        }
    }
    // The generator keeping the randc cycles of the randomize() with calls of the objects of a
    // class without a class generator, in the base-most class like a class generator
    AstVar* getCreateRandcHistoryp(AstClass* classp) {
        classp = classp->baseMostClassp();
        static constexpr const char* const name = "__Vrandc_history";
        if (AstVar* const varp = VN_CAST(m_memberMap.findMember(classp, name), Var)) return varp;
        AstVar* const varp = new AstVar{classp->fileline(), VVarType::MEMBER, name,
                                        classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        varp->user2p(classp);
        classp->addMembersp(varp);
        m_memberMap.insert(classp, varp);
        return varp;
    }
    // The generator keeping the cycles of the static randc variables of a class and its bases,
    // shared by all their objects (IEEE 1800-2023 18.4.2), in the base-most class like a class
    // generator; nullptr if they have none
    AstVar* getCreateRandcStaticp(AstClass* const classp) {
        bool hasStatic = false;
        for (AstClass* basep = classp; basep && !hasStatic;
             basep = basep->extendsp() ? basep->extendsp()->classp() : nullptr) {
            hasStatic = m_randcStaticClasses.count(basep);
        }
        if (!hasStatic) return nullptr;
        AstClass* const basep = classp->baseMostClassp();
        static constexpr const char* const name = "__Vrandc_static";
        if (AstVar* const varp = VN_CAST(m_memberMap.findMember(basep, name), Var)) return varp;
        AstVar* const varp = new AstVar{basep->fileline(), VVarType::MODULETEMP, name,
                                        basep->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        // V3Class moves it to the class package
        varp->lifetime(VLifetime::STATIC_EXPLICIT);
        varp->user2p(basep);
        basep->addMembersp(varp);
        m_memberMap.insert(basep, varp);
        return varp;
    }
    // Statement continuing the static randc cycles of genp from, or keeping them in, staticGenp
    static AstNodeStmt* newRandcStaticp(FileLine* const fl, AstVar* const genp,
                                        AstVar* const staticGenp, const bool keep) {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            keep ? VCMethod::RANDOMIZER_RANDC_STATIC_TO : VCMethod::RANDOMIZER_RANDC_STATIC_FROM,
            new AstVarRef{fl, VN_AS(staticGenp->user2p(), NodeModule), staticGenp,
                          keep ? VAccess::READWRITE : VAccess::READ}};
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    AstNodeStmt* implementConstraintsClearAll(FileLine* const fileline, AstVar* const genp) {
        AstCMethodHard* const clearp = new AstCMethodHard{
            fileline,
            new AstVarRef{fileline, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_CLEARALL};
        clearp->dtypeSetVoid();
        return clearp->makeStmt();
    }
    // Get or create a size variable for a constrained dynamic array or queue.
    AstVar* createOrGetSizeVar(AstVar* const arrVarp, FileLine* const fl,
                               AstNodeDType* const signed32DTypep) {
        AstVar* sizeVarp = VN_CAST(arrVarp->user4p(), Var);
        if (!sizeVarp) {
            // Declared next to the array, so every class constraining the array's size
            // (e.g. sibling classes extending the array's class) shares it
            sizeVarp = newSizeVar(VN_AS(arrVarp->user2p(), Class), SmtUtil::sizeVarName(arrVarp),
                                  fl, signed32DTypep);
            // The size of a static array is a static too, one for all the objects
            if (arrVarp->lifetime().isStatic()) sizeVarp->lifetime(VLifetime::STATIC_EXPLICIT);
            arrVarp->user4p(sizeVarp);
        }
        return sizeVarp;
    }
    // A reference to size variable sizeVarp, of a static array through the array's class
    static AstVarRef* newSizeVarRefp(FileLine* const fl, AstVar* const sizeVarp) {
        AstNodeModule* const classp = VN_AS(sizeVarp->user2p(), NodeModule);
        AstVarRef* const refp = new AstVarRef{fl, classp, sizeVarp, VAccess::READ};
        if (sizeVarp->lifetime().isStatic()) refp->classOrPackagep(classp);
        return refp;
    }
    // Create a size variable member of classp
    AstVar* newSizeVar(AstClass* const classp, const std::string& name, FileLine* const fl,
                       AstNodeDType* const signed32DTypep) {
        AstVar* const sizeVarp = new AstVar{fl, VVarType::MEMBER, name, signed32DTypep};
        classp->addMembersp(sizeVarp);
        m_memberMap.insert(classp, sizeVarp);
        sizeVarp->user2p(classp);
        sizeVarp->setRandSizeVar();
        return sizeVarp;
    }
    // Get or create the size variable of an array sized through a member select, whose name
    // func_round_next in verilated_random.cpp also builds, to pin an array argument
    AstVar* createOrGetMemberSizeVar(AstVar* const arrVarp, FileLine* const fl,
                                     AstNodeDType* const signed32DTypep) {
        // Separate from the array's direct size variable (createOrGetSizeVar), which is
        // registered once (AstVar::user3), in the constructor of the array's class
        AstVar*& sizeVarp = m_memberSizeVars[arrVarp];
        if (!sizeVarp) {
            sizeVarp = newSizeVar(VN_AS(arrVarp->user2p(), Class),
                                  "__V" + arrVarp->name() + "_msize", fl, signed32DTypep);
        }
        return sizeVarp;
    }
    // Size variable of arrVarp, accessed through member select mselp if not null
    AstVar* sizeVarOf(AstVar* const arrVarp, const AstMemberRef* const mselp) const {
        if (!mselp) return VN_AS(arrVarp->user4p(), Var);
        const auto it = m_memberSizeVars.find(arrVarp);
        UASSERT_OBJ(it != m_memberSizeVars.end(), arrVarp, "Member array without size variable");
        return it->second;
    }
    // Paths whose sizes the class constraints solve, including inherited/global constraints.
    static bool isSameOrDerived(const AstClass* classp, const AstClass* const basep) {
        for (; classp; classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
            if (classp == basep) return true;
        }
        return false;
    }
    // Paths of member arrays sized by the constraints of declp or a class derived from it.
    // A constraint of declp is lowered once, into setup every such class runs, so its layout
    // depends on the array sizes of each. Classes not yet visited still have their size
    // methods, which make the size variables needed for the gates.
    std::set<std::string> gateMemberPaths(AstClass* const declp) {
        std::set<std::string> paths;
        // A path names an array in each class the same way only from a variable that declp
        // can see; a same-named variable of a derived class is another array
        const auto addPath = [&](const AstMemberRef* const selp) {
            const AstNodeExpr* rootp = selp;
            while (const AstMemberRef* const ownerp = VN_CAST(rootp, MemberRef))
                rootp = ownerp->fromp();
            const AstVarRef* const rootRefp = VN_CAST(rootp, VarRef);
            if (!rootRefp) return false;
            const AstClass* const ownerClassp = VN_CAST(rootRefp->varp()->user2p(), Class);
            if (ownerClassp && !isSameOrDerived(declp, ownerClassp)) return false;
            paths.insert(buildMemberPath(selp));
            return true;
        };
        // declp and the classes derived from it. A class has one base class, so it is in the
        // derived class list of only that one, once.
        std::vector<AstClass*> classps{declp};
        for (size_t i = 0; i < classps.size(); ++i) {
            const auto it = m_derivedClasses.find(classps[i]);
            if (it != m_derivedClasses.end())
                classps.insert(classps.end(), it->second.begin(), it->second.end());
        }
        for (AstClass* const classp : classps) {
            classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
                if (const AstTask* const taskp = VN_CAST(constrp->user3p(), Task)) {
                    taskp->foreach([&](const AstCMethodHard* const methodp) {
                        if (methodp->method() != VCMethod::DYN_RESIZE) return;
                        if (const AstMemberRef* const selp = VN_CAST(methodp->fromp(), MemberRef))
                            addPath(selp);
                    });
                }
                constrp->foreach([&](AstCMethodHard* const methodp) {
                    if (methodp->method() != VCMethod::DYN_SIZE || !methodp->fromp()->user1())
                        return;
                    AstMemberRef* const selp = VN_CAST(methodp->fromp(), MemberRef);
                    if (selp && addPath(selp))
                        createOrGetMemberSizeVar(selp->varp(), methodp->fileline(),
                                                 methodp->findIntDType());
                });
            });
        }
        return paths;
    }
    // The member arrays resized by this call, with the other member arrays the constraints
    // of classp and its base classes are gated on. Those keep their live size in this call.
    MemberArrays withGatedMemberArrays(AstClass* const classp, const MemberArrays& resizedArrays) {
        MemberArrays arrays = resizedArrays;
        const MemberArrays gated = gatedOnlyMemberArrays(classp, resizedArrays);
        arrays.insert(gated.begin(), gated.end());
        return arrays;
    }
    // Only the gated member arrays this call does not resize
    MemberArrays gatedOnlyMemberArrays(AstClass* classp, const MemberArrays& resizedArrays) {
        MemberArrays arrays;
        for (; classp; classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
            const auto it = m_gatedMemberPaths.find(classp);
            if (it == m_gatedMemberPaths.end()) continue;
            for (const auto& pathSel : it->second) {
                if (!resizedArrays.count(pathSel.first))
                    arrays.emplace(pathSel.first, pathSel.second);
            }
        }
        return arrays;
    }
    // Keep the live sizes of the gated member arrays this call does not resize, once the
    // constraints are cleared and set up again
    void addGatedOnlyPins(FileLine* const fl, AstNodeFTask* const funcp, AstVar* const genp,
                          const MemberArrays& gatedOnlyArrays) {
        for (const auto& pathMsel : gatedOnlyArrays) {
            const AstMemberRef* const mselp = pathMsel.second;
            AstNodeStmt* const stmtsp = newSizeVarAssign(fl, mselp->varp(), mselp);
            stmtsp->addNext(newPinSizeVariable(fl, mselp->varp(), genp, mselp));
            funcp->addStmtsp(newIfNonNullp(fl, stmtsp, mselp));
        }
    }
    std::set<std::string> sizedMemberPaths(AstClass* const classp) const {
        std::set<std::string> paths;
        classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
            const auto it = m_constraintSizedArrays.find(constrp);
            if (it != m_constraintSizedArrays.end())
                paths.insert(it->second.begin(), it->second.end());
        });
        return paths;
    }
    // Build a size >= 0 constraint expression (signed int size must be non-negative).
    // Returns a new AstConstraintExpr with user1 bits set for solver visibility, under a guard
    // that the handles to the array's object are not null if it is of a member object, as
    // reading its size through a null handle is an error (see newNullCheckedSizep)
    AstNodeConstraintItem* createSizeGteZeroConstraint(FileLine* const fl, AstVar* const sizeVarp,
                                                       AstNodeExpr* derefFromp = nullptr) {
        AstNodeExpr* sizeNodeExprp = nullptr;
        if (derefFromp) {
            sizeNodeExprp = buildMemberRefExprp(derefFromp, sizeVarp);
        } else {
            sizeNodeExprp = newSizeVarRefp(fl, sizeVarp);
        }
        sizeNodeExprp->user1(true);
        AstGteS* const sizeGtep = new AstGteS{fl, sizeNodeExprp, new AstConst{fl, 0}};
        sizeGtep->user1(true);
        // Of no column, as no constraint item states it, for reporting it unsatisfied
        FileLine* const implicitFlp = new FileLine{fl};
        implicitFlp->column(0, 0);
        AstConstraintExpr* const exprp = new AstConstraintExpr{implicitFlp, sizeGtep};
        const AstMemberRef* const memberRefp = VN_CAST(derefFromp, MemberRef);
        AstNodeExpr* const nonNullp
            = memberRefp ? newHandlesActivep(m_memberMap, memberRefp->fromp(), false, true)
                         : nullptr;
        if (!nonNullp) return exprp;
        return new AstConstraintIf{fl, nonNullp, exprp, nullptr};
    }
    // Constraint limiting a bounded queue's size (IEEE 1800-2023 7.10.5); nullptr when unbounded.
    // Under the same guard as createSizeGteZeroConstraint, for an array of a member object.
    AstNodeConstraintItem* newQueueBoundConstraintp(FileLine* const fl,
                                                    const AstVar* const arrVarp,
                                                    AstVar* const sizeVarp,
                                                    AstNodeExpr* derefFromp = nullptr) {
        const AstQueueDType* const queueDtp = VN_CAST(arrVarp->dtypep()->skipRefp(), QueueDType);
        if (!queueDtp || !queueDtp->boundp()) return nullptr;
        AstNodeExpr* boundp = V3Const::constifyEdit(queueDtp->boundp()->cloneTree(false));
        const AstConst* const constp = VN_CAST(boundp, Const);
        const int64_t bound = constp ? AstQueueDType::boundValue(constp) : -1;
        VL_DO_DANGLING(boundp->deleteTree(), boundp);
        // The signed 32-bit size never exceeds a bound of INT32_MAX or more
        if (bound < 0 || bound >= std::numeric_limits<int32_t>::max()) return nullptr;
        AstNodeExpr* const sizep = derefFromp ? buildMemberRefExprp(derefFromp, sizeVarp)
                                              : newSizeVarRefp(fl, sizeVarp);
        sizep->user1(true);
        AstLteS* const sizeLtep
            = new AstLteS{fl, sizep, new AstConst{fl, static_cast<uint32_t>(bound + 1)}};
        sizeLtep->user1(true);
        AstConstraintExpr* const exprp = new AstConstraintExpr{fl, sizeLtep};
        const AstMemberRef* const memberRefp = VN_CAST(derefFromp, MemberRef);
        AstNodeExpr* const nonNullp
            = memberRefp ? newHandlesActivep(m_memberMap, memberRefp->fromp(), false, true)
                         : nullptr;
        if (!nonNullp) return exprp;
        return new AstConstraintIf{fl, nonNullp, exprp, nullptr};
    }
    // Returns MemberRef chain, with deepest VarRef being reference to deepestVarp
    AstNodeExpr* buildMemberRefExprp(AstNodeExpr* exprp, AstVar* deepestVarp) {
        UASSERT_OBJ(VN_IS(exprp, MemberRef) || VN_IS(exprp, VarRef), exprp,
                    "Should be MemberRef or VarRef");

        AstNodeExpr* resExprp = nullptr;
        if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            resExprp = buildMemberRefExprp(memberRefp->fromp(), nullptr);
            AstVar* varp = memberRefp->varp();
            if (deepestVarp) varp = deepestVarp;
            resExprp = new AstMemberRef{exprp->fileline(), resExprp, varp};
        } else if (const AstVarRef* const varRefp = VN_CAST(exprp, VarRef)) {
            AstVar* varp = varRefp->varp();
            if (deepestVarp) varp = deepestVarp;
            resExprp = new AstVarRef{exprp->fileline(), VN_AS(varp->user2p(), NodeModule), varp,
                                     VAccess::READWRITE};
        }

        resExprp->user1(true);
        return resExprp;
    }

    // The size of a dynamic array or queue whose size is not constrained shall not change
    // (IEEE 1800-2023 18.4). So keep the size of an array unless a reference to its size is in
    // force: one under conditions that hold, in a constraint not switched off.
    static void addSizeRef(AstVar* arrVarp, AstNodeExpr* termp, SizeRefTerms& refs) {
        refs.arrVars.insert(arrVarp);
        SizeTerms& arrTerms = refs.terms[arrVarp];
        if (termp) {
            arrTerms.termps.push_back(termp);
        } else {
            arrTerms.always = true;
        }
    }
    void addClassSizeRefs(AstClass* classp, SizeRefTerms& refs) {
        std::vector<AstConstraint*> constrps;
        classp->foreachMember(
            [&](AstClass*, AstConstraint* constrp) { constrps.push_back(constrp); });
        // A constraint of a derived class overrides one of the same name of a base class
        std::unordered_map<std::string, const AstConstraint*> namedps;
        for (const AstConstraint* const constrp : constrps) namedps[constrp->name()] = constrp;
        for (AstConstraint* const constrp : constrps) addSizeRefs(classp, constrp, namedps, refs);
    }
    // Add the size references of constrp of classp
    void addSizeRefs(AstClass* classp, AstConstraint* constrp,
                     const std::unordered_map<std::string, const AstConstraint*>& namedps,
                     SizeRefTerms& refs) {
        const auto it = m_sizeRefs.find(constrp);
        if (it != m_sizeRefs.end()) addSizeRefs(classp, constrp, namedps, it->second, refs);
        const auto sitesIt = m_elemSizeSites.find(constrp);
        if (sitesIt == m_elemSizeSites.end()) return;
        AstNodeExpr* const onp = newRefOnp(classp, constrp, namedps);
        for (const ElemSizeSite& site : sitesIt->second) {
            addSizeRef(site.sizesVarp,
                       newRefTermp({site.sizesVarp, site.always ? nullptr : site.guardp}, onp),
                       refs);
        }
    }
    void addSizeRefs(AstClass* classp, AstConstraint* constrp,
                     const std::unordered_map<std::string, const AstConstraint*>& namedps,
                     const std::vector<ConstraintSizeRef>& sizeRefs, SizeRefTerms& refs) {
        if (m_cloneObjps.count(constrp)) {
            // A constraint of a member object is taken as always in force
            for (const auto& ref : sizeRefs) addSizeRef(ref.arrVarp, nullptr, refs);
        } else {
            addRefTerms(sizeRefs, newRefOnp(classp, constrp, namedps), refs);
        }
    }
    // Whether constrp of classp is switched on, nullptr if always; a false constant if overridden,
    // as never in force, though its arrays' sizes are still solved. Deleted later.
    AstNodeExpr* newRefOnp(AstClass* classp, AstConstraint* constrp,
                           const std::unordered_map<std::string, const AstConstraint*>& namedps) {
        AstNodeExpr* const onp = namedps.at(constrp->name()) != constrp
                                     ? new AstConst{constrp->fileline(), AstConst::BitFalse{}}
                                     : newConstraintOnp(classp, constrp);
        if (onp) pushDeletep(onp);  // Copied into each term
        return onp;
    }
    // Add the terms of size references sizeRefs of a constraint switched on where onp holds
    static void addRefTerms(const std::vector<ConstraintSizeRef>& sizeRefs, AstNodeExpr* onp,
                            SizeRefTerms& refs) {
        for (const auto& ref : sizeRefs) addSizeRef(ref.arrVarp, newRefTermp(ref, onp), refs);
    }
    // The term of size reference ref of a constraint switched on where onp holds, nullptr if
    // always in force
    static AstNodeExpr* newRefTermp(const ConstraintSizeRef& ref, AstNodeExpr* onp) {
        AstNodeExpr* const guardp = ref.guardp ? ref.guardp->cloneTree(false) : nullptr;
        if (!onp) return guardp;
        AstNodeExpr* const thisOnp = onp->cloneTree(false);
        if (!guardp) return thisOnp;
        return SmtUtil::logicOp(new AstLogAnd{thisOnp->fileline(), thisOnp, guardp}, thisOnp,
                                guardp);
    }
    // Whether constrp of classp is switched on, nullptr if constraint_mode() never switches it
    AstNodeExpr* newConstraintOnp(AstClass* classp, const AstConstraint* constrp) {
        const RandomizeMode rmode = {.asUQuad = constrp->user1()};
        if (!rmode.usesMode) return nullptr;
        FileLine* const fl = constrp->fileline();
        AstNodeExpr* bitp;
        if (constrp->isStatic()) {
            bitp = RandModeVars::newStaticModeReadp(fl, getStaticConstraintModeVar(constrp),
                                                    rmode.index);
        } else {
            AstVar* const modeVarp = getConstraintModeVar(classp);
            bitp = new AstDynArraySel{
                fl,
                new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp, VAccess::READ},
                new AstConst{fl, rmode.index}};
            bitp->dtypeSetUInt32();
        }
        return SmtUtil::logicOp(
            new AstNeq{fl, bitp, new AstConst{fl, AstConst::WidthedValue{}, 32, 0}}, bitp);
    }
    // Delete the terms of an array always in force
    static void deleteTerms(const SizeTerms& arrTerms) {
        for (AstNodeExpr* termp : arrTerms.termps) VL_DO_DANGLING(termp->deleteTree(), termp);
    }
    // Disjunction of lhsp, if any, and rhsp
    static AstNodeExpr* newOrp(AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        if (!lhsp) return rhsp;
        return SmtUtil::logicOp(new AstLogOr{rhsp->fileline(), lhsp, rhsp}, lhsp, rhsp);
    }
    // Constraints keeping the size of each array in arrVars unless one of its terms holds. The
    // size kept is the one at the start of randomize(), saved into a new member of classp if
    // any, else into a new variable of funcp, so the solve after resizing arrays keeps the
    // sizes the first solve kept.
    SizeDefaults newSizeDefaults(FileLine* fl, AstClass* classp, AstFunc* funcp,
                                 const SizeRefTerms& refs) {
        SizeDefaults defaults;
        for (AstVar* const arrVarp : refs.arrVars) {
            const SizeTerms& arrTerms = refs.terms.at(arrVarp);
            if (arrTerms.always) {
                deleteTerms(arrTerms);
                continue;
            }
            if (AstVar* const elemArrVarp = elemSizesArrayp(arrVarp)) {
                // The elements of an array of arrays keep the sizes they have before
                // randomize(); one the solve adds, none
                AstVar* const startVarp = getCreateElemSizesStartVar(elemArrVarp);
                defaults.snapshotsp = AstNode::addNext(defaults.snapshotsp,
                                                       newElemSizesSyncp(fl, elemArrVarp, true));
                // Not always, so has a term, each of an element, at the index the guards use
                AstNodeExpr* anyp = nullptr;
                for (AstNodeExpr* const termp : arrTerms.termps) anyp = newOrp(anyp, termp);
                AstNodeExpr* const nonep = SmtUtil::logicOp(new AstLogNot{fl, anyp}, anyp);
                AstVar* const guardIdxVarp = m_elemSizesIdxVars.at(arrVarp);
                defaults.itemsp = AstNode::addNext(
                    defaults.itemsp,
                    newElemSizesItemp(
                        fl, elemArrVarp, arrVarp,
                        [&](AstNodeExpr* const sizep, AstVar* const idxVarp) {
                            nonep->foreach([&](AstVarRef* const refp) {
                                if (refp->varp() == guardIdxVarp) refp->varp(idxVarp);
                            });
                            AstNodeExpr* const keepp = new AstEq{
                                fl, sizep, newIdxElemp(fl, startVarp, idxVarp, VAccess::READ)};
                            keepp->user1(true);
                            return SmtUtil::logicOp(new AstLogIf{fl, nonep, keepp}, nonep, keepp);
                        }));
                continue;
            }
            AstVar* const sizeVarp = VN_AS(arrVarp->user4p(), Var);
            AstVarRef* const sizeRefp = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule),
                                                      sizeVarp, VAccess::READ};
            sizeRefp->user1(true);
            AstCMethodHard* const currentp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_AS(arrVarp->user2p(), NodeModule), arrVarp, VAccess::READ},
                VCMethod::DYN_SIZE};
            currentp->dtypep(sizeVarp->dtypep());
            const std::string startName = m_uniqueNames.get("__Vsize_start");
            AstVar* const startVarp
                = new AstVar{fl, classp ? VVarType::MEMBER : VVarType::BLOCKTEMP, startName,
                             sizeVarp->dtypep()};
            if (classp) {
                classp->addMembersp(startVarp);
                startVarp->user2p(classp);
            } else {
                startVarp->funcLocal(true);
                funcp->addDeclsp(startVarp);
            }
            defaults.snapshotsp = AstNode::addNext(
                defaults.snapshotsp,
                new AstAssign{fl, new AstVarRef{fl, classp, startVarp, VAccess::WRITE}, currentp});
            AstVarRef* const startRefp = new AstVarRef{fl, classp, startVarp, VAccess::READ};
            AstNodeExpr* exprp
                = SmtUtil::logicOp(new AstEq{fl, sizeRefp, startRefp}, sizeRefp, startRefp);
            // Not always, so has a term
            AstNodeExpr* anyp = nullptr;
            for (AstNodeExpr* const termp : arrTerms.termps) anyp = newOrp(anyp, termp);
            AstNodeExpr* const nonep = SmtUtil::logicOp(new AstLogNot{fl, anyp}, anyp);
            exprp = SmtUtil::logicOp(new AstLogIf{fl, nonep, exprp}, nonep, exprp);
            defaults.itemsp = AstNode::addNext(defaults.itemsp, new AstConstraintExpr{fl, exprp});
        }
        return defaults;
    }
    // The fast sampler does not see the constraints keeping sizes
    static AstNodeStmt* newFastDisablep(FileLine* fl, AstVar* genp) {
        AstCMethodHard* const disablep = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_FAST_DISABLE};
        disablep->dtypeSetVoid();
        return disablep->makeStmt();
    }
    // Add the constraints keeping the sizes of the arrays of classp, in a task the solve after
    // resizing arrays calls again
    SizeDefaults addClassSizeDefaults(AstClass* classp, AstFunc* randomizep, AstVar* genp,
                                      AstVar* randModeVarp) {
        SizeRefTerms refs;
        addClassSizeRefs(classp, refs);
        FileLine* const fl = classp->fileline();
        SizeDefaults defaults = newSizeDefaults(fl, classp, randomizep, refs);
        if (!defaults.itemsp) return defaults;
        if (defaults.snapshotsp) randomizep->addStmtsp(defaults.snapshotsp);
        defaults.snapshotsp = nullptr;
        defaults.taskp = new AstTask{fl, m_uniqueNames.get("__Vsize_defaults")};
        defaults.taskp->classMethod(true);
        classp->addMembersp(defaults.taskp);
        AstBegin* const holderp = SmtUtil::newItemsHolderp(fl, defaults.itemsp);
        defaults.itemsp = nullptr;
        defaults.taskp->addStmtsp(holderp);
        const std::set<std::string> paths = sizedMemberPaths(classp);
        ConstraintExprVisitor{classp,
                              m_memberMap,
                              m_staticReaches,
                              m_elementBounds,
                              {m_memberSizeVars, paths},
                              holderp->declsp(),
                              nullptr,
                              genp,
                              randModeVarp,
                              m_writtenVars,
                              &m_uniqueConstraintId,
                              m_uniqueNames,
                              randomizep,
                              nullptr,
                              nullptr,
                              &m_newWrittenVars,
                              nullptr,
                              false,
                              false,
                              &m_constraintReadps};
        SmtUtil::replaceWithLowered(holderp);
        addSizeDefaultsCall(randomizep, genp, defaults);
        return defaults;
    }
    // Call the task adding the constraints keeping sizes
    static void addSizeDefaultsCall(AstFunc* randomizep, AstVar* genp,
                                    const SizeDefaults& defaults) {
        FileLine* const fl = defaults.taskp->fileline();
        randomizep->addStmtsp((new AstTaskRef{fl, defaults.taskp})->makeStmt());
        randomizep->addStmtsp(newFastDisablep(fl, genp));
    }

    static void addUpdateRandVarsStmts(AstFunc* const updatep, AstNode* const stmtsp) {
        for (AstNode* const stmtp : VNList<AstNode>{stmtsp}) {
            if (AstBegin* const blockp = VN_CAST(stmtp, Begin)) {
                addUpdateRandVarsStmts(updatep, blockp->stmtsp());
                continue;
            }
            AstStmtExpr* const stmtExprp = VN_CAST(stmtp, StmtExpr);
            if (!stmtExprp) continue;
            AstCMethodHard* const methodp = VN_CAST(stmtExprp->exprp(), CMethodHard);
            if (!methodp || methodp->method() != VCMethod::RANDOMIZER_WRITE_VAR) continue;

            AstNodeVarRef* const varRefp = VN_AS(methodp->pinsp(), NodeVarRef);
            if (varRefp->varp()->lifetime().isStatic()) {
                // There is no need to update pointer to a static variable
                continue;
            }
            if (SmtUtil::holdsResizableArray(varRefp->dtypep())) {
                // Its elements may differ from those registered, so it is registered again
                updatep->addStmtsp(methodp->cloneTree(false)->makeStmt());
                continue;
            }
            AstCMethodHard* const updateMethodp = new AstCMethodHard{
                methodp->fileline(), methodp->fromp()->cloneTreePure(false),
                VCMethod::RANDOMIZER_UPDATE_VAR, varRefp->cloneTreePure(false)};
            updateMethodp->dtypeSetVoid();
            AstNodeExpr* const namep = VN_AS(varRefp->nextp()->nextp(), NodeExpr);
            updateMethodp->addPinsp(namep->cloneTreePure(false));
            updateMethodp->method(VCMethod::RANDOMIZER_UPDATE_VAR);
            updatep->addStmtsp(updateMethodp->makeStmt());
        }
    }

    AstFunc* addUpdateRandVarsBody(AstClass* const nodep, AstFunc* const randomizep) {
        UASSERT_OBJ(!nodep->hasRandVarsUpdate(), nodep, "__VupdateRandVars already exists");
        AstFunc* const updatep = new AstFunc{nodep->fileline(), "__VupdateRandVars"};
        updatep->classMethod(true);
        updatep->isVirtual(true);
        updatep->keepAlive(true);
        updatep->needsSyms(false);
        nodep->addMembersp(updatep);
        nodep->hasRandVarsUpdate(true);

        for (AstClass* classp = nodep; classp; classp = classp->baseClassp()) {
            AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(classp, "new"), NodeFTask);
            addUpdateRandVarsStmts(updatep, newp->stmtsp());
        }
        return updatep;
    }

    // Rewrite a LogIf-of-Dist chain into nested AstConstraintIf. The outermost
    // AstLogIf shell is left for the caller's AstConstraintExpr to free; inner
    // shells are deleted here once their children are transplanted.
    AstConstraintIf* liftLogIfChainToConstraintIf(AstLogIf* logIfp) {
        FileLine* const fl = logIfp->fileline();
        AstNodeExpr* const condp = logIfp->lhsp()->unlinkFrBack();
        AstNodeExpr* const rhsp = logIfp->rhsp()->unlinkFrBack();
        AstNodeConstraintItem* thenBodyp;
        if (AstLogIf* const innerLogIfp = VN_CAST(rhsp, LogIf)) {
            thenBodyp = liftLogIfChainToConstraintIf(innerLogIfp);
            VL_DO_DANGLING(pushDeletep(innerLogIfp), innerLogIfp);
        } else {
            thenBodyp = new AstConstraintExpr{fl, rhsp};
        }
        return new AstConstraintIf{fl, condp, thenBodyp, nullptr};
    }

    // A variable the solver draws: rand, or a std::randomize() argument
    static bool isSolvedVar(const AstVar* varp) {
        return varp->rand().isRandomizable() || varp->isStdRandomizeArg();
    }
    static bool distBoundRefsRandVar(const AstNode* boundp) {
        return boundp->exists([](const AstVarRef* vrefp) { return isSolvedVar(vrefp->varp()); });
    }

    static bool distBoundRefsModeVar(const AstNode* boundp) {
        return boundp->exists([](const AstVarRef* vrefp) {
            if (!vrefp->varp()->rand().isRandomizable()) return false;
            const RandomizeMode rmode = {.asUQuad = vrefp->varp()->user1()};
            return rmode.usesMode;
        });
    }

    // nodep truncated or extended to width, with its sign if isSigned
    static AstNodeExpr* newResized(FileLine* fl, AstNodeExpr* nodep, int width, bool isSigned) {
        if (nodep->width() > width) return new AstSel{fl, nodep, 0, width};
        if (nodep->width() == width) return nodep;
        if (isSigned) return new AstExtendS{fl, nodep, width};
        return new AstExtend{fl, nodep, width};
    }

    // 'exprp type valuep' compared as the explicit operator would compare them
    static AstNodeExpr* newDistCompare(FileLine* fl, VNType type, AstNodeExpr* exprp,
                                       AstNodeExpr* valuep) {
        AstNodeExpr* const lhsp = exprp->cloneTreePure(false);
        AstNodeExpr* const rhsp = valuep->cloneTreePure(false);
        // An extension depends on randomized variables as its operand does
        const bool lhsRand = lhsp->user1();
        const bool rhsRand = rhsp->user1();
        AstNodeBiop* const cmpp = AstNodeBiop::newTypedCompare(type, fl, lhsp, rhsp);
        cmpp->lhsp()->user1(lhsRand);
        cmpp->rhsp()->user1(rhsRand);
        cmpp->user1(true);
        return cmpp;
    }

    // (distExpr >= lo) && (distExpr <= hi), each bound compared as the explicit operator
    static AstNodeExpr* newDistRangeMembership(AstDist* distp, const AstInsideRange* irp) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* const andp
            = new AstLogAnd{fl, newDistCompare(fl, VNType::Gte, distp->exprp(), irp->lhsp()),
                            newDistCompare(fl, VNType::Lte, distp->exprp(), irp->rhsp())};
        andp->user1(true);
        return andp;
    }

    // Number of values from lop to hip of a dist expression of exprWidth bits: for constant
    // bounds a 64-bit constant (0 for all 2^64 values), or a constant of the bits it needs if
    // they select more than 2^64 values, or nullptr if they select none; else an expression at
    // a width holding each bound with one bit more, so also 2^64 values of 64-bit bounds, 0 if
    // reversed.
    static AstNodeExpr* newDistRangeSize(FileLine* fl, const AstInsideRange* irp, bool loSigned,
                                         bool hiSigned, int exprWidth) {
        AstNodeExpr* const lop = irp->lhsp();
        AstNodeExpr* const hip = irp->rhsp();
        const AstConst* const lopCp = VN_CAST(lop, Const);
        const AstConst* const hipCp = VN_CAST(hip, Const);
        if (lopCp && hipCp) {
            // Exactly, at a width holding each bound with its sign
            const int width = std::max(lopCp->width(), hipCp->width()) + 1;
            const auto extended = [&](const AstConst* constp, bool isSigned) {
                V3Number num{fl, width, 0};
                if (isSigned) {
                    num.opExtendS(constp->num(), constp->width());
                } else {
                    num.opAssign(constp->num());
                }
                return num;
            };
            const V3Number lo = extended(lopCp, loSigned);
            const V3Number hi = extended(hipCp, hiSigned);
            V3Number reversed{fl, 1, 0};
            reversed.opLtS(hi, lo);
            if (reversed.isNeqZero()) return nullptr;
            V3Number sizeLess1{fl, width, 0};
            sizeLess1.opSub(hi, lo);
            if (sizeLess1.mostSetBitP1() <= VL_QUADSIZE) {
                return new AstConst{fl, AstConst::Unsized64{}, sizeLess1.toUQuad() + 1};
            }
            const V3Number one{fl, width, 1};
            V3Number size{fl, width, 0};
            size.opAdd(sizeLess1, one);
            V3Number count{fl, static_cast<int>(size.mostSetBitP1()), 0};
            count.opAssign(size);
            return new AstConst{fl, count};
        }
        if (lop->width() > VL_QUADSIZE || hip->width() > VL_QUADSIZE) {
            if (exprWidth < std::max(lop->width(), hip->width())) {
                // Its values from the lower bound are not the expression's values
                irp->v3warn(E_UNSUPPORTED, "Unsupported: dist range bound wider than 64 bits"
                                           " and than the dist expression.");
                return new AstConst{fl, AstConst::Unsized64{}, 1};
            }
        }
        // At a width holding each bound with its sign; none if reversed, as for constant bounds
        const int width = std::max(lop->width(), hip->width()) + 1;
        AstNodeExpr* const lo = newResized(fl, lop->cloneTreePure(false), width, loSigned);
        AstNodeExpr* const hi = newResized(fl, hip->cloneTreePure(false), width, hiSigned);
        const V3Number zero{fl, width, 0};
        const V3Number one{fl, width, 1};
        return new AstCond{fl, new AstLtS{fl, hi->cloneTreePure(false), lo->cloneTreePure(false)},
                           new AstConst{fl, zero},
                           new AstAdd{fl, new AstConst{fl, one}, new AstSub{fl, hi, lo}}};
    }

    // Consecutive values of the dist expression in a range, for its weight and pick
    struct DistPiece final {
        AstNodeExpr* firstp;  // First value, at the dist expression width
        AstNodeExpr* countp;  // Number of values, 64 bits, or wider for a constant above 2^64
    };
    // Delete the clone templates of a piece
    void deletePiece(DistPiece& piece) {
        VL_DO_DANGLING(pushDeletep(piece.firstp), piece.firstp);
        VL_DO_DANGLING(pushDeletep(piece.countp), piece.countp);
    }

    // The values of the dist expression that a range or value selects (IEEE 1800-2023 18.5.3),
    // as the bound comparisons of newDistRangeMembership do. Bounds of one signedness select
    // one piece in their order; constant bounds of mixed signedness can select two.
    std::vector<DistPiece> newDistPieces(AstDist* distp, AstNodeExpr* rangep) {
        FileLine* const fl = distp->fileline();
        AstInsideRange* const irp = VN_CAST(rangep, InsideRange);
        AstNodeExpr* const lop = irp ? irp->lhsp() : rangep;
        AstNodeExpr* const hip = irp ? irp->rhsp() : rangep;
        const int width = distp->exprp()->width();
        const bool loSigned = distp->exprp()->isSigned() && lop->isSigned();
        const bool hiSigned = distp->exprp()->isSigned() && hip->isSigned();
        // A bound with x or z bits is computed at runtime, as base did
        const auto twoStatep = [](AstNodeExpr* exprp) -> const AstConst* {
            const AstConst* const constp = VN_CAST(exprp, Const);
            return constp && !constp->num().isFourState() ? constp : nullptr;
        };
        const AstConst* const loConstp = twoStatep(lop);
        const AstConst* const hiConstp = twoStatep(hip);
        std::vector<DistPiece> pieces;
        if (width > VL_QUADSIZE
            || (!(loConstp && hiConstp)
                && (lop->width() > VL_QUADSIZE || hip->width() > VL_QUADSIZE))) {
            // 64-bit weights: the lower bound at the expression width, count unclamped
            AstNodeExpr* const countp = !irp
                                            ? new AstConst{fl, AstConst::Unsized64{}, 1}
                                            : newDistRangeSize(fl, irp, loSigned, hiSigned, width);
            if (countp) {
                pieces.push_back(
                    {newResized(fl, lop->cloneTreePure(false), width, loSigned), countp});
            }
            return pieces;
        }
        // The expression has at most 64 bits from here
        const uint64_t mask = VL_MASK_Q(width);
        const uint64_t half = 1ULL << (width - 1);
        if (loConstp && hiConstp) {
            for (const DistRun& run :
                 distConstRuns(width, distp->exprp()->isSigned(), loConstp, hiConstp)) {
                V3Number first{distp, width, 0};
                first.setQuad(run.first);
                pieces.push_back(
                    {new AstConst{fl, first}, new AstConst{fl, AstConst::Unsized64{}, run.count}});
            }
            return pieces;
        }
        // Within each half of the values, a bound compares with keys of its order that are the
        // values offset by a constant, so each half holds one piece. Keys are 64 bits, and a
        // signed key is the value offset by 2^63. A key comparison, or its folding, may be
        // constant.
        static constexpr uint64_t SIGNED_KEY_BIAS = 1ULL << (VL_QUADSIZE - 1);
        FileLine* const keyFl = new FileLine{fl};
        keyFl->modifyWarnOff(V3ErrorCode::UNSIGNED, true);
        keyFl->modifyWarnOff(V3ErrorCode::CMPCONST, true);
        const auto newConstp
            = [&](uint64_t value) { return new AstConst{keyFl, AstConst::Unsized64{}, value}; };
        const auto newKeyp = [&](AstNodeExpr* boundp, bool isSigned) -> AstNodeExpr* {
            AstNodeExpr* const keyp
                = newResized(keyFl, boundp->cloneTreePure(false), VL_QUADSIZE, isSigned);
            if (!isSigned) return keyp;
            return new AstXor{keyFl, keyp, newConstp(SIGNED_KEY_BIAS)};
        };
        AstNodeExpr* const loKeyp = newKeyp(lop, loSigned);
        AstNodeExpr* const hiKeyp = newKeyp(hip, hiSigned);
        for (const bool negative : {false, true}) {
            const uint64_t first = negative ? half : 0;
            const uint64_t last = negative ? mask : half - 1;
            const uint64_t signedOffset = SIGNED_KEY_BIAS - (negative ? half << 1 : 0);
            const uint64_t loOffset = loSigned ? signedOffset : 0;
            const uint64_t hiOffset = hiSigned ? signedOffset : 0;
            AstNodeExpr* const startp = new AstCond{
                fl, new AstLte{keyFl, loKeyp->cloneTreePure(false), newConstp(first + loOffset)},
                newConstp(first),
                new AstSub{keyFl, loKeyp->cloneTreePure(false), newConstp(loOffset)}};
            AstNodeExpr* const endp = new AstCond{
                fl, new AstGte{keyFl, hiKeyp->cloneTreePure(false), newConstp(last + hiOffset)},
                newConstp(last),
                new AstSub{keyFl, hiKeyp->cloneTreePure(false), newConstp(hiOffset)}};
            AstNodeExpr* const emptyp = new AstLogOr{
                keyFl,
                new AstLogOr{
                    fl, new AstGt{keyFl, loKeyp->cloneTreePure(false), newConstp(last + loOffset)},
                    new AstLt{keyFl, hiKeyp->cloneTreePure(false), newConstp(first + hiOffset)}},
                new AstGt{keyFl, startp, endp}};
            AstNodeExpr* const countp
                = new AstCond{keyFl, emptyp, newConstp(0),
                              new AstAdd{keyFl, newConstp(1),
                                         new AstSub{keyFl, endp->cloneTreePure(false),
                                                    startp->cloneTreePure(false)}}};
            pieces.push_back({new AstCCast{keyFl, startp->cloneTreePure(false), width}, countp});
        }
        VL_DO_DANGLING(loKeyp->deleteTree(), loKeyp);
        VL_DO_DANGLING(hiKeyp->deleteTree(), hiKeyp);
        return pieces;
    }

    struct DistBucket final {
        AstNodeExpr* rangep;  // A single value or an InsideRange
        AstNodeExpr* weightExprp;  // Effective weight (range weight scaled by size)
        AstNodeExpr* itemWeightp;  // The item's own weight, in the AstDist
        std::vector<DistPiece> pieces;  // Values of the item
    };

    // Number of bits of a value
    static int bitsOf(uint64_t value) {
        int bits = 0;
        for (; value; value >>= 1) ++bits;
        return bits;
    }

    // A constant of the bucket weight width
    static AstConst* newDistWeightConstp(AstDist* distp, int width, uint64_t value) {
        FileLine* const fl = distp->fileline();
        if (width == VL_QUADSIZE) return new AstConst{fl, AstConst::Unsized64{}, value};
        V3Number num{distp, width, 0};
        num.setQuad(value);
        return new AstConst{fl, num};
    }

    // The size of the := range of item ditemp, of values pieces, by which it weighs: all its
    // values, also those the dist expression cannot take (IEEE 1800-2023 18.5.3), as nullptr if
    // they are those of pieces, or with constant bounds as a constant. A range whose bounds
    // compare in mixed orders keeps the weight of each value it selects, as it may select two
    // runs, or more values than it spans.
    static AstNodeExpr* newDistWholeSizep(const AstDist* distp, const AstDistItem* ditemp,
                                          const std::vector<DistPiece>& pieces, int& bitsr) {
        const AstInsideRange* const irp = VN_CAST(ditemp->rangep(), InsideRange);
        if (ditemp->isWhole() || !irp || pieces.empty() || distp->exprp()->width() > VL_QUADSIZE) {
            return nullptr;
        }
        FileLine* const fl = distp->fileline();
        const bool exprSigned = distp->exprp()->isSigned();
        const bool loSigned = exprSigned && irp->lhsp()->isSigned();
        const bool hiSigned = exprSigned && irp->rhsp()->isSigned();
        const AstConst* const lop = VN_CAST(irp->lhsp(), Const);
        const AstConst* const hip = VN_CAST(irp->rhsp(), Const);
        if (lop && hip && !lop->num().isFourState() && !hip->num().isFourState()) {
            // As newDistPieces: one run of 2^64 values or fewer
            const AstConst* const countp = VN_CAST(pieces.front().countp, Const);
            if (pieces.size() != 1 || !countp) return nullptr;
            const V3Number size = distRangeSize(lop, hip, loSigned, hiSigned);
            const int width = std::max(size.width(), VL_QUADSIZE + 1);
            V3Number count{fl, width, 0};
            count.setQuad(countp->toUQuad());
            if (countp->isZero()) count.setBit(VL_QUADSIZE, 1);
            V3Number wideSize{fl, width, 0};
            wideSize.opAssign(size);
            V3Number more{fl, 1, 0};
            more.opGt(wideSize, count);
            if (!more.isNeqZero()) return nullptr;
            bitsr = size.mostSetBitP1();
            return new AstConst{fl, size};
        }
        // Runtime bounds of up to 64 bits, as newDistPieces, of one order: lo to hi, or no
        // value as the pieces then have none
        if (loSigned != hiSigned || irp->lhsp()->width() > VL_QUADSIZE
            || irp->rhsp()->width() > VL_QUADSIZE) {
            return nullptr;
        }
        bitsr = std::max(irp->lhsp()->width(), irp->rhsp()->width()) + 1;
        return new AstAdd{
            fl, new AstConst{fl, AstConst::WidthedValue{}, bitsr, 1},
            new AstSub{fl, newResized(fl, irp->rhsp()->cloneTreePure(false), bitsr, hiSigned),
                       newResized(fl, irp->lhsp()->cloneTreePure(false), bitsr, loSigned)}};
    }

    // Whether item ditemp is a range with a bound solved with the dist, so of values known only
    // once solved: with ':/' it has the values it is solved with, its membership keeping the
    // value in it; with ':=' it weighs by the values of its bounds before the solve
    static bool isDistSolvedRange(const AstDistItem* ditemp) {
        const AstInsideRange* const irp = VN_CAST(ditemp->rangep(), InsideRange);
        return irp && (distBoundRefsRandVar(irp->lhsp()) || distBoundRefsRandVar(irp->rhsp()));
    }

    // Whether the dist expression has no value in the range of item ditemp, of values pieces,
    // when known only at runtime, else nullptr. Each piece is tested, as their sum, of all 2^64
    // values of a 64-bit expression, wraps to 0. A constant count is never of no value, and the
    // counts of a range are all constant or none (see newDistPieces). None for a range with a
    // bound solved with the dist (see isDistSolvedRange).
    static AstNodeExpr* newDistNoValuep(const AstDistItem* ditemp,
                                        const std::vector<DistPiece>& pieces) {
        if (!VN_IS(ditemp->rangep(), InsideRange) || isDistSolvedRange(ditemp)
            || std::any_of(pieces.begin(), pieces.end(),
                           [](const DistPiece& piece) { return VN_IS(piece.countp, Const); })) {
            return nullptr;
        }
        AstNodeExpr* nonep = nullptr;
        for (const DistPiece& piece : pieces) {
            FileLine* const fl = piece.countp->fileline();
            AstNodeExpr* const zerop
                = new AstEq{fl, piece.countp->cloneTreePure(false),
                            new AstConst{fl, AstConst::WidthedValue{}, piece.countp->width(), 0}};
            nonep = nonep ? new AstLogAnd{fl, nonep, zerop} : zerop;
        }
        return nonep;
    }

    // Non-zero-weight buckets, and in widthr the width of their weights, each the item weight
    // times its range size, and of their sum, below 2^sumBitsr. A sum of up to 64 bits keeps
    // 64-bit weights; a wider one is computed with 64 bits more, so a draw of that many random
    // bits picks a bucket biased by at most 2^-64.
    std::vector<DistBucket> collectDistBuckets(AstDist* const distp, int& widthr, int& sumBitsr) {
        FileLine* const fl = distp->fileline();
        struct Item final {
            AstDistItem* itemp;
            std::vector<DistPiece> pieces;
            // See newDistWholeSizep; owned until the weight is built from it
            AstNodeExpr* wholeSizep;
        };
        std::vector<Item> items;
        int itemBits = 0;
        for (AstDistItem* const ditemp : distp->itemspList()) {
            // A weight is evaluated, not solved, so is checked here
            if (!checkTwoState(ditemp->weightp())) continue;
            const AstConst* const weightp = VN_CAST(ditemp->weightp(), Const);
            if (weightp && weightp->num().isEqZero()) continue;
            std::vector<DistPiece> pieces = newDistPieces(distp, ditemp->rangep());
            int bits = weightp ? weightp->num().mostSetBitP1() : ditemp->weightp()->width();
            // A count wider than 64 bits already counts the values written (newDistPieces)
            const bool wideCount = pieces.size() == 1 && pieces[0].countp->width() > VL_QUADSIZE;
            // Weighs by the item weight alone, not by the size of its range
            const bool perItem = ditemp->isWhole();
            int wholeBits = 0;
            AstNodeExpr* const wholeSizep
                = wideCount || perItem ? nullptr
                                       : newDistWholeSizep(distp, ditemp, pieces, wholeBits);
            if (wideCount) {
                // A count wider than 64 bits, of a constant range of more than 2^64 values, of
                // the bits it needs, or of bounds wider than 64 bits that are not constant: the
                // weights and their sum hold it, also for a weight of the whole range, to which
                // it is added only to be tested for zero
                const AstConst* const countConstp = VN_CAST(pieces[0].countp, Const);
                const int sizeBits
                    = countConstp ? countConstp->num().mostSetBitP1() : pieces[0].countp->width();
                bits = perItem ? std::max(bits, sizeBits) : bits + sizeBits;
            } else if (wholeSizep) {
                bits += wholeBits;
            } else if (!perItem && VN_IS(ditemp->rangep(), InsideRange) && !pieces.empty()) {
                // The bits of the range size, of up to 2^64 values per piece: a constant count
                // of 0 is 2^64 values
                uint64_t sizeHi = 0;
                uint64_t sizeLo = 0;
                bool sized = true;
                for (size_t k = 0; k < pieces.size(); ++k) {
                    const AstConst* const countp = VN_CAST(pieces[k].countp, Const);
                    sized &= countp != nullptr;
                    const uint64_t count = countp ? countp->toUQuad() : 0;
                    sizeHi += (count == 0) + (sizeLo + count < sizeLo);
                    sizeLo += count;
                }
                const int exprWidth = distp->exprp()->width();
                bits += !sized   ? std::min(exprWidth, VL_QUADSIZE) + 1
                        : sizeHi ? VL_QUADSIZE + bitsOf(sizeHi)
                                 : bitsOf(sizeLo);
            }
            itemBits = std::max(itemBits, bits);
            items.push_back({ditemp, std::move(pieces), wholeSizep});
        }
        int sumBits = itemBits;
        while ((1LL << (sumBits - itemBits)) < static_cast<long long>(items.size())) ++sumBits;
        const int width = sumBits <= VL_QUADSIZE ? VL_QUADSIZE : sumBits + VL_QUADSIZE;
        widthr = width;
        sumBitsr = sumBits;
        std::vector<DistBucket> buckets;
        for (Item& item : items) {
            AstDistItem* const ditemp = item.itemp;
            std::vector<DistPiece>& pieces = item.pieces;
            const AstInsideRange* const irp = VN_CAST(ditemp->rangep(), InsideRange);
            AstNodeExpr* weightExprp
                = new AstExtend{fl, ditemp->weightp()->cloneTreePure(false), width};
            const auto addCount = [&](AstNodeExpr* sump, const DistPiece& piece) -> AstNodeExpr* {
                AstNodeExpr* countp = piece.countp->cloneTreePure(false);
                if (width > VL_QUADSIZE) {
                    const AstConst* const constp = VN_CAST(countp, Const);
                    if (constp && constp->isZero()) {
                        // All 2^64 values
                        AstConst* const allp = newDistWeightConstp(distp, width, 0);
                        allp->num().setBit(VL_QUADSIZE, 1);
                        VL_DO_DANGLING(pushDeletep(countp), countp);
                        countp = allp;
                    } else {
                        // Of 64 bits, or of more for more than 2^64 values
                        countp = newResized(fl, countp, width, false);
                    }
                }
                return sump ? new AstAdd{fl, sump, countp} : countp;
            };
            AstNodeExpr* sizep = nullptr;
            for (const DistPiece& piece : pieces) sizep = addCount(sizep, piece);
            if (!sizep) sizep = newDistWeightConstp(distp, width, 0);
            if (pieces.empty()) {
                // No value of the expression is in the range, so it has no weight
                VL_DO_DANGLING(pushDeletep(weightExprp), weightExprp);
                weightExprp = sizep->cloneTreePure(false);
            } else if (item.wholeSizep) {
                // := on a range weights all its values, also those not of the expression
                AstNodeExpr* const wholep = newResized(fl, item.wholeSizep, width, false);
                item.wholeSizep = nullptr;
                weightExprp = new AstMul{fl, weightExprp, wholep};
                // But none if the expression has no value in the range, for a range with a
                // bound solved with the dist as its bounds had before the solve
                AstNodeExpr* const nonep
                    = !isDistSolvedRange(ditemp) ? newDistNoValuep(ditemp, pieces)
                      : VN_IS(sizep, Const)      ? nullptr
                                                 : new AstEq{fl, sizep->cloneTreePure(false),
                                                        newDistWeightConstp(distp, width, 0)};
                if (nonep) {
                    weightExprp = new AstCond{fl, nonep, newDistWeightConstp(distp, width, 0),
                                              weightExprp};
                }
            } else if (!ditemp->isWhole() && irp) {
                // := on a range weights every element, so scale by the range size.
                weightExprp = new AstMul{fl, weightExprp, sizep->cloneTreePure(false)};
            } else if (AstNodeExpr* const nonep = newDistNoValuep(ditemp, pieces)) {
                weightExprp
                    = new AstCond{fl, nonep, newDistWeightConstp(distp, width, 0), weightExprp};
            }
            VL_DO_DANGLING(pushDeletep(sizep), sizep);
            buckets.push_back({ditemp->rangep(), weightExprp, ditemp->weightp(), pieces});
        }
        return buckets;
    }

    // Membership test for one bucket: a range comparison or an equality.
    static AstNodeExpr* newDistMembershipTerm(AstDist* distp, AstNodeExpr* rangep) {
        if (const AstInsideRange* const irp = VN_CAST(rangep, InsideRange)) {
            return newDistRangeMembership(distp, irp);
        }
        return newDistCompare(distp->fileline(), VNType::Eq, distp->exprp(), rangep);
    }

    // Whether the dist value is in a range with a nonzero weight
    static AstNodeExpr* newDistMembershipp(AstDist* distp,
                                           const std::vector<DistBucket>& buckets) {
        // IEEE 1800-2023 18.5.3: values outside the set never appear, and a weight of zero is
        // a constraint, also when it is only known at runtime (or solved, if it is random).
        FileLine* const fl = distp->fileline();
        AstNodeExpr* unionExprp = nullptr;
        for (const auto& bucket : buckets) {
            AstNodeExpr* memberp = newDistMembershipTerm(distp, bucket.rangep);
            if (!VN_IS(bucket.itemWeightp, Const)) {
                AstNodeExpr* const weightp = bucket.itemWeightp->cloneTreePure(false);
                AstNeq* const nzp = new AstNeq{
                    fl, weightp, new AstConst{fl, AstConst::WidthedValue{}, weightp->width(), 0}};
                nzp->user1(true);
                memberp = new AstLogAnd{fl, memberp, nzp};
                memberp->user1(true);
            }
            if (!unionExprp) {
                unionExprp = memberp;
            } else {
                unionExprp = new AstLogOr{fl, memberp, unionExprp};
                unionExprp->user1(true);
            }
        }
        return unionExprp;
    }

    // Gate junction with constants folded and identical terms merged.
    AstNodeExpr* newGateJoin(FileLine* fl, AstNodeExpr* ap, AstNodeExpr* bp, bool isAnd) {
        if (ap->sameTree(bp)) {
            VL_DO_DANGLING(pushDeletep(bp), bp);
            return ap;
        }
        if (VN_IS(bp, Const)) std::swap(ap, bp);
        if (VN_IS(ap, Const)) {
            const bool constWins = VN_AS(ap, Const)->isZero() == isAnd;
            if (!constWins) std::swap(ap, bp);
            VL_DO_DANGLING(pushDeletep(bp), bp);
            return ap;
        }
        if (isAnd) return new AstLogAnd{fl, ap, bp};
        return new AstLogOr{fl, ap, bp};
    }
    AstNodeExpr* newGateOr(FileLine* fl, AstNodeExpr* ap, AstNodeExpr* bp) {
        return newGateJoin(fl, ap, bp, false);
    }
    AstNodeExpr* newGateAnd(FileLine* fl, AstNodeExpr* ap, AstNodeExpr* bp) {
        return newGateJoin(fl, ap, bp, true);
    }

    // The rand_mode bit of varp: static class var, owner object's array via the
    // member select, or this object's array.
    AstNodeExpr* newModeBitRead(AstVar* varp, const AstMemberRef* memberRefp, AstVar* randModeVarp,
                                FileLine* fl) {
        AstNodeExpr* arrayp = nullptr;
        if (varp->lifetime().isStatic()) {
            AstClass* const ownerp = VN_CAST(varp->user2p(), Class);
            UASSERT_OBJ(ownerp, varp, "usesMode static var without an owning class");
            AstVar* const smodep = getStaticRandModeVar(ownerp);
            UASSERT_OBJ(smodep, varp, "usesMode static var without a static rand-mode array");
            arrayp = new AstVarRef{fl, VN_AS(smodep->user2p(), NodeModule), smodep, VAccess::READ};
        } else if (memberRefp) {
            AstVar* const memberModep
                = RandModeVars::randModeVarp(VN_AS(varp->user2p(), NodeModule));
            UASSERT_OBJ(memberModep, varp, "usesMode member without a class rand-mode array");
            arrayp = new AstMemberRef{fl, memberRefp->fromp()->cloneTreePure(false), memberModep};
        } else {
            UASSERT_OBJ(randModeVarp, varp, "rand_mode variable without a class mode array");
            arrayp = new AstVarRef{fl, VN_AS(randModeVarp->user2p(), NodeModule), randModeVarp,
                                   VAccess::READ};
        }
        const RandomizeMode rmode = {.asUQuad = varp->user1()};
        AstDynArraySel* const atp = new AstDynArraySel{fl, arrayp, new AstConst{fl, rmode.index}};
        atp->dtypeSetUInt32();
        return atp;
    }

    // The rand_mode bit of one variable access, or a constant when it has none.
    // A non-rand value can never be re-drawn; a non-rand owner level is skipped.
    AstNodeExpr* newVarGate(AstVar* varp, const AstMemberRef* memberRefp, bool ownerLevel,
                            AstVar* randModeVarp, FileLine* fl) {
        if (!isSolvedVar(varp)) return new AstConst{fl, AstConst::BitTrue{}, ownerLevel};
        const RandomizeMode rmode = {.asUQuad = varp->user1()};
        if (!rmode.usesMode) return new AstConst{fl, AstConst::BitTrue{}};
        return newModeBitRead(varp, memberRefp, randModeVarp, fl);
    }

    // Change bit of one variable access, ANDed level by level down the
    // member-select owner path.
    AstNodeExpr* newAccessGate(const AstNode* nodep, bool ownerLevel, AstVar* randModeVarp,
                               FileLine* fl) {
        if (const AstMemberRef* const memberRefp = VN_CAST(nodep, MemberRef)) {
            return newGateAnd(
                fl, newVarGate(memberRefp->varp(), memberRefp, ownerLevel, randModeVarp, fl),
                newAccessGate(memberRefp->fromp(), true, randModeVarp, fl));
        }
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            return newVarGate(refp->varp(), nullptr, ownerLevel, randModeVarp, fl);
        }
        if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            return newAccessGate(selp->fromp(), true, randModeVarp, fl);
        }
        if (distBoundRefsModeVar(nodep)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: 'rand_mode' on a variable used inside this form of"
                          " 'dist' expression");
        }
        return new AstConst{fl, AstConst::BitTrue{}};
    }

    // Gate of one dist expression node: nonzero while its value can still be
    // freshly drawn. Constant when no runtime rand_mode bit is involved.
    AstNodeExpr* newDistGate(const AstNode* nodep, AstVar* randModeVarp, FileLine* fl) {
        if (VN_IS(nodep, NodeVarRef) || VN_IS(nodep, MemberRef)) {
            return newAccessGate(nodep, false, randModeVarp, fl);
        }
        // A selection is drawn through its base; the index never gates.
        if (const AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            return newDistGate(selp->fromp(), randModeVarp, fl);
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            return newDistGate(selp->fromp(), randModeVarp, fl);
        }
        if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
            return newDistGate(selp->fromp(), randModeVarp, fl);
        }
        // A conditional re-draws through an active selector or the selected arm.
        if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            AstNodeExpr* const thenGatep = newDistGate(condp->thenp(), randModeVarp, fl);
            AstNodeExpr* const elseGatep = newDistGate(condp->elsep(), randModeVarp, fl);
            AstNodeExpr* armGatep = thenGatep;
            if (thenGatep->sameTree(elseGatep)) {
                VL_DO_DANGLING(pushDeletep(elseGatep), elseGatep);
            } else {
                armGatep
                    = new AstCond{fl, condp->condp()->cloneTreePure(false), thenGatep, elseGatep};
            }
            return newGateOr(fl, newDistGate(condp->condp(), randModeVarp, fl), armGatep);
        }
        if (const AstNodeUniop* const uopp = VN_CAST(nodep, NodeUniop)) {
            return newDistGate(uopp->lhsp(), randModeVarp, fl);
        }
        if (const AstNodeBiop* const bopp = VN_CAST(nodep, NodeBiop)) {
            return newGateOr(fl, newDistGate(bopp->lhsp(), randModeVarp, fl),
                             newDistGate(bopp->rhsp(), randModeVarp, fl));
        }
        if (distBoundRefsModeVar(nodep)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: 'rand_mode' on a variable used inside this form of"
                          " 'dist' expression");
        }
        // Constants and remaining forms re-draw only if a rand var is inside.
        return new AstConst{fl, AstConst::BitTrue{}, distBoundRefsRandVar(nodep)};
    }

    // Weighted chain, gated on the dist value still being drawable; nullptr if it never is.
    AstNodeConstraintItem* gateFrozenDist(AstNodeConstraintItem* chainp, AstDist* distp,
                                          AstVar* randModeVarp) {
        // Once frozen, the hard membership alone constrains the value
        FileLine* const fl = distp->fileline();
        AstNodeExpr* gatep = newDistGate(distp->exprp(), randModeVarp, fl);
        if (VN_IS(gatep, Const)) {
            const bool drawable = !VN_AS(gatep, Const)->isZero();
            VL_DO_DANGLING(pushDeletep(gatep), gatep);
            if (drawable) return chainp;
            VL_DO_DANGLING(pushDeletep(chainp), chainp);
            return nullptr;
        }
        // A constraint 'if' condition is boolean, and the gate may be a wider mode word
        return new AstConstraintIf{fl, new AstRedOr{fl, gatep}, chainp, nullptr};
    }

    // A dist draw below a count of up to 2^this takes 64 random bits, see newRandBelow
    static constexpr int DIST_DRAW_NARROW_BITS = 32;

    // A random value below the 64-bit count countp, of at most 2^maxBits: 64 random bits
    // modulo a count known to be at most 2^DIST_DRAW_NARROW_BITS, or a constant power of two,
    // else a call of VL_RANDOM_BELOW_Q in that place, which does the same for such a count
    // and takes 128 random bits modulo another, so a count near 2^64 is not picked mostly
    // from its low values.
    static AstNodeExpr* newRandBelow(FileLine* const fl, const int maxBits, AstNodeExpr* countp) {
        // Folded now, as it would be later, so that a count folding to a constant, as of a
        // range whose bounds are the same, is known as one; one with x bits is an error
        // reported later, so is left as it is
        AstNodeExpr* const foldedp = V3Const::constifyEdit(countp->cloneTreePure(false));
        const AstConst* countConstp = VN_CAST(foldedp, Const);
        if (countConstp && !countConstp->num().isFourState()) {
            VL_DO_DANGLING(countp->deleteTree(), countp);
            countp = foldedp;
        } else {
            countConstp = nullptr;
            VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
        }
        const uint64_t count = countConstp ? countConstp->toUQuad() : 0;
        if (maxBits <= DIST_DRAW_NARROW_BITS
            || (countConstp
                && (count <= (1ULL << DIST_DRAW_NARROW_BITS) || (count & (count - 1)) == 0))) {
            AstNodeExpr* const randp = new AstRand{fl, nullptr, false};
            randp->dtypeSetUInt64();
            return new AstModDiv{fl, randp, countp};
        }
        // Impure, as an AstRand is: a draw changes the random state
        AstCExpr* const callp = new AstCExpr{fl, "VL_RANDOM_BELOW_Q(", VL_QUADSIZE};
        callp->add(countp);
        callp->add(")");
        return callp;
    }

    // A value of a piece: its first value and a random offset among its values
    AstNodeExpr* newPieceValue(AstDist* distp, const DistPiece& piece) {
        FileLine* const fl = distp->fileline();
        const int distWidth = distp->exprp()->width();
        const int countWidth = piece.countp->width();
        AstNodeExpr* offsetp = new AstRand{fl, nullptr, false};
        if (countWidth > VL_QUADSIZE) {
            // A count of more than 64 bits, of more than 2^64 values or of bounds not constant
            // (see newDistRangeSize): drawn with 64 bits more than the count, the offset is
            // biased by at most 2^-64, and is less than the count, so it fits the expression
            // width
            const int randWidth = countWidth + VL_QUADSIZE;
            offsetp->dtypep(offsetp->findBitDType(randWidth, randWidth, VSigning::UNSIGNED));
            offsetp = new AstModDiv{
                fl, offsetp, new AstExtend{fl, piece.countp->cloneTreePure(false), randWidth}};
            offsetp = newResized(fl, offsetp, distWidth, false);
        } else if (VN_IS(piece.countp, Const) && VN_AS(piece.countp, Const)->isZero()) {
            // All 2^64 values, any random value is in the range
            offsetp->dtypeSetUInt64();
        } else {
            VL_DO_DANGLING(pushDeletep(offsetp), offsetp);
            offsetp = newRandBelow(fl, distWidth, piece.countp->cloneTreePure(false));
        }
        // Evaluate the offset once before wide expansion can duplicate operands.
        // A C cast is only to a basic C type; a wider result needs zero extension.
        if (distWidth > VL_QUADSIZE) {
            const bool wideOffset = countWidth > VL_QUADSIZE;
            AstVar* const offsetVarp = new AstVar{
                fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vdist_offset"),
                wideOffset ? distp->findBitDType(distWidth, distWidth, VSigning::UNSIGNED)
                           : distp->findUInt64DType()};
            offsetVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            AstBegin* const blockp
                = new AstBegin{fl, m_uniqueNames.get("__Vdist_offset_block"), nullptr, true};
            blockp->addDeclsp(offsetVarp);
            blockp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, offsetVarp, VAccess::WRITE}, offsetp});
            AstNodeExpr* const readp = new AstVarRef{fl, offsetVarp, VAccess::READ};
            offsetp = new AstExprStmt{fl, blockp,
                                      wideOffset ? readp : new AstExtend{fl, readp, distWidth}};
        } else {
            offsetp = new AstCCast{fl, offsetp, distWidth};
        }
        return new AstAdd{fl, piece.firstp->cloneTreePure(false), offsetp};
    }

    // Soft pick of a value uniformly among the pieces of a range: a piece by its share of
    // the values, then a value within it, from independent draws
    AstNodeExpr* newUniformRangePick(AstDist* distp, const std::vector<DistPiece>& pieces,
                                     bool recordPick) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* const distExprCopyp = distp->exprp()->cloneTreePure(false);
        AstNodeExpr* valuep = newPieceValue(distp, pieces.front());
        if (pieces.size() > 1) {
            const auto newRandp = [fl]() {
                AstNodeExpr* const randp = new AstRand{fl, nullptr, false};
                randp->dtypeSetUInt64();
                return randp;
            };
            const auto newTotalp = [&]() {
                return new AstAdd{fl, pieces[0].countp->cloneTreePure(false),
                                  pieces[1].countp->cloneTreePure(false)};
            };
            // A count may be constant
            FileLine* const countFl = new FileLine{fl};
            countFl->modifyWarnOff(V3ErrorCode::UNSIGNED, true);
            countFl->modifyWarnOff(V3ErrorCode::CMPCONST, true);
            // A draw below the values of both pieces, of all 64 random bits for 2^64 values,
            // whose count wraps to 0 in 64 bits
            AstNodeExpr* const drawp = new AstCond{
                fl, new AstEq{countFl, newTotalp(), new AstConst{fl, AstConst::Unsized64{}, 0}},
                newRandp(), newRandBelow(fl, distp->exprp()->width(), newTotalp())};
            valuep = new AstCond{fl,
                                 new AstLt{countFl, drawp, pieces[0].countp->cloneTreePure(false)},
                                 valuep, newPieceValue(distp, pieces[1])};
        }
        const auto fastIt = m_fastDistGens.find(distp);
        if (recordPick && fastIt != m_fastDistGens.end()) {
            // Record at the original RHS evaluation point, not hoisted across a
            // mode/condition/solve round. The solver fallback sees the same value.
            AstVar* const pickVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vdist_pick"),
                             distp->exprp()->dtypep()};
            pickVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            pickVarp->isInternal(true);
            AstBegin* const blockp
                = new AstBegin{fl, m_uniqueNames.get("__Vdist_pick_block"), nullptr, true};
            blockp->addDeclsp(pickVarp);
            blockp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, pickVarp, VAccess::WRITE}, valuep});
            AstVar* const genp = fastIt->second;
            AstCMethodHard* const recordp = new AstCMethodHard{
                fl,
                new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
                VCMethod::RANDOMIZER_FAST_DIST_PICK};
            AstNodeExpr* const targetp = distp->exprp()->cloneTreePure(false);
            if (AstVarRef* const refp = VN_CAST(targetp, VarRef)) refp->access(VAccess::READWRITE);
            if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef))
                refp->access(VAccess::READWRITE);
            recordp->addPinsp(targetp);
            recordp->addPinsp(new AstVarRef{fl, pickVarp, VAccess::READ});
            recordp->dtypeSetVoid();
            blockp->addStmtsp(recordp->makeStmt());
            valuep = new AstExprStmt{fl, blockp, new AstVarRef{fl, pickVarp, VAccess::READ}};
        }
        AstNodeExpr* const eqp = new AstEq{fl, distExprCopyp, valuep};
        eqp->user1(true);
        return eqp;
    }

    // Soft weighted bucket chain: select a bucket by bucketVar against cumulative weights.
    // A range bucket gives a value picked in the range, or with 'pick' false the whole range.
    // Of a soft dist, 'softDist', the chain is removed by a disable soft of its variables.
    AstConstraintExpr* buildWeightedBucketChain(AstDist* distp,
                                                const std::vector<DistBucket>& buckets,
                                                AstVar* bucketVarp,
                                                const std::vector<AstNodeExpr*>& cumSums,
                                                bool pick, bool softDist) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* chainp = nullptr;
        for (int i = static_cast<int>(buckets.size()) - 1; i >= 0; --i) {
            AstNodeExpr* constraintExprp;
            const AstInsideRange* const irp = VN_CAST(buckets[i].rangep, InsideRange);
            if (irp
                && (!pick || distBoundRefsRandVar(irp->lhsp()) || distBoundRefsRandVar(irp->rhsp())
                    || buckets[i].pieces.empty())) {
                constraintExprp = newDistRangeMembership(distp, irp);
            } else if (irp) {
                constraintExprp
                    = newUniformRangePick(distp, buckets[i].pieces, buckets.size() == 1);
            } else {
                constraintExprp
                    = newDistCompare(fl, VNType::Eq, distp->exprp(), buckets[i].rangep);
            }
            if (!chainp) {
                chainp = constraintExprp;
            } else {
                AstNodeExpr* const condp
                    = new AstLte{fl, new AstVarRef{fl, bucketVarp, VAccess::READ}, cumSums[i]};
                condp->user1(true);
                chainp = new AstCond{fl, condp, constraintExprp, chainp};
                chainp->user1(true);
            }
        }
        AstConstraintExpr* const chainExprp = new AstConstraintExpr{fl, chainp};
        chainExprp->isSoft(true);
        chainExprp->isDistPick(true);
        chainExprp->isSoftDistPick(softDist);
        return chainExprp;
    }

    // Whether nodep is state, known when the constraints are set up, so evaluated there
    static bool isDistState(AstNode* const nodep) {
        return !nodep->exists([](const AstVarRef* const refp) {
            return refp->varp()->isRandSizeVar();
        }) && !FastConstraintBuilder::checkedReceiver(nodep)
               && FastConstraintBuilder::stateExpression(nodep);
    }
    // Whether a dist expression is one solver term of solved variables, which the runtime
    // compares with a value it draws: variables, elements at state indices and selects at
    // state positions, and operators formatted once, not a term per element or bit
    bool isIndependentDistTarget(AstNodeExpr* const nodep) const {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            AstVar* const varp = refp->varp();
            if (varp->isRandSizeVar()) return false;
            if (!refp->user1()) return !isSolvedVar(varp);
            return isSolvedVar(varp) && !varp->rand().isRandC() && !m_elemModes.hasModes(varp);
        }
        if (AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
            return (VN_IS(selp, ArraySel) || VN_IS(selp, AssocSel) || VN_IS(selp, DynArraySel)
                    || VN_IS(selp, QueueSel))
                   && isDistState(selp->bitp()) && isIndependentDistTarget(selp->fromp());
        }
        if (AstSel* const selp = VN_CAST(nodep, Sel)) {
            return isDistState(selp->lsbp()) && isIndependentDistTarget(selp->fromp());
        }
        if (VN_IS(nodep, Extend) || VN_IS(nodep, ExtendS) || VN_IS(nodep, LogNot)
            || VN_IS(nodep, Negate) || VN_IS(nodep, Not) || VN_IS(nodep, RedAnd)
            || VN_IS(nodep, RedOr)) {
            return isIndependentDistTarget(VN_AS(nodep, NodeUniop)->lhsp());
        }
        if (VN_IS(nodep, Add) || VN_IS(nodep, And) || VN_IS(nodep, Concat) || VN_IS(nodep, Div)
            || VN_IS(nodep, DivS) || VN_IS(nodep, Eq) || VN_IS(nodep, Gt) || VN_IS(nodep, Gte)
            || VN_IS(nodep, GteS) || VN_IS(nodep, GtS) || VN_IS(nodep, LogAnd)
            || VN_IS(nodep, LogOr) || VN_IS(nodep, Lt) || VN_IS(nodep, Lte) || VN_IS(nodep, LteS)
            || VN_IS(nodep, LtS) || VN_IS(nodep, ModDiv) || VN_IS(nodep, ModDivS)
            || VN_IS(nodep, Mul) || VN_IS(nodep, MulS) || VN_IS(nodep, Neq) || VN_IS(nodep, Or)
            || VN_IS(nodep, ShiftL) || VN_IS(nodep, ShiftR) || VN_IS(nodep, ShiftRS)
            || VN_IS(nodep, Sub) || VN_IS(nodep, Xor)) {
            const AstNodeBiop* const opp = VN_AS(nodep, NodeBiop);
            // Whole-array equality is a term per element, not one operator
            return opp->lhsp()->dtypep()->skipRefp()->isIntegralOrPacked()
                   && opp->rhsp()->dtypep()->skipRefp()->isIntegralOrPacked()
                   && isIndependentDistTarget(opp->lhsp()) && isIndependentDistTarget(opp->rhsp());
        }
        return VN_IS(nodep, Const);
    }
    // Lower an independent dist, of an expression the runtime draws (isIndependentDistTarget),
    // and of weights, bounds and guards that are state, in place: it keeps the constraint
    // that its value is of an item of nonzero weight, and registers the buckets the runtime
    // draws by weight against the solver, with the values of each (VlRandomizerState::
    // solveDist). The registration is formatted with the constraint, so under its guards,
    // and once per element in a foreach. False to lower it to a weighted bucket draw.
    bool lowerIndependentDist(AstDist* const distp, const bool allow, AstVar* const randModeVarp,
                              AstVar* const genp) {
        static constexpr int maxBits = 1024;  // Of the expression, a bound or a weight
        static constexpr size_t maxItems = 341;  // Items, each registered at runtime
        if (!allow || m_fastDistGens.count(distp)) return false;
        AstNodeExpr* const exprp = distp->exprp();
        if (!exprp->user1() || exprp->width() > maxBits || !isIndependentDistTarget(exprp)) {
            return false;
        }
        size_t items = 0;
        for (AstDistItem* const itemp : distp->itemspList()) {
            if (++items > maxItems || itemp->rangep()->width() > maxBits
                || itemp->weightp()->width() > maxBits || !isDistState(itemp->weightp())
                || !isDistState(itemp->rangep())) {
                return false;
            }
        }
        FileLine* const fl = distp->fileline();
        AstNodeExpr* const gatep = newDistGate(exprp, randModeVarp, fl);
        // A value that is never drawn has only its membership
        if (VN_IS(gatep, Const) && VN_AS(gatep, Const)->isZero()) {
            VL_DO_DANGLING(pushDeletep(gatep), gatep);
            return false;
        }
        int width;
        int sumBits;  // Not needed: the runtime draws below the total exactly (solveDist)
        std::vector<DistBucket> buckets = collectDistBuckets(distp, width, sumBits);
        // A bucket of no value of the expression has no weight
        const auto drawnEnd = std::remove_if(buckets.begin(), buckets.end(), [&](DistBucket& b) {
            if (!b.pieces.empty()) return false;
            VL_DO_DANGLING(pushDeletep(b.weightExprp), b.weightExprp);
            return true;
        });
        buckets.erase(drawnEnd, buckets.end());
        if (buckets.empty()) {
            VL_DO_DANGLING(pushDeletep(gatep), gatep);
            return false;
        }
        AstNodeModule* const genModp = VN_AS(genp->user2p(), NodeModule);
        const auto newCallp = [&](VCMethod method, AstNodeExpr* argp) {
            AstCMethodHard* const callp = new AstCMethodHard{
                fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE}, method, argp};
            callp->dtypeSetVoid();
            return callp;
        };
        // Each bucket with its values, one or two pieces (see newDistPieces), the second empty
        // if absent, registered after the dist (see visit(AstDist*)) to follow it
        AstNodeStmt* drawsp = nullptr;
        for (DistBucket& bucket : buckets) {
            UASSERT_OBJ(bucket.pieces.size() <= 2, distp, "Dist bucket of over two pieces");
            AstCMethodHard* const callp
                = newCallp(VCMethod::RANDOMIZER_DIST_BUCKET, bucket.weightExprp);
            for (DistPiece& piece : bucket.pieces) {
                AstNodeExpr* countp = piece.countp;
                const AstConst* const constp = VN_CAST(countp, Const);
                if (constp && constp->isZero()) {
                    // All 2^64 values, see newDistPieces
                    V3Number all{fl, VL_QUADSIZE + 1, 0};
                    all.setBit(VL_QUADSIZE, 1);
                    VL_DO_DANGLING(pushDeletep(countp), countp);
                    countp = new AstConst{fl, all};
                }
                callp->addPinsp(piece.firstp);
                callp->addPinsp(countp);
            }
            if (bucket.pieces.size() == 1) {
                callp->addPinsp(new AstConst{fl, AstConst::WidthedValue{}, exprp->width(), 0});
                callp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 0});
            }
            drawsp = AstNode::addNext(drawsp, callp->makeStmt());
        }
        if (VN_IS(gatep, Const)) {
            VL_DO_DANGLING(pushDeletep(gatep), gatep);
        } else {
            // A constraint 'if' condition is boolean, and the gate may be a wider mode word
            drawsp = new AstIf{fl, new AstRedOr{fl, gatep}, drawsp};
        }
        distp->addDrawsp(drawsp);
        distp->membershipp(newDistMembershipp(distp, buckets));
        V3Stats::addStatSum("Constraint DIST, Independent sites", 1);
        return true;
    }

    // Replace AstDist with weighted bucket selection via AstConstraintIf chain.
    // Supports both constant and variable weight expressions. An independent dist, in items
    // allowIndependent allows, is kept, see lowerIndependentDist.
    void lowerDistConstraints(AstNodeFTask* taskp, AstNodeConstraintItem* constrItemsp,
                              AstVar* randModeVarp, AstVar* genp, bool allowIndependent,
                              AstConstraintForeach* foreachp = nullptr) {
        // When inside a foreach, bucket preamble stmts are stored in foreachp->user3p()
        // (as a linked list) so visit(AstConstraintForeach*) can inject them into the
        // real AstForeach body. Recursive branches share and append to the same list. The
        // variables are always declared in taskp, assigned before use in each iteration.
        auto addStmt = [&](AstNodeStmt* nodep) {
            if (foreachp) {
                foreachp->user3p(AstNode::addNext(foreachp->user3p(), nodep));
            } else {
                taskp->addStmtsp(nodep);
            }
        };

        for (AstNodeConstraintItem* const itemp : VNList<AstNodeConstraintItem>{constrItemsp}) {
            // dist can appear inside an if/else or foreach constraint.
            if (AstConstraintIf* const cifp = VN_CAST(itemp, ConstraintIf)) {
                // A guard known at setup formats only the items in force
                const bool independent = allowIndependent && isDistState(cifp->condp());
                lowerDistConstraints(taskp, cifp->thensp(), randModeVarp, genp, independent,
                                     foreachp);
                if (cifp->elsesp()) {
                    lowerDistConstraints(taskp, cifp->elsesp(), randModeVarp, genp, independent,
                                         foreachp);
                }
                continue;
            }
            if (AstConstraintForeach* const cfep = VN_CAST(itemp, ConstraintForeach)) {
                lowerDistConstraints(taskp, cfep->bodyp(), randModeVarp, genp, allowIndependent,
                                     cfep);
                continue;
            }

            AstConstraintExpr* const constrExprp = VN_CAST(itemp, ConstraintExpr);
            if (!constrExprp) continue;

            // `cond -> x dist {...}` parses as ConstraintExpr(LogIf(cond, Dist)).
            // This pass only scans ConstraintExpr/If/Foreach for Dist, so lift the
            // LogIf chain into nested ConstraintIf first. Chains like
            // `a -> b -> dist` nest accordingly.
            if (AstLogIf* const topLogIfp = VN_CAST(constrExprp->exprp(), LogIf)) {
                AstNode* chainEndp = topLogIfp->rhsp();
                while (AstLogIf* const innerp = VN_CAST(chainEndp, LogIf)) {
                    chainEndp = innerp->rhsp();
                }
                if (AstDist* const distp = VN_CAST(chainEndp, Dist)) {
                    bool independent = allowIndependent;
                    for (AstLogIf* guardp = topLogIfp; independent && guardp;
                         guardp = VN_CAST(guardp->rhsp(), LogIf)) {
                        independent = isDistState(guardp->lhsp());
                    }
                    if (lowerIndependentDist(distp, independent, randModeVarp, genp)) continue;
                    AstConstraintIf* const liftedp = liftLogIfChainToConstraintIf(topLogIfp);
                    constrExprp->replaceWith(liftedp);
                    VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
                    lowerDistConstraints(taskp, liftedp->thensp(), randModeVarp, genp, false,
                                         foreachp);
                    continue;
                }
            }

            AstDist* const distp = VN_CAST(constrExprp->exprp(), Dist);
            if (!distp || lowerIndependentDist(distp, allowIndependent, randModeVarp, genp)) {
                continue;
            }

            FileLine* const fl = distp->fileline();

            int width;
            int sumBits;  // The total weight is below 2^sumBits
            std::vector<DistBucket> buckets = collectDistBuckets(distp, width, sumBits);
            // Weights, their sums and the bucket drawn: 64-bit, or wider (collectDistBuckets)
            const auto setWidth = [&](AstNode* nodep) {
                if (width == VL_QUADSIZE) {
                    nodep->dtypeSetUInt64();
                } else {
                    nodep->dtypep(nodep->findBitDType(width, width, VSigning::UNSIGNED));
                }
            };

            if (buckets.empty()) {
                // No item has a weight, or a value of the expression: no value is a member
                // (IEEE 1800-2023 18.5.3), as for weights zero only at runtime
                AstConstraintExpr* const falsep
                    = new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitFalse{}}};
                falsep->isSoft(constrExprp->isSoft());
                constrExprp->replaceWith(falsep);
                VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
                continue;
            }

            // The dist value is in a range with a nonzero weight
            AstConstraintExpr* const membershipp
                = new AstConstraintExpr{distp->fileline(), newDistMembershipp(distp, buckets)};
            // A soft dist's membership is a soft constraint, as the dist (IEEE 1800-2023 18.5.13)
            const bool softDist = constrExprp->isSoft();
            membershipp->isSoft(softDist);

            // Build totalWeight expression: w[0] + w[1] + ... + w[N-1]
            AstNodeExpr* totalWeightExprp = nullptr;
            for (auto& bucket : buckets) {
                if (!totalWeightExprp) {
                    totalWeightExprp = bucket.weightExprp->cloneTreePure(false);
                } else {
                    totalWeightExprp = new AstAdd{fl, totalWeightExprp,
                                                  bucket.weightExprp->cloneTreePure(false)};
                    setWidth(totalWeightExprp);
                }
            }

            // Store totalWeight in temp var (evaluated once, used twice)
            const int distId = m_distNum++;
            const std::string totalName = "__Vdist_total" + cvtToStr(distId);
            AstVar* const totalVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, totalName, taskp->findUInt64DType()};
            setWidth(totalVarp);
            totalVarp->noSubst(true);
            totalVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            totalVarp->funcLocal(true);
            totalVarp->isInternal(true);
            taskp->addDeclsp(totalVarp);
            addStmt(
                new AstAssign{fl, new AstVarRef{fl, totalVarp, VAccess::WRITE}, totalWeightExprp});

            // bucketVar = (random % totalWeight) + 1, see newRandBelow
            const std::string bucketName = "__Vdist_bucket" + cvtToStr(distId);
            AstVar* const bucketVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, bucketName, taskp->findUInt64DType()};
            setWidth(bucketVarp);
            bucketVarp->noSubst(true);
            bucketVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            bucketVarp->funcLocal(true);
            bucketVarp->isInternal(true);
            taskp->addDeclsp(bucketVarp);

            // A single bucket is the unconditional default, reading no bucket, so it draws none
            if (buckets.size() > 1) {
                AstNodeExpr* drawp;
                if (width == VL_QUADSIZE) {
                    drawp = newRandBelow(fl, sumBits, new AstVarRef{fl, totalVarp, VAccess::READ});
                } else {
                    AstNodeExpr* const randp = new AstRand{fl, nullptr, false};
                    setWidth(randp);
                    drawp = new AstModDiv{fl, randp, new AstVarRef{fl, totalVarp, VAccess::READ}};
                }
                addStmt(
                    new AstAssign{fl, new AstVarRef{fl, bucketVarp, VAccess::WRITE},
                                  new AstAdd{fl, newDistWeightConstp(distp, width, 1), drawp}});
            }

            // Build cumulative sum expressions forward: cumSum[i] = w[0]+...+w[i]
            std::vector<AstNodeExpr*> cumSums;
            AstNodeExpr* runningSump = nullptr;
            for (size_t i = 0; i < buckets.size(); ++i) {
                if (!runningSump) {
                    runningSump = buckets[i].weightExprp->cloneTreePure(false);
                } else {
                    runningSump = new AstAdd{fl, runningSump,
                                             buckets[i].weightExprp->cloneTreePure(false)};
                    setWidth(runningSump);
                }
                cumSums.push_back(runningSump->cloneTreePure(true));
            }

            // IEEE 1800-2023 18.5.3 weighs a range by all its values, also those other
            // constraints exclude, so a picked value they exclude must not lose its range's
            // weight: the whole range drawn is a pick of lower priority. Only needed among
            // several items, one of them a range.
            AstNodeConstraintItem* rangeChainp = nullptr;
            if (buckets.size() > 1
                && std::any_of(buckets.begin(), buckets.end(), [](const DistBucket& bucket) {
                       return VN_IS(bucket.rangep, InsideRange);
                   })) {
                std::vector<AstNodeExpr*> rangeCumSums(cumSums.size());
                std::transform(cumSums.begin(), cumSums.end(), rangeCumSums.begin(),
                               [](AstNodeExpr* sump) { return sump->cloneTreePure(false); });
                rangeChainp = buildWeightedBucketChain(distp, buckets, bucketVarp, rangeCumSums,
                                                       false, softDist);
                pushDeletep(rangeCumSums.back());  // Unused, as the last of cumSums
                rangeChainp = gateFrozenDist(rangeChainp, distp, randModeVarp);
            }
            AstNodeConstraintItem* chainp
                = buildWeightedBucketChain(distp, buckets, bucketVarp, cumSums, true, softDist);

            chainp = gateFrozenDist(chainp, distp, randModeVarp);

            // Hard membership precedes the soft bucket chains in the constraint list, the range
            // chain before the picked one, which has the higher priority of the two
            m_fastDistGens.erase(distp);  // The original dist is deleted with its expression
            constrExprp->replaceWith(membershipp);
            VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
            if (chainp) membershipp->addNextHere(chainp);
            if (rangeChainp) membershipp->addNextHere(rangeChainp);

            // Clean up nodes used only as clone templates (never inserted into tree)
            for (auto& bucket : buckets) {
                VL_DO_DANGLING(pushDeletep(bucket.weightExprp), bucket.weightExprp);
                for (DistPiece& piece : bucket.pieces) deletePiece(piece);
            }
            VL_DO_DANGLING(pushDeletep(runningSump), runningSump);
            // Last cumSum is unused (last bucket is unconditional default)
            pushDeletep(cumSums.back());
        }
    }

    // Clone a list of constraint items with the dist preambles of their foreach items
    static AstNode* cloneWithDistPreambles(AstNode* const nodep) {
        // The preambles are off-tree, so are cloned separately. Their references to the loop
        // indices, also of enclosing loops, are moved to the indices of the cloned loops. The
        // dist variables they assign are declared in the function, shared by both.
        AstNode* const clonep = nodep->cloneTree(true);
        std::unordered_map<const AstVar*, AstVar*> idxVarps;  // Index var -> its clone
        // Each foreach with a preamble, and its clone
        std::vector<std::pair<AstConstraintForeach*, AstConstraintForeach*>> withPreambleps;
        nodep->foreachAndNext([&](AstConstraintForeach* const foreachp) {
            AstConstraintForeach* const clonedForeachp = foreachp->clonep();
            AstNode* clonedElemp = clonedForeachp->headerp()->elementsp();
            for (AstNode* const elemp : foreachp->headerp()->elementspList()) {
                if (AstVar* const varp = VN_CAST(elemp, Var)) {
                    idxVarps.emplace(varp, VN_AS(clonedElemp, Var));
                }
                clonedElemp = clonedElemp->nextp();
            }
            if (foreachp->user3p()) withPreambleps.emplace_back(foreachp, clonedForeachp);
        });
        for (const auto& pair : withPreambleps) {
            AstNode* const preamblep = pair.first->user3p()->cloneTree(true);
            preamblep->foreachAndNext([&](AstVarRef* const refp) {
                const auto it = idxVarps.find(refp->varp());
                if (it != idxVarps.end()) refp->varp(it->second);
            });
            pair.second->user3p(preamblep);
        }
        return clonep;
    }
    // Delete the off-tree dist preambles of the foreach items under nodep
    static void deleteDistPreambles(AstNode* const nodep) {
        nodep->foreach([](AstConstraintForeach* const foreachp) {
            if (AstNode* const preamblep = foreachp->user3p()) {
                foreachp->user3p(nullptr);
                VL_DO_DANGLING(preamblep->deleteTree(), preamblep);
            }
        });
    }

    static bool isDynArrOfClassTypeRecurse(const AstNodeDType* const dtypep) {
        const AstNodeDType* const refp = dtypep->skipRefp();
        if (VN_IS(refp, DynArrayDType) || VN_IS(refp, QueueDType)) {
            return isDynArrOfClassTypeRecurse(refp->subDTypep());
        } else if (VN_IS(refp, ClassRefDType)) {
            return true;
        }
        return false;
    }

    // Reference varp in the object of member select mselp, or in this object without mselp
    static AstNodeExpr* newSiblingRefp(FileLine* const fl, AstVar* const varp,
                                       const AstMemberRef* const mselp, const VAccess access) {
        if (!mselp) return new AstVarRef{fl, VN_AS(varp->user2p(), NodeModule), varp, access};
        AstMemberRef* const selp
            = new AstMemberRef{fl, mselp->fromp()->cloneTreePure(false), varp};
        selp->access(access);
        selp->foreach([access](AstVarRef* const refp) { refp->access(access); });
        return selp;
    }
    // SMT name of varp in the object of member select mselp, or in this object without mselp
    std::string siblingSmtName(const AstVar* const varp, const AstMemberRef* const mselp) const {
        return mselp ? buildMemberPath(mselp->fromp()) + "." + varp->name()
                     : SmtUtil::smtSymbol(SmtUtil::solverVarName(m_solveClassp, varp));
    }
    // Statements stmtsp on the array of member select mselp, if any, run only while the
    // handles to its object are not null
    AstNodeStmt* newIfNonNullp(FileLine* const fl, AstNodeStmt* const stmtsp,
                               const AstMemberRef* const mselp) {
        // The object of a null handle is not randomized (IEEE 1800-2023 18.4), and its
        // constraints copied into this class are not solved
        if (!mselp) return stmtsp;
        return new AstIf{fl, newHandlesActivep(m_memberMap, mselp->fromp(), false, true), stmtsp};
    }
    // Add write_var calls for each array element after resizing it with array-size constraint
    void addArrayElemRefresh(FileLine* const fl, AstVar* const arrVarp, AstFunc* const randomizep,
                             AstVar* const genp, const AstMemberRef* const mselp = nullptr) {
        AstNodeModule* const genModp = VN_AS(genp->user2p(), NodeModule);
        // Array elements of class data type are passed to the solver as separate
        // variables, so passing the original array variable is redundant, because it
        // won't be referenced
        const uint32_t unpackedDims = arrVarp->dtypep()->dimensions(false).second;
        if (isDynArrOfClassTypeRecurse(arrVarp->dtypep())) {
            if (unpackedDims > 1) {
                arrVarp->v3warn(E_UNSUPPORTED,
                                "Unsupported: Nested array element access in global constraint");
            }
            return;
        }
        AstCMethodHard* const methodp
            = new AstCMethodHard{fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_WRITE_VAR};
        methodp->dtypeSetVoid();

        methodp->addPinsp(newSiblingRefp(fl, arrVarp, mselp, VAccess::WRITE));

        const size_t width = RandomizeUtil::arrayElementDTypep(arrVarp->dtypep())->width();

        methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, width});
        AstNodeExpr* const varnamep = new AstCExpr{
            fl, AstCExpr::Pure{}, "\"" + siblingSmtName(arrVarp, mselp) + "\"", arrVarp->width()};
        varnamep->dtypep(arrVarp->dtypep());
        methodp->addPinsp(varnamep);
        methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, unpackedDims});
        const RandomizeMode rmode = {.asUQuad = arrVarp->user1()};
        // A member object array is already registered, with its rand_mode, by the constraints
        if (rmode.usesMode && !mselp) {
            methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, rmode.index});
        }

        randomizep->addStmtsp(newIfNonNullp(fl, methodp->makeStmt(), mselp));
    }

    AstNodeStmt* newPinSizeVariable(FileLine* const fl, AstVar* const arrVarp, AstVar* const genp,
                                    const AstMemberRef* const mselp = nullptr) {
        AstNodeModule* const genModp = VN_AS(genp->user2p(), NodeModule);
        AstVar* const sizeVarp = sizeVarOf(arrVarp, mselp);
        AstCMethodHard* const pinp
            = new AstCMethodHard{fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_PIN_VAR};
        pinp->dtypeSetVoid();
        AstCExpr* const namep
            = new AstCExpr{fl, AstCExpr::Pure{}, "\"" + siblingSmtName(sizeVarp, mselp) + "\""};
        namep->dtypeSetUInt32();
        pinp->addPinsp(namep);
        pinp->addPinsp(
            new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(sizeVarp->width())});
        pinp->addPinsp(newSiblingRefp(fl, sizeVarp, mselp, VAccess::READ));
        return pinp->makeStmt();
    }

    // Assign the current size of a size-constrained array to its size variable
    AstAssign* newSizeVarAssign(FileLine* const fl, AstVar* const arrVarp,
                                const AstMemberRef* const mselp = nullptr) const {
        AstVar* const sizeVarp = sizeVarOf(arrVarp, mselp);
        AstCMethodHard* const currentSizep = new AstCMethodHard{
            fl, newSiblingRefp(fl, arrVarp, mselp, VAccess::READ), VCMethod::DYN_SIZE};
        currentSizep->dtypep(sizeVarp->dtypep());
        return new AstAssign{fl, newSiblingRefp(fl, sizeVarp, mselp, VAccess::WRITE),
                             currentSizep};
    }
    void addFrozenSizePin(FileLine* const fl, AstVar* const arrVarp, AstFunc* const randomizep,
                          AstVar* const genp, AstVar* const randModeVarp,
                          const AstMemberRef* const mselp = nullptr) {
        // The size variable of a resized array starts as the array's size, which a solve
        // giving a size over the limit keeps where the constraints leave it unbounded
        // (VlRandomizer::boundSizes). The size of an array of a member object is also kept
        // while a handle to the object is inactive (IEEE 1800-2023 18.8); its constraints use
        // the size variable even then
        const RandomizeMode rmode = {.asUQuad = arrVarp->user1()};
        AstNodeExpr* activep
            = mselp ? newHandlesActivep(m_memberMap, mselp->fromp(), true, false) : nullptr;
        if (rmode.usesMode) {
            AstNodeExpr* const modep = newModeBitRead(arrVarp, mselp, randModeVarp, fl);
            activep = activep ? new AstLogAnd{fl, activep, modep} : modep;
        }
        AstNodeStmt* const stmtsp = newSizeVarAssign(fl, arrVarp, mselp);
        AstCMethodHard* const markp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_MARK_RESIZED};
        markp->dtypeSetVoid();
        AstCExpr* const namep = new AstCExpr{
            fl, AstCExpr::Pure{}, "\"" + siblingSmtName(sizeVarOf(arrVarp, mselp), mselp) + "\""};
        namep->dtypeSetUInt32();
        markp->addPinsp(namep);
        stmtsp->addNext(markp->makeStmt());
        if (activep) {
            stmtsp->addNext(new AstIf{fl, new AstLogNot{fl, activep},
                                      newPinSizeVariable(fl, arrVarp, genp, mselp)});
        }
        randomizep->addStmtsp(newIfNonNullp(fl, stmtsp, mselp));
    }

    void collectSizeConstrainedArrays(AstClass* classp,
                                      VInsertionSet<AstVar*>& sizeArrayVars) const {
        while (classp) {
            const auto sizeArraysIt = m_sizeConstrainedArrays.find(classp);
            if (sizeArraysIt != m_sizeConstrainedArrays.end()) {
                sizeArrayVars.insert(sizeArraysIt->second.begin(), sizeArraysIt->second.end());
            }
            classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr;
        }
    }

    // Add the arrays that the class constraints resize to arrVars and memberArrays
    void addResizedArrays(AstClass* const classp, VInsertionSet<AstVar*>& arrVars,
                          MemberArrays& memberArrays) {
        const AstTask* const resizeAllTaskp
            = VN_AS(m_memberMap.findMember(classp, "__Vresize_constrained_arrays"), Task);
        if (!resizeAllTaskp) return;
        // Each constraint's resize task holds only DYN_RESIZE calls on the array VarRef,
        // or on the member select of an array in a member object
        resizeAllTaskp->foreach([&](const AstTaskRef* const refp) {
            refp->taskp()->foreach([&](const AstCMethodHard* const resizep) {
                if (const AstMemberRef* const mselp = VN_CAST(resizep->fromp(), MemberRef)) {
                    memberArrays.emplace(buildMemberPath(mselp), mselp);
                } else {
                    arrVars.insert(VN_AS(resizep->fromp(), VarRef)->varp());
                }
            });
        });
    }
    struct RetainedStructSizes final {
        AstNodeStmt* setupsp = nullptr;  // Before constraint setup snapshots
        AstNodeStmt* pinsp = nullptr;  // After registration, before the first solve
    };
    // Use the same mode-wrapped tasks that resize the container, not a historical size proxy.
    // The size proxies of member object arrays, which the constraints gate on (see
    // gateOnCurrentSize), are kept the same way while all the constraints sizing them are off.
    RetainedStructSizes newRetainedStructSizes(AstClass* const classp,
                                               const VInsertionSet<AstVar*>& arrays,
                                               const VInsertionSet<AstVar*>& inlineArrays,
                                               const MemberArrays& memberArrays,
                                               const std::set<std::string>& inlineMemberPaths,
                                               AstFunc* const randomizep, AstVar* const genp) {
        FileLine* const fl = randomizep->fileline();
        RetainedStructSizes result;
        const auto newActiveVarp = [&](bool inlineSized) {
            AstVar* const activep
                = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VsizeActive"),
                             randomizep->findBitDType()};
            activep->funcLocal(true);
            randomizep->addDeclsp(activep);
            result.setupsp = AstNode::addNextNull(
                result.setupsp, new AstAssign{fl, new AstVarRef{fl, activep, VAccess::WRITE},
                                              new AstConst{fl, AstConst::WidthedValue{}, 1,
                                                           static_cast<uint32_t>(inlineSized)}});
            return activep;
        };
        std::unordered_map<AstVar*, AstVar*> activeVars;
        for (AstVar* const arrVarp : arrays) {
            if (!isSizeBackedStructContainer(arrVarp)) continue;
            activeVars.emplace(arrVarp, newActiveVarp(inlineArrays.exists(arrVarp)));
        }
        std::map<std::string, AstVar*> activeMembers;  // By member path
        for (const auto& pathMsel : memberArrays) {
            activeMembers.emplace(pathMsel.first,
                                  newActiveVarp(inlineMemberPaths.count(pathMsel.first)));
        }
        if (activeVars.empty() && activeMembers.empty()) return result;
        classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
            const AstTask* const taskp = VN_CAST(constrp->user3p(), Task);
            if (!taskp) return;
            // Resize statements are generated by lowerConstraintMethod, those of member object
            // arrays under a null check of the object
            taskp->foreach([&](const AstCMethodHard* const methodp) {
                if (methodp->method() != VCMethod::DYN_RESIZE) return;
                AstVar* activep = nullptr;
                if (const AstVarRef* const refp = VN_CAST(methodp->fromp(), VarRef)) {
                    const auto it = activeVars.find(refp->varp());
                    if (it != activeVars.end()) activep = it->second;
                } else {
                    const auto it
                        = activeMembers.find(buildMemberPath(VN_AS(methodp->fromp(), MemberRef)));
                    if (it != activeMembers.end()) activep = it->second;
                }
                if (!activep) return;
                result.setupsp = AstNode::addNextNull(
                    result.setupsp,
                    wrapIfConstraintMode(classp, constrp,
                                         new AstAssign{fl,
                                                       new AstVarRef{fl, activep, VAccess::WRITE},
                                                       new AstConst{fl, AstConst::BitTrue{}}}));
            });
        });
        for (AstVar* const arrVarp : arrays) {
            const auto it = activeVars.find(arrVarp);
            if (it == activeVars.end()) continue;
            result.setupsp = AstNode::addNextNull(
                result.setupsp,
                new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, it->second, VAccess::READ}},
                          newSizeVarAssign(fl, arrVarp)});
            result.pinsp = AstNode::addNextNull(
                result.pinsp,
                new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, it->second, VAccess::READ}},
                          newPinSizeVariable(fl, arrVarp, genp)});
        }
        for (const auto& pathMsel : memberArrays) {
            AstVar* const activep = activeMembers.at(pathMsel.first);
            const AstMemberRef* const mselp = pathMsel.second;
            result.setupsp = AstNode::addNextNull(
                result.setupsp,
                newIfNonNullp(
                    fl,
                    new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, activep, VAccess::READ}},
                              newSizeVarAssign(fl, mselp->varp(), mselp)},
                    mselp));
            result.pinsp = AstNode::addNextNull(
                result.pinsp,
                newIfNonNullp(
                    fl,
                    new AstIf{fl, new AstLogNot{fl, new AstVarRef{fl, activep, VAccess::READ}},
                              newPinSizeVariable(fl, mselp->varp(), genp, mselp)},
                    mselp));
        }
        return result;
    }
    void syncStructSizes(const VInsertionSet<AstVar*>& arrays, AstFunc* const randomizep) {
        for (AstVar* const arrVarp : arrays) {
            if (isSizeBackedStructContainer(arrVarp)) {
                randomizep->addStmtsp(newSizeVarAssign(randomizep->fileline(), arrVarp));
            }
        }
    }

    // Pin the sizes of the disabled arrays among arrVars and memberArrays
    void addFrozenSizePins(const VInsertionSet<AstVar*>& arrVars, const MemberArrays& memberArrays,
                           AstFunc* const randomizep, AstVar* const genp,
                           AstVar* const randModeVarp) {
        // A disabled array keeps its current size. Pin its size proxy before solving so
        // an incompatible size constraint fails instead of resizing the frozen array.
        FileLine* const fl = randomizep->fileline();
        for (AstVar* const arrVarp : arrVars) {
            addFrozenSizePin(fl, arrVarp, randomizep, genp, randModeVarp);
        }
        for (const auto& pathMsel : memberArrays) {
            const AstMemberRef* const mselp = pathMsel.second;
            addFrozenSizePin(fl, mselp->varp(), randomizep, genp, randModeVarp, mselp);
        }
    }

    static void copyVariableRegistrations(AstNodeFTask* const sourcep,
                                          AstNodeFTask* const targetp) {
        for (AstNodeStmt* const stmtp : sourcep->stmtspList()) {
            // Function-call solve rounds start with the constraint clearing
            if (VN_IS(stmtp, Loop)) break;
            bool hasRegistration = false;
            bool foundClearConstraints = false;
            // stmtp is possibly begin containing a few statements
            stmtp->foreach([&](AstCMethodHard* methodp) {
                if (methodp->method() == VCMethod::RANDOMIZER_WRITE_VAR
                    || methodp->method() == VCMethod::RANDOMIZER_MARK_RANDC
                    || methodp->method() == VCMethod::RANDOMIZER_MARK_RANDC_STATIC) {
                    hasRegistration = true;
                } else if (methodp->method() == VCMethod::RANDOMIZER_CLEARCONSTRAINTS) {
                    foundClearConstraints = true;
                }
            });
            UASSERT_OBJ(!(hasRegistration && foundClearConstraints), stmtp,
                        "Block containing both variable registration and constraint clearing");
            if (hasRegistration) targetp->addStmtsp(stmtp->cloneTree(false));
            if (foundClearConstraints) break;
        }
    }

    // Function calls with random arguments in the constraints of a class and its bases
    std::vector<ConstraintFuncCall> classFuncCalls(AstClass* const classp) {
        std::vector<ConstraintFuncCall> calls;
        classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
            const std::vector<ConstraintFuncCall>& constrCalls = m_constraintFuncCalls[constrp];
            calls.insert(calls.end(), constrCalls.begin(), constrCalls.end());
        });
        return calls;
    }
    // Function calls with random arguments in the constraints of a class's derived classes
    std::vector<ConstraintFuncCall>
    derivedFuncCalls(AstClass* const classp, const std::function<void(AstClass*)>& lowerClass) {
        // The constraint setup is virtual, so 'randomize() with' through a base class handle
        // adds the constraints of the object's class
        std::vector<ConstraintFuncCall> calls;
        for (AstClass* const derivedp : m_derivedClasses[classp]) {
            if (derivedp->user1()) {
                // Lower its constraints first; that resets the per-class written variables
                VL_RESTORER_COPY(m_writtenVars);
                lowerClass(derivedp);
            }
            for (AstNode* itemp = derivedp->membersp(); itemp; itemp = itemp->nextp()) {
                if (const AstConstraint* const constrp = VN_CAST(itemp, Constraint)) {
                    const std::vector<ConstraintFuncCall>& constrCalls
                        = m_constraintFuncCalls[constrp];
                    calls.insert(calls.end(), constrCalls.begin(), constrCalls.end());
                }
            }
            const std::vector<ConstraintFuncCall> deeperCalls
                = derivedFuncCalls(derivedp, lowerClass);
            calls.insert(calls.end(), deeperCalls.begin(), deeperCalls.end());
        }
        return calls;
    }

    // Repeat the statements from firstp on in rounds that solve function arguments first
    static void addFuncRounds(AstFunc* const funcp, AstNodeStmt* const firstp, AstVar* const genp,
                              AstVar* const solveGenp, AstVar* const okVarp,
                              const std::vector<ConstraintFuncCall>& calls,
                              AstNodeStmt* const roundSetupp = nullptr) {
        const ConstraintFuncRounds rounds{calls};
        if (!rounds.lastRound()) {
            if (roundSetupp) VL_DO_DANGLING(roundSetupp->deleteTree(), roundSetupp);
            return;
        }
        FileLine* const fl = funcp->fileline();
        AstNodeModule* const genModp = VN_CAST(genp->user2p(), NodeModule);
        AstLoop* const loopp = new AstLoop{fl, roundSetupp};
        // Declarations are not statements, so stay outside of the loop
        if (firstp) loopp->addStmtsp(firstp->unlinkFrBackWithNext());
        // Stop at a failing round: the later rounds have its constraints too
        AstCMethodHard* const nextRoundp = new AstCMethodHard{
            fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_FUNC_ROUND_NEXT,
            new AstVarRef{fl, VN_CAST(solveGenp->user2p(), NodeModule), solveGenp, VAccess::READ}};
        nextRoundp->dtypeSetBit();
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp, new AstLogAnd{fl, new AstVarRef{fl, okVarp, VAccess::READ}, nextRoundp}});
        AstCMethodHard* const startp
            = new AstCMethodHard{fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_FUNC_ROUND_START,
                                 new AstConst{fl, static_cast<uint32_t>(rounds.lastRound())}};
        startp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, rounds.roundList()});
        startp->dtypeSetVoid();
        funcp->addStmtsp(startp->makeStmt());
        funcp->addStmtsp(loopp);
        AstCMethodHard* const endp = new AstCMethodHard{
            fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_FUNC_ROUND_END, new AstVarRef{fl, okVarp, VAccess::READ}};
        endp->addPinsp(
            new AstVarRef{fl, VN_CAST(solveGenp->user2p(), NodeModule), solveGenp, VAccess::READ});
        endp->dtypeSetVoid();
        funcp->addStmtsp(endp->makeStmt());
    }

    // Statement calling method of randomizer genp
    static AstNodeStmt* newGenCallp(AstVar* const genp, const VCMethod method,
                                    AstNodeExpr* const argp = nullptr) {
        FileLine* const fl = genp->fileline();
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            method, argp};
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // 'if (fvar) {basicp; afterp;} else {failp; undop;}', where a call commits: every phase
    // must set fvar before it; undop restores only the arrays a size phase resized. genp keeps
    // its solution over basicp; if prior, also its prior values when basicp fails.
    static AstIf* newBasicAfterSolvep(AstVar* const fvarp, AstNodeStmt* stmtsp, AstVar* const genp,
                                      const bool prior, AstNodeStmt* const afterp,
                                      AstNodeStmt* const failp, AstNodeStmt* const undop) {
        FileLine* const fl = fvarp->fileline();
        if (genp) {
            AstNodeStmt* const keepp = newGenCallp(genp, VCMethod::RANDOMIZER_KEEP_SOLUTION);
            keepp->addNext(stmtsp);
            keepp->addNext(newGenCallp(genp, VCMethod::RANDOMIZER_RESTORE_SOLUTION));
            stmtsp = keepp;
        }
        AstNode::addNextNull(stmtsp, afterp);
        AstNodeStmt* elsesp = AstNode::addNextNull(failp, undop);
        if (prior) {
            // Before the arrays are assigned back, which may hold the variables
            const auto newEndPriorp = [&]() {
                return newGenCallp(genp, VCMethod::RANDOMIZER_END_PRIOR,
                                   new AstVarRef{fl, fvarp, VAccess::READ});
            };
            stmtsp->addNext(newEndPriorp());
            elsesp = AstNode::addNext(newEndPriorp(), elsesp);
        }
        if (undop) {
            stmtsp->addNext(new AstIf{fl,
                                      new AstLogNot{fl, new AstVarRef{fl, fvarp, VAccess::READ}},
                                      undop->cloneTree(true)});
        }
        return new AstIf{fl, new AstVarRef{fl, fvarp, VAccess::READ}, stmtsp, elsesp};
    }
    // Copy the arrays a size phase resizes into copiesp, and return the statements assigning
    // them back, for a failed final solve
    AstNodeStmt* newResizeUndop(AstFunc* const funcp, const VInsertionSet<AstVar*>& arrVars,
                                const MemberArrays& memberArrays, AstNodeStmt*& copiesp) {
        FileLine* const fl = funcp->fileline();
        AstNodeStmt* undosp = nullptr;
        const auto addArray = [&](AstVar* const arrVarp, const AstMemberRef* const mselp) {
            AstVar* const prevVarp = new AstVar{
                fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vresized"), arrVarp->dtypep()};
            prevVarp->funcLocal(true);
            prevVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            funcp->addDeclsp(prevVarp);
            copiesp = AstNode::addNextNull(
                copiesp,
                newIfNonNullp(fl,
                              new AstAssign{fl, new AstVarRef{fl, prevVarp, VAccess::WRITE},
                                            newSiblingRefp(fl, arrVarp, mselp, VAccess::READ)},
                              mselp));
            undosp = AstNode::addNextNull(
                undosp,
                newIfNonNullp(fl,
                              new AstAssign{fl, newSiblingRefp(fl, arrVarp, mselp, VAccess::WRITE),
                                            new AstVarRef{fl, prevVarp, VAccess::READ}},
                              mselp));
        };
        for (AstVar* const arrVarp : arrVars) addArray(arrVarp, nullptr);
        for (const auto& pathMsel : memberArrays) {
            addArray(pathMsel.second->varp(), pathMsel.second);
        }
        return undosp;
    }
    // A call of a method of the randomizer genp
    static AstCMethodHard* newGenMethodp(FileLine* fl, AstVar* genp, VCMethod method,
                                         AstNodeExpr* pinsp = nullptr) {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            method, pinsp};
        callp->dtypeSetVoid();
        return callp;
    }
    // The task merging the solver variables and constraints of an object of classp into a
    // randomizer: virtual, so of the object's own class
    NestedMergeTask& getCreateNestedMergeTask(AstClass* classp) {
        NestedMergeTask& merge = m_nestedMergeTasks[classp];
        if (merge.taskp) return merge;
        FileLine* const fl = classp->fileline();
        merge.taskp = new AstTask{fl, "__Vnested_merge"};
        merge.taskp->classMethod(true);
        merge.taskp->isVirtual(true);
        merge.intop = new AstVar{fl, VVarType::MEMBER, "__Vinto",
                                 classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        merge.intop->direction(VDirection::REF);
        merge.pathp = new AstVar{fl, VVarType::MEMBER, "__Vpath", classp->findStringDType()};
        merge.pathp->direction(VDirection::INPUT);
        for (AstVar* const varp : {merge.intop, merge.pathp}) addTaskPort(merge.taskp, varp);
        classp->addMembersp(merge.taskp);
        m_memberMap.insert(classp, merge.taskp);
        return merge;
    }
    static void addTaskPort(AstTask* taskp, AstVar* varp) {
        varp->funcLocal(true);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        taskp->addDeclsp(varp);
    }
    // Merge into the randomizer genp the solver variables and constraints of the objects of
    // the rand class handles of merged classes (see RandDispatch), which the object's own class
    // sets up (IEEE 1800-2023 18.5.2), in classp's constraint setup setupTaskp
    void addNestedMerges(AstClass* classp, AstTask* setupTaskp, AstVar* genp) {
        const std::vector<std::vector<AstVar*>> paths = m_dispatch.mergedPaths(classp);
        if (paths.empty()) return;
        FileLine* const fl = classp->fileline();
        setupTaskp->addStmtsp(newGenMethodp(fl, genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                            new AstConst{fl, AstConst::BitTrue{}})
                                  ->makeStmt());
        for (const std::vector<AstVar*>& path : paths) addNestedMerge(setupTaskp, genp, path);
        setupTaskp->addStmtsp(newGenMethodp(fl, genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                            new AstConst{fl, AstConst::BitFalse{}})
                                  ->makeStmt());
    }
    AstVar* newJointRandomizerp(AstClass* classp, AstVar* fvarp, AstNodeStmt*& beginpr,
                                AstNodeStmt*& endpr) override {
        FileLine* const fl = classp->fileline();
        ++m_statJointSolves;
        // Kept over calls, as the randomizer of a class, for the randc cycles it solves
        AstVar* const jointp
            = new AstVar{fl, VVarType::MEMBER, "__Vjoint",
                         classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        jointp->user2p(classp);
        classp->addMembersp(jointp);
        beginpr = implementConstraintsClear(fl, jointp);
        beginpr->addNext(newGenMethodp(fl, jointp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                       new AstConst{fl, AstConst::BitTrue{}})
                             ->makeStmt());
        endpr = newGenMethodp(fl, jointp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                              new AstConst{fl, AstConst::BitFalse{}})
                    ->makeStmt();
        AstNodeExpr* const failedp = new AstLogNot{fl, newSolverCallp(jointp)};
        failedp->dtypeSetBit();
        endpr->addNext(
            new AstIf{fl, failedp,
                      new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE},
                                    new AstConst{fl, AstConst::WidthedValue{}, 32, 0}}});
        return jointp;
    }
    AstNodeStmt* newJointMergep(FileLine* fl, AstNodeExpr* objp, AstClass* classp,
                                AstNodeExpr* intop, AstNodeExpr* pathp) override {
        // Merged before, perhaps of an object no longer held
        AstCMethodHard* const clearp
            = new AstCMethodHard{fl, intop->cloneTree(false), VCMethod::RANDOMIZER_CLEAR_NESTED,
                                 pathp->cloneTree(false)};
        clearp->dtypeSetVoid();
        AstNodeStmt* const stmtsp = clearp->makeStmt();
        AstTask* const mergeTaskp = getCreateNestedMergeTask(classp).taskp;
        AstArg* const argsp = new AstArg{fl, "", intop};
        argsp->addNext(new AstArg{fl, "", pathp});
        AstMethodCall* const callp = new AstMethodCall{fl, objp, mergeTaskp->name(), argsp};
        callp->taskp(mergeTaskp);
        callp->dtypeSetVoid();
        stmtsp->addNext(callp->makeStmt());
        return stmtsp;
    }
    // Merge into the randomizer genp, in classp's setup setupTaskp, each object of the array
    // arrVarp, of this object or of the member object the rand class handles prefixps reach
    // (see addElementMerges)
    void addElementMerge(AstClass* classp, AstTask* setupTaskp, AstVar* genp, AstVar* arrVarp,
                         const std::vector<AstVar*>& prefixps) {
        FileLine* const fl = classp->fileline();
        ++m_statNestedMerges;
        AstNodeModule* const ownerp = VN_AS(arrVarp->user2p(), NodeModule);
        AstNodeDType* const arrDtp = arrVarp->dtypep()->skipRefp();
        AstNodeDType* const elemDtp = arrDtp->subDTypep();
        AstClass* const elemClassp = VN_AS(elemDtp->skipRefp(), ClassRefDType)->classp();
        NestedPath prefix;
        for (AstVar* const varp : prefixps) addPathHandle(fl, prefix, varp);
        const auto arrRefp = [&]() -> AstNodeExpr* {
            if (prefix.objp) return newPathRefp(fl, prefix, arrVarp);
            return new AstVarRef{fl, ownerp, arrVarp, VAccess::READ};
        };
        const std::string arrName
            = (prefix.name.empty() ? "" : prefix.name + ".") + arrVarp->name();
        AstVar* const idxVarp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vmerge"),
                                           classp->findIntDType()};
        idxVarp->funcLocal(true);
        AstForeachHeader* const headerp = new AstForeachHeader{fl, arrRefp(), idxVarp};
        const auto elemAtp = [&]() {
            AstNodeExpr* const elemp = RandomizeUtil::newIdxSelp(fl, arrRefp(), idxVarp);
            elemp->dtypep(elemDtp);
            return elemp;
        };
        const bool fixed = VN_IS(arrDtp, UnpackArrayDType);
        const auto newNamep = [&](const std::string& suffix) {
            AstNodeExpr* const idxNamep
                = fixed ? RandomizeUtil::newElemOffsetp(fl, arrDtp,
                                                        new AstVarRef{fl, idxVarp, VAccess::READ})
                        : new AstVarRef{fl, idxVarp, VAccess::READ};
            AstSFormatF* const namep = new AstSFormatF{
                fl, arrName + (fixed ? ".%0x" : ".%x") + suffix, false, idxNamep};
            namep->dtypeSetString();
            return namep;
        };
        const auto newNonNullp = [&]() {
            AstNodeExpr* const nonNullp
                = new AstNeq{fl, elemAtp(), new AstConst{fl, AstConst::Null{}}};
            nonNullp->dtypeSetBit();
            return nonNullp;
        };
        AstNodeStmt* stmtsp = nullptr;
        if (m_dispatch.dispatches(elemClassp)) {
            AstTask* const taskp = getCreateNestedMergeTask(elemClassp).taskp;
            stmtsp = newNamedMergep(fl, genp, elemAtp(), taskp, newNamep(""),
                                    new AstConst{fl, AstConst::BitTrue{}});
        } else {
            // The objects of the elements' rand class handles that dispatch, which the
            // clones of the elements' constraints leave out, each through its path
            for (const std::vector<AstVar*>& handles : m_dispatch.mergedPaths(elemClassp)) {
                NestedPath path;
                path.objp = elemAtp();
                for (AstVar* const varp : handles) addPathHandle(fl, path, varp);
                AstClass* const handleClassp = RandDispatch::randHandleClassp(handles.back());
                AstTask* const taskp = getCreateNestedMergeTask(handleClassp).taskp;
                stmtsp = AstNode::addNext(stmtsp,
                                          newNamedMergep(fl, genp, path.objp, taskp,
                                                         newNamep("." + path.name), path.condp));
            }
        }
        UASSERT_OBJ(stmtsp, arrVarp, "Array merged by its objects without a merge");
        AstNodeStmt* loopp = new AstForeach{fl, headerp, new AstIf{fl, newNonNullp(), stmtsp}};
        // Not of an array whose rand_mode is off, whose objects are state
        const RandomizeMode randMode = {.asUQuad = arrVarp->user1()};
        if (AstVar* const modeVarp
            = randMode.usesMode ? RandModeVars::randModeVarp(VN_AS(ownerp, Class)) : nullptr) {
            AstNodeExpr* const modeRefp
                = prefix.objp ? newPathRefp(fl, prefix, modeVarp)
                              : new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp,
                                              VAccess::READ};
            AstDynArraySel* const atp
                = new AstDynArraySel{fl, modeRefp, new AstConst{fl, randMode.index}};
            atp->dtypeSetUInt32();
            AstNodeExpr* const onp = new AstNeq{fl, atp, new AstConst{fl, 0}};
            onp->dtypeSetBit();
            loopp = new AstIf{fl, onp, loopp};
        }
        // Of a member object, while the handles to it are not null and have rand_mode on
        if (prefix.condp) loopp = new AstIf{fl, prefix.condp, loopp};
        if (prefix.objp) VL_DO_DANGLING(prefix.objp->deleteTree(), prefix.objp);
        setupTaskp->addStmtsp(loopp);
    }
    // Merge into the randomizer genp each object of the arrays of class handles that classp's
    // solve merges (see RandDispatch::mergesElements), by the object's own class (IEEE
    // 1800-2023 18.5.2), under the name the solve gives the element: of a fixed-size array's
    // element by its offset, of a queue's or dynamic array's by its index
    // Statements clearing what an earlier merge into genp under the name namep merged, perhaps
    // of an object no longer held, and merging objp by its class's taskp, if condp holds
    AstNodeStmt* newNamedMergep(FileLine* fl, AstVar* genp, AstNodeExpr* objp, AstTask* taskp,
                                AstNodeExpr* namep, AstNodeExpr* condp) {
        AstNodeStmt* const stmtsp
            = newGenMethodp(fl, genp, VCMethod::RANDOMIZER_CLEAR_NESTED, namep->cloneTree(false))
                  ->makeStmt();
        AstArg* const argsp = new AstArg{
            fl, "",
            new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE}};
        argsp->addNext(new AstArg{fl, "", namep});
        AstMethodCall* const callp = new AstMethodCall{fl, objp, taskp->name(), argsp};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        stmtsp->addNext(new AstIf{fl, condp, callp->makeStmt()});
        return stmtsp;
    }
    // Merge into the randomizer genp each object of the arrays of class handles that classp's
    // solve merges (see RandDispatch::mergesElements), by the object's own class (IEEE
    // 1800-2023 18.5.2), or else the objects of its rand class handles that dispatch, under the
    // name the solve gives the element: of a fixed-size array's element by its offset, of a
    // queue's or dynamic array's by its index
    void addElementMerges(AstClass* classp, AstTask* setupTaskp, AstVar* genp) {
        std::vector<AstVar*> arrVarps;
        classp->foreachMember([&](AstClass*, AstVar* const varp) {
            if (m_dispatch.mergesElements(classp, varp)) arrVarps.push_back(varp);
        });
        // And those of the arrays of member objects, by the paths of rand class handles from
        // members of classp or of its base classes, whose clones it inherits
        std::vector<const std::vector<AstVar*>*> pathps;
        for (const AstClass* basep = classp; basep;
             basep = basep->extendsp() ? basep->extendsp()->classp() : nullptr) {
            for (const std::vector<AstVar*>& path : m_dispatch.pathElementMerges(basep)) {
                pathps.push_back(&path);
            }
        }
        if (arrVarps.empty() && pathps.empty()) return;
        FileLine* const fl = classp->fileline();
        setupTaskp->addStmtsp(newGenMethodp(fl, genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                            new AstConst{fl, AstConst::BitTrue{}})
                                  ->makeStmt());
        for (AstVar* const arrVarp : arrVarps) {
            addElementMerge(classp, setupTaskp, genp, arrVarp, {});
        }
        for (const std::vector<AstVar*>* const pathp : pathps) {
            const std::vector<AstVar*> prefixps{pathp->begin(), pathp->end() - 1};
            addElementMerge(classp, setupTaskp, genp, pathp->back(), prefixps);
        }
        setupTaskp->addStmtsp(newGenMethodp(fl, genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                            new AstConst{fl, AstConst::BitFalse{}})
                                  ->makeStmt());
    }
    // The object held through a path of rand class handles, and the condition that the handles
    // are not null and have rand_mode on, so it is randomized (IEEE 1800-2023 18.8)
    struct NestedPath final {
        AstNodeExpr* objp = nullptr;  // The object, through the handles so far
        AstNodeExpr* condp = nullptr;  // The condition, so far
        std::string name;  // Path, as a prefix of solver variable names
    };
    static void andCond(FileLine* fl, NestedPath& path, AstNodeExpr* termp) {
        termp->dtypeSetBit();
        path.condp = path.condp ? new AstLogAnd{fl, path.condp, termp} : termp;
        path.condp->dtypeSetBit();
    }
    // A reference to member varp of the object path.objp, else of this object
    static AstNodeExpr* newPathRefp(FileLine* fl, const NestedPath& path, AstVar* varp) {
        AstNodeExpr* const refp
            = path.objp
                  ? static_cast<AstNodeExpr*>(
                        new AstMemberRef{fl, path.objp->cloneTree(false), varp})
                  : new AstVarRef{fl, VN_AS(varp->user2p(), NodeModule), varp, VAccess::READ};
        refp->dtypep(varp->dtypep());
        return refp;
    }
    static void addPathHandle(FileLine* fl, NestedPath& path, AstVar* varp) {
        const RandomizeMode randMode = {.asUQuad = varp->user1()};
        AstVar* const modeVarp = randMode.usesMode
                                     ? RandModeVars::randModeVarp(VN_AS(varp->user2p(), Class))
                                     : nullptr;
        if (modeVarp) {
            AstDynArraySel* const atp = new AstDynArraySel{fl, newPathRefp(fl, path, modeVarp),
                                                           new AstConst{fl, randMode.index}};
            atp->dtypeSetUInt32();
            andCond(fl, path, new AstNeq{fl, atp, new AstConst{fl, 0}});
        }
        AstNodeExpr* const objp = newPathRefp(fl, path, varp);
        if (path.objp) VL_DO_DANGLING(path.objp->deleteTree(), path.objp);
        path.objp = objp;
        andCond(fl, path,
                new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}});
        path.name += (path.name.empty() ? "" : ".") + varp->name();
    }
    void addNestedMerge(AstTask* setupTaskp, AstVar* genp, const std::vector<AstVar*>& handles) {
        FileLine* const fl = handles.back()->fileline();
        NestedPath path;
        ++m_statNestedMerges;
        for (AstVar* const varp : handles) addPathHandle(fl, path, varp);
        AstNodeExpr* const objp = path.objp;
        AstNodeExpr* const condp = path.condp;
        const std::string& pathName = path.name;
        // Merged before, perhaps of an object no longer held
        setupTaskp->addStmtsp(newGenMethodp(fl, genp, VCMethod::RANDOMIZER_CLEAR_NESTED,
                                            new AstConst{fl, AstConst::String{}, pathName})
                                  ->makeStmt());
        AstClass* const handleClassp = RandDispatch::randHandleClassp(handles.back());
        AstTask* const mergeTaskp = getCreateNestedMergeTask(handleClassp).taskp;
        AstArg* const argsp = new AstArg{
            fl, "",
            new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE}};
        argsp->addNext(new AstArg{fl, "", new AstConst{fl, AstConst::String{}, pathName}});
        AstMethodCall* const callp = new AstMethodCall{fl, objp, mergeTaskp->name(), argsp};
        callp->taskp(mergeTaskp);
        callp->dtypeSetVoid();
        setupTaskp->addStmtsp(new AstIf{fl, condp, callp->makeStmt()});
    }
    // Body of the task merging an object of classp into a randomizer: its variables are
    // registered as by randomize(), and its constraints set up, in its own randomizer, merged
    void addNestedMergeBody(AstClass* classp, AstFunc* randomizep, AstVar* genp) {
        const NestedMergeTask& merge = getCreateNestedMergeTask(classp);
        AstTask* const taskp = merge.taskp;
        AstVar* const intop = merge.intop;
        AstVar* const pathp = merge.pathp;
        FileLine* const fl = classp->fileline();
        AstTask* const holderp = new AstTask{fl, "__Vholder"};
        copyVariableRegistrations(randomizep, holderp);
        AstNode* const stmtsp
            = holderp->stmtsp() ? holderp->stmtsp()->unlinkFrBackWithNext() : nullptr;
        VL_DO_DANGLING(holderp->deleteTree(), holderp);
        AstNode* thensp = AstNode::addNextNull(stmtsp, implementConstraintsClear(fl, genp));
        // Its tables are named apart from those of the randomizer it is merged into, and the
        // objects it holds are merged into that randomizer too
        AstCMethodHard* const intoCallp
            = newGenMethodp(fl, genp, VCMethod::RANDOMIZER_NESTED_INTO,
                            new AstVarRef{fl, intop, VAccess::READWRITE});
        intoCallp->addPinsp(new AstVarRef{fl, pathp, VAccess::READ});
        thensp = AstNode::addNext(thensp, static_cast<AstNode*>(intoCallp->makeStmt()));
        AstTask* const setupTaskp = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
        thensp = AstNode::addNext(thensp, (new AstTaskRef{fl, setupTaskp})->makeStmt());
        AstNodeExpr* const argsp
            = new AstVarRef{fl, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READ};
        argsp->addNext(new AstVarRef{fl, pathp, VAccess::READ});
        AstCMethodHard* const mergep
            = new AstCMethodHard{fl, new AstVarRef{fl, intop, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_MERGE_NESTED, argsp};
        mergep->dtypeSetVoid();
        thensp = AstNode::addNext(thensp, static_cast<AstNode*>(mergep->makeStmt()));
        // Not again in a cycle of rand class handles back to the object
        AstCMethodHard* const busyp = newGenMethodp(fl, genp, VCMethod::RANDOMIZER_NESTED_BUSY);
        busyp->dtypeSetBit();
        AstNodeExpr* const idlep = new AstLogNot{fl, busyp};
        idlep->dtypeSetBit();
        taskp->addStmtsp(new AstIf{fl, idlep, VN_AS(thensp, NodeStmt)});
    }

    // sizeSolve for the solve of array sizes before the final solve
    static AstCExpr* newSolverCallp(AstVar* const genp, const bool sizeSolve = false) {
        AstCExpr* const callp = new AstCExpr{genp->fileline()};
        callp->dtypeSetBit();
        callp->add(new AstVarRef{genp->fileline(), VN_CAST(genp->user2p(), NodeModule), genp,
                                 VAccess::READWRITE});
        callp->add(sizeSolve ? ".next_size(__Vm_rng)" : ".next(__Vm_rng)");
        return callp;
    }
    // Solve for the element values if the size solve succeeded
    static AstIf* newFinalSolvep(FileLine* fl, AstVar* sizeOkVarp, AstVar* finalOkVarp,
                                 AstVar* genp) {
        // A failed size solve, or an array element's randomize(), already reported why
        return new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                         new AstAssign{fl, new AstVarRef{fl, finalOkVarp, VAccess::WRITE},
                                       newSolverCallp(genp)}};
    }

    // Whether the solved size 'sizeRefp' of 'arrVarp' is one its elements can be allocated
    // for, recording a failure of randomize() in the generator if not
    static AstCExpr* newArraySizeOkp(FileLine* const fl, const AstVar* const arrVarp,
                                     AstNodeExpr* const sizeRefp, AstVar* const genp) {
        return newArraySizeOkp(fl, arrVarp->prettyName(), sizeRefp, genp);
    }
    // Likewise, of the array named 'name'
    static AstCExpr* newArraySizeOkp(FileLine* const fl, const std::string& name,
                                     AstNodeExpr* const sizeRefp, AstVar* const genp) {
        AstCExpr* const callp = new AstCExpr{fl};
        callp->dtypeSetBit();
        callp->add(
            new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE});
        callp->add(".array_size_ok(");
        callp->add(sizeRefp);
        // The name and the file name protected as the other names and file names of the
        // generated code are
        callp->add(", \"" + VIdProtect::protectWordsIf(name) + "\", \""
                   + VIdProtect::protect(fl->filename()) + "\", " + cvtToStr(fl->lineno()) + ")");
        return callp;
    }
    // The name of argument 'argVarp' of std::randomize() call 'callp', for messages: the
    // variable of its n-th argument is __Varg<n> (see V3Randomize)
    static std::string stdArgName(const AstNodeFTaskRef* const callp,
                                  const AstVar* const argVarp) {
        const size_t n = std::stoul(argVarp->name().substr(std::strlen("__Varg")));
        size_t i = 0;
        for (const AstArg* const argp : callp->argspList()) {
            if (++i == n) return argp->exprp()->prettyName();
        }
        return argVarp->prettyName();  // LCOV_EXCL_LINE
    }
    // Whether randomize() has not failed for a reason the generator recorded
    static AstNodeExpr* newNotFailedp(FileLine* const fl, AstVar* const genp) {
        AstCExpr* const callp = new AstCExpr{fl};
        callp->dtypeSetBit();
        callp->add("!");
        callp->add(
            new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE});
        callp->add(".failed()");
        return callp;
    }
    // 'okVarp' &&= no failure recorded in 'genp'
    static AstNodeStmt* newAndNotFailedp(FileLine* const fl, AstVar* const okVarp,
                                         AstVar* const genp) {
        return new AstAssign{
            fl, new AstVarRef{fl, okVarp, VAccess::WRITE},
            new AstAnd{fl, new AstVarRef{fl, okVarp, VAccess::READ}, newNotFailedp(fl, genp)}};
    }
    AstTask* getCreateAggrCheckTask(AstClass* const classp) {
        static constexpr const char* const name = "__Vcheck_constrained_arrays";
        AstTask* checkTaskp = VN_AS(m_memberMap.findMember(classp, name), Task);
        if (checkTaskp) return checkTaskp;
        checkTaskp = new AstTask{classp->fileline(), name};
        checkTaskp->classMethod(true);
        checkTaskp->isVirtual(true);
        classp->addMembersp(checkTaskp);
        m_memberMap.insert(classp, checkTaskp);
        return checkTaskp;
    }

    // Most times randomize() solves the sizes again after the elements cannot be solved with
    // the sizes solved, each time excluding those sizes
    static constexpr int s_sizeRetries = 8;
    // The last statement of a function
    static AstNodeStmt* lastStmtp(AstFunc* const funcp) {
        AstNode* lastp = funcp->stmtsp();
        while (lastp && lastp->nextp()) lastp = lastp->nextp();
        return VN_AS(lastp, NodeStmt);
    }
    // Clones of the statements from firstp to lastp
    static AstNodeStmt* cloneStmtsp(AstNodeStmt* const firstp, AstNodeStmt* const lastp) {
        AstNodeStmt* clonesp = nullptr;
        for (AstNode* np = firstp; np; np = np->nextp()) {
            clonesp = AstNode::addNext(clonesp, VN_AS(np->cloneTree(false), NodeStmt));
            if (np == lastp) break;
        }
        return clonesp;
    }
    // Call of method 'call' of randomizer genp, returning a bit, with 'argp' and ')' after it
    static AstCExpr* newGenTextExprp(AstVar* const genp, const std::string& call,
                                     AstNodeExpr* const argp = nullptr) {
        FileLine* const fl = genp->fileline();
        AstCExpr* const callp = new AstCExpr{fl};
        callp->dtypeSetBit();
        callp->add(
            new AstVarRef{fl, VN_CAST(genp->user2p(), NodeModule), genp, VAccess::READWRITE});
        callp->add(call);
        if (argp) {
            callp->add(argp);
            callp->add(")");
        }
        return callp;
    }
    // Statement calling such a method, which returns true
    static AstNodeStmt* newGenTextCallp(AstVar* const genp, const std::string& call,
                                        AstNodeExpr* const argp = nullptr) {
        return new AstStmtExpr{genp->fileline(), newGenTextExprp(genp, call, argp)};
    }
    // After the solve of the elements, if it failed with the sizes the size solve gave, retry:
    // exclude those sizes, put the arrays back, and set up and solve the sizes and the
    // elements again, up to s_sizeRetries times. Size constraints are still solved before
    // the iterative constraints (IEEE 1800-2023 18.5.8.1), but sizes the elements cannot be
    // solved with no longer make a satisfiable randomize() fail.
    template <typename T_AddResize>
    void addSizeRetries(AstFunc* const randomizep, AstVar* const genp, AstVar* const sizeOkVarp,
                        AstVar* const finalOkVarp, AstNodeStmt* const undop,
                        AstNodeStmt* const setupFirstp, AstNodeStmt* const setupLastp,
                        AstNodeStmt* const rebuildAfterp, AstNodeStmt* const rebuildLastp,
                        const T_AddResize& addResizep) {
        FileLine* const fl = randomizep->fileline();
        AstVar* const retryVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsize_retry",
                                             randomizep->findBasicDType(VBasicDTypeKwd::INT)};
        retryVarp->funcLocal(true);
        randomizep->addDeclsp(retryVarp);
        const auto retryRefp
            = [&](VAccess access) { return new AstVarRef{fl, retryVarp, access}; };
        const auto retriesp = [&]() { return new AstConst{fl, s_sizeRetries}; };
        randomizep->addStmtsp(new AstAssign{fl, retryRefp(VAccess::WRITE), new AstConst{fl, 0}});
        AstLoop* const loopp = new AstLoop{fl};
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl,
                              new AstLogAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                            new AstLogNot{fl, new AstVarRef{fl, finalOkVarp,
                                                                            VAccess::READ}}},
                              // Not after another failure, as reading a member of a null handle
                              newGenTextExprp(genp, ".unsat()")},
                new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}}});
        loopp->addStmtsp(
            new AstAssign{fl, retryRefp(VAccess::WRITE),
                          new AstAdd{fl, retryRefp(VAccess::READ), new AstConst{fl, 1}}});
        // The last try reports why it failed
        loopp->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(",
                                         new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}));
        loopp->addStmtsp(newGenTextCallp(genp, ".exclude_sizes()"));
        loopp->addStmtsp(undop->cloneTree(true));
        loopp->addStmtsp(cloneStmtsp(setupFirstp, setupLastp));
        loopp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, sizeOkVarp, VAccess::WRITE},
                                       newSolverCallp(genp, true)});
        // Out of sizes: the setup, with the sizes excluded, stays to report why
        loopp->addStmtsp(new AstLoopTest{fl, loopp, new AstVarRef{fl, sizeOkVarp, VAccess::READ}});
        // The resize and the rebuild after it, as built for the first try
        AstNodeStmt* const tailp = lastStmtp(randomizep);
        addResizep();
        for (AstNode* np = tailp->nextp(); np;) {
            AstNode* const nextp = np->nextp();
            loopp->addStmtsp(VN_AS(np->unlinkFrBack(), NodeStmt));
            np = nextp;
        }
        loopp->addStmtsp(cloneStmtsp(VN_AS(rebuildAfterp->nextp(), NodeStmt), rebuildLastp));
        loopp->addStmtsp(newFinalSolvep(fl, sizeOkVarp, finalOkVarp, genp));
        randomizep->addStmtsp(loopp);
        // A size solve the exclusions left unsatisfied was quiet; a solved size refused as too
        // large was reported where it was checked
        AstNodeExpr* const reportCondp = new AstLogAnd{
            fl,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl, new AstLogNot{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}},
                              newGenTextExprp(genp, ".unsat()")},
                new AstLtS{fl, new AstConst{fl, 0}, retryRefp(VAccess::READ)}},
            new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}};
        randomizep->addStmtsp(
            new AstIf{fl, reportCondp, newGenTextCallp(genp, ".report_unsat()")});
        // A last try failing for another reason, after quiet tries, reports the failure too
        randomizep->addStmtsp(new AstIf{
            fl,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl, new AstLogNot{fl, new AstVarRef{fl, finalOkVarp, VAccess::READ}},
                              new AstVarRef{fl, sizeOkVarp, VAccess::READ}},
                new AstLogAnd{fl, new AstLtS{fl, new AstConst{fl, 0}, retryRefp(VAccess::READ)},
                              new AstLogNot{fl, newGenTextExprp(genp, ".unsat()")}}},
            newGenTextCallp(genp, ".report_retry_failure()")});
        randomizep->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(false)"));
        randomizep->addStmtsp(newGenTextCallp(genp, ".clear_size_exclusions()"));
    }
    // As addSizeRetries, for randomize() with, whose setup, from setupFirstp through the solve
    // of the elements (the last statement), runs again in a loop: it copies genp from
    // stateGenp, so the exclusions and the quiet flag are kept there between tries
    void addInlineSizeRetries(AstFunc* const randomizep, AstVar* const genp,
                              AstVar* const stateGenp, AstVar* const sizeOkVarp,
                              AstVar* const finalOkVarp, AstNodeStmt* const undop,
                              AstNodeStmt* const setupFirstp, AstNodeStmt* const sizeSolvep) {
        FileLine* const fl = randomizep->fileline();
        AstVar* const retryVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsize_retry",
                                             randomizep->findBasicDType(VBasicDTypeKwd::INT)};
        retryVarp->funcLocal(true);
        randomizep->addDeclsp(retryVarp);
        const auto retryRefp
            = [&](VAccess access) { return new AstVarRef{fl, retryVarp, access}; };
        const auto retriesp = [&]() { return new AstConst{fl, s_sizeRetries}; };
        const auto okRefp = [&](AstVar* varp) { return new AstVarRef{fl, varp, VAccess::READ}; };
        AstNodeStmt* const finalSolvep = lastStmtp(randomizep);
        setupFirstp->addHereThisAsNext(
            new AstAssign{fl, retryRefp(VAccess::WRITE), new AstConst{fl, 0}});
        AstLoop* const loopp = new AstLoop{fl};
        setupFirstp->addHereThisAsNext(loopp);
        // A try between the first and the last does not report, the others do
        loopp->addStmtsp(newGenTextCallp(
            stateGenp, ".quiet_unsat(",
            new AstLogAnd{fl, new AstLtS{fl, new AstConst{fl, 0}, retryRefp(VAccess::READ)},
                          new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}}));
        loopp->addStmtsp(setupFirstp->unlinkFrBackWithNext());
        // Out of sizes: the setup, with the sizes excluded, stays to report why
        sizeSolvep->addNextHere(new AstLoopTest{fl, loopp, okRefp(sizeOkVarp)});
        // The solve of the elements reports unless more tries follow
        finalSolvep->addHereThisAsNext(newGenTextCallp(
            genp, ".quiet_unsat(", new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}));
        // Not after another failure, as reading a member of a null handle
        loopp->addStmtsp(
            new AstLoopTest{fl, loopp,
                            new AstLogAnd{fl,
                                          new AstLogAnd{fl, new AstLogNot{fl, okRefp(finalOkVarp)},
                                                        newGenTextExprp(genp, ".unsat()")},
                                          new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}}});
        loopp->addStmtsp(
            new AstAssign{fl, retryRefp(VAccess::WRITE),
                          new AstAdd{fl, retryRefp(VAccess::READ), new AstConst{fl, 1}}});
        loopp->addStmtsp(newGenTextCallp(genp, ".exclude_sizes()"));
        if (stateGenp != genp) {
            AstCExpr* const carryp = newGenTextExprp(genp, ".carry_size_exclusions(");
            carryp->add(new AstVarRef{fl, VN_CAST(stateGenp->user2p(), NodeModule), stateGenp,
                                      VAccess::READWRITE});
            carryp->add(")");
            loopp->addStmtsp(new AstStmtExpr{fl, carryp});
        }
        loopp->addStmtsp(undop->cloneTree(true));
        // A size solve the exclusions left unsatisfied was quiet
        randomizep->addStmtsp(new AstIf{
            fl,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl,
                              new AstLogAnd{fl, new AstLogNot{fl, okRefp(sizeOkVarp)},
                                            newGenTextExprp(genp, ".unsat()")},
                              new AstLtS{fl, new AstConst{fl, 0}, retryRefp(VAccess::READ)}},
                new AstLtS{fl, retryRefp(VAccess::READ), retriesp()}},
            newGenTextCallp(genp, ".report_unsat()")});
        // A last try failing for another reason, after quiet tries, reports the failure too
        randomizep->addStmtsp(new AstIf{
            fl,
            new AstLogAnd{
                fl, new AstLogAnd{fl, new AstLogNot{fl, okRefp(finalOkVarp)}, okRefp(sizeOkVarp)},
                new AstLogAnd{fl, new AstLtS{fl, new AstConst{fl, 0}, retryRefp(VAccess::READ)},
                              new AstLogNot{fl, newGenTextExprp(genp, ".unsat()")}}},
            newGenTextCallp(genp, ".report_retry_failure()")});
        randomizep->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(false)"));
        randomizep->addStmtsp(newGenTextCallp(genp, ".clear_size_exclusions()"));
        if (stateGenp != genp) {
            randomizep->addStmtsp(newGenTextCallp(stateGenp, ".quiet_unsat(false)"));
            randomizep->addStmtsp(newGenTextCallp(stateGenp, ".clear_size_exclusions()"));
        }
    }
    // The arrays of arrays the constraints of classp read the sizes of the elements of
    VInsertionSet<AstVar*> classElemSizeArrays(AstClass* const classp) const {
        VInsertionSet<AstVar*> arrVars;
        classp->foreachMember([&](AstClass*, AstConstraint* const constrp) {
            const auto it = m_constraintElemSizes.find(constrp);
            if (it != m_constraintElemSizes.end())
                arrVars.insert(it->second.begin(), it->second.end());
        });
        return arrVars;
    }
    // Statement making the element sizes variable of array of arrays arrVarp, or if start the
    // variable of their sizes before randomize(), hold the sizes its elements have: the solve
    // uses those of the elements the size solve keeps (see gateOnCurrentSize)
    AstNodeStmt* newElemSizesSyncp(FileLine* const fl, AstVar* const arrVarp,
                                   const bool start = false) {
        AstClass* const classp = VN_AS(arrVarp->user2p(), Class);
        std::pair<AstTask*, AstTask*>& tasks = m_elemSizesSyncTasks[arrVarp];
        AstTask*& taskp = start ? tasks.second : tasks.first;
        if (!taskp) {
            taskp
                = new AstTask{arrVarp->fileline(),
                              SmtUtil::elemSizesVarName(arrVarp, start ? "_start_sync" : "_sync")};
            taskp->classMethod(true);
            taskp->addStmtsp(newElemSizesSyncStmtsp(arrVarp->fileline(), arrVarp,
                                                    start ? getCreateElemSizesStartVar(arrVarp)
                                                          : m_elemSizesVars.at(arrVarp)));
            classp->addMembersp(taskp);
            m_memberMap.insert(classp, taskp);
        }
        AstTaskRef* const callp = new AstTaskRef{fl, taskp};
        callp->classOrPackagep(classp);
        return callp->makeStmt();
    }
    // The variable holding the sizes of the elements of array of arrays arrVarp before
    // randomize(), which they keep where no constraint on them is in force
    AstVar* getCreateElemSizesStartVar(AstVar* const arrVarp) {
        AstVar*& startVarp = m_elemSizesStartVars[arrVarp];
        if (startVarp) return startVarp;
        AstClass* const classp = VN_AS(arrVarp->user2p(), Class);
        startVarp = new AstVar{arrVarp->fileline(), VVarType::MEMBER,
                               SmtUtil::elemSizesVarName(arrVarp, "_start"),
                               m_elemSizesVars.at(arrVarp)->dtypep()};
        classp->addMembersp(startVarp);
        m_memberMap.insert(classp, startVarp);
        startVarp->user2p(classp);
        return startVarp;
    }
    // Statements resizing sizesVarp to array of arrays arrVarp, and setting each of its
    // elements to the size of the element of arrVarp
    AstNodeStmt* newElemSizesSyncStmtsp(FileLine* const fl, AstVar* const arrVarp,
                                        AstVar* const sizesVarp) {
        AstNodeDType* const elemDtp = sizesVarp->dtypep()->skipRefp()->subDTypep();
        AstCMethodHard* const arrSizep = new AstCMethodHard{
            fl, newMemberVarRefp(fl, arrVarp, VAccess::READ), VCMethod::DYN_SIZE};
        arrSizep->dtypep(elemDtp);
        AstCMethodHard* const resizep
            = new AstCMethodHard{fl, newMemberVarRefp(fl, sizesVarp, VAccess::READWRITE),
                                 VCMethod::DYN_RESIZE, arrSizep};
        resizep->dtypeSetVoid();
        AstVar* const idxVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_randArrayUniqueNames.get(""), elemDtp};
        AstNodeStmt* const stmtsp = resizep->makeStmt();
        stmtsp->addNext(new AstForeach{
            fl, new AstForeachHeader{fl, newMemberVarRefp(fl, arrVarp, VAccess::READ), idxVarp},
            new AstAssign{fl, newIdxElemp(fl, sizesVarp, idxVarp, VAccess::WRITE),
                          newIdxElemSizep(fl, arrVarp, idxVarp, elemDtp)}});
        return stmtsp;
    }
    // Statements of addElemSizeStage, for all the arrays of arrays it resizes the elements of
    struct ElemSizeStmts final {
        AstNodeStmt* checksp = nullptr;  // Checking the sizes, recording a failure
        AstNodeStmt* resizesp = nullptr;  // Resizing the elements
        AstNodeStmt* pinsp = nullptr;  // Pinning the sizes in the solve
        AstNodeStmt* exclsp = nullptr;  // Adding the sizes to the text excluding them
        AstNodeStmt* restoresp = nullptr;  // Putting the elements back
        AstNodeStmt* restoreBoundsp = nullptr;  // Likewise, for the bounding of the sizes
        AstNodeStmt* oversp = nullptr;  // Recording the elements with sizes over the limit
        AstNodeStmt* keepsp = nullptr;  // Keeping the sizes of those before the call
        AstNodeStmt* capsp = nullptr;  // Bounding the sizes of those
    };
    // The limit on the size of a randomized array, see VerilatedContext::randArrayMax
    static AstCExpr* newRandArrayMaxp(FileLine* const fl) {
        AstCExpr* const exprp
            = new AstCExpr{fl, AstCExpr::Pure{},
                           "static_cast<IData>(Verilated::threadContextp()->randArrayMax())"};
        exprp->dtypeSetUInt32();
        return exprp;
    }
    // Add to stmts those of array of arrays arrVarp, randomized by genp in funcp, with the
    // text of the sizes excluded in exclVarp, setting anyNewVarp if an element is first
    // recorded as over the limit, and bounding the sizes of those at capVarp
    void addElemSizeStmts(ElemSizeStmts& stmts, AstFunc* const funcp, AstVar* const genp,
                          AstVar* const arrVarp, AstVar* const exclVarp, AstVar* const anyNewVarp,
                          AstVar* const capVarp) {
        FileLine* const fl = funcp->fileline();
        AstVar* const sizesVarp = m_elemSizesVars.at(arrVarp);
        AstNodeDType* const elemDtp = sizesVarp->dtypep()->skipRefp()->subDTypep();
        // A loop over the elements of overVarp, with the body makeBodyp of the index
        const auto newLoopp = [&](AstVar* const overVarp, const auto& makeBodyp) {
            AstVar* const idxVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, m_randArrayUniqueNames.get(""), elemDtp};
            return new AstForeach{
                fl,
                new AstForeachHeader{fl, newMemberVarRefp(fl, overVarp, VAccess::READ), idxVarp},
                makeBodyp(idxVarp)};
        };
        const auto sizep = [&](AstVar* const idxVarp) {
            return newIdxElemp(fl, sizesVarp, idxVarp, VAccess::READ);
        };
        // Text of whether the size of element idxVarp is the one it has, formatted with
        // sizeArgsp
        const std::string sizeText
            = " (= (select " + SmtUtil::smtSymbol(sizesVarp->name()) + " %s) %s)";
        const auto sizeArgsp = [&](AstVar* const idxVarp) {
            return AstNode::addNext(
                new AstSFormatF{fl, "#x%08x", false, new AstVarRef{fl, idxVarp, VAccess::READ}},
                getConstFormat(sizep(idxVarp)));
        };
        stmts.checksp = AstNode::addNext(
            stmts.checksp, newLoopp(sizesVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
                return new AstStmtExpr{
                    fl, newArraySizeOkp(fl, arrVarp->prettyName() + "[]", sizep(idxVarp), genp)};
            }));
        stmts.resizesp = AstNode::addNext(
            stmts.resizesp, newLoopp(arrVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
                AstCMethodHard* const resizep
                    = new AstCMethodHard{fl, newIdxElemp(fl, arrVarp, idxVarp, VAccess::READWRITE),
                                         VCMethod::DYN_RESIZE, sizep(idxVarp)};
                resizep->dtypeSetVoid();
                return resizep->makeStmt();
            }));
        stmts.pinsp = AstNode::addNext(
            stmts.pinsp, newLoopp(sizesVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
                AstCMethodHard* const pinp = newGenMethodp(
                    fl, genp, VCMethod::RANDOMIZER_HARD,
                    new AstSFormatF{fl, "(__Vbv" + sizeText + ")", false, sizeArgsp(idxVarp)});
                // A name formatted at runtime is not kept as a constraint's variable name.
                // After every constraint with a source, and with none, as pin_var().
                pinp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
                return pinp->makeStmt();
            }));
        stmts.exclsp = AstNode::addNext(
            stmts.exclsp, newLoopp(sizesVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
                return new AstAssign{
                    fl, new AstVarRef{fl, exclVarp, VAccess::WRITE},
                    new AstSFormatF{
                        fl, "%s" + sizeText, false,
                        AstNode::addNext<AstNodeExpr, AstNodeExpr>(
                            new AstVarRef{fl, exclVarp, VAccess::READ}, sizeArgsp(idxVarp))}};
            }));
        // The elements as they are before they are resized
        AstVar* const copyVarp = new AstVar{fl, VVarType::BLOCKTEMP,
                                            m_uniqueNames.get("__Velem_sized"), arrVarp->dtypep()};
        copyVarp->funcLocal(true);
        funcp->addDeclsp(copyVarp);
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, copyVarp, VAccess::WRITE},
                                       newMemberVarRefp(fl, arrVarp, VAccess::READ)});
        for (AstNodeStmt** const restorespp : {&stmts.restoresp, &stmts.restoreBoundsp}) {
            *restorespp = AstNode::addNext(
                *restorespp, new AstAssign{fl, newMemberVarRefp(fl, arrVarp, VAccess::WRITE),
                                           new AstVarRef{fl, copyVarp, VAccess::READ}});
            (*restorespp)->addNext(newElemSizesSyncp(fl, arrVarp));
        }
        // Whether a solve in this call gave each element a size over the limit, as one the
        // constraints leave unbounded above
        AstVar* const overVarp = new AstVar{
            fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_over"), sizesVarp->dtypep()};
        overVarp->funcLocal(true);
        funcp->addDeclsp(overVarp);
        const auto overp = [&](AstVar* const idxVarp, const VAccess access) {
            return new AstDynArraySel{fl, new AstVarRef{fl, overVarp, access},
                                      new AstVarRef{fl, idxVarp, VAccess::READ}};
        };
        AstCMethodHard* const overResizep = new AstCMethodHard{
            fl, new AstVarRef{fl, overVarp, VAccess::READWRITE}, VCMethod::DYN_RESIZE,
            new AstCMethodHard{fl, newMemberVarRefp(fl, sizesVarp, VAccess::READ),
                               VCMethod::DYN_SIZE}};
        overResizep->dtypeSetVoid();
        VN_AS(overResizep->pinsp(), CMethodHard)
            ->dtypeFrom(sizesVarp->dtypep()->skipRefp()->subDTypep());
        stmts.oversp = AstNode::addNext(stmts.oversp, overResizep->makeStmt());
        stmts.oversp->addNext(newLoopp(sizesVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
            AstNodeStmt* const recordp
                = new AstAssign{fl, overp(idxVarp, VAccess::WRITE), new AstConst{fl, 1}};
            recordp->addNext(new AstAssign{fl, new AstVarRef{fl, anyNewVarp, VAccess::WRITE},
                                           new AstConst{fl, AstConst::BitTrue{}}});
            return new AstIf{fl,
                             new AstLogAnd{fl, new AstGt{fl, sizep(idxVarp), newRandArrayMaxp(fl)},
                                           new AstLogNot{fl, overp(idxVarp, VAccess::READ)}},
                             recordp};
        }));
        // The sizes the elements have before they are resized, as before the call, but for
        // the elements the outer array's resize added, which have none
        AstVar* const startVarp = getCreateElemSizesStartVar(arrVarp);
        funcp->addStmtsp(newElemSizesSyncp(fl, arrVarp, true));
        // Pins of the sizes of the elements recorded, to boundp of the index
        const auto newBoundsp = [&](const std::string& op, const auto& boundp) {
            return newLoopp(sizesVarp, [&](AstVar* const idxVarp) -> AstNodeStmt* {
                AstCMethodHard* const pinp = newGenMethodp(
                    fl, genp, VCMethod::RANDOMIZER_HARD,
                    new AstSFormatF{fl,
                                    "(__Vbv (" + op + " (select "
                                        + SmtUtil::smtSymbol(sizesVarp->name()) + " %s) %s))",
                                    false,
                                    AstNode::addNext(
                                        new AstSFormatF{fl, "#x%08x", false,
                                                        new AstVarRef{fl, idxVarp, VAccess::READ}},
                                        getConstFormat(boundp(idxVarp)))});
                pinp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
                return new AstIf{fl, overp(idxVarp, VAccess::READ), pinp->makeStmt()};
            });
        };
        const auto startp = [&](AstVar* const idxVarp) {
            return newIdxElemp(fl, startVarp, idxVarp, VAccess::READ);
        };
        stmts.keepsp = AstNode::addNext(stmts.keepsp, newBoundsp("=", startp));
        stmts.capsp = AstNode::addNext(
            stmts.capsp, newBoundsp("bvule", [&](AstVar* const idxVarp) -> AstNodeExpr* {
                AstNodeExpr* const capp = new AstVarRef{fl, capVarp, VAccess::READ};
                AstCond* const maxp
                    = new AstCond{fl, new AstGt{fl, startp(idxVarp), capp->cloneTree(false)},
                                  startp(idxVarp), capp};
                maxp->dtypeFrom(sizesVarp->dtypep()->skipRefp()->subDTypep());
                return maxp;
            }));
    }
    // After the final solve, which gave the sizes of the elements of the arrays of arrays
    // arrVars, check those sizes and resize the elements to them; then set up the constraints
    // again with the statements rebuildsp, and solve again with the sizes pinned, so that the
    // constraints on the elements of the elements see them (IEEE 1800-2023 18.5.8.1). If that
    // fails with those sizes, exclude them, put the elements back, and solve the sizes and then
    // the elements again, up to s_sizeRetries times, as addSizeRetries does for array sizes.
    void addElemSizeStage(AstFunc* const funcp, AstVar* const genp, AstVar* const sizeOkVarp,
                          AstVar* const finalOkVarp, const VInsertionSet<AstVar*>& arrVars,
                          AstNodeStmt* const rebuildsp) {
        FileLine* const fl = funcp->fileline();
        AstNode* rebuildLastp = rebuildsp;
        while (rebuildLastp->nextp()) rebuildLastp = rebuildLastp->nextp();
        // The setup for the solve of the sizes again, on a retry
        AstNodeStmt* const resetupsp = cloneStmtsp(rebuildsp, VN_AS(rebuildLastp, NodeStmt));
        // And on a solve bounding sizes over the limit
        AstNodeStmt* const boundSetupsp = cloneStmtsp(rebuildsp, VN_AS(rebuildLastp, NodeStmt));
        // The copies of the setup declare their locals again, in blocks of their own
        for (AstNode* const setupsp :
             {static_cast<AstNode*>(rebuildsp), static_cast<AstNode*>(resetupsp),
              static_cast<AstNode*>(boundSetupsp)}) {
            for (AstNode* np = setupsp; np; np = np->nextp()) {
                np->foreach([&](AstBegin* const blockp) {
                    blockp->name(m_uniqueNames.get(blockp->name()));
                });
                np->foreach(
                    [&](AstVar* const varp) { varp->name(m_uniqueNames.get(varp->name())); });
            }
        }
        AstVar* const retryVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_retry"),
                         funcp->findBasicDType(VBasicDTypeKwd::INT)};
        retryVarp->funcLocal(true);
        funcp->addDeclsp(retryVarp);
        // Text of a constraint excluding the sizes that failed, one more each retry
        AstVar* const exclVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_excl"),
                         funcp->findStringDType()};
        exclVarp->funcLocal(true);
        exclVarp->solverText(true);
        funcp->addDeclsp(exclVarp);
        // Whether an element was first recorded as over the limit
        AstVar* const anyNewVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_new_over"),
                         funcp->findBasicDType(VBasicDTypeKwd::BIT)};
        anyNewVarp->funcLocal(true);
        funcp->addDeclsp(anyNewVarp);
        // The bound of the sizes of such elements: 0 to keep their sizes, all ones for none
        AstVar* const capVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_cap"),
                         funcp->findUInt32DType()};
        capVarp->funcLocal(true);
        funcp->addDeclsp(capVarp);
        AstVar* const boundsVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Velem_size_bounds"),
                         funcp->findBasicDType(VBasicDTypeKwd::INT)};
        boundsVarp->funcLocal(true);
        funcp->addDeclsp(boundsVarp);
        ElemSizeStmts stmts;
        for (AstVar* const arrVarp : arrVars) {
            addElemSizeStmts(stmts, funcp, genp, arrVarp, exclVarp, anyNewVarp, capVarp);
        }
        const auto okp = [&]() {
            return new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                              new AstVarRef{fl, finalOkVarp, VAccess::READ}};
        };
        const auto newSolvep = [&]() {
            return new AstAssign{fl, new AstVarRef{fl, finalOkVarp, VAccess::WRITE},
                                 newSolverCallp(genp)};
        };
        const auto notLastTryp = [&]() {
            return new AstLtS{fl, new AstVarRef{fl, retryVarp, VAccess::READ},
                              new AstConst{fl, s_sizeRetries}};
        };
        const auto newExclAppendp = [&](const std::string& text) {
            return new AstAssign{fl, new AstVarRef{fl, exclVarp, VAccess::WRITE},
                                 new AstSFormatF{fl, "%s" + text, false,
                                                 new AstVarRef{fl, exclVarp, VAccess::READ}}};
        };
        funcp->addStmtsp(
            new AstAssign{fl, new AstVarRef{fl, retryVarp, VAccess::WRITE}, new AstConst{fl, 0}});
        const auto newExclHardp = [&]() {
            AstCMethodHard* const exclp
                = newGenMethodp(fl, genp, VCMethod::RANDOMIZER_HARD,
                                new AstSFormatF{fl, "(__Vbv (and true%s))", false,
                                                new AstVarRef{fl, exclVarp, VAccess::READ}});
            exclp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{}"});
            return exclp->makeStmt();
        };
        const auto capRefp = [&](VAccess access) { return new AstVarRef{fl, capVarp, access}; };
        const auto noCapp
            = [&]() { return new AstConst{fl, AstConst::WidthedValue{}, 32, 0xffffffffU}; };
        AstLoop* const loopp = new AstLoop{fl};
        loopp->addStmtsp(new AstLoopTest{fl, loopp, okp()});
        // A size the constraints leave unbounded above takes what the solver picks, mostly
        // over the limit; as for an array's size (see VlRandomizerState::boundSizes), each
        // element given one keeps the size it had if the constraints allow, else is bounded,
        // the bound doubled until they allow it. The elements a solve so bounded gives a size
        // over the limit are bounded too, a limited number of times.
        AstLoop* const boundLoopp = new AstLoop{fl};
        boundLoopp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, anyNewVarp, VAccess::WRITE},
                                            new AstConst{fl, AstConst::BitFalse{}}});
        boundLoopp->addStmtsp(stmts.oversp);
        boundLoopp->addStmtsp(new AstLoopTest{
            fl, boundLoopp,
            new AstLogAnd{fl, new AstVarRef{fl, anyNewVarp, VAccess::READ},
                          new AstLtS{fl, new AstVarRef{fl, boundsVarp, VAccess::READ},
                                     new AstConst{fl, s_sizeRetries}}}});
        boundLoopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, boundsVarp, VAccess::WRITE},
            new AstAdd{fl, new AstVarRef{fl, boundsVarp, VAccess::READ}, new AstConst{fl, 1}}});
        boundLoopp->addStmtsp(new AstAssign{fl, capRefp(VAccess::WRITE),
                                            new AstConst{fl, AstConst::WidthedValue{}, 32, 0}});
        AstLoop* const capLoopp = new AstLoop{fl};
        capLoopp->addStmtsp(stmts.restoreBoundsp);
        capLoopp->addStmtsp(boundSetupsp);
        capLoopp->addStmtsp(newExclHardp());
        capLoopp->addStmtsp(new AstIf{
            fl,
            new AstEq{fl, capRefp(VAccess::READ),
                      new AstConst{fl, AstConst::WidthedValue{}, 32, 0}},
            stmts.keepsp,
            new AstIf{fl, new AstNeq{fl, capRefp(VAccess::READ), noCapp()}, stmts.capsp}});
        // The last solve, with no bound, reports a size the constraints keep over the limit
        capLoopp->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(",
                                            new AstNeq{fl, capRefp(VAccess::READ), noCapp()}));
        capLoopp->addStmtsp(newSolvep());
        capLoopp->addStmtsp(new AstLoopTest{
            fl, capLoopp,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl, new AstLogNot{fl, new AstVarRef{fl, finalOkVarp, VAccess::READ}},
                              newGenTextExprp(genp, ".unsat()")},
                new AstNeq{fl, capRefp(VAccess::READ), noCapp()}}});
        // 0, 1, 2, 4, ..., then none once over the limit
        capLoopp->addStmtsp(new AstAssign{
            fl, capRefp(VAccess::WRITE),
            new AstCond{
                fl,
                new AstEq{fl, capRefp(VAccess::READ),
                          new AstConst{fl, AstConst::WidthedValue{}, 32, 0}},
                new AstConst{fl, AstConst::WidthedValue{}, 32, 1},
                new AstCond{fl, new AstGte{fl, capRefp(VAccess::READ), newRandArrayMaxp(fl)},
                            noCapp(),
                            new AstShiftL{fl, capRefp(VAccess::READ), new AstConst{fl, 1}, 32}}}});
        boundLoopp->addStmtsp(capLoopp);
        boundLoopp->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(false)"));
        boundLoopp->addStmtsp(new AstLoopTest{fl, boundLoopp, okp()});
        funcp->addStmtsp(
            new AstAssign{fl, new AstVarRef{fl, boundsVarp, VAccess::WRITE}, new AstConst{fl, 0}});
        loopp->addStmtsp(new AstIf{fl, okp(), boundLoopp});
        // Every size is checked before any element is resized
        loopp->addStmtsp(new AstIf{fl, okp(), stmts.checksp});
        loopp->addStmtsp(newAndNotFailedp(fl, finalOkVarp, genp));
        // The setup registers the arrays again, of their new elements
        AstNodeStmt* const solvesp = stmts.resizesp;
        solvesp->addNext(rebuildsp);
        solvesp->addNext(stmts.pinsp);
        // A try before the last does not report why it failed
        solvesp->addNext(newGenTextCallp(genp, ".quiet_unsat(", notLastTryp()));
        solvesp->addNext(newSolvep());
        loopp->addStmtsp(new AstIf{fl, okp(), solvesp});
        // Not after another failure, as of a size over the limit
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp,
            new AstLogAnd{
                fl,
                new AstLogAnd{fl, new AstLogNot{fl, new AstVarRef{fl, finalOkVarp, VAccess::READ}},
                              newGenTextExprp(genp, ".unsat()")},
                notLastTryp()}});
        loopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, retryVarp, VAccess::WRITE},
            new AstAdd{fl, new AstVarRef{fl, retryVarp, VAccess::READ}, new AstConst{fl, 1}}});
        loopp->addStmtsp(newExclAppendp(" (not (and true"));
        loopp->addStmtsp(stmts.exclsp);
        loopp->addStmtsp(newExclAppendp("))"));
        loopp->addStmtsp(stmts.restoresp);
        loopp->addStmtsp(resetupsp);
        loopp->addStmtsp(newExclHardp());
        loopp->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(false)"));
        loopp->addStmtsp(newSolvep());
        funcp->addStmtsp(loopp);
        funcp->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(false)"));
    }
    AstVar* addSizeSolvep(AstFunc* const randomizep, AstVar* const genp) {
        FileLine* const fl = randomizep->fileline();
        AstVar* const sizeOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsize_ok",
                                              randomizep->findBasicDType(VBasicDTypeKwd::BIT)};
        sizeOkVarp->funcLocal(true);
        randomizep->addDeclsp(sizeOkVarp);
        randomizep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, sizeOkVarp, VAccess::WRITE},
                                            newSolverCallp(genp, true)});
        return sizeOkVarp;
    }

    // Rebuild constraints after resize
    void addConstraintRebuild(AstFunc* const randomizep, AstVar* const setupGenp,
                              AstVar* const solveGenp, const VInsertionSet<AstVar*>& sizeArrayVars,
                              const VInsertionSet<AstVar*>& resizedArrayVars,
                              const MemberArrays& memberArrays,
                              const MemberArrays& gatedOnlyArrays,
                              const std::set<std::string>& writtenVars,
                              AstNodeStmt* const setupStmtsp) {
        FileLine* const fl = randomizep->fileline();
        syncStructSizes(resizedArrayVars, randomizep);
        for (AstVar* const arrVarp : sizeArrayVars) {
            addArrayElemRefresh(fl, arrVarp, randomizep, setupGenp);
        }
        // Member object arrays are registered when constraints use their elements
        for (const auto& pathMsel : memberArrays) {
            if (!writtenVars.count(pathMsel.first)) continue;
            const AstMemberRef* const mselp = pathMsel.second;
            addArrayElemRefresh(fl, mselp->varp(), randomizep, setupGenp, mselp);
        }
        randomizep->addStmtsp(implementConstraintsClear(fl, setupGenp));
        randomizep->addStmtsp(setupStmtsp);
        // The arrays are resized once, so their sizes must not change in the final solve. An
        // array a disabled constraint did not resize keeps its size, as the constraints on its
        // elements see (see gateOnCurrentSize)
        for (AstVar* const arrVarp : resizedArrayVars) {
            randomizep->addStmtsp(newSizeVarAssign(fl, arrVarp));
            randomizep->addStmtsp(newPinSizeVariable(fl, arrVarp, solveGenp));
        }
        for (const auto& pathMsel : memberArrays) {
            const AstMemberRef* const mselp = pathMsel.second;
            randomizep->addStmtsp(
                newIfNonNullp(fl, newPinSizeVariable(fl, mselp->varp(), solveGenp, mselp), mselp));
        }
        addGatedOnlyPins(fl, randomizep, solveGenp, gatedOnlyArrays);
    }

    // Classes whose own constraints call a function that is not pure (see
    // impureConstraintCalls), found on the first prepareClass, before any is lowered
    std::unordered_set<const AstClass*> m_impureCallClasses;
    bool m_impureCallsFound = false;
    void findImpureConstraintCalls() {
        if (m_impureCallsFound) return;
        m_impureCallsFound = true;
        v3Global.rootp()->foreach([&](AstClass* classp) {
            classp->foreach([&](AstConstraint* constrp) {
                if (hasImpureCalls(constrp)) m_impureCallClasses.insert(classp);
            });
        });
    }
    // Whether nodep calls a function or system function that is not pure, so would have
    // another effect when called again. $random and $urandom, which isPure() takes as pure,
    // advance the random state, also in a function nodep calls.
    static bool hasImpureCalls(AstNode* const nodep) {
        std::unordered_set<const AstNodeFTask*> visited;
        return hasImpureCalls(nodep, visited, true);
    }
    static bool hasImpureCalls(AstNode* const nodep,
                               std::unordered_set<const AstNodeFTask*>& visited,
                               const bool exprs) {
        bool impure = false;
        nodep->foreach([&](AstNode* np) {
            if (impure) return;
            if (VN_IS(np, Rand)) {
                impure = true;
            } else if (AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef)) {
                if (!refp->isPure()) {
                    impure = true;
                } else if (AstNodeFTask* const taskp = refp->taskp()) {
                    if (visited.insert(taskp).second && hasImpureCalls(taskp, visited, false)) {
                        impure = true;
                    }
                }
            } else if (exprs) {
                if (AstNodeExpr* const exprp = VN_CAST(np, NodeExpr)) {
                    if (!exprp->isPure()) impure = true;
                }
            }
        });
        return impure;
    }
    // Whether the constraints of classp or of a base call a function that is not pure, which
    // a retry of the size solve would call again, so the sizes are not retried. A pure
    // function may be called any number of times (IEEE 1800-2023 18.5.12).
    bool impureConstraintCalls(const AstClass* classp) const {
        while (classp) {
            if (m_impureCallClasses.count(classp)) return true;
            classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr;
        }
        return false;
    }

public:
    // CONSTRUCTORS
    SolverSmtLowering(VMemberMap& memberMap, V3UniqueNames& uniqueNames,
                      const RandModeVars& modeVars, ElemRandModes& elemModes,
                      const ClonedConstraints& cloneObjps, const RandDispatch& dispatch,
                      VNDeleter& deleter)
        : V3SolverLowering{memberMap,  uniqueNames, modeVars, elemModes,
                           cloneObjps, dispatch,    deleter} {
        findRandcClasses(v3Global.rootp());
        V3Randomize::constraintReadVars(v3Global.rootp(), m_constraintReadps);
        v3Global.rootp()->foreach([&](AstClass* const classp) {
            if (classp->extendsp())
                m_derivedClasses[classp->extendsp()->classp()].push_back(classp);
        });
        // The bounds a sum reads are of the constraints of any class, which are unlinked as
        // they are lowered, so all are found first, in one walk
        v3Global.rootp()->foreach([&](AstConstraint* const constrp) {
            for (AstNode* const itemp : VNList<AstNode>{constrp->itemsp()}) {
                if (AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach)) {
                    FastConstraintBuilder::elementBound(foreachp, m_uniqueNames, m_elementBounds);
                }
            }
        });
        SolverSmtDistSetupVisitor::apply(v3Global.rootp(), m_derivedClasses, m_phasedDistClasses);
    }
    ~SolverSmtLowering() override {
        for (auto& sites : m_elemSizeSites) {
            for (ElemSizeSite& site : sites.second) {
                if (site.guardp) VL_DO_DANGLING(site.guardp->deleteTree(), site.guardp);
            }
        }
        for (auto& idxVar : m_elemSizesIdxVars) {
            VL_DO_DANGLING(idxVar.second->deleteTree(), idxVar.second);
        }
        V3Stats::addStatSum("Randomize, Merged rand class handles", m_statNestedMerges);
        V3Stats::addStatSum("Randomize, Solved sizes of elements of arrays", m_statElemSizes);
        V3Stats::addStatSum("Randomize, Joint solves of objects reached twice", m_statJointSolves);
        V3Stats::addStatSum("Randomize, Own solves joining objects reached twice", m_statOwnJoins);
        for (auto& classEntry : m_gatedMemberPaths) {
            for (auto& pathEntry : classEntry.second)
                VL_DO_DANGLING(pathEntry.second->deleteTree(), pathEntry.second);
        }
        for (auto& entry : m_stagedFields) {
            if (entry.second.registrationsp)
                VL_DO_DANGLING(entry.second.registrationsp->deleteTree(),
                               entry.second.registrationsp);
        }
    }

    // Decide, once, before the first constraint, of a class or of a 'with' of randomize(), is
    // lowered, which arrays are declared element by element and which are sampled natively
    void decideScalars() {
        if (!m_scalarsDecided && v3Global.opt.fConstraintScalar()) {
            m_scalarsDecided = true;
            SolverScalarArrayVisitor{v3Global.rootp(), m_elemModes, m_dispatch};
        }
    }

    // V3SolverLowering
    void prepareClass(AstClass* classp) override {
        findImpureConstraintCalls();
        decideScalars();
        createRandomGenerator(classp);
    }
    void finish() override { m_staticReaches.makeBodies(); }
    void startClass(AstClass*) override {
        m_writtenVars.clear();  // Each class has its own set of written variables
    }
    // The array of arrays whose element nodep, a read of an element's size in a constraint,
    // selects, if the solve gives the sizes of its elements; else nullptr. Only a random dynamic
    // array or queue member of dynamic arrays or queues of integral values, its element selected
    // by the first index of a foreach over it, so of an element it has (IEEE 1800-2023 18.4,
    // 18.5.8.1).
    static AstVar* elemSizeArrayp(const AstCMethodHard* nodep,
                                  const AstConstraintForeach*& foreachpr) {
        if (nodep->method() != VCMethod::DYN_SIZE || !nodep->fromp()->user1()
            || SmtUtil::isSolveBeforeItem(nodep)) {
            return nullptr;
        }
        const AstNodeSel* const selp = VN_CAST(nodep->fromp(), NodeSel);
        const AstQueueSel* const queueSelp = VN_CAST(selp, QueueSel);
        if (!(VN_IS(selp, DynArraySel) || (queueSelp && !queueSelp->fromBack()))) return nullptr;
        const AstVarRef* const refp = VN_CAST(selp->fromp(), VarRef);
        const AstVarRef* const idxRefp = VN_CAST(selp->bitp(), VarRef);
        if (!refp || !idxRefp) return nullptr;
        const AstConstraintForeach* foreachp = nullptr;
        for (const AstNode* np = nodep; !foreachp && (np = np->aboveLoopp());) {
            const AstConstraintForeach* const overp = VN_CAST(np, ConstraintForeach);
            if (!overp) continue;
            const AstVarRef* const overRefp = VN_CAST(overp->headerp()->fromp(), VarRef);
            if (overRefp && overRefp->varp() == refp->varp()
                && overp->headerp()->elementsp() == idxRefp->varp()) {
                foreachp = overp;
            }
        }
        if (!foreachp) return nullptr;
        foreachpr = foreachp;
        AstVar* const varp = refp->varp();
        if (!varp->rand().isRandomizable() || varp->lifetime().isStatic()
            || !VN_IS(varp->user2p(), Class)) {
            return nullptr;
        }
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        if (!VN_IS(dtypep, DynArrayDType) && !VN_IS(dtypep, QueueDType)) return nullptr;
        const AstNodeDType* const elemDtp = dtypep->subDTypep()->skipRefp();
        if (!VN_IS(elemDtp, DynArrayDType) && !VN_IS(elemDtp, QueueDType)) return nullptr;
        if (!elemDtp->subDTypep()->skipRefp()->isIntegralOrPacked()) return nullptr;
        return varp;
    }
    // Get or create the variable holding the sizes of the elements of array of arrays arrVarp
    // for the solver, a dynamic array of their sizes, declared next to the array: the solve
    // gives its elements, and the elements of the array are resized to them (see
    // addElemSizeStage). It has the rand_mode() of the array, so is kept with it.
    AstVar* getCreateElemSizesVar(AstVar* const arrVarp, AstNodeDType* const intDtp) {
        AstVar*& sizesVarp = m_elemSizesVars[arrVarp];
        if (sizesVarp) return sizesVarp;
        FileLine* const fl = arrVarp->fileline();
        AstClass* const classp = VN_AS(arrVarp->user2p(), Class);
        AstDynArrayDType* const dtypep = new AstDynArrayDType{fl, intDtp};
        dtypep->dtypep(dtypep);
        v3Global.rootp()->typeTablep()->addTypesp(dtypep);
        sizesVarp = new AstVar{fl, VVarType::MEMBER, SmtUtil::elemSizesVarName(arrVarp), dtypep};
        classp->addMembersp(sizesVarp);
        m_memberMap.insert(classp, sizesVarp);
        sizesVarp->user2p(classp);
        sizesVarp->user1(arrVarp->user1());
        m_elemSizesArrays.emplace(sizesVarp, arrVarp);
        m_elemSizesIdxVars.emplace(sizesVarp, new AstVar{fl, VVarType::BLOCKTEMP, "__Vk", intDtp});
        return sizesVarp;
    }
    // The array of arrays sizesVarp holds the element sizes of, else nullptr
    AstVar* elemSizesArrayp(const AstVar* const sizesVarp) const {
        const auto it = m_elemSizesArrays.find(sizesVarp);
        return it == m_elemSizesArrays.end() ? nullptr : it->second;
    }
    // Reference to member varp of its class
    static AstVarRef* newMemberVarRefp(FileLine* const fl, AstVar* const varp,
                                       const VAccess access) {
        return new AstVarRef{fl, VN_AS(varp->user2p(), NodeModule), varp, access};
    }
    // Element at index idxVarp of array arrVarp, a member
    static AstNodeExpr* newIdxElemp(FileLine* const fl, AstVar* const arrVarp,
                                    AstVar* const idxVarp, const VAccess access) {
        AstVarRef* const arrRefp = newMemberVarRefp(fl, arrVarp, access);
        AstVarRef* const idxRefp = new AstVarRef{fl, idxVarp, VAccess::READ};
        if (VN_IS(arrVarp->dtypep()->skipRefp(), QueueDType)) {
            return new AstQueueSel{fl, arrRefp, idxRefp};
        }
        return new AstDynArraySel{fl, arrRefp, idxRefp};
    }
    // Size of the element at index idxVarp of array of arrays arrVarp
    static AstNodeExpr* newIdxElemSizep(FileLine* const fl, AstVar* const arrVarp,
                                        AstVar* const idxVarp, const AstNodeDType* const dtypep) {
        AstCMethodHard* const sizep = new AstCMethodHard{
            fl, newIdxElemp(fl, arrVarp, idxVarp, VAccess::READ), VCMethod::DYN_SIZE};
        sizep->dtypep(const_cast<AstNodeDType*>(dtypep));
        return sizep;
    }
    // Constraint item holding, for each element of array of arrays arrVarp, makeExprp of its
    // size in the solve, an element of sizesVarp, and the index of the element
    template <typename T_MakeExpr>
    AstConstraintForeach* newElemSizesItemp(FileLine* const fl, AstVar* const arrVarp,
                                            AstVar* const sizesVarp, const T_MakeExpr& makeExprp) {
        AstNodeDType* const elemDtp = sizesVarp->dtypep()->skipRefp()->subDTypep();
        AstVar* const idxVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_randArrayUniqueNames.get(""), elemDtp};
        AstNodeExpr* const sizep = newIdxElemp(fl, sizesVarp, idxVarp, VAccess::READ);
        sizep->user1(true);
        VN_AS(sizep, NodeSel)->fromp()->user1(true);
        AstNodeExpr* const exprp = makeExprp(sizep, idxVarp);
        exprp->dtypeSetBit();
        exprp->user1(true);
        // Of no column, as no constraint item states it, for reporting it unsatisfied
        FileLine* const implicitFlp = new FileLine{fl};
        implicitFlp->column(0, 0);
        return new AstConstraintForeach{
            fl, new AstForeachHeader{fl, newMemberVarRefp(fl, arrVarp, VAccess::READ), idxVarp},
            new AstConstraintExpr{implicitFlp, exprp}};
    }
    // The site of nodep, a read of the size of the element selected by the first index of
    // foreachp, its guard the conditions it is under, as ConstraintSizeGuardVisitor takes them,
    // and also those reading that index, of the element, so of each element in newSizeDefaults
    ElemSizeSite newElemSizeSite(const AstConstraintForeach* const foreachp,
                                 const AstNode* const nodep, AstVar* const sizesVarp) {
        const AstVar* const idxVarp = VN_AS(foreachp->headerp()->elementsp(), Var);
        // The loop variables of other foreaches, and of other indices, a guard cannot be copied
        // out of the foreach with
        std::unordered_set<const AstVar*> otherIdxVars;
        for (const AstNode* np = nodep; (np = np->aboveLoopp()) && !VN_IS(np, Constraint);) {
            if (const AstConstraintForeach* const overp = VN_CAST(np, ConstraintForeach)) {
                for (const AstNode* elemp = overp->headerp()->elementsp(); elemp;
                     elemp = elemp->nextp()) {
                    if (elemp != idxVarp) otherIdxVars.emplace(VN_CAST(elemp, Var));
                }
            }
        }
        ElemSizeSite site{sizesVarp, nullptr, false};
        const AstNode* childp = nodep;
        for (const AstNode* np = nodep; (np = np->aboveLoopp()) && !VN_IS(np, Constraint);
             childp = np) {
            AstNodeExpr* condp = nullptr;
            bool negate = false;
            if (const AstConstraintIf* const ifp = VN_CAST(np, ConstraintIf)) {
                condp = ifp->condp();
                negate = !inList(ifp->thensp(), childp);
                if (negate && !inList(ifp->elsesp(), childp)) condp = nullptr;
            } else if (const AstLogIf* const logIfp = VN_CAST(np, LogIf)) {
                if (childp == logIfp->rhsp()) condp = logIfp->lhsp();
            } else if (const AstCond* const condExprp = VN_CAST(np, Cond)) {
                condp = condExprp->condp();
                negate = childp == condExprp->elsep();
                if (!negate && childp != condExprp->thenp()) condp = nullptr;
            } else if (const AstConstraintExpr* const exprp = VN_CAST(np, ConstraintExpr)) {
                // In force only while the soft constraint holds (IEEE 1800-2023 18.5.13)
                if (exprp->isSoft()) condp = exprp->exprp();
            }
            if (!condp) continue;
            const bool uncopiable = condp->exists([&](AstNode* const termp) {
                if (VN_IS(termp, Dist)) return true;
                if (const AstNodeVarRef* const refp = VN_CAST(termp, NodeVarRef)) {
                    return otherIdxVars.count(refp->varp()) != 0;
                }
                AstNodeFTaskRef* const callp = VN_CAST(termp, NodeFTaskRef);
                return callp && (callp->user1() || !callp->isPure());
            });
            if (uncopiable) {
                site.always = true;
                continue;
            }
            AstNodeExpr* termp = condp->cloneTree(false);
            termp->foreach([&](AstVarRef* const refp) {
                if (refp->varp() == idxVarp) refp->varp(m_elemSizesIdxVars.at(sizesVarp));
            });
            if (negate) termp = SmtUtil::logicOp(new AstLogNot{termp->fileline(), termp}, termp);
            site.guardp
                = site.guardp
                      ? SmtUtil::logicOp(new AstLogAnd{termp->fileline(), site.guardp, termp},
                                         site.guardp, termp)
                      : termp;
        }
        return site;
    }
    // Whether nodep is in the list from headp
    static bool inList(const AstNode* headp, const AstNode* const nodep) {
        for (; headp; headp = headp->nextp()) {
            if (headp == nodep) return true;
        }
        return false;
    }
    // Replace nodep, a read of the size of an element of array of arrays arrVarp in constraint
    // constrp, as a[i].size(), with element i of the variable holding those sizes for the solve
    void lowerElemSize(AstConstraint* const constrp, const AstConstraintForeach* const foreachp,
                       AstCMethodHard* const nodep, AstVar* const arrVarp) {
        FileLine* const fl = nodep->fileline();
        AstVar* const sizesVarp = getCreateElemSizesVar(arrVarp, nodep->findIntDType());
        if (m_constraintElemSizes[constrp].insert(arrVarp)) {
            // The sizes are not negative
            constrp->addItemsp(
                newElemSizesItemp(fl, arrVarp, sizesVarp, [&](AstNodeExpr* const sizep, AstVar*) {
                    return new AstGteS{fl, sizep, new AstConst{fl, 0}};
                }));
        }
        AstVarRef* const sizesRefp = newMemberVarRefp(fl, sizesVarp, VAccess::READ);
        sizesRefp->user1(true);
        AstDynArraySel* const elemp = new AstDynArraySel{
            fl, sizesRefp, VN_AS(nodep->fromp(), NodeSel)->bitp()->unlinkFrBack()};
        elemp->user1(true);
        nodep->replaceWith(elemp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        // After the replacement, so a soft constraint it is under reads the size in the solve
        m_elemSizeSites[constrp].push_back(newElemSizeSite(foreachp, elemp, sizesVarp));
        ++m_statElemSizes;
    }
    // Whether nodep, a read of the size of the array at path, is within the index of an element
    // select of another array in constraint constrp, as arr[q.size()]; not q[q.size() - 1],
    // which the solve sizes q for
    bool inOtherSelectIndex(const AstConstraint* constrp, const AstNode* nodep,
                            const std::string& path) {
        return constrp->exists([&](const AstNodeSel* selp) {
            if (!selp->bitp()->exists([&](const AstNode* exprp) { return exprp == nodep; })) {
                return false;
            }
            // An element select of an element is of another array
            const AstNodeExpr* rootp = selp->fromp();
            while (const AstMemberRef* const refp = VN_CAST(rootp, MemberRef)) {
                rootp = refp->fromp();
            }
            return !VN_IS(rootp, VarRef) || buildMemberPath(selp->fromp()) != path;
        });
    }
    // Whether a constraint of classp reads the size of the array at path other than in the
    // index of an element select of another array
    bool readsSizeOutsideIndex(const AstClass* classp, const std::string& path) {
        return classp->existsMember([&](const AstClass*, const AstConstraint* constrp) {
            return constrp->exists([&](const AstCMethodHard* methodp) {
                return methodp->method() == VCMethod::DYN_SIZE
                       && buildMemberPath(methodp->fromp()) == path
                       && !inOtherSelectIndex(constrp, methodp, path);
            });
        });
    }
    void lowerConstraintMethod(AstNodeModule* modp, AstConstraint* constrp,
                               AstCMethodHard* nodep) override {
        // Replace '.size()' of a constrained array with a solver size variable
        FileLine* const fl = nodep->fileline();
        const AstConstraintForeach* foreachp = nullptr;
        if (AstVar* const arrVarp = elemSizeArrayp(nodep, foreachp)) {
            lowerElemSize(constrp, foreachp, nodep, arrVarp);
            return;
        }
        // The size of an associative array is not random (IEEE 1800-2023 18.4), so it stays
        // a state value
        if (nodep->fromp()->user1() && !SmtUtil::isSolveBeforeItem(nodep)
            && nodep->method() == VCMethod::DYN_SIZE) {
            AstClass* const classp = VN_AS(modp, Class);
            // The array is a member of this class, or of a rand member object (global
            // constraints, IEEE 1800-2023 18.5.8) reached through a member select chain
            AstNodeExpr* const arrayp = nodep->fromp();
            AstMemberRef* const memberRefp = VN_CAST(arrayp, MemberRef);
            AstNodeExpr* rootp = arrayp;
            while (AstMemberRef* const selp = VN_CAST(rootp, MemberRef)) rootp = selp->fromp();
            // Warning from ConstraintExprVisitor will be thrown
            if (!VN_IS(rootp, VarRef)) return;
            AstVar* const queueVarp
                = memberRefp ? memberRefp->varp() : VN_AS(arrayp, VarRef)->varp();
            // A size read only in the index of an element select of another array does not
            // constrain the size, which the array keeps, read as state (IEEE 1800-2023 18.4)
            const std::string path = buildMemberPath(arrayp);
            const bool sizeVarExists = memberRefp ? m_memberSizeVars.count(queueVarp) > 0
                                                  : queueVarp->user4p() != nullptr;
            if (!sizeVarExists && inOtherSelectIndex(constrp, nodep, path)
                && !readsSizeOutsideIndex(classp, path)) {
                return;
            }
            AstVar* const sizeVarp
                = memberRefp ? createOrGetMemberSizeVar(queueVarp, fl, nodep->findIntDType())
                             : createOrGetSizeVar(queueVarp, fl, nodep->findIntDType());
            const auto newSizeRefp = [&]() -> AstNodeExpr* {
                if (memberRefp) return buildMemberRefExprp(memberRefp, sizeVarp);
                return newSizeVarRefp(fl, sizeVarp);
            };
            // Each constraint sizing the array resizes it and guards its size, so
            // constraint_mode(0) leaves the array unchanged only when all are off
            if (m_constraintSizedArrays[constrp].insert(buildMemberPath(arrayp)).second) {
                AstTask* resizerTaskp = VN_AS(constrp->user3p(), Task);
                if (!resizerTaskp) {
                    resizerTaskp = newResizeConstrainedArrayTask(classp, constrp->name());
                    constrp->user3p(resizerTaskp);
                }
                AstCMethodHard* const resizep = new AstCMethodHard{
                    fl, arrayp->unlinkFrBack(), VCMethod::DYN_RESIZE, newSizeRefp()};
                resizep->dtypep(nodep->findVoidDType());
                resizerTaskp->addStmtsp(
                    newIfNonNullp(fl, new AstStmtExpr{fl, resizep}, memberRefp));
                // An unbounded size constraint lets the solver give the array more elements
                // than can be allocated, so each size is checked before any array is resized
                AstTask*& checkTaskp = m_constraintCheckTasks[constrp];
                if (!checkTaskp) {
                    checkTaskp = new AstTask{fl, constrp->name() + "_check_array_size"};
                    checkTaskp->classMethod(true);
                    classp->addMembersp(checkTaskp);
                }
                checkTaskp->addStmtsp(newIfNonNullp(
                    fl,
                    new AstStmtExpr{fl, newArraySizeOkp(fl, queueVarp, newSizeRefp(),
                                                        SmtUtil::getRandomGenerator(classp))},
                    memberRefp));

                // Since size variable is signed int, we need additional constraint
                // to make sure it is always >= 0.
                constrp->addItemsp(createSizeGteZeroConstraint(fl, sizeVarp, memberRefp));
                if (AstNodeConstraintItem* const boundp
                    = newQueueBoundConstraintp(fl, queueVarp, sizeVarp, memberRefp)) {
                    constrp->addItemsp(boundp);
                }
            }
            AstNodeExpr* const sizeRefp = newSizeRefp();
            sizeRefp->user1(true);
            if (!memberRefp) sizeRefp->user3p(queueVarp);
            nodep->replaceWith(sizeRefp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
        }
    }
    AstNodeExpr* lowerClassRandomize(AstClass* nodep, AstFunc* randomizep, AstVar* randModeVarp,
                                     bool keepSolution) override {
        VL_RESTORER(m_solveClassp);
        m_solveClassp = nodep;
        m_distNum = 0;
        m_setupEnds.erase(randomizep);
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* beginValp = nullptr;
        bool sizePhase = false;  // Sizes are solved and arrays resized before the final solve
        AstNodeStmt* roundsFirstp = nullptr;  // First statement of the solve
        AstNodeStmt* undoResizep = nullptr;  // Assigns back the arrays the size phase resizes
        AstVar* genp = SmtUtil::getRandomGenerator(nodep);
        if (genp) {
            std::map<AstClass*, std::set<std::string>> memberSizePaths;
            // Phase 1: Process all constraints (create tasks, run ConstraintExprVisitor)
            // Setup task refs are NOT added to setupAllTaskp here -- done in phase 2
            AstTask* const prepareArraysTaskp = createPrepareConstrainedArraysTask(nodep);
            nodep->foreachMember([&](AstClass* const classp, AstConstraint* const constrp) {
                AstTask* taskp = VN_AS(constrp->user2p(), Task);
                if (!taskp) {
                    taskp = newSetupConstraintTask(classp, constrp->name());
                    constrp->user2p(taskp);
                }

                if (AstTask* const resizeTaskp = VN_CAST(constrp->user3p(), Task)) {
                    AstTask* const resizeAllTaskp = getCreateAggrResizeTask(nodep);
                    AstTaskRef* const resizeTaskRefp
                        = new AstTaskRef{constrp->fileline(), resizeTaskp};
                    resizeTaskRefp->classOrPackagep(classp);
                    resizeAllTaskp->addStmtsp(
                        wrapIfConstraintMode(nodep, constrp, resizeTaskRefp->makeStmt()));
                    // A constraint turned off does not check its arrays either
                    const auto checkIt = m_constraintCheckTasks.find(constrp);
                    if (checkIt != m_constraintCheckTasks.end()) {
                        AstTaskRef* const checkTaskRefp
                            = new AstTaskRef{constrp->fileline(), checkIt->second};
                        checkTaskRefp->classOrPackagep(classp);
                        getCreateAggrCheckTask(nodep)->addStmtsp(
                            wrapIfConstraintMode(nodep, constrp, checkTaskRefp->makeStmt()));
                    }
                }

                if (constrp->itemsp()) {
                    // The guards are cloned for each randomize(), so deleted later
                    m_sizeRefs[constrp]
                        = ConstraintSizeGuardVisitor::apply(constrp->itemsp(), &m_deleter);
                    // Capture the original items under the same mode guard as the
                    // SMT setup. Inherited setup tasks retain their own metadata.
                    if (AstNodeStmt* fastp = FastConstraintBuilder::apply(
                            constrp->itemsp(), genp, true, &m_fastDistGens, &m_uniqueNames)) {
                        fastp = wrapIfConstraintMode(nodep, constrp, fastp);
                        // Test cloned owners before reading their modes or storage,
                        // exactly as the SMT setup below does.
                        const auto it = m_cloneObjps.find(constrp);
                        if (it != m_cloneObjps.end()) {
                            if (AstNodeExpr* const activep
                                = newHandlesActivep(m_memberMap, it->second.objp, true, true)) {
                                fastp = new AstIf{constrp->fileline(), activep, fastp};
                            }
                        }
                        taskp->addStmtsp(fastp);
                    }
                }
                if (constrp->itemsp()) {
                    ForeachSizeConjunctMover::apply(constrp->itemsp());
                    lowerDistConstraints(taskp, constrp->itemsp(), randModeVarp, genp,
                                         !m_phasedDistClasses.count(classp)
                                             && !m_cloneObjps.count(constrp));
                }
                VInsertionSet<AstVar*>& sizeArrays = m_sizeConstrainedArrays[classp];
                if (constrp->itemsp()) {
                    AstBegin* const holderp = SmtUtil::newItemsHolderp(
                        constrp->fileline(), constrp->itemsp()->unlinkFrBackWithNext());
                    taskp->addStmtsp(holderp);
                    const auto pathsIt = memberSizePaths.find(classp);
                    const std::set<std::string>& paths
                        = pathsIt != memberSizePaths.end()
                              ? pathsIt->second
                              : memberSizePaths.emplace(classp, gateMemberPaths(classp))
                                    .first->second;
                    // A constraint cloned from an object not coupled for its reads compares
                    // them only with the class's own rand class handles
                    const auto cloneIt = m_cloneObjps.find(constrp);
                    const bool ownHolders
                        = cloneIt != m_cloneObjps.end() && !cloneIt->second.allHolders;
                    const ConstraintExprVisitor exprVisitor{
                        classp,
                        m_memberMap,
                        m_staticReaches,
                        m_elementBounds,
                        {m_memberSizeVars, paths, &m_gatedMemberPaths[classp], &m_elemSizesVars},
                        holderp->declsp(),
                        nullptr,
                        genp,
                        randModeVarp,
                        m_writtenVars,
                        &m_uniqueConstraintId,
                        m_uniqueNames,
                        taskp,
                        &sizeArrays,
                        prepareArraysTaskp,
                        nullptr,
                        nullptr,
                        ownHolders,
                        m_dispatch.isMerged(classp),
                        &m_constraintReadps};
                    std::vector<ConstraintFuncCall>& calls = m_constraintFuncCalls[constrp];
                    const std::vector<ConstraintFuncCall>& newCalls = exprVisitor.funcCalls();
                    calls.insert(calls.end(), newCalls.begin(), newCalls.end());
                    // After the registrations the lowering added to the task, which the terms
                    // of the elements of a scalar array read (see elemTerm)
                    holderp->unlinkFrBack();
                    if (holderp->declsp()) skipInactiveElems(constrp, holderp);
                    AstNodeStmt* stmtsp = wrapIfConstraintMode(nodep, constrp, holderp);
                    // The constraints of objects of inactive handles are not solved
                    const auto it = m_cloneObjps.find(constrp);
                    if (it != m_cloneObjps.end()) {
                        if (AstNodeExpr* const activep
                            = newHandlesActivep(m_memberMap, it->second.objp, true, true)) {
                            stmtsp = new AstIf{constrp->fileline(), activep, stmtsp};
                        }
                    }
                    taskp->addStmtsp(stmtsp);
                    SmtUtil::replaceWithLowered(holderp);
                }
            });

            // Phase 2: Add setup task refs in depth order (deepest first = lowest priority)
            // Ensures outer-scope soft constraints override inner-scope (IEEE 18.5.13)
            {
                // Count nesting depth by GLOBAL_CONSTRAINT_SEPARATOR occurrences
                const auto constraintDepth = [](const AstConstraint* constrp) {
                    int depth = 0;
                    size_t pos = 0;
                    while ((pos = constrp->name().find(GLOBAL_CONSTRAINT_SEPARATOR, pos))
                           != std::string::npos) {
                        ++depth;
                        pos += std::strlen(GLOBAL_CONSTRAINT_SEPARATOR);
                    }
                    return depth;
                };
                int maxDepth = 0;
                nodep->foreachMember([&](AstClass* const, AstConstraint* const constrp) {
                    maxDepth = std::max(maxDepth, constraintDepth(constrp));
                });
                AstTask* const setupAllTaskp
                    = SmtUtil::getCreateConstraintSetupFunc(nodep, m_memberMap);
                // Unlowered ancestors have only their own registration blocks. A lowered
                // ancestor's setup already includes the remaining chain, so copy it just once.
                for (AstClass* parentClassp
                     = nodep->extendsp() ? nodep->extendsp()->classp() : nullptr;
                     parentClassp;
                     parentClassp
                     = parentClassp->extendsp() ? parentClassp->extendsp()->classp() : nullptr) {
                    if (AstTask* const parentSetupTaskp = VN_CAST(
                            m_memberMap.findMember(parentClassp, "__Vsetup_constraints"), Task)) {
                        copyVariableRegistrations(parentSetupTaskp, setupAllTaskp);
                    }
                    if (m_classWrittenVars.count(parentClassp)) break;
                }
                addNestedMerges(nodep, setupAllTaskp, genp);
                for (int d = maxDepth; d >= 0; --d) {
                    nodep->foreachMember(
                        [&](AstClass* const classp, AstConstraint* const constrp) {
                            if (constraintDepth(constrp) != d) return;
                            AstTask* const taskp = VN_AS(constrp->user2p(), Task);
                            AstTaskRef* const setupTaskRefp
                                = new AstTaskRef{constrp->fileline(), taskp};
                            setupTaskRefp->classOrPackagep(classp);
                            setupAllTaskp->addStmtsp(setupTaskRefp->makeStmt());
                        });
                }
                // After the constraints' registrations of the objects of the arrays, which
                // clear the names under the arrays' before registering theirs
                addElementMerges(nodep, setupAllTaskp, genp);
                if (AstNodeStmt* const pinsp = newClassElemModePinsp(nodep, genp)) {
                    setupAllTaskp->addStmtsp(pinsp);
                }
            }
            // For derived classes: save every array that has is size-constrained array to
            // generate array element refresh later
            VInsertionSet<AstVar*> sizeArrayVars;
            std::set<std::string>& writtenVars = m_classWrittenVars[nodep];
            writtenVars = m_writtenVars;
            if (nodep->extendsp()) {
                AstClass* parentClassp = nodep->extendsp()->classp();
                collectSizeConstrainedArrays(parentClassp, sizeArrayVars);
                while (parentClassp) {
                    // Inherited constraints were lowered, and their variables registered, there
                    const auto writtenIt = m_classWrittenVars.find(parentClassp);
                    if (writtenIt != m_classWrittenVars.end()) {
                        writtenVars.insert(writtenIt->second.begin(), writtenIt->second.end());
                    }
                    parentClassp
                        = parentClassp->extendsp() ? parentClassp->extendsp()->classp() : nullptr;
                }
            }
            roundsFirstp = implementConstraintsClear(fl, genp);
            randomizep->addStmtsp(roundsFirstp);

            const auto sizeArraysIt = m_sizeConstrainedArrays.find(nodep);
            if (sizeArraysIt != m_sizeConstrainedArrays.end()) {
                for (AstVar* const arrVarp : sizeArraysIt->second) sizeArrayVars.insert(arrVarp);
            }
            AstTask* const setupAllTaskp
                = SmtUtil::getCreateConstraintSetupFunc(nodep, m_memberMap);
            VInsertionSet<AstVar*> pinnedArrays = sizeArrayVars;
            MemberArrays memberArrays;
            addResizedArrays(nodep, pinnedArrays, memberArrays);
            const RetainedStructSizes retained = newRetainedStructSizes(
                nodep, pinnedArrays, {}, withGatedMemberArrays(nodep, memberArrays), {},
                randomizep, genp);
            if (retained.setupsp) randomizep->addStmtsp(retained.setupsp);
            if (!sizeArrayVars.empty() && prepareArraysTaskp->stmtsp()) {
                // Before the setup registers the elements
                randomizep->addStmtsp((new AstTaskRef{fl, prepareArraysTaskp})->makeStmt());
            }
            // The sizes of the elements of arrays of arrays, which the solve gives
            const VInsertionSet<AstVar*> elemSizeArrays = classElemSizeArrays(nodep);
            for (AstVar* const arrVarp : elemSizeArrays) {
                randomizep->addStmtsp(newElemSizesSyncp(fl, arrVarp));
            }
            AstTaskRef* const setupTaskRefp = new AstTaskRef{fl, setupAllTaskp};
            randomizep->addStmtsp(setupTaskRefp->makeStmt());
            if (AstVar* const randcStaticp = getCreateRandcStaticp(nodep)) {
                randomizep->addStmtsp(newRandcStaticp(fl, genp, randcStaticp, false));
            }
            const SizeDefaults sizeDefaults
                = addClassSizeDefaults(nodep, randomizep, genp, randModeVarp);

            addFrozenSizePins(pinnedArrays, memberArrays, randomizep, genp, randModeVarp);
            if (retained.pinsp) randomizep->addStmtsp(retained.pinsp);
            if (!ConstraintFuncRounds{classFuncCalls(nodep)}.lastRound()) {
                m_setupEnds[randomizep] = SetupEnd{lastStmtp(randomizep), genp};
            }

            // A member object array is randomized with the outer object, after its resize
            sizePhase = !sizeArrayVars.empty() || !memberArrays.empty() || !elemSizeArrays.empty();
            if (sizePhase) {
                // The setup, from roundsFirstp, which a retry of the size solve runs again
                AstNodeStmt* const setupLastp = lastStmtp(randomizep);
                // Before the solve, so outside of any function-call solve rounds
                AstNodeStmt* copiesp = nullptr;
                VInsertionSet<AstVar*> resizedArrays = pinnedArrays;
                resizedArrays.insert(elemSizeArrays.begin(), elemSizeArrays.end());
                undoResizep = newResizeUndop(randomizep, resizedArrays, memberArrays, copiesp);
                roundsFirstp->addHereThisAsNext(copiesp);
                // A size the elements cannot be solved with is excluded and the sizes solved
                // again, except where the setup is not one run of statements
                const bool retry = undoResizep
                                   && !impureConstraintCalls(nodep)
                                   && !ConstraintFuncRounds{classFuncCalls(nodep)}.lastRound();
                AstVar* const sizeOkVarp = addSizeSolvep(randomizep, genp);
                AstTask* const checkAllTaskp
                    = VN_AS(m_memberMap.findMember(nodep, "__Vcheck_constrained_arrays"), Task);
                AstTask* const resizeAllTaskp
                    = VN_AS(m_memberMap.findMember(nodep, "__Vresize_constrained_arrays"), Task);
                const auto addResizep = [&]() {
                    // Every solved size is checked before any array is resized
                    if (checkAllTaskp) {
                        randomizep->addStmtsp(
                            new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                      (new AstTaskRef{fl, checkAllTaskp})->makeStmt(), nullptr});
                        randomizep->addStmtsp(newAndNotFailedp(fl, sizeOkVarp, genp));
                    }
                    if (resizeAllTaskp) {
                        randomizep->addStmtsp(
                            new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                      (new AstTaskRef{fl, resizeAllTaskp})->makeStmt(), nullptr});
                    }
                    // The elements the resize added have their sizes too
                    for (AstVar* const arrVarp : elemSizeArrays) {
                        randomizep->addStmtsp(
                            new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                      newElemSizesSyncp(fl, arrVarp)});
                    }
                };
                addResizep();
                AstNodeStmt* const rebuildAfterp = lastStmtp(randomizep);
                addConstraintRebuild(randomizep, genp, genp, sizeArrayVars, pinnedArrays,
                                     memberArrays, gatedOnlyMemberArrays(nodep, memberArrays),
                                     writtenVars, (new AstTaskRef{fl, setupAllTaskp})->makeStmt());
                // The solve after resizing keeps the sizes the first solve kept, their arrays
                // being resized, so pinned
                if (sizeDefaults.taskp) addSizeDefaultsCall(randomizep, genp, sizeDefaults);
                AstNodeStmt* const rebuildLastp = lastStmtp(randomizep);

                AstVar* const finalOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfinal_ok",
                                                       nodep->findBasicDType(VBasicDTypeKwd::BIT)};
                finalOkVarp->funcLocal(true);
                randomizep->addDeclsp(finalOkVarp);
                // A failed solve after the elements of arrays of arrays are resized leaves the
                // values the solve before it wrote (IEEE 1800-2023 18.6.3)
                if (keepSolution || !elemSizeArrays.empty())
                    randomizep->addStmtsp(newGenCallp(genp, VCMethod::RANDOMIZER_KEEP_PRIOR));
                if (retry) randomizep->addStmtsp(newGenTextCallp(genp, ".quiet_unsat(true)"));
                randomizep->addStmtsp(newFinalSolvep(fl, sizeOkVarp, finalOkVarp, genp));
                if (retry) {
                    addSizeRetries(randomizep, genp, sizeOkVarp, finalOkVarp, undoResizep,
                                   roundsFirstp, setupLastp, rebuildAfterp, rebuildLastp,
                                   addResizep);
                }
                if (!elemSizeArrays.empty()) {
                    addElemSizeStage(
                        randomizep, genp, sizeOkVarp, finalOkVarp, elemSizeArrays,
                        cloneStmtsp(VN_AS(rebuildAfterp->nextp(), NodeStmt), rebuildLastp));
                    // Else after the basic randomization, see finishClassRandomize
                    if (!keepSolution) {
                        randomizep->addStmtsp(newGenCallp(
                            genp, VCMethod::RANDOMIZER_END_PRIOR,
                            new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                       new AstVarRef{fl, finalOkVarp, VAccess::READ}}));
                    }
                }

                beginValp = new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                       new AstVarRef{fl, finalOkVarp, VAccess::READ}};
            } else {
                beginValp = newSolverCallp(genp);
            }
            if (randModeVarp) {
                AstNodeModule* const randModeClassp = VN_AS(randModeVarp->user2p(), Class);
                AstNodeFTask* const newp
                    = VN_AS(m_memberMap.findMember(randModeClassp, "new"), NodeFTask);
                UASSERT_OBJ(newp, randModeClassp, "No new() in class");
                addSetRandMode(newp, genp, randModeVarp);
            }
            if (AstVar* const staticRandModeVarp = getStaticRandModeVar(nodep)) {
                // Wire the shared static rand_mode queue into the class generator.
                AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(nodep, "new"), NodeFTask);
                UASSERT_OBJ(newp, nodep, "No new() in class");
                addSetStaticRandMode(newp, genp, staticRandModeVarp);
            }
        } else {
            beginValp = new AstConst{fl, AstConst::WidthedValue{}, 32, 1};
        }

        if (genp && (m_dispatch.isMerged(nodep) || m_dispatch.jointMerges(nodep))) {
            addNestedMergeBody(nodep, randomizep, genp);
        }
        AstFunc* const updatep = addUpdateRandVarsBody(nodep, randomizep);
        // A copy of the object has its own rand_mode state
        if (genp && randModeVarp) addSetRandMode(updatep, genp, randModeVarp);
        // Before the solve, as the size phase has its own. Also to undo the solve when a size
        // it solves fails its check after it (see addAfterClassSolve).
        if (genp && !sizePhase
            && (keepSolution || m_memberMap.findMember(nodep, "__Vcheck_constrained_arrays"))) {
            randomizep->addStmtsp(newGenCallp(genp, VCMethod::RANDOMIZER_KEEP_PRIOR));
        }
        m_classSolves[nodep]
            = ClassSolve{sizePhase, roundsFirstp, genp, undoResizep, keepSolution};
        if (sizePhase) m_setupEnds.erase(randomizep);
        return beginValp;
    }
    bool addSetupMerges(AstClass* nodep, AstFunc* randomizep, AstNodeExpr* condp,
                        const std::function<AstNodeStmt*(AstVar*)>& newMergesp) override {
        const auto it = m_setupEnds.find(randomizep);
        if (it == m_setupEnds.end()) {
            VL_DO_DANGLING(condp->deleteTree(), condp);
            return false;
        }
        const SetupEnd solve = it->second;
        m_setupEnds.erase(it);
        ++m_statOwnJoins;
        FileLine* const fl = nodep->fileline();
        AstNodeStmt* const stmtsp
            = newGenMethodp(fl, solve.genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                            new AstConst{fl, AstConst::BitTrue{}})
                  ->makeStmt();
        stmtsp->addNext(newMergesp(solve.genp));
        stmtsp->addNext(newGenMethodp(fl, solve.genp, VCMethod::RANDOMIZER_SET_NESTED_BUSY,
                                      new AstConst{fl, AstConst::BitFalse{}})
                            ->makeStmt());
        solve.setupEndp->addNextHere(new AstIf{fl, condp, stmtsp});
        return true;
    }
    void finishClassRandomize(AstClass* nodep, AstFunc* randomizep, AstFunc* basicRandomizep,
                              AstNodeStmt* afterp, AstNodeStmt* failp) override {
        const ClassSolve& solve = m_classSolves[nodep];
        if (solve.roundsFirstp) {
            addFuncRounds(randomizep, solve.roundsFirstp, solve.genp, solve.genp,
                          randomizep->fvarp(), classFuncCalls(nodep));
        }
        FileLine* const fl = nodep->fileline();
        randomizep->addStmtsp(newBasicAfterSolvep(
            randomizep->fvarp(),
            new AstAssign{fl, new AstVarRef{fl, randomizep->fvarp(), VAccess::WRITE},
                          new AstFuncRef{fl, basicRandomizep}},
            solve.keepSolution ? solve.genp : nullptr, solve.keepSolution, afterp, failp,
            solve.undoResizep));
        // A failed call leaves the static randc cycles alone
        if (AstVar* const randcStaticp = solve.genp ? getCreateRandcStaticp(nodep) : nullptr) {
            randomizep->addStmtsp(new AstIf{fl,
                                            new AstVarRef{fl, randomizep->fvarp(), VAccess::READ},
                                            newRandcStaticp(fl, solve.genp, randcStaticp, true)});
        }
    }
    void addAfterClassSolve(AstClass* nodep, AstFunc* randomizep) override {
        // Size-only resize fallback (no element constraint, so no two-pass phase).
        // Must run after the solver .next() that sets the size variable.
        if (m_classSolves[nodep].sizePhase) return;
        if (AstTask* const resizeAllTaskp
            = VN_AS(m_memberMap.findMember(nodep, "__Vresize_constrained_arrays"), Task)) {
            FileLine* const fl = nodep->fileline();
            // Every solved size is checked before any array is resized
            if (AstTask* const checkAllTaskp
                = VN_AS(m_memberMap.findMember(nodep, "__Vcheck_constrained_arrays"), Task)) {
                randomizep->addStmtsp(
                    new AstIf{fl, new AstVarRef{fl, randomizep->fvarp(), VAccess::READ},
                              (new AstTaskRef{fl, checkAllTaskp})->makeStmt()});
                AstVar* const genp = SmtUtil::getRandomGenerator(nodep);
                randomizep->addStmtsp(newAndNotFailedp(fl, randomizep->fvarp(), genp));
                // A failed check leaves the values the solve wrote (IEEE 1800-2023 18.6.3)
                if (!m_classSolves[nodep].keepSolution) {
                    randomizep->addStmtsp(
                        newGenCallp(genp, VCMethod::RANDOMIZER_END_PRIOR,
                                    new AstVarRef{fl, randomizep->fvarp(), VAccess::READ}));
                }
            }
            // Not if the solve failed (IEEE 1800-2023 18.6.3)
            randomizep->addStmtsp(new AstIf{fl,
                                            new AstVarRef{fl, randomizep->fvarp(), VAccess::READ},
                                            (new AstTaskRef{fl, resizeAllTaskp})->makeStmt()});
        }
    }
    void lowerInlineRandomize(AstNodeFTaskRef* nodep, AstClass* classp, AstFunc* randomizeFuncp,
                              AstNode* capturedTreep, const AstVar* thisVarp, AstNodeStmt* basicp,
                              AstNodeExpr* elemsp, AstNodeStmt* elemsFailp, AstNodeStmt* afterp,
                              AstNodeStmt* failp) override {
        VL_RESTORER(m_solveClassp);
        m_solveClassp = classp;
        m_setupEnds.erase(randomizeFuncp);
        AstVar* const classGenp = SmtUtil::getRandomGenerator(classp);
        StagedFieldGroup& classStaged = stagedFields(classp);
        StagedFieldGroup inlineStaged;
        inlineStaged.ownerp = classStaged.ownerp;
        inlineStaged.parentp = &classStaged;
        AstVar* priorPhasep = nullptr;
        std::vector<ConstraintFuncCall> calls = std::move(m_inlineDerivedCalls[classp]);
        m_inlineDerivedCalls.erase(classp);
        AstVar* const localGenp
            = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, "randomizer",
                         classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        localGenp->funcLocal(true);

        // Last statement before the solve, which starts with registering the arrays' elements
        AstNode* const solveAfterp
            = randomizeFuncp->stmtsp() ? randomizeFuncp->stmtsp()->lastp() : nullptr;
        // At least the call of the pre-randomize phase
        UASSERT_OBJ(solveAfterp, nodep, "No statement before the solve");
        // Add constraints clearing code. A retry of the size solve runs the setup again, so it
        // starts without the constraints of an earlier try.
        if (classGenp) {
            randomizeFuncp->addStmtsp(
                implementConstraintsClear(randomizeFuncp->fileline(), classGenp));
        } else {
            randomizeFuncp->addStmtsp(implementConstraintsClear(nodep->fileline(), localGenp));
        }

        randomizeFuncp->addDeclsp(localGenp);

        AstNodeStmt* classSetupCallp = nullptr;
        // The sizes of the elements of arrays of arrays, which the class constraints solve
        const VInsertionSet<AstVar*> elemSizeArrays
            = classGenp ? classElemSizeArrays(classp) : VInsertionSet<AstVar*>{};
        for (AstVar* const arrVarp : elemSizeArrays) {
            randomizeFuncp->addStmtsp(newElemSizesSyncp(nodep->fileline(), arrVarp));
        }
        // Copy (derive) class constraints if present
        if (classGenp) {
            AstTask* const constrSetupFuncp
                = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
            AstTaskRef* const callp = new AstTaskRef{nodep->fileline(), constrSetupFuncp};
            classSetupCallp = callp->makeStmt();
            randomizeFuncp->addStmtsp(classSetupCallp);
            randomizeFuncp->addStmtsp(new AstAssign{
                nodep->fileline(), new AstVarRef{nodep->fileline(), localGenp, VAccess::WRITE},
                new AstVarRef{nodep->fileline(), VN_AS(classGenp->user2p(), NodeModule), classGenp,
                              VAccess::READ}});
        }

        // The randc cycles continue across calls (IEEE 1800-2023 18.4.2), but this call's
        // generator also holds its own constraints, so only its randc cycles are kept
        AstVar* const randcHistoryp = !m_randcClasses.count(classp) ? nullptr
                                      : classGenp                   ? classGenp
                                                  : getCreateRandcHistoryp(classp);
        if (randcHistoryp && !classGenp) {
            randomizeFuncp->addStmtsp(
                newRandcHistoryFromp(nodep->fileline(), localGenp, randcHistoryp));
        }
        AstVar* const randcStaticp = getCreateRandcStaticp(classp);
        if (randcStaticp) {
            randomizeFuncp->addStmtsp(
                newRandcStaticp(nodep->fileline(), localGenp, randcStaticp, false));
        }

        // Set rand mode if present (not needed if classGenp exists and was copied)
        AstVar* const randModeVarp = RandModeVars::randModeVarp(classp);
        if (!classGenp && randModeVarp) addSetRandMode(randomizeFuncp, localGenp, randModeVarp);
        if (!classGenp) {
            if (AstVar* const sVarp = getStaticRandModeVar(classp)) {
                addSetStaticRandMode(randomizeFuncp, localGenp, sVarp);
            }
        }

        // Generate constraint setup code and a hardcoded call to the solver
        AstBegin* const holderp = SmtUtil::newItemsHolderp(nodep->fileline(), capturedTreep);
        AstBegin* const setupBlockp
            = new AstBegin{nodep->fileline(), "__Vsetup_constraints", holderp, true};
        // Analyze before dist loses its membership/weight/soft-priority structure.
        AstNodeStmt* const fastStmtsp = FastConstraintBuilder::apply(
            holderp->declsp(), localGenp, true, &m_fastDistGens, &m_uniqueNames);
        // For the solve after a size solve, which starts from a copy of the class's generator
        AstNodeStmt* fastCopyp = fastStmtsp ? fastStmtsp->cloneTree(true) : nullptr;
        // Its blocks renamed, so the locals they hold, flattened into the function, are not
        // declared twice
        if (fastCopyp) {
            fastCopyp->foreachAndNext(
                [&](AstBegin* blockp) { blockp->name(m_uniqueNames.get(blockp->name())); });
        }
        randomizeFuncp->addStmtsp(fastStmtsp);
        // Dist bucket draws go into the function, ahead of the constraints reading them
        lowerDistConstraints(randomizeFuncp, VN_AS(holderp->declsp(), NodeConstraintItem),
                             randModeVarp, localGenp,
                             !m_phasedDistClasses.count(classp) && calls.empty()
                                 && distSetupUnphased(holderp->declsp()));
        capturedTreep = holderp->declsp();
        randomizeFuncp->addStmtsp(setupBlockp);
        // With a class generator the class setup above added them
        if (!classGenp) {
            if (AstNodeStmt* const pinsp = newClassElemModePinsp(classp, localGenp)) {
                randomizeFuncp->addStmtsp(pinsp);
            }
        }

        // Pre-scan captured tree for .size on dynamic arrays and queues and replace
        // with size variables, using shared createOrGetSizeVar helper.
        // After CaptureVisitor, fromp() of .size is AstMemberRef (not VarRef),
        // so extract the underlying variable from the MemberRef chain.
        // Collect the class-wide resize call and the with-block's own resize
        // statements to run after a successful solver call.
        AstNodeStmt* resizeStmtsp = nullptr;
        // Checks of the sizes so resized, run before any of them, recording a failure in the
        // generators they name
        AstNodeStmt* checkStmtsp = nullptr;
        if (AstTask* const resizeAllTaskp
            = VN_AS(m_memberMap.findMember(classp, "__Vresize_constrained_arrays"), Task)) {
            resizeStmtsp = (new AstTaskRef{nodep->fileline(), resizeAllTaskp})->makeStmt();
        }
        if (AstTask* const checkAllTaskp
            = VN_AS(m_memberMap.findMember(classp, "__Vcheck_constrained_arrays"), Task)) {
            checkStmtsp = (new AstTaskRef{nodep->fileline(), checkAllTaskp})->makeStmt();
        }
        VInsertionSet<AstVar*> inlineSizedArrays;  // Arrays of classp this with-block resizes
        MemberArrays memberArrays;  // Arrays of member objects this call resizes
        {
            std::vector<AstCMethodHard*> sizeMethodps;
            capturedTreep->foreachAndNext([&](AstCMethodHard* methodp) {
                // Not of an associative array, whose size is not random (IEEE 1800-2023 18.4)
                if (methodp->method() == VCMethod::DYN_SIZE
                    && !SmtUtil::isSolveBeforeItem(methodp)) {
                    sizeMethodps.push_back(methodp);
                }
            });
            SizeRefTerms sizeRefs;  // Size references
            addClassSizeRefs(classp, sizeRefs);
            for (AstCMethodHard* const methodp : sizeMethodps) {
                // Extract array variable from fromp (VarRef or MemberRef after capture)
                AstVar* arrVarp = nullptr;
                AstNodeExpr* const rootExprp = methodp->fromp();
                if (AstMemberRef* memberRefp = VN_CAST(rootExprp, MemberRef)) {
                    arrVarp = memberRefp->varp();
                    // A non-random array is not randomized however it is reached (IEEE
                    // 1800-2023 18.4), so its size is a state value
                    if (!arrVarp->rand().isRandomizable()) continue;
                    while (VN_IS(memberRefp->fromp(), MemberRef)) {
                        memberRefp = VN_CAST(memberRefp->fromp(), MemberRef);
                    }
                    // Only variables that are part of object that randomize is called on shall be
                    // randomized (18.6.1), skip randomization if deepest variable is reference to
                    // __Vthis
                    const AstNodeExpr* const fromp = memberRefp->fromp();
                    if (const AstVarRef* const varRefp = VN_CAST(fromp, VarRef)) {
                        if (varRefp->varp() == thisVarp) continue;
                    } else {
                        fromp->v3warn(E_UNSUPPORTED, "Unsupported: Unsupported size constraint "
                                                     "inside 'with' statement of type "
                                                         << fromp->dtypep()->prettyTypeNameQ());
                        continue;
                    }
                } else if (AstVarRef* const varRefp = VN_CAST(rootExprp, VarRef)) {
                    arrVarp = varRefp->varp();
                }
                if (!arrVarp) continue;
                // Only handle rand-declared dynamic array and queue variables
                if (!arrVarp->rand().isRandomizable()) continue;
                FileLine* const fl = methodp->fileline();
                // An array of a rand member object has the size variable of the class
                // constraints reaching it, and is resized by each with-block sizing it.
                // The size of an array of another object is a state value.
                const bool viaMember = VN_IS(rootExprp, MemberRef);
                if (viaMember && !rootExprp->user1()) continue;
                const std::string memberPath = viaMember ? buildMemberPath(rootExprp) : "";
                AstVar* const sizeVarp
                    = viaMember ? createOrGetMemberSizeVar(arrVarp, fl, methodp->findIntDType())
                                : createOrGetSizeVar(arrVarp, fl, methodp->findIntDType());
                // arrVarp and sizeVarp may live in a base class when the
                // array is inherited; route VarRefs through their declaring
                // class so V3Scope can resolve them.
                // Each with-block sizing the array resizes it, even if another created sizeVarp
                if (viaMember ? !memberArrays.count(memberPath)
                              : inlineSizedArrays.insert(arrVarp)) {
                    AstNodeExpr* const resizeVarRefp = buildMemberRefExprp(rootExprp, arrVarp);
                    if (viaMember)
                        memberArrays.emplace(memberPath, VN_AS(resizeVarRefp, MemberRef));
                    AstNodeExpr* const sizeExprp = buildMemberRefExprp(rootExprp, sizeVarp);
                    // Append size >= 0 constraint so ConstraintExprVisitor processes it
                    capturedTreep->addNext(createSizeGteZeroConstraint(fl, sizeVarp, rootExprp));
                    // An array of a member object is checked and resized only through non-null
                    // handles, as a guard may keep its size out of the solve
                    const AstMemberRef* const mselp = VN_CAST(resizeVarRefp, MemberRef);
                    checkStmtsp = AstNode::addNext(
                        checkStmtsp,
                        newIfNonNullp(
                            fl,
                            new AstStmtExpr{fl, newArraySizeOkp(fl, arrVarp,
                                                                sizeExprp->cloneTree(false),
                                                                localGenp)},
                            mselp));
                    if (AstNodeConstraintItem* const boundp
                        = newQueueBoundConstraintp(fl, arrVarp, sizeVarp, rootExprp)) {
                        capturedTreep->addNext(boundp);
                    }
                    AstCMethodHard* const resizep
                        = new AstCMethodHard{fl, resizeVarRefp, VCMethod::DYN_RESIZE, sizeExprp};
                    resizep->dtypep(methodp->findVoidDType());
                    resizeStmtsp = AstNode::addNext(
                        resizeStmtsp, newIfNonNullp(fl, new AstStmtExpr{fl, resizep}, mselp));
                }
                AstNodeExpr* const sizeNodeExprp = buildMemberRefExprp(rootExprp, sizeVarp);
                if (viaMember) {
                    // Of a member object, so always taken as constrained
                    addSizeRef(arrVarp, nullptr, sizeRefs);
                } else {
                    sizeNodeExprp->user3p(arrVarp);
                }
                methodp->replaceWith(sizeNodeExprp);
                VL_DO_DANGLING(methodp->deleteTree(), methodp);
            }
            for (const auto& ref : ConstraintSizeGuardVisitor::apply(capturedTreep, nullptr)) {
                addSizeRef(ref.arrVarp, ref.guardp, sizeRefs);
            }
            ForeachSizeConjunctMover::apply(capturedTreep);
            const SizeDefaults defaults
                = newSizeDefaults(nodep->fileline(), nullptr, randomizeFuncp, sizeRefs);
            if (defaults.itemsp) {
                capturedTreep->addNext(defaults.itemsp);
                if (defaults.snapshotsp) setupBlockp->addHereThisAsNext(defaults.snapshotsp);
                randomizeFuncp->addStmtsp(newFastDisablep(nodep->fileline(), localGenp));
                fastCopyp
                    = AstNode::addNext(fastCopyp, newFastDisablep(nodep->fileline(), localGenp));
            }
        }

        // Keep an independent copy of the lowered with-block constraints to rebuild
        // them against post-resize arrays if a size phase is needed below.
        AstBegin* const capturedClonep
            = SmtUtil::newItemsHolderp(nodep->fileline(), cloneWithDistPreambles(capturedTreep));
        // Its blocks renamed, as of dist picks, so the locals they hold are not declared twice
        capturedClonep->foreach([&](AstBegin* blockp) {
            if (blockp != capturedClonep) blockp->name(m_uniqueNames.get(blockp->name()));
        });
        // A function that is not pure the with-block calls would be called again on each retry
        // of the size solve, so then the sizes are not retried (see impureConstraintCalls)
        const bool withImpureCalls = hasImpureCalls(capturedClonep);

        // Arrays that gain a size var from THIS with-block's own inline .size()==expr
        // constraint (as opposed to a class-level one) and are also referenced by a
        // unique{} constraint here; see the m_sizeConstrainedArraysp comment in
        // ConstraintExprVisitor::visit(AstConstraintUnique). Merged below with any
        // class-level size-constrained arrays.
        VInsertionSet<AstVar*> allSizeArrays;
        std::set<std::string> memberSizePaths = sizedMemberPaths(classp);
        for (const auto& memberArray : memberArrays) memberSizePaths.insert(memberArray.first);
        const ConstraintExprVisitor exprVisitor{
            classp,
            m_memberMap,
            m_staticReaches,
            m_elementBounds,
            {m_memberSizeVars, memberSizePaths, nullptr, &m_elemSizesVars},
            holderp->declsp(),
            setupBlockp,
            localGenp,
            randModeVarp,
            m_writtenVars,
            &m_uniqueConstraintId,
            m_uniqueNames,
            nullptr,
            &allSizeArrays,
            nullptr,
            nullptr,
            &inlineStaged,
            false,
            false,
            &m_constraintReadps};
        SmtUtil::replaceWithLowered(holderp);

        // A with-block touching a size-constrained array (class-level, or made so by
        // its own inline .size()==expr above) needs the same two-phase solve as the
        // plain randomize() path above: solve once to pin down sizes, resize, then
        // rebuild and solve again so unique{}/element constraints see the arrays'
        // final (post-resize) length rather than their pre-solve (usually empty) one.
        FileLine* const fl = nodep->fileline();
        collectSizeConstrainedArrays(classp, allSizeArrays);
        // Arrays resized by the class constraints also need their sizes solved first and
        // pinned; their elements are not re-registered unless constrained as above
        VInsertionSet<AstVar*> pinnedArrays = allSizeArrays;
        std::set<std::string> inlineMemberPaths;  // Sized by this with-block, so always active
        for (const auto& memberArray : memberArrays) inlineMemberPaths.insert(memberArray.first);
        addResizedArrays(classp, pinnedArrays, memberArrays);
        // Arrays of member objects are resized only in the size phase, as are those this
        // with-block sizes, so that the class constraints see their new elements
        const bool needsSizePhase = !pinnedArrays.empty() || !memberArrays.empty()
                                    || !inlineSizedArrays.empty() || !elemSizeArrays.empty();
        AstVar* const retVarp = randomizeFuncp->fvarp();
        if (!basicp) {
            // randomize(null): every variable is state, so the constraints are only checked
            // against the current values (IEEE 1800-2023 18.11.1)
            if (needsSizePhase || classStaged.phasep || inlineStaged.phasep) {
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'randomize(null) with' of an object "
                                             "whose constraints size arrays.");
            }
            if (fastCopyp) VL_DO_DANGLING(fastCopyp->deleteTree(), fastCopyp);
            if (resizeStmtsp) VL_DO_DANGLING(resizeStmtsp->deleteTree(), resizeStmtsp);
            if (checkStmtsp) VL_DO_DANGLING(checkStmtsp->deleteTree(), checkStmtsp);
            // Preambles held in user3p are off-tree, so are not freed with the copy
            deleteDistPreambles(capturedClonep);
            VL_DO_DANGLING(capturedClonep->deleteTree(), capturedClonep);
            AstCExpr* const checkp = new AstCExpr{fl};
            checkp->dtypeSetBit();
            checkp->add(new AstVarRef{fl, localGenp, VAccess::READWRITE});
            checkp->add(".next_check_only(__Vm_rng)");
            classp->needRNG(true);
            randomizeFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, retVarp, VAccess::WRITE}, checkp});
            return;
        }
        // Arrays whose size this call solves; each is pinned when frozen and for the final solve
        VInsertionSet<AstVar*> sizedArrays = pinnedArrays;
        sizedArrays.insert(inlineSizedArrays.begin(), inlineSizedArrays.end());
        const RetainedStructSizes retained = newRetainedStructSizes(
            classp, sizedArrays, inlineSizedArrays, withGatedMemberArrays(classp, memberArrays),
            inlineMemberPaths, randomizeFuncp, localGenp);
        if (retained.setupsp) {
            if (solveAfterp) {
                solveAfterp->addNextHere(retained.setupsp);
            } else {
                AstNodeStmt* const oldp = randomizeFuncp->stmtsp()->unlinkFrBackWithNext();
                randomizeFuncp->addStmtsp(retained.setupsp);
                randomizeFuncp->addStmtsp(oldp);
            }
        }
        addFrozenSizePins(sizedArrays, memberArrays, randomizeFuncp, localGenp, randModeVarp);
        if (retained.pinsp) randomizeFuncp->addStmtsp(retained.pinsp);

        AstNodeStmt* resizeCopiesp = nullptr;  // Placed before the solve, see newResizeUndop
        VInsertionSet<AstVar*> resizedArrays = sizedArrays;
        resizedArrays.insert(elemSizeArrays.begin(), elemSizeArrays.end());
        AstNodeStmt* const undoResizep
            = needsSizePhase
                  ? newResizeUndop(randomizeFuncp, resizedArrays, memberArrays, resizeCopiesp)
                  : nullptr;
        if (needsSizePhase) {
            // Array elements randomized by their own randomize() keep the setup from being
            // retried (see addInlineSizeRetries)
            const bool hadElems = elemsp;
            AstVar* const finalOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfinal_ok",
                                                   classp->findBasicDType(VBasicDTypeKwd::BIT)};
            finalOkVarp->funcLocal(true);
            randomizeFuncp->addDeclsp(finalOkVarp);

            // First pass: solve to determine sizes
            AstVar* const sizeOkVarp = addSizeSolvep(randomizeFuncp, localGenp);
            AstNodeStmt* const sizeSolvep = lastStmtp(randomizeFuncp);
            // Every solved size is checked before any array is resized
            if (checkStmtsp) {
                randomizeFuncp->addStmtsp(
                    new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}, checkStmtsp});
                randomizeFuncp->addStmtsp(newAndNotFailedp(fl, sizeOkVarp, localGenp));
                if (classGenp) {
                    randomizeFuncp->addStmtsp(newAndNotFailedp(fl, sizeOkVarp, classGenp));
                }
                checkStmtsp = nullptr;
            }

            // The sizes the final solve is pinned to are those the arrays have after the resize:
            // one a disabled constraint did not resize keeps its size (see gateOnCurrentSize).
            // Not as callbacks of the elements below may leave them.
            for (AstVar* const arrVarp : sizedArrays) {
                resizeStmtsp = AstNode::addNextNull(resizeStmtsp, newSizeVarAssign(fl, arrVarp));
            }
            // The elements the resize added have their sizes too
            for (AstVar* const arrVarp : elemSizeArrays) {
                resizeStmtsp = AstNode::addNextNull(resizeStmtsp, newElemSizesSyncp(fl, arrVarp));
            }
            // Resize constrained arrays before rebuilding constraints: both any
            // class-wide resize task (class-level size constraints) and this
            // with-block's own inline-size resize statements.
            // Randomize the array elements, whose callbacks may change what the solve registers,
            // before it registers again, once, in the final function-call round; if one fails,
            // the final solve does not run. Else a failed call calls their pre_randomize.
            if (elemsp) {
                AstVar* const elemsDoneVarp
                    = new AstVar{fl, VVarType::BLOCKTEMP, "__Velems_done", sizeOkVarp->dtypep()};
                elemsDoneVarp->funcLocal(true);
                randomizeFuncp->addDeclsp(elemsDoneVarp);
                AstCMethodHard* const finalp
                    = new AstCMethodHard{fl, new AstVarRef{fl, localGenp, VAccess::READ},
                                         VCMethod::RANDOMIZER_FUNC_ROUND_FINAL};
                finalp->dtypeSetBit();
                AstNodeStmt* const elemsStmtsp = new AstAssign{
                    fl, new AstVarRef{fl, sizeOkVarp, VAccess::WRITE},
                    new AstNeq{fl, elemsp, new AstConst{fl, AstConst::WidthedValue{}, 32, 0}}};
                elemsStmtsp->addNext(
                    new AstAssign{fl, new AstVarRef{fl, elemsDoneVarp, VAccess::WRITE},
                                  new AstConst{fl, AstConst::BitTrue{}}});
                resizeStmtsp
                    = AstNode::addNextNull(resizeStmtsp, new AstIf{fl, finalp, elemsStmtsp});
                elemsp = nullptr;
                elemsFailp = new AstIf{
                    fl, new AstLogNot{fl, new AstVarRef{fl, elemsDoneVarp, VAccess::READ}},
                    elemsFailp};
            }
            if (resizeStmtsp) {
                AstIf* const ifp
                    = new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}, resizeStmtsp};
                randomizeFuncp->addStmtsp(ifp);
            }
            AstNodeStmt* const rebuildAfterp = lastStmtp(randomizeFuncp);

            // Clear this call's constraints, then rebuild them fresh against the
            // resized arrays: the class's own constraints (re-copied from a freshly
            // re-run class setup, if any), and this with-block's own constraints
            // (re-lowered from the pristine clone snapshotted above).
            {
                AstCMethodHard* const clearp
                    = new AstCMethodHard{fl, new AstVarRef{fl, localGenp, VAccess::READWRITE},
                                         VCMethod::RANDOMIZER_CLEARCONSTRAINTS};
                clearp->dtypeSetVoid();
                randomizeFuncp->addStmtsp(clearp->makeStmt());
            }
            syncStructSizes(sizedArrays, randomizeFuncp);
            if (classGenp) {
                randomizeFuncp->addStmtsp(implementConstraintsClear(fl, classGenp));
                AstTask* const constrSetupFuncp2
                    = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
                randomizeFuncp->addStmtsp((new AstTaskRef{fl, constrSetupFuncp2})->makeStmt());
                // The copy keeps the randc cycles of this call, as its size solve left them
                AstVar* const randcKeepp
                    = randcHistoryp
                          ? new AstVar{fl, VVarType::BLOCKTEMP, "__Vrandc_keep",
                                       classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)}
                          : nullptr;
                if (randcKeepp) {
                    randcKeepp->funcLocal(true);
                    randomizeFuncp->addDeclsp(randcKeepp);
                    randomizeFuncp->addStmtsp(newRandcHistoryFromp(fl, randcKeepp, localGenp));
                }
                randomizeFuncp->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, localGenp, VAccess::WRITE},
                                  new AstVarRef{fl, VN_AS(classGenp->user2p(), NodeModule),
                                                classGenp, VAccess::READ}});
                if (randcKeepp) {
                    randomizeFuncp->addStmtsp(newRandcHistoryFromp(fl, localGenp, randcKeepp));
                }
            } else if (AstNodeStmt* const pinsp = newClassElemModePinsp(classp, localGenp)) {
                randomizeFuncp->addStmtsp(pinsp);
            }
            // The copy describes the class constraints for sampling without the solver; this
            // with-block's are described again, as of the arrays it samples natively
            if (fastCopyp) randomizeFuncp->addStmtsp(fastCopyp);
            fastCopyp = nullptr;

            // Refresh array element tables after resize, on localGenp -- AFTER the
            // classGenp copy above, so this overwrites whatever (possibly now-stale,
            // pre-resize) entry that copy brought in. write_var's compile-time,
            // once-ever registration (AstVar::user3()) does not re-run on the second
            // lowering pass below, so it is redone here by hand, same as the
            // class-level pattern above.
            // The with-block re-registers the member object arrays it uses below; those
            // the class constraints use are registered again here
            const std::set<std::string>& classWrittenVars = m_classWrittenVars[classp];
            for (const auto& pathMsel : memberArrays) {
                if (!classWrittenVars.count(pathMsel.first)) continue;
                const AstMemberRef* const mselp = pathMsel.second;
                addArrayElemRefresh(fl, mselp->varp(), randomizeFuncp, localGenp, mselp);
            }
            for (AstVar* const arrVarp : pinnedArrays) {
                // The size var itself needs write_var'ing here too, unconditionally:
                // the pin below always references it by name, but nothing else in
                // THIS with-block's own (re-)lowered tree is guaranteed to touch it --
                // unlike the class-level pattern, where the class's constraint setup
                // always re-asserts the arr.size() == expr equality (and so always
                // write_vars the size var as a side effect), a with-block that adds
                // unique{} to an array sized by a *different* call/constraint has no
                // size-var reference of its own to trigger that.
                if (AstVar* const sizeVarp = VN_CAST(arrVarp->user4p(), Var)) {
                    AstCMethodHard* const sizeMethodp
                        = new AstCMethodHard{fl, new AstVarRef{fl, localGenp, VAccess::READWRITE},
                                             VCMethod::RANDOMIZER_WRITE_VAR};
                    sizeMethodp->dtypeSetVoid();
                    AstNodeModule* const sizeClassp = VN_AS(sizeVarp->user2p(), NodeModule);
                    AstVarRef* const sizeVarRefp
                        = new AstVarRef{fl, sizeClassp, sizeVarp, VAccess::WRITE};
                    sizeVarRefp->classOrPackagep(sizeClassp);
                    sizeMethodp->addPinsp(sizeVarRefp);
                    sizeMethodp->addPinsp(new AstConst{fl, AstConst::Unsized64{},
                                                       static_cast<uint64_t>(sizeVarp->width())});
                    AstNodeExpr* const sizeNamep = new AstCExpr{
                        fl, AstCExpr::Pure{},
                        "\"" + SmtUtil::solverVarName(classp, sizeVarp) + "\"", sizeVarp->width()};
                    sizeMethodp->addPinsp(sizeNamep);
                    sizeMethodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 0});
                    randomizeFuncp->addStmtsp(sizeMethodp->makeStmt());
                }
                if (!allSizeArrays.exists(arrVarp))
                    continue;  // Elements left to basic randomization

                if (isDynArrOfClassTypeRecurse(arrVarp->dtypep())) {
                    const uint32_t unpackedDims = arrVarp->dtypep()->dimensions(false).second;
                    if (unpackedDims > 1) {
                        // A genuinely nested (unpackedDims > 1) dynamic array of
                        // class-typed elements already hits unrelated, pre-existing
                        // unsupported-constraint/internal-error paths well before
                        // reaching a randomize() with {} two-phase solve, so this
                        // can't currently be exercised from here.
                        arrVarp->v3warn(  // LCOV_EXCL_LINE
                            E_UNSUPPORTED,
                            "Unsupported: Nested array element access in global constraint");
                    }
                    continue;
                }
                AstCMethodHard* const methodp
                    = new AstCMethodHard{fl, new AstVarRef{fl, localGenp, VAccess::READWRITE},
                                         VCMethod::RANDOMIZER_WRITE_VAR};
                methodp->dtypeSetVoid();

                AstNodeModule* const arrClassp = VN_AS(arrVarp->user2p(), NodeModule);
                AstVarRef* const varRefp = new AstVarRef{fl, arrClassp, arrVarp, VAccess::WRITE};
                varRefp->classOrPackagep(arrClassp);
                methodp->addPinsp(varRefp);

                const uint32_t dimension = arrVarp->dtypep()->dimensions(false).second;

                const size_t width = RandomizeUtil::arrayElementDTypep(arrVarp->dtypep())->width();
                methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, width});
                AstNodeExpr* const varnamep = new AstCExpr{
                    fl, AstCExpr::Pure{},
                    "\"" + SmtUtil::smtSymbol(SmtUtil::solverVarName(classp, arrVarp)) + "\"",
                    arrVarp->width()};
                varnamep->dtypep(arrVarp->dtypep());
                methodp->addPinsp(varnamep);
                methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, dimension});

                randomizeFuncp->addStmtsp(methodp->makeStmt());
            }

            AstBegin* const elementSetupBlockp
                = new AstBegin{fl, "__Vsetup_constraints", capturedClonep, true};
            randomizeFuncp->addStmtsp(elementSetupBlockp);
            ConstraintExprVisitor{classp,
                                  m_memberMap,
                                  m_staticReaches,
                                  m_elementBounds,
                                  {m_memberSizeVars, memberSizePaths, nullptr, &m_elemSizesVars},
                                  capturedClonep->declsp(),
                                  elementSetupBlockp,
                                  localGenp,
                                  randModeVarp,
                                  m_writtenVars,
                                  &m_uniqueConstraintId,
                                  m_uniqueNames,
                                  nullptr,
                                  nullptr,
                                  nullptr,
                                  nullptr,
                                  nullptr,
                                  false,
                                  false,
                                  &m_constraintReadps};
            SmtUtil::replaceWithLowered(capturedClonep);

            // Pin the sizes so the final solve can't move them
            for (AstVar* const arrVarp : sizedArrays) {
                randomizeFuncp->addStmtsp(newPinSizeVariable(fl, arrVarp, localGenp));
            }

            for (const auto& pathMsel : memberArrays) {
                const AstMemberRef* const mselp = pathMsel.second;
                randomizeFuncp->addStmtsp(newIfNonNullp(
                    fl, newPinSizeVariable(fl, mselp->varp(), localGenp, mselp), mselp));
            }
            addGatedOnlyPins(fl, randomizeFuncp, localGenp,
                             gatedOnlyMemberArrays(classp, memberArrays));
            // The setup again, for the solve after the elements of arrays of arrays are resized
            AstNodeStmt* const rebuildsp
                = elemSizeArrays.empty() ? nullptr
                                         : cloneStmtsp(VN_AS(rebuildAfterp->nextp(), NodeStmt),
                                                       lastStmtp(randomizeFuncp));

            // A failed solve after the elements of arrays of arrays are resized leaves the values
            // the solve before it wrote (IEEE 1800-2023 18.6.3), kept in a copy of the randomizer,
            // as the setup copies the class randomizer into it again
            AstVar* priorGenp = nullptr;
            if (rebuildsp) {
                priorGenp
                    = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vprior_randomizer"),
                                 localGenp->dtypep()};
                priorGenp->funcLocal(true);
                randomizeFuncp->addDeclsp(priorGenp);
                randomizeFuncp->addStmtsp(newGenCallp(localGenp, VCMethod::RANDOMIZER_KEEP_PRIOR));
                randomizeFuncp->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, priorGenp, VAccess::WRITE},
                                  new AstVarRef{fl, localGenp, VAccess::READ}});
            }

            // Final solve: element values with sizes pinned
            randomizeFuncp->addStmtsp(newFinalSolvep(fl, sizeOkVarp, finalOkVarp, localGenp));
            // A size the elements cannot be solved with is excluded and the sizes solved again,
            // except where the setup is not one run of statements
            if (!hadElems && !randcHistoryp && !withImpureCalls && !impureConstraintCalls(classp)
                && undoResizep && calls.empty() && classFuncCalls(classp).empty()
                && exprVisitor.funcCalls().empty()) {
                addInlineSizeRetries(randomizeFuncp, localGenp, classGenp ? classGenp : localGenp,
                                     sizeOkVarp, finalOkVarp, undoResizep,
                                     VN_AS(solveAfterp->nextp(), NodeStmt), sizeSolvep);
            }
            if (rebuildsp) {
                addElemSizeStage(randomizeFuncp, localGenp, sizeOkVarp, finalOkVarp,
                                 elemSizeArrays, rebuildsp);
                randomizeFuncp->addStmtsp(
                    newGenCallp(priorGenp, VCMethod::RANDOMIZER_END_PRIOR,
                                new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                           new AstVarRef{fl, finalOkVarp, VAccess::READ}}));
            }

            randomizeFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, retVarp, VAccess::WRITE},
                              new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                         new AstVarRef{fl, finalOkVarp, VAccess::READ}}});
        } else {
            // Preambles held in user3p are off-tree, so are not freed with the copy
            deleteDistPreambles(capturedClonep);
            VL_DO_DANGLING(capturedClonep->deleteTree(), capturedClonep);

            // Call the solver and set return value
            AstCExpr* const solverCallp = newSolverCallp(localGenp);
            randomizeFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, retVarp, VAccess::WRITE}, solverCallp});
            // Every solved size is checked before any array is resized
            if (checkStmtsp) {
                randomizeFuncp->addStmtsp(
                    new AstIf{fl, new AstVarRef{fl, retVarp, VAccess::READ}, checkStmtsp});
                randomizeFuncp->addStmtsp(newAndNotFailedp(fl, retVarp, localGenp));
                if (classGenp) randomizeFuncp->addStmtsp(newAndNotFailedp(fl, retVarp, classGenp));
            }
        }
        if (fastCopyp) VL_DO_DANGLING(fastCopyp->deleteTree(), fastCopyp);
        {
            // The class's constraints were set up in the class's generator, which holds the
            // rounds and is copied into this call's generator
            const std::vector<ConstraintFuncCall> classCalls = classFuncCalls(classp);
            calls.insert(calls.end(), classCalls.begin(), classCalls.end());
            const std::vector<ConstraintFuncCall>& newCalls = exprVisitor.funcCalls();
            calls.insert(calls.end(), newCalls.begin(), newCalls.end());
            // The class setup runs once, so the objects merged there are merged into the
            // class's generator before it is copied (see addSetupMerges)
            if (classSetupCallp && !needsSizePhase && !ConstraintFuncRounds{calls}.lastRound()) {
                m_setupEnds[randomizeFuncp] = SetupEnd{classSetupCallp, classGenp};
            }
            addFuncRounds(randomizeFuncp, VN_AS(solveAfterp->nextp(), NodeStmt),
                          classGenp ? classGenp : localGenp, localGenp, retVarp, calls,
                          classGenp ? nullptr : implementConstraintsClear(fl, localGenp));
        }
        // Outside of any function-call solve rounds
        if (resizeCopiesp) solveAfterp->addNextHere(resizeCopiesp);
        // Basic randomization only after a successful solve (IEEE 1800-2023 18.6.3). It does not
        // skip the leaves only this call's constraints solve
        if (elemsp) {
            basicp->addNext(
                new AstAssign{fl, new AstVarRef{fl, retVarp, VAccess::WRITE},
                              new AstAnd{fl, new AstVarRef{fl, retVarp, VAccess::READ}, elemsp}});
        }
        failp = AstNode::addNextNull(failp, elemsFailp);
        randomizeFuncp->addStmtsp(
            newBasicAfterSolvep(retVarp, basicp, localGenp, false, afterp, failp, undoResizep));
        // Resize constrained arrays only when the call succeeds
        if (!needsSizePhase && resizeStmtsp) {
            randomizeFuncp->addStmtsp(
                new AstIf{fl, new AstVarRef{fl, retVarp, VAccess::READ}, resizeStmtsp});
        }
        // A failed call leaves the randc cycles alone
        if (randcHistoryp) {
            randomizeFuncp->addStmtsp(
                new AstIf{fl, new AstVarRef{fl, retVarp, VAccess::READ},
                          newRandcHistoryFromp(fl, randcHistoryp, localGenp)});
        }
        if (randcStaticp) {
            randomizeFuncp->addStmtsp(
                new AstIf{fl, new AstVarRef{fl, retVarp, VAccess::READ},
                          newRandcStaticp(fl, localGenp, randcStaticp, true)});
        }
        setStagedPhase(randomizeFuncp, classStaged, priorPhasep);
        if (inlineStaged.registrationsp)
            VL_DO_DANGLING(inlineStaged.registrationsp->deleteTree(), inlineStaged.registrationsp);
    }
    // Size methods of the queues and dynamic arrays std::randomize() arguments that treep
    // constrains
    static std::vector<AstCMethodHard*> stdArgSizeMethods(AstNode* const treep) {
        std::vector<AstCMethodHard*> methodps;
        treep->foreachAndNext([&](AstCMethodHard* const methodp) {
            if (methodp->method() != VCMethod::DYN_SIZE || SmtUtil::isSolveBeforeItem(methodp)) {
                return;
            }
            const AstVarRef* const refp = VN_CAST(methodp->fromp(), VarRef);
            if (refp && refp->varp()->isStdRandomizeArg()
                && !isDynArrOfClassTypeRecurse(refp->varp()->dtypep())) {
                methodps.push_back(methodp);
            }
        });
        return methodps;
    }
    // Replace the size methods of std::randomize() arguments in treep by size variables of
    // randomizep; return the arguments so sized
    VInsertionSet<AstVar*> replaceStdArgSizes(AstNode* const treep, AstFunc* const randomizep) {
        VInsertionSet<AstVar*> sizedArgs;
        for (AstCMethodHard* const methodp : stdArgSizeMethods(treep)) {
            FileLine* const fl = methodp->fileline();
            AstVar* const argVarp = VN_AS(methodp->fromp(), VarRef)->varp();
            AstVar* sizeVarp = VN_CAST(argVarp->user4p(), Var);
            if (!sizeVarp) {
                // Named as the size of the array, which the bounds of uniqueness use
                sizeVarp = new AstVar{fl, VVarType::BLOCKTEMP, SmtUtil::sizeVarName(argVarp),
                                      methodp->findIntDType()};
                sizeVarp->funcLocal(true);
                sizeVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                sizeVarp->setRandSizeVar();
                sizeVarp->user2p(argVarp->user2p());
                randomizep->addDeclsp(sizeVarp);
                argVarp->user4p(sizeVarp);
                treep->addNext(createSizeGteZeroConstraint(fl, sizeVarp));
            }
            sizedArgs.insert(argVarp);
            AstVarRef* const sizeRefp = new AstVarRef{fl, sizeVarp, VAccess::READ};
            sizeRefp->user1(true);
            sizeRefp->user3p(argVarp);
            methodp->replaceWith(sizeRefp);
            VL_DO_DANGLING(methodp->deleteTree(), methodp);
        }
        return sizedArgs;
    }
    AstNodeExpr* lowerStdRandomizeWith(
        AstNodeFTaskRef* nodep, AstFunc* randomizeFuncp, AstNode* capturedTreep, AstVar* stdrandp,
        const std::function<AstNodeStmt*(AstVar*, AstNodeExpr*)>& newBasicp) override {
        FileLine* const fl = nodep->fileline();
        // Clear old constraints and variables for std::randomize with clause
        AstNodeStmt* const roundsFirstp
            = implementConstraintsClearAll(randomizeFuncp->fileline(), stdrandp);
        randomizeFuncp->addStmtsp(roundsFirstp);
        AstBegin* const holderp = SmtUtil::newItemsHolderp(fl, capturedTreep);
        AstBegin* const setupBlockp = new AstBegin{fl, "__Vsetup_constraints", holderp, true};
        // The sizes of arguments are solved before their elements, by the solver alone
        const bool sized = !stdArgSizeMethods(holderp->declsp()).empty();
        // Selected pieces may be marshalled through distinct temporaries despite
        // aliasing the same SV storage. Only direct scalar arguments use this path.
        bool fastArgs = true;
        for (const AstArg* const argp : nodep->argspList()) {
            const AstNodeExpr* const exprp = argp->exprp();
            fastArgs &= VN_IS(exprp, VarRef) || VN_IS(exprp, MemberRef);
        }
        if (!sized) {
            randomizeFuncp->addStmtsp(FastConstraintBuilder::apply(
                holderp->declsp(), stdrandp, fastArgs, &m_fastDistGens, &m_uniqueNames));
        }
        lowerDistConstraints(randomizeFuncp, VN_AS(holderp->declsp(), NodeConstraintItem), nullptr,
                             stdrandp, !sized && distSetupUnphased(holderp->declsp()));
        randomizeFuncp->addStmtsp(setupBlockp);
        const VInsertionSet<AstVar*> sizedArgs
            = sized ? replaceStdArgSizes(holderp->declsp(), randomizeFuncp)
                    : VInsertionSet<AstVar*>{};
        // The constraints again, for the solve of the elements after the resize
        AstBegin* const finalHolderp
            = sized ? SmtUtil::newItemsHolderp(fl, cloneWithDistPreambles(holderp->declsp()))
                    : nullptr;
        const std::set<std::string> memberSizePaths;
        VInsertionSet<AstVar*> elemArgs;  // Sized arguments whose elements are constrained
        const ConstraintExprVisitor exprVisitor{nullptr,
                                                m_memberMap,
                                                m_staticReaches,
                                                m_elementBounds,
                                                {m_memberSizeVars, memberSizePaths},
                                                holderp->declsp(),
                                                setupBlockp,
                                                stdrandp,
                                                nullptr,
                                                m_writtenVars,
                                                &m_uniqueConstraintId,
                                                m_uniqueNames,
                                                nullptr,
                                                &elemArgs,
                                                nullptr,
                                                nullptr,
                                                nullptr,
                                                false,
                                                false,
                                                &m_constraintReadps};
        SmtUtil::replaceWithLowered(holderp);
        m_stdFuncRounds[randomizeFuncp] = StdFuncRounds{roundsFirstp, exprVisitor.funcCalls()};
        if (sized) {
            return newStdSizedSolvep(nodep, randomizeFuncp, stdrandp, roundsFirstp, finalHolderp,
                                     sizedArgs, elemArgs, newBasicp,
                                     exprVisitor.funcCalls().empty());
        }
        AstCExpr* const solverCallp = new AstCExpr{fl};
        solverCallp->dtypeSetBit();
        solverCallp->add(new AstVarRef{fl, stdrandp, VAccess::READWRITE});
        solverCallp->add(".next()");
        return solverCallp;
    }
    // The solves of std::randomize() with constraints sizing the arguments sizedArgs: of their
    // sizes, after the setup of the constraints, then, after the resize, of the elements with
    // the constraints in finalHolderp set up again, which registers the resized arguments again
    // (IEEE 1800-2023 18.12, 18.4). The elements of an argument in sizedArgs but not in
    // elemArgs, unconstrained, are randomized after the resize without the solver, by
    // newBasicp, as by randomize(). A size the elements cannot be solved with is excluded and
    // the sizes solved again, unless the constraints call functions, which solve in rounds.
    // Returns the result.
    AstNodeExpr* newStdSizedSolvep(
        const AstNodeFTaskRef* const callp, AstFunc* const randomizep, AstVar* const stdrandp,
        AstNodeStmt* const setupFirstp, AstBegin* const finalHolderp,
        const VInsertionSet<AstVar*>& sizedArgs, const VInsertionSet<AstVar*>& elemArgs,
        const std::function<AstNodeStmt*(AstVar*, AstNodeExpr*)>& newBasicp, const bool retry) {
        FileLine* const fl = randomizep->fileline();
        // The generator of std::randomize() holds its random number generator
        const auto newSolvep = [&](AstVar* const okVarp, const char* const callp) {
            AstCExpr* const solvep = new AstCExpr{fl};
            solvep->dtypeSetBit();
            solvep->add(new AstVarRef{fl, stdrandp, VAccess::READWRITE});
            solvep->add(callp);
            return new AstAssign{fl, new AstVarRef{fl, okVarp, VAccess::WRITE}, solvep};
        };
        AstVar* const sizeOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsize_ok",
                                              randomizep->findBasicDType(VBasicDTypeKwd::BIT)};
        sizeOkVarp->funcLocal(true);
        randomizep->addDeclsp(sizeOkVarp);
        // A size the constraints leave unbounded, solved over the limit, is kept, as by
        // randomize() (VlRandomizer::boundSizes)
        const auto addSizeStart = [&](AstVar* const varp) {
            addFrozenSizePin(fl, varp, randomizep, stdrandp, nullptr);
        };
        for (AstVar* const varp : sizedArgs) addSizeStart(varp);
        AstNodeStmt* const sizeSolvep = newSolvep(sizeOkVarp, ".next_size()");
        randomizep->addStmtsp(sizeSolvep);
        AstNodeStmt* checksp = nullptr;
        AstNodeStmt* resizesp = nullptr;
        AstNodeStmt* undosp = nullptr;
        // The statements of each sized argument
        const auto addArgStmts = [&](AstVar* const argVarp) {
            AstVar* const sizeVarp = VN_AS(argVarp->user4p(), Var);
            checksp = AstNode::addNext(
                checksp,
                new AstStmtExpr{fl, newArraySizeOkp(fl, stdArgName(callp, argVarp),
                                                    new AstVarRef{fl, sizeVarp, VAccess::READ},
                                                    stdrandp)});
            AstCMethodHard* const resizep = new AstCMethodHard{
                fl, new AstVarRef{fl, argVarp, VAccess::READWRITE}, VCMethod::DYN_RESIZE,
                new AstVarRef{fl, sizeVarp, VAccess::READ}};
            resizep->dtypeSetVoid();
            resizesp = AstNode::addNext(resizesp, resizep->makeStmt());
            if (!elemArgs.exists(argVarp)) {
                resizesp = AstNode::addNext(
                    resizesp,
                    newBasicp(sizeOkVarp, new AstVarRef{fl, argVarp, VAccess::READWRITE}));
            }
            // The values before the size solve, for its retries
            AstVar* const prevVarp = new AstVar{
                fl, VVarType::BLOCKTEMP, "__Vunsized_" + argVarp->name(), argVarp->dtypep()};
            prevVarp->funcLocal(true);
            prevVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            randomizep->addDeclsp(prevVarp);
            setupFirstp->addHereThisAsNext(
                new AstAssign{fl, new AstVarRef{fl, prevVarp, VAccess::WRITE},
                              new AstVarRef{fl, argVarp, VAccess::READ}});
            undosp = AstNode::addNext(undosp,
                                      new AstAssign{fl, new AstVarRef{fl, argVarp, VAccess::WRITE},
                                                    new AstVarRef{fl, prevVarp, VAccess::READ}});
        };
        for (AstVar* const argVarp : sizedArgs) addArgStmts(argVarp);
        // Every solved size is checked before any argument is resized
        randomizep->addStmtsp(
            new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}, checksp});
        randomizep->addStmtsp(newAndNotFailedp(fl, sizeOkVarp, stdrandp));
        randomizep->addStmtsp(
            new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}, resizesp});
        randomizep->addStmtsp(implementConstraintsClear(fl, stdrandp));
        AstBegin* const setupBlockp = new AstBegin{fl, "__Vsetup_constraints", finalHolderp, true};
        randomizep->addStmtsp(setupBlockp);
        const std::set<std::string> memberSizePaths;
        ConstraintExprVisitor{nullptr,
                              m_memberMap,
                              m_staticReaches,
                              m_elementBounds,
                              {m_memberSizeVars, memberSizePaths},
                              finalHolderp->declsp(),
                              setupBlockp,
                              stdrandp,
                              nullptr,
                              m_writtenVars,
                              &m_uniqueConstraintId,
                              m_uniqueNames,
                              nullptr,
                              nullptr,
                              nullptr,
                              nullptr,
                              nullptr,
                              false,
                              false,
                              &m_constraintReadps};
        SmtUtil::replaceWithLowered(finalHolderp);
        // The sizes stay those of the resized arguments
        const auto addSizePin = [&](AstVar* const argVarp) {
            randomizep->addStmtsp(newSizeVarAssign(fl, argVarp));
            randomizep->addStmtsp(newPinSizeVariable(fl, argVarp, stdrandp));
        };
        for (AstVar* const argVarp : sizedArgs) addSizePin(argVarp);
        AstVar* const finalOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfinal_ok",
                                               randomizep->findBasicDType(VBasicDTypeKwd::BIT)};
        finalOkVarp->funcLocal(true);
        randomizep->addDeclsp(finalOkVarp);
        randomizep->addStmtsp(new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                        newSolvep(finalOkVarp, ".next()")});
        if (retry) {
            addInlineSizeRetries(randomizep, stdrandp, stdrandp, sizeOkVarp, finalOkVarp, undosp,
                                 setupFirstp, sizeSolvep);
        }
        VL_DO_DANGLING(undosp->deleteTree(), undosp);
        return new AstLogAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                             new AstVarRef{fl, finalOkVarp, VAccess::READ}};
    }
    void finishStdRandomizeWith(AstFunc* randomizep, AstVar* stdrandp) override {
        const auto it = m_stdFuncRounds.find(randomizep);
        UASSERT_OBJ(it != m_stdFuncRounds.end(), randomizep, "Missing std::randomize lowering");
        addFuncRounds(randomizep, it->second.firstp, stdrandp, stdrandp, randomizep->fvarp(),
                      it->second.calls);
        m_stdFuncRounds.erase(it);
    }
    void prepareWith() override { decideScalars(); }
    void prepareInlineRandomize(AstClass* classp,
                                const std::function<void(AstClass*)>& lowerClass) override {
        // Lowering the derived classes can lower a nested 'randomize() with' of the same class,
        // which takes its entry, so get the calls before the entry
        std::vector<ConstraintFuncCall> calls = derivedFuncCalls(classp, lowerClass);
        m_inlineDerivedCalls[classp] = std::move(calls);
    }
    AstNodeExpr* lowerCheckOnly(AstClass* classp, AstFunc* funcp) override {
        FileLine* const fl = classp->fileline();
        AstVar* const classGenp = SmtUtil::getRandomGenerator(classp);
        if (!classGenp) return new AstConst{fl, AstConst::WidthedValue{}, 32, 1};
        // Register the variables as new() and randomize() do, so arrays have their current
        // elements, and set the size variables the solver checks array sizes with
        VInsertionSet<AstVar*> sizedArrays;
        for (AstClass* cp = classp; cp; cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            copyVariableRegistrations(VN_AS(m_memberMap.findMember(cp, "new"), Func), funcp);
            for (AstVar* const arrVarp : m_sizeConstrainedArrays[cp]) sizedArrays.insert(arrVarp);
        }
        // Arrays with only a size constraint, and arrays of member objects, also have one
        MemberArrays memberArrays;
        addResizedArrays(classp, sizedArrays, memberArrays);
        for (AstVar* const arrVarp : sizedArrays) funcp->addStmtsp(newSizeVarAssign(fl, arrVarp));
        // The gated member arrays are checked at their live sizes too
        for (const auto& pathMsel : withGatedMemberArrays(classp, memberArrays)) {
            const AstMemberRef* const mselp = pathMsel.second;
            funcp->addStmtsp(newIfNonNullp(fl, newSizeVarAssign(fl, mselp->varp(), mselp), mselp));
        }
        AstNodeModule* const genModp = VN_AS(classGenp->user2p(), NodeModule);
        funcp->addStmtsp(implementConstraintsClear(fl, classGenp));
        AstTask* const setupAllTaskp = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
        funcp->addStmtsp((new AstTaskRef{fl, setupAllTaskp})->makeStmt());
        AstCExpr* const solverCallp = new AstCExpr{fl};
        solverCallp->dtypeSetBit();
        solverCallp->add(new AstVarRef{fl, genModp, classGenp, VAccess::READWRITE});
        solverCallp->add(".next_check_only(__Vm_rng)");
        classp->needRNG(true);
        return solverCallp;
    }
};

//######################################################################
// V3SolverSmt class functions

std::unique_ptr<V3SolverLowering>
V3SolverSmt::newLowering(VMemberMap& memberMap, V3UniqueNames& uniqueNames,
                         const RandModeVars& modeVars, ElemRandModes& elemModes,
                         const ClonedConstraints& cloneObjps, const RandDispatch& dispatch,
                         VNDeleter& deleter) const {
    return std::unique_ptr<V3SolverLowering>{new SolverSmtLowering{
        memberMap, uniqueNames, modeVars, elemModes, cloneObjps, dispatch, deleter}};
}

std::vector<std::string> V3SolverSmt::runtimeCFlags() const {
    std::vector<std::string> cflags;
    const std::string solver = V3Options::getenvVERILATOR_SOLVER();
    if (solver != "") {
        cflags.emplace_back("-DVM_SOLVER_DEFAULT='\"" + V3OutFormatter::quoteNameControls(solver)
                            + "\"'");
    }
    const std::string sampler = V3Options::getenvVERILATOR_RAND_SAMPLER();
    if (sampler != "") {
        cflags.emplace_back("-DVM_RAND_SAMPLER_DEFAULT='\""
                            + V3OutFormatter::quoteNameControls(sampler) + "\"'");
    }
    return cflags;
}
