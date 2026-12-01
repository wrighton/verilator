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
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "verilatedos.h"

#include "V3SolverSmt.h"

#include "V3Const.h"
#include "V3File.h"
#include "V3MemberMap.h"
#include "V3Randomize.h"
#include "V3Stats.h"
#include "V3Task.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Helpers shared by the lowering visitors

// Whether the handles on the path objp, a chain of member selects from a member of 'this', are
// not null, nullptr if it has none: the object of a null handle is not randomized (IEEE
// 1800-2023 18.4)
static AstNodeExpr* newPathNonNullp(AstNodeExpr* objp) {
    AstNodeExpr* condp = nullptr;
    while (objp) {
        AstMemberRef* const selp = VN_CAST(objp, MemberRef);
        const AstVar* const varp = selp ? selp->varp() : VN_AS(objp, VarRef)->varp();
        if (VN_IS(varp->dtypep()->skipRefp(), ClassRefDType)) {
            FileLine* const fl = objp->fileline();
            AstNodeExpr* const levelp
                = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
            condp = condp ? new AstLogAnd{fl, levelp, condp} : levelp;
        }
        objp = selp ? selp->fromp() : nullptr;  // nullptr: 'this'
    }
    return condp;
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
        if (classp->extendsp()) return getRandomGenerator(classp->extendsp()->classp());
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

    // Solver variable name for a constrained dynamic or queue size.
    static std::string sizeVarName(const AstVar* const varp) {
        return "__V" + varp->name() + "_size";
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

    // Look through unpacked array dimensions to the element type
    static AstNodeDType* arrayElementDTypep(AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
        return dtypep;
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
// Whether the randomized object reaches the static rand members of a class

// Each call of __Vstatic_start() of StaticReachFuncs walks the objects reached and tells the
// classes reached, so make the reads of its result that a method of a class makes one walk,
// before the statement of its body making the first, and read whether each class was reached
// right after it, as a later walk, from a method called, tells the classes it reached: no
// statement of these methods changes the handles walked
class StaticWalkHoistVisitor final : public VNVisitor {
    const std::unordered_set<const AstNodeFTask*>& m_startFuncps;  // The methods walking
    V3UniqueNames& m_uniqueNames;  // Unique names of the variables
    AstNodeFTask* m_ftaskp = nullptr;  // Method being visited
    AstNode* m_stmtp = nullptr;  // Statement of its body being visited
    AstVar* m_walkVarp = nullptr;  // The variable of m_ftaskp holding the number of its walk
    AstNode* m_walkStmtp = nullptr;  // The statement setting it
    // The variable of m_ftaskp telling whether its walk reached a class, by the static telling
    std::unordered_map<const AstVar*, AstVar*> m_reachedps;

    AstVar* newLocalp(FileLine* fl, const std::string& name, AstNodeDType* dtypep) {
        AstVar* const varp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get(name), dtypep};
        varp->funcLocal(true);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        m_ftaskp->addDeclsp(varp);
        return varp;
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        VL_RESTORER(m_stmtp);
        VL_RESTORER(m_walkVarp);
        VL_RESTORER(m_walkStmtp);
        m_ftaskp = nodep;
        m_walkVarp = nullptr;
        m_walkStmtp = nullptr;
        m_reachedps.clear();
        for (AstNode *stmtp = nodep->stmtsp(), *nextp; stmtp; stmtp = nextp) {
            nextp = stmtp->nextp();
            m_stmtp = stmtp;
            iterate(stmtp);
        }
        m_reachedps.clear();
    }
    void visit(AstEq* nodep) override {
        AstFuncRef* const startp = VN_CAST(nodep->rhsp(), FuncRef);
        if (!startp || !m_startFuncps.count(startp->taskp())) {
            iterateChildren(nodep);
            return;
        }
        UASSERT_OBJ(m_ftaskp, nodep, "Static member reach outside of a method");
        FileLine* const fl = nodep->fileline();
        if (!m_walkVarp) {
            m_walkVarp = newLocalp(fl, "__Vwalk", nodep->findUInt64DType());
            m_walkStmtp = new AstAssign{fl, new AstVarRef{fl, m_walkVarp, VAccess::WRITE},
                                        startp->cloneTree(false)};
            m_stmtp->addHereThisAsNext(m_walkStmtp);
        }
        AstVarRef* const foundRefp = VN_AS(nodep->lhsp(), VarRef);
        AstVar*& reachedpr = m_reachedps[foundRefp->varp()];
        if (!reachedpr) {
            reachedpr = newLocalp(fl, "__Vreached", nodep->findBitDType());
            AstEq* const eqp = new AstEq{fl, foundRefp->cloneTree(false),
                                         new AstVarRef{fl, m_walkVarp, VAccess::READ}};
            eqp->dtypeSetBit();
            m_walkStmtp->addNextHere(
                new AstAssign{fl, new AstVarRef{fl, reachedpr, VAccess::WRITE}, eqp});
        }
        nodep->replaceWith(new AstVarRef{fl, reachedpr, VAccess::READ});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    StaticWalkHoistVisitor(AstClass* classp,
                           const std::unordered_set<const AstNodeFTask*>& startFuncps,
                           V3UniqueNames& uniqueNames)
        : m_startFuncps{startFuncps}
        , m_uniqueNames{uniqueNames} {
        iterateChildren(classp);
    }
};

// A constraint takes a static rand member of another class, whose objects the objects of the
// constraint's class may reach through rand class handles, as a random variable, but only
// while the randomized object reaches one through handles that are not null (IEEE 1800-2023
// 18.4); else as a state variable, see newCallp(). For each class of such members (owner),
// every class of the class hierarchies reached gets a virtual method
// __Vstatic_members<N>(walk): whether its object is of the owner's class, or reaches one
// through its rand class handles; the base-most class of each a method __Vstatic_reaches<N>(walk)
// calling it, unless the walk already reached the object, so a walk reaches each object once,
// also in a cycle; and the owner a static method __Vstatic_walk<N>() numbering the walks. The
// bodies are made after the lowering, by makeBodies().
class StaticReachFuncs final {
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    V3UniqueNames& m_uniqueNames;  // Unique names of loop variables
    // The classes whose statics are read, each told reached by its static __Vstatic_found
    std::unordered_set<const AstClass*> m_targetps;
    AstClass* m_counterClassp = nullptr;  // Holding the number of the last walk, see newCallp
    std::vector<AstClass*> m_roots;  // The base-most classes of the hierarchies walked
    std::unordered_set<const AstClass*> m_rootSet;  // As m_roots
    // The classes extending each class
    using DerivedMap = std::unordered_map<const AstClass*, std::vector<AstClass*>>;
    std::unordered_map<const AstFunc*, AstVar*> m_walkVarps;  // Argument of each method
    DerivedMap m_derivedps;  // The classes extending each class, in the order of addClass()
    std::unordered_set<const AstClass*> m_addedClassps;  // Classes addClass() added
    // The classes of the calls of newCallp(), in order, and the methods they call, see
    // StaticWalkHoistVisitor
    std::vector<AstClass*> m_callerClassps;
    std::unordered_set<const AstClass*> m_callerClassSet;
    std::unordered_set<const AstNodeFTask*> m_startFuncps;
    // The array of the size variable of each static array (see createOrGetSizeVar), which
    // follows its array while the object reaches no object of its class
    std::unordered_map<const AstVar*, AstVar*> m_sizedArrays;

    // Whether the rand_mode of the rand class handle, or array of them, objp selects is on,
    // nullptr if not used: a static handle's is held by the class declaring it or a base of it,
    // a member's by this object
    AstNodeExpr* newHandleModep(AstNodeExpr* objp) const {
        while (const AstNodeSel* const selp = VN_CAST(objp, NodeSel)) objp = selp->fromp();
        const AstVar* const varp = VN_AS(objp, VarRef)->varp();
        const RandomizeMode mode = {.asUQuad = varp->user1()};
        if (!varp->isRand() || !mode.usesMode) return nullptr;
        AstVar* modeVarp = nullptr;
        if (varp->lifetime().isStatic()) {
            for (AstClass* cp = VN_AS(varp->user2p(), Class); cp && !modeVarp;
                 cp = baseClassp(cp)) {
                modeVarp = VN_CAST(m_memberMap.findMember(cp, "__Vstaticrandmode"), Var);
            }
        } else {
            modeVarp = RandModeVars::randModeVarp(VN_AS(varp->user2p(), NodeModule));
        }
        UASSERT_OBJ(modeVarp, varp, "No rand_mode array");
        FileLine* const fl = objp->fileline();
        AstDynArraySel* const atp = new AstDynArraySel{
            fl, new AstVarRef{fl, VN_AS(modeVarp->user2p(), NodeModule), modeVarp, VAccess::READ},
            new AstConst{fl, mode.index}};
        atp->dtypeSetUInt32();
        return atp;
    }

    // The class extended by classp, if any
    static AstClass* baseClassp(const AstClass* classp) {
        const AstClassExtends* const extp = classp->extendsp();
        return extp && !extp->isImplements() ? extp->classp() : nullptr;
    }
    static AstClass* rootClassp(AstClass* classp) {
        while (AstClass* const basep = baseClassp(classp)) classp = basep;
        return classp;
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
    // A method name of classp, taking the number of the walk if walk, returning that number
    // if not, else a bit
    AstFunc* getCreateFuncp(AstClass* classp, const std::string& name, bool isVirtual, bool walk) {
        if (AstFunc* const funcp = VN_CAST(m_memberMap.findMember(classp, name), Func)) {
            return funcp;
        }
        FileLine* const fl = classp->fileline();
        AstFunc* const funcp
            = new AstFunc{fl, name, walk ? classp->findBitDType() : classp->findUInt64DType()};
        if (walk) {
            AstVar* const walkVarp
                = new AstVar{fl, VVarType::MEMBER, "__Vwalk", classp->findUInt64DType()};
            walkVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            walkVarp->funcLocal(true);
            walkVarp->direction(VDirection::INPUT);
            funcp->addDeclsp(walkVarp);
            m_walkVarps.emplace(funcp, walkVarp);
        }
        funcp->classMethod(true);
        funcp->isVirtual(isVirtual);
        classp->addMembersp(funcp);
        m_memberMap.insert(classp, funcp);
        return funcp;
    }
    // __Vstatic_visit of the hierarchy of classp, visiting its object once per walk
    AstFunc* getCreateVisitp(AstClass* classp) {
        AstClass* const rootp = rootClassp(classp);
        if (m_rootSet.insert(rootp).second) m_roots.push_back(rootp);
        return getCreateFuncp(rootp, "__Vstatic_visit", false, true);
    }
    // __Vstatic_members of classp, dispatched to the object's class
    AstFunc* getCreateMembersp(AstClass* classp) {
        return getCreateFuncp(classp, "__Vstatic_members", true, true);
    }
    // A call of funcp passing the number of the walk walkp
    static AstNodeFTaskRef* newWalkCallp(AstNodeFTaskRef* callp, AstFunc* funcp,
                                         AstNodeExpr* walkp) {
        callp->taskp(funcp);
        callp->addArgsp(new AstArg{callp->fileline(), "", walkp});
        callp->dtypeSetBit();
        return callp;
    }
    AstVarRef* newWalkRefp(const AstFunc* funcp) const {
        return new AstVarRef{funcp->fileline(), m_walkVarps.at(funcp), VAccess::READ};
    }
    // A reference of the static of target classp holding the number of the walk that reached
    // it last
    AstVarRef* newFoundRefp(FileLine* fl, AstClass* classp, VAccess access) {
        AstVar* const foundVarp = getCreateVarp(classp, "__Vstatic_found", true);
        AstVarRef* const refp = new AstVarRef{fl, classp, foundVarp, access};
        refp->classOrPackagep(classp);
        return refp;
    }
    void makeVisitBody(AstClass* rootp) {
        AstFunc* const funcp = getCreateVisitp(rootp);
        FileLine* const fl = funcp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        AstVar* const walkedVarp = getCreateVarp(rootp, "__Vstatic_walked", false);
        // No walk visited a new object: the walks are numbered from 1
        AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(rootp, "new"), NodeFTask);
        newp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, walkedVarp, VAccess::WRITE},
                                      new AstConst{fl, AstConst::Unsized64{}, 0}});
        AstFunc* const membersFuncp = getCreateMembersp(rootp);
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
    // Statement visiting the object of handle objp, unless null or its rand_mode is off
    AstNodeStmt* newHandleVisitp(const AstFunc* funcp, AstNodeExpr* objp) {
        FileLine* const fl = objp->fileline();
        AstClass* const classp = VN_AS(objp->dtypep()->skipRefp(), ClassRefDType)->classp();
        AstFunc* const visitp = getCreateVisitp(classp);
        AstNodeExpr* const callp
            = newWalkCallp(new AstMethodCall{fl, objp->cloneTree(false), visitp->name(), nullptr},
                           visitp, newWalkRefp(funcp));
        AstNodeExpr* condp
            = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
        // Nor through a handle whose rand_mode is off, whose object is not randomized
        // (IEEE 1800-2023 18.8)
        if (AstNodeExpr* const modep = newHandleModep(objp)) {
            condp = new AstLogAnd{fl, condp, modep};
        }
        VL_DO_DANGLING(objp->deleteTree(), objp);
        return new AstIf{
            fl, condp,
            new AstAssign{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::WRITE}, callp}};
    }
    // Statement visiting the objects of array arrayRefp, of handles or of arrays of them
    AstNodeStmt* newElementsVisitp(const AstFunc* funcp, AstNodeExpr* arrayRefp) {
        FileLine* const fl = arrayRefp->fileline();
        AstNodeDType* const dtypep = arrayRefp->dtypep()->skipRefp();
        AstNodeDType* const elemDtp = dtypep->subDTypep();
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
        AstNodeStmt* const bodyp = elemDtp->skipRefp()->isNonPackedArray()
                                       ? newElementsVisitp(funcp, elemp)
                                       : newHandleVisitp(funcp, elemp);
        return new AstForeach{fl, headerp, bodyp};
    }
    // The body of __Vstatic_members of classp: the object is of classp, and of the classes it
    // extends, which the walk tells reached, then the objects of its rand class handles
    void makeMembersBody(AstClass* classp) {
        AstFunc* const funcp = getCreateMembersp(classp);
        FileLine* const fl = funcp->fileline();
        AstVar* const fvarp = funcp->fvarp();
        AstNodeExpr* initp = new AstConst{fl, AstConst::BitFalse{}};
        if (AstClass* const basep = baseClassp(classp)) {
            AstFunc* const superFuncp = getCreateMembersp(basep);
            AstFuncRef* const superp = new AstFuncRef{fl, superFuncp};
            superp->classOrPackagep(basep);
            superp->superReference(true);
            VL_DO_DANGLING(initp->deleteTree(), initp);
            initp = newWalkCallp(superp, superFuncp, newWalkRefp(funcp));
        }
        funcp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, fvarp, VAccess::WRITE}, initp});
        if (m_targetps.count(classp)) {
            funcp->addStmtsp(
                new AstAssign{fl, newFoundRefp(fl, classp, VAccess::WRITE), newWalkRefp(funcp)});
        }
        // The rand class handles it declares, and the arrays of them
        for (AstNode* const memberp : classp->memberspList()) {
            AstVar* const varp = VN_CAST(memberp, Var);
            if (!varp || !varp->rand().isRandomizable()) continue;
            AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
            // Of every dimension of an array
            AstNodeDType* elemDtp = dtypep;
            while (elemDtp->isNonPackedArray()) elemDtp = elemDtp->subDTypep()->skipRefp();
            const AstClassRefDType* const refp = VN_CAST(elemDtp, ClassRefDType);
            if (!refp || refp->classp()->isInterfaceClass()) continue;
            AstVarRef* const varRefp = new AstVarRef{fl, classp, varp, VAccess::READ};
            funcp->addStmtsp(elemDtp == dtypep ? newHandleVisitp(funcp, varRefp)
                                               : newElementsVisitp(funcp, varRefp));
        }
    }
    // The bodies of __Vstatic_members of classp and the classes derived from it
    void makeMembersBodies(AstClass* classp) {
        makeMembersBody(classp);
        const auto it = m_derivedps.find(classp);
        if (it != m_derivedps.end()) {
            for (AstClass* const cp : it->second) makeMembersBodies(cp);
        }
    }

public:
    StaticReachFuncs(VMemberMap& memberMap, V3UniqueNames& uniqueNames)
        : m_memberMap{memberMap}
        , m_uniqueNames{uniqueNames} {}
    // Record classp, for the classes extending each class (see makeBodies)
    void addClass(AstClass* classp) {
        if (!m_addedClassps.insert(classp).second) return;
        if (AstClass* const basep = baseClassp(classp)) m_derivedps[basep].push_back(classp);
    }
    void addSizeVar(const AstVar* sizeVarp, AstVar* arrVarp) {
        m_sizedArrays.emplace(sizeVarp, arrVarp);
    }
    // The static array whose size variable sizeVarp is, else nullptr
    AstVar* sizedArrayp(const AstVar* sizeVarp) const {
        AstVar* arrVarp = nullptr;
        const auto it = m_sizedArrays.find(sizeVarp);
        if (it != m_sizedArrays.end()) arrVarp = it->second;
        return arrVarp;
    }
    // Whether the object of a method of classp reaches objects of class targetp: whether the
    // walk from it, numbered by one counter for all walks, reached one. One walk per method
    // tells every class reached (see StaticWalkHoistVisitor), so the code grows with the
    // classes and handles walked, not with them times the classes whose statics are read.
    AstNodeExpr* newCallp(FileLine* fl, AstClass* classp, AstClass* targetp) {
        m_targetps.insert(targetp);
        if (!m_counterClassp) m_counterClassp = targetp;
        AstClass* const rootp = rootClassp(classp);
        AstFunc* const startFuncp = getCreateFuncp(rootp, "__Vstatic_start", false, false);
        if (!startFuncp->stmtsp()) {
            // A new walk from this object, numbered from 1, see makeVisitBody()
            AstVar* const walksVarp = getCreateVarp(m_counterClassp, "__Vstatic_walks", true);
            AstVarRef* const walksRefp
                = new AstVarRef{fl, m_counterClassp, walksVarp, VAccess::READ};
            walksRefp->classOrPackagep(m_counterClassp);
            AstVarRef* const walksWrRefp
                = new AstVarRef{fl, m_counterClassp, walksVarp, VAccess::WRITE};
            walksWrRefp->classOrPackagep(m_counterClassp);
            startFuncp->addStmtsp(new AstAssign{
                fl, walksWrRefp,
                new AstAdd{fl, walksRefp, new AstConst{fl, AstConst::Unsized64{}, 1}}});
            AstVarRef* const walksRd2p
                = new AstVarRef{fl, m_counterClassp, walksVarp, VAccess::READ};
            walksRd2p->classOrPackagep(m_counterClassp);
            startFuncp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, startFuncp->fvarp(), VAccess::WRITE}, walksRd2p});
            AstFunc* const visitp = getCreateVisitp(rootp);
            AstVar* const dummyVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, "__Vvisited", classp->findBitDType()};
            dummyVarp->funcLocal(true);
            dummyVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            startFuncp->addDeclsp(dummyVarp);
            startFuncp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, dummyVarp, VAccess::WRITE},
                newWalkCallp(new AstFuncRef{fl, visitp}, visitp,
                             new AstVarRef{fl, startFuncp->fvarp(), VAccess::READ})});
        }
        AstFuncRef* const startp = new AstFuncRef{fl, startFuncp};
        startp->dtypeFrom(startFuncp);
        if (m_callerClassSet.insert(classp).second) m_callerClassps.push_back(classp);
        m_startFuncps.insert(startFuncp);
        AstNodeExpr* const reachedp
            = new AstEq{fl, newFoundRefp(fl, targetp, VAccess::READ), startp};
        reachedp->dtypeSetBit();
        return reachedp;
    }
    // Make the bodies of the methods of the hierarchies walked, after addClass() of every
    // class
    void makeBodies() {
        for (AstClass* const classp : m_callerClassps) {
            StaticWalkHoistVisitor{classp, m_startFuncps, m_uniqueNames};
        }
        // Grows as the bodies reach other hierarchies
        for (size_t i = 0; i < m_roots.size(); ++i) {
            AstClass* const rootp = m_roots[i];
            makeVisitBody(rootp);
            makeMembersBodies(rootp);
        }
    }
};

//######################################################################
// Visitor that turns constraints into template strings for solvers

class ConstraintExprVisitor final : public VNVisitor {
    // NODE STATE
    // AstVar::user3() -> bool. Handled in constraints
    // AstNodeExpr::user1()    -> bool. Depending on a randomized variable
    // AstMemberRef::user2p()  -> AstNodeModule*. Pointer to containing module
    // VNuser3InUse m_inuser3; (Allocated for use in RandomizeVisitor)

    AstClass* const m_classp;  // Class being processed
    AstBegin* const m_inlineInitBlockp;  // Block to add write_var calls to
                                         // (may be null, then new() is used)
    AstNodeFTask* const m_memberrefInitTaskp;  // Fallback for memberref write_var when
                                               // classp has no randomize() (inherited members)
    AstVar* const m_genp;  // VlRandomizer variable of the class
    AstVar* m_randModeVarp;  // Relevant randmode state variable
    bool m_wantSingle = false;  // Whether to merge constraint expressions with LOGAND
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    V3RandomizeHandleFuncs& m_handleFuncs;  // See V3Randomize::getCreateHandleFunc
    StaticReachFuncs& m_staticReaches;  // Methods telling whether the object reaches statics
    bool m_structSel = false;  // Marks when inside structSel
                               // (used to format "%s.%s" for struct arrays and nested structs)
    bool m_deferRandModeHoist = false;  // Wait for the complete struct member path
    // Disjunction "(or ...)" that a random index selects one of the objects of a rand handle
    // array read by the comparison being formatted, which conjoins it (see
    // lowerRandIndexedObjectMember)
    AstNodeExpr* m_objIndexValidp = nullptr;
    bool m_inComparison = false;  // Formatting the operands of a comparison
    uint32_t m_objIndexValidations = 0;  // Comparisons that took the validity of an object select
    uint32_t m_randIndexLowerings = 0;  // Object selects at a random index lowered
    // Reading arrays not randomized by a random index as before, at the index's value before
    // the solve, below a read that is
    bool m_stateIndexAsBefore = false;
    // Reads of arrays not randomized that the scans of contexts where the validity of an object
    // select cannot be required found, to lower without it
    std::unordered_set<const AstMemberRef*> m_unvalidatedReadps;
    bool m_objIndexValidated = false;  // The operand just formatted is a comparison that took
                                       // the validity of a random object select
    // Why a random object select here cannot be required valid, or nullptr
    const char* m_objIndexRejectp = nullptr;
    bool m_inSoftItem = false;  // Formatting a soft constraint
    AstQueueDType* m_textQueueDtp = nullptr;  // Of the queues of texts of a select's keys
    std::set<std::string>& m_writtenVars;  // Track which variable paths have write_var generated
                                           // (shared across all constraints)
    std::set<std::string> m_inlineWrittenVars;  // Per-instance tracking for inline constraints
    VInsertionSet<AstVar*>* m_sizeConstrainedArraysp = nullptr;  // Arrays with size constraints
    // Conditions of the enclosing guards without random variables, unlowered, which keep the
    // reads of the constraints they guard from being evaluated when false (IEEE 1800-2023
    // 18.5.12)
    std::vector<AstNodeExpr*> m_stateGuardps;
    AstNodeExpr* m_conditionp = nullptr;  // Condition under which current expression is defined
                                          // (nullptr == always defined)
    // Range checks of the element selects under an integral element select (IEEE 1800-2023 7.4.5)
    struct SelGuards final {
        std::vector<AstNodeExpr*> smtps;  // Of random indices, as solver terms
        AstNodeExpr* statep = nullptr;  // Of other indices, evaluated when randomize() is called
        AstNodeExpr* nullTextp = nullptr;  // Read through a null class handle, see statep
        // Names bound to the random indices the solver terms read, with their texts
        std::vector<std::pair<std::string, AstNodeExpr*>> lets;
    };
    SelGuards* m_selGuardsp = nullptr;  // Those of the integral element select being translated
    AstNodeFTask* m_prepareConstrainedArraysp = nullptr;  // Grow arrays for indexed struct access
    uint32_t* m_uniqueConstraintIdp = nullptr;  // Current ID of unique call
    V3UniqueNames& m_uniqueNames;  // Unique names of temporaries, and of blocks holding them
    std::vector<AstVar*> m_rangeConstrainedEnums;  // Enums that are already range-constrained
    // First expression found under an inside index
    AstNode* m_firstExpressionInsideIndexp = nullptr;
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
    // Whether a constraint folded by a top-level if multiplies, divides or takes the remainder of
    // two random terms, or raises one to a power; false except until m_foldTakerp takes it over
    bool m_foldNonlinear = false;
    // Where the variable references being lowered record their solver names. Set by
    // visit(AstConstraintExpr*), the only visit reaching a variable reference: the other
    // constraint items either move their expressions into one or never iterate them.
    std::set<std::string>* m_constraintVarsp = nullptr;

    class NestedAccessPath final {
        AstMemberRef* m_topNestedArrayMemberRefp
            = nullptr;  // Top node of nested array/member access
        AstSFormatF* m_nestedNameFormatTopp = nullptr;  // Top node of variable's name format
        AstSFormatF* m_nestedNameFormatp = nullptr;  // Last node of variable's name format
        AstNode** m_firstExpressionInsideIndexPointerp
            = nullptr;  // First expression with no name, used for "Multiple expressions inside
                        // indices of complex expression in constraint" error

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
            // Some expressions have empty name which can cause some variables to have the same
            // name and only first one will be written
            if (name == "") {
                if (*m_firstExpressionInsideIndexPointerp) {
                    (*m_firstExpressionInsideIndexPointerp)
                        ->v3warn(
                            E_UNSUPPORTED,
                            "Unsupported: Multiple expressions inside indices of complex "
                            "expression in constraint\n"
                                << (*m_firstExpressionInsideIndexPointerp)->warnContextPrimary()
                                << nodep->warnOther() << "... Location of second expression\n"
                                << nodep->warnContextSecondary());
                }
                *m_firstExpressionInsideIndexPointerp = nodep;
            }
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

            const AstNodeDType* const dtypep = varp->dtypep();  // Width
            const size_t width = m_topNestedArrayMemberRefp->varp()->dtypep()->width();
            methodp->addPinsp(new AstConst{dtypep->fileline(), AstConst::Unsized64{}, width});

            methodp->addPinsp(m_nestedNameFormatTopp);  // Solver name
            m_nestedNameFormatp = nullptr;

            methodp->addPinsp(
                new AstConst{dtypep->fileline(), AstConst::Unsized64{}, 0});  // Dimension

            m_topNestedArrayMemberRefp = nullptr;
            return methodp->makeStmt();
        }

        AstNodeExpr* cloneName() { return m_nestedNameFormatTopp->cloneTree(false); }

        void error() {
            VL_DO_DANGLING(m_topNestedArrayMemberRefp->deleteTree(), m_topNestedArrayMemberRefp);
        }

        NestedAccessPath(AstMemberRef* topMemberRefp, AstNode** pointerToFirstExprp)
            : m_topNestedArrayMemberRefp{topMemberRefp}
            , m_firstExpressionInsideIndexPointerp{pointerToFirstExprp} {}
        ~NestedAccessPath() {
            if (m_nestedNameFormatp) {
                VL_DO_CLEAR(m_nestedNameFormatTopp->deleteTree(),
                            m_nestedNameFormatTopp = nullptr);
                m_nestedNameFormatp = nullptr;
            }
        }
    };
    NestedAccessPath* m_nestedAccessp = nullptr;  // Indicates state of nested access

    // Emit enum range hard constraint for a single variable
    AstNodeExpr* createEnumConstraint(FileLine* const fl, const std::string& smtName,
                                      AstEnumDType* const enumDtp, AstVar* const genVarp) {
        AstNodeModule* const genModp = VN_AS(genVarp->user2p(), NodeModule);
        const int width = enumDtp->width();
        std::string constraint = "(__Vbv (or";
        for (AstEnumItem* const itemp : enumDtp->originalOrThisDTypep()->itemspList()) {
            const AstConst* const vconstp = VN_AS(itemp->valuep(), Const);
            constraint += " (= " + smtName + " (_ bv" + cvtToStr(vconstp->toUInt()) + " "
                          + cvtToStr(width) + "))";
        }
        constraint += "))";
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, genModp, genVarp, VAccess::READWRITE}, VCMethod::RANDOMIZER_HARD,
            new AstConst{fl, AstConst::String{}, constraint}};
        // hard() pin layout is asserted in EmitCFunc: the variable list is always pin 2
        callp->addPinsp(new AstCExpr{fl, AstCExpr::Pure{}, "{\"" + smtName + "\"}"});
        callp->dtypeSetVoid();
        return callp;
    };

    // Routes nested sub-objects with static rand vars when the outer class has none.
    AstVar* findStaticRandModeVarMember(AstClass* classp) const {
        while (true) {
            if (AstVar* const varp
                = VN_CAST(m_memberMap.findMember(classp, "__Vstaticrandmode"), Var)) {
                return varp;
            }
            AstClassExtends* const extendsp = classp->extendsp();
            if (!extendsp) return nullptr;
            classp = extendsp->classp();
        }
    }
    // Reference to the static rand_mode array of a static variable's own class, if any
    AstVarRef* newStaticRandModeRefp(const AstVar* varp) const {
        AstClass* const classp = VN_CAST(varp->user2p(), Class);
        AstVar* const modeVarp = varp->lifetime().isStatic() && classp
                                     ? findStaticRandModeVarMember(classp)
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

    // IEEE 1800-2023 18.4: all rand members of a rand unpacked struct are solved
    // concurrently, so unreferenced rand members must still reach the solver.
    static void markStructConstrainedRandRecurse(AstNodeDType* const dtypep) {
        AstStructDType* const structp = VN_CAST(SmtUtil::arrayElementDTypep(dtypep), StructDType);
        if (!structp || structp->packed()) return;
        structp->markConstrainedRand(true);
        for (AstMemberDType* const memberp : structp->memberspList()) {
            // Non-rand members keep their value. TODO: randc members are solved as
            // plain rand (uniform); per-member cyclic state is not generated for structs.
            if (!memberp->rand().isRandomizable()) continue;
            memberp->markConstrainedRand(true);
            markStructConstrainedRandRecurse(memberp->subDTypep());
        }
    }

    // Build full path for a MemberRef chain (e.g., "obj.l2.l3.l4")
    std::string buildMemberPath(const AstMemberRef* const memberRefp) {
        const AstNode* fromp = memberRefp->fromp();
        if (const AstVarRef* const refp = VN_CAST(fromp, VarRef)) {
            // Base case: reached root VarRef
            return refp->name() + "." + memberRefp->name();
        } else if (const AstMemberRef* const fromRefp = VN_CAST(fromp, MemberRef)) {
            // Recursive case: build path from outer levels
            return buildMemberPath(fromRefp) + "." + memberRefp->name();
        }
        memberRefp->v3fatalSrc("Unexpected node type in MemberRef chain");
        return "";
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

    // Solver name of the element at index 'idxp' of the array named 'namep'. The index is
    // formatted as 32 bits, so as 8 hex digits.
    static AstNodeExpr* newElementNamep(FileLine* fl, AstNodeExpr* namep, AstNodeExpr* idxp) {
        AstNodeExpr* const idx32p
            = adjustWidth(fl, idxp->cloneTreePure(false), 32, VSigning::UNSIGNED);
        AstSFormatF* const hexp = new AstSFormatF{fl, "%x", false, idx32p};
        AstNodeExpr* const prefixp
            = new AstConcatN{fl, namep, new AstConst{fl, AstConst::String{}, "."}};
        return new AstConcatN{fl, prefixp, hexp};
    }

    // Solver name of the variable referenced by the selects and array elements in 'nodep'
    AstNodeExpr* buildNamePrefix(FileLine* fl, const AstNodeExpr* const nodep) const {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            return new AstConst{fl, AstConst::String{}, solverVarName(refp)};
        }

        // Empty if not rooted in a variable, as under an unsupported MemberRef reported below
        const AstNodeExpr* const fromp = getFromp(nodep);
        AstNodeExpr* const namep
            = fromp ? buildNamePrefix(fl, fromp) : new AstConst{fl, AstConst::String{}, ""};

        if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
            return new AstConcatN{fl, namep,
                                  new AstConst{fl, AstConst::String{}, "." + selp->name()}};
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
            return new AstConst{fl, AstConst::String{}, solverVarName(varrefp)};
        }
        // Handle MemberRef or StructSel (V3Width converts MemberRef -> StructSel for structs)
        if (AstNodeExpr* const selFromp = getSelFromp(exprp)) {
            const std::string selName = exprp->name();
            // Check if fromp chain contains ArraySel (e.g., cfg[i].w)
            if (const AstArraySel* const arrSelp = VN_CAST(selFromp, ArraySel)) {
                std::string baseName;
                if (const AstVarRef* const vp = VN_CAST(arrSelp->fromp(), VarRef)) {
                    baseName = solverVarName(vp);
                } else if (const AstMemberRef* const memberRefp
                           = VN_CAST(arrSelp->fromp(), MemberRef)) {
                    baseName = buildMemberPath(memberRefp);
                }
                if (baseName.empty()) return nullptr;
                return newElementNamep(fl, new AstConst{fl, AstConst::String{}, baseName},
                                       arrSelp->bitp());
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
            }
        }
        if (VN_IS(exprp, DynArraySel) || VN_IS(exprp, QueueSel)) {
            return buildPathExpr(fl, exprp, "");
        }
        const AstNodeSel* selp = VN_CAST(exprp, ArraySel);
        if (!selp) selp = VN_CAST(exprp, AssocSel);
        if (selp) {
            // arr[i] -> dynamic name
            std::string baseName;
            if (const AstVarRef* const vp = VN_CAST(selp->fromp(), VarRef)) {
                baseName = solverVarName(vp);
            } else if (const AstMemberRef* const memberRefp = VN_CAST(selp->fromp(), MemberRef)) {
                baseName = buildMemberPath(memberRefp);
            }
            if (baseName.empty()) return nullptr;
            return newElementNamep(fl, new AstConst{fl, AstConst::String{}, baseName},
                                   selp->bitp());
        }
        // Packed struct member: SEL(ARRAYSEL(...)) -- bit select on array element.
        // Solver registers the whole element, so promote to array element level.
        if (const AstSel* const bitSelp = VN_CAST(exprp, Sel)) {
            return buildSolveBeforeNameExpr(fl, bitSelp->fromp());
        }
        return nullptr;
    }

    AstSFormatF* getConstFormat(AstNodeExpr* nodep) {
        return new AstSFormatF{nodep->fileline(), (nodep->width() & 3) ? "#b%b" : "#x%x", false,
                               nodep};
    }
    bool editFormat(AstNodeExpr* nodep) {
        if (nodep->user1()) return false;
        // Replace computable expression with SMT constant
        VNRelinker handle;
        nodep->unlinkFrBack(&handle);
        // Nothing is read through a null class handle
        AstNodeExpr* pathp = nullptr;
        AstNodeExpr* const handlesp = nodep->dtypep()->skipRefp()->isIntegralOrPacked()
                                          ? newReadHandlesNonNullp(nodep, pathp)
                                          : nullptr;
        if (!handlesp) {
            handle.relink(getConstFormat(nodep));
            return true;
        }
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const nullTextp
            = newNullReadTextp(handlesp->cloneTreePure(false), pathp, nodep->width());
        handle.relink(new AstSFormatF{
            fl, "%s", false, new AstCond{fl, handlesp, getConstFormat(nodep), nullTextp}});
        return true;
    }
    // Members that 'nodep' reads through class handles, outermost first, not below a ?:, &&
    // or ||, whose operands may be kept from being read by the others
    static void collectMemberReads(AstNode* nodep, std::vector<AstMemberRef*>& refps) {
        if (VN_IS(nodep, Cond) || VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr)
            || VN_IS(nodep, LogIf)) {
            return;
        }
        if (AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) refps.push_back(refp);
        for (AstNode* const childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* itemp = childp; itemp; itemp = itemp->nextp()) {
                collectMemberReads(itemp, refps);
            }
        }
    }
    // Condition that no class handle expression 'exprp' reads a member through is null, each
    // path from the variable outwards, and in 'pathpr' its outermost member read; nullptr if
    // it reads none (see collectMemberReads)
    AstNodeExpr* newReadHandlesNonNullp(AstNodeExpr* exprp, AstNodeExpr*& pathpr) const {
        std::vector<AstMemberRef*> refps;
        collectMemberReads(exprp, refps);
        if (refps.empty()) return nullptr;
        pathpr = refps.front();
        // The handles of a path of HANDLE_FUNC_MIN or more, read by a member read not itself read
        // through, are checked together, through the function returning the object the read is
        // of (see newHandlesNonNullFuncp)
        std::unordered_set<const AstMemberRef*> throughps;  // Reads another is read through
        for (const AstMemberRef* const refp : refps) {
            if (const AstMemberRef* const fromp = VN_CAST(refp->fromp(), MemberRef)) {
                throughps.insert(fromp);
            }
        }
        std::unordered_map<const AstMemberRef*, AstNodeExpr*> funcCondps;  // By outermost read
        std::unordered_set<const AstMemberRef*> coveredps;  // Reads those check the path of
        for (AstMemberRef* const refp : refps) {
            if (throughps.count(refp)) continue;
            std::vector<const AstMemberRef*> pathps;  // From the outermost
            for (const AstNodeExpr* pathp = refp;
                 const AstMemberRef* const memberp = VN_CAST(pathp, MemberRef);
                 pathp = memberp->fromp()) {
                pathps.push_back(memberp);
            }
            if (pathps.size() < V3Randomize::HANDLE_FUNC_MIN) continue;
            if (AstNodeExpr* const funcCondp = newHandlesNonNullFuncp(pathps)) {
                funcCondps.emplace(refp, funcCondp);
                coveredps.insert(pathps.begin(), pathps.end());
            }
        }
        AstNodeExpr* condp = nullptr;
        // A path's inner members follow its outer ones
        for (size_t i = refps.size(); i > 0; --i) {
            const AstMemberRef* const refp = refps[i - 1];
            AstNodeExpr* termp = nullptr;
            const auto it = funcCondps.find(refp);
            if (it != funcCondps.end()) {
                termp = it->second;
            } else if (!coveredps.count(refp)) {
                FileLine* const fl = refp->fileline();
                termp = new AstNeq{fl, refp->fromp()->cloneTreePure(false),
                                   new AstConst{fl, AstConst::Null{}}};
            }
            if (termp) condp = condp ? new AstLogAnd{termp->fileline(), condp, termp} : termp;
        }
        return condp;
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
                         AstNodeExpr* rhsp = nullptr, AstNodeExpr* thsp = nullptr) {
        // Replace incomputable (result-dependent) expression with SMT expression
        std::string smtExpr = nodep->emitSMT();  // Might need child width (AstExtend)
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
    // only as an operand of a conjunction, disjunction or implication consequent, not as a
    // value. A conjunction or disjunction of one is such a predicate too, so passes it on.
    void checkObjIndexValidated(AstNode* const nodep, bool& validatedr) {
        if (!m_objIndexValidated) return;
        m_objIndexValidated = false;
        if (VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr) || VN_IS(nodep, LogIf)) {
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

    // Extract return expression from a simple function body, or nullptr if too complex.
    // Uses foreach to walk all assigns regardless of body organization (JumpBlock nesting etc.).
    // Takes the last assignment to the return variable -- the first is the initializer.
    AstNodeExpr* extractReturnExpr(AstFunc* funcp) {
        AstVar* const retVarp = funcp->fvarp();
        if (!retVarp) return nullptr;
        AstNodeExpr* retExprp = nullptr;
        int assignCount = 0;
        funcp->foreach([&](AstAssign* assignp) {
            AstVarRef* const lhsp = VN_CAST(assignp->lhsp(), VarRef);
            if (!lhsp || lhsp->varp() != retVarp) return;
            retExprp = assignp->rhsp();
            ++assignCount;
        });
        // Simple function: initializer + return (2) or just return (1)
        if (assignCount > 2 || !retExprp) return nullptr;
        return retExprp;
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

    // Constraint text over the elements of an array is built at run time, by a loop
    // appending to a string variable.

    // Variable the text is built in
    static AstVar* newTextVarp(AstNode* nodep) {
        AstVar* const varp = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, "__Vtext",
                                        nodep->findStringDType()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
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
    // Statement appending a space and the term 'termp' to the text in 'varp'
    static AstStmtExpr* newTermAppendp(FileLine* flp, AstVar* varp, AstNodeExpr* termp) {
        return newTextAppendp(
            flp, varp, new AstConcatN{flp, new AstConst{flp, AstConst::String{}, " "}, termp});
    }
    // The SMT operator 'op' applied to the terms in 'varp', or 'identity' if there are none
    static AstCond* newTextApplyp(FileLine* flp, AstVar* varp, const std::string& op,
                                  const std::string& identity) {
        AstNodeExpr* const isEmptyp = new AstEqN{flp, new AstVarRef{flp, varp, VAccess::READ},
                                                 new AstConst{flp, AstConst::String{}, ""}};
        AstNodeExpr* const openp
            = new AstConcatN{flp, new AstConst{flp, AstConst::String{}, "(" + op},
                             new AstVarRef{flp, varp, VAccess::READ}};
        AstNodeExpr* const appliedp
            = new AstConcatN{flp, openp, new AstConst{flp, AstConst::String{}, ")"}};
        return new AstCond{flp, isEmptyp, new AstConst{flp, AstConst::String{}, identity},
                           appliedp};
    }
    // The text 'resultp', after the loop 'loopp' built it in 'varp', starting from 'init'
    AstSFormatF* newTextBuildp(FileLine* flp, AstVar* varp, const std::string& init,
                               AstNodeStmt* loopp, AstNodeExpr* resultp) {
        AstBegin* const blockp
            = new AstBegin{flp, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        blockp->addDeclsp(varp);
        blockp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                        new AstConst{flp, AstConst::String{}, init}});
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

    // Create SFormatF for array dereference inside solver
    AstSFormatF* createSolverArrDerefp(FileLine* const fl, AstNodeExpr* const arrExprp,
                                       AstNodeExpr* const idxExprp) {
        AstNodeExpr* const argsp = AstNode::addNext(arrExprp, idxExprp);
        AstSFormatF* const formatp = new AstSFormatF{fl, "(select %s %s)", false, argsp};
        return formatp;
    }

    // Disable the registered variable, so it is not written back, while its rand_mode (if
    // randMode.usesMode) is off or reachp (if any) is false; enable it otherwise
    void setRandMode(AstVar* const varp, AstMemberRef* const memberRefp,
                     const std::string& smtName, const RandomizeMode& randMode,
                     AstNodeExpr* reachp, AstBegin* const initp) {
        AstNodeExpr* activep = reachp;
        if (randMode.usesMode) {
            // A static's rand_mode is held by its class, a member's by its object
            AstNodeExpr* randModeArrayp = newStaticRandModeRefp(varp);
            if (!randModeArrayp) {
                UASSERT_OBJ(!varp->lifetime().isStatic(), varp, "No static rand_mode array");
                AstNodeModule* const varClassp = VN_AS(varp->user2p(), NodeModule);
                if (AstVar* const subRandModeVarp = RandModeVars::randModeVarp(varClassp)) {
                    AstNodeExpr* const parentAccessp = memberRefp->fromp()->cloneTree(false);
                    AstMemberRef* const randModeRefp
                        = new AstMemberRef{varp->fileline(), parentAccessp, subRandModeVarp};
                    randModeRefp->dtypep(subRandModeVarp->dtypep());
                    randModeArrayp = randModeRefp;
                }
            }
            if (randModeArrayp) {
                AstDynArraySel* const atp
                    = new AstDynArraySel{varp->fileline(), randModeArrayp,
                                         new AstConst{varp->fileline(), randMode.index}};
                atp->dtypeSetUInt32();
                activep = activep ? new AstLogAnd{varp->fileline(), activep, atp}
                                  : static_cast<AstNodeExpr*>(atp);
            }
        }
        if (activep) {
            // rand_mode ON: clear disabled state
            AstCMethodHard* const enablep = new AstCMethodHard{
                varp->fileline(),
                new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                              VAccess::READWRITE},
                VCMethod::RANDOMIZER_CLEAR_VAR_DISABLED};
            enablep->dtypeSetVoid();
            AstNodeExpr* const nameExprp
                = m_nestedAccessp ? m_nestedAccessp->cloneName()
                                  : new AstSFormatF{varp->fileline(), smtName, false, nullptr};
            nameExprp->dtypep(varp->dtypep());
            enablep->addPinsp(nameExprp);
            // rand_mode OFF: set disabled state
            AstCMethodHard* const disablep = new AstCMethodHard{
                varp->fileline(),
                new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                              VAccess::READWRITE},
                VCMethod::RANDOMIZER_SET_VAR_DISABLED};
            disablep->dtypeSetVoid();
            AstNodeExpr* const disnp = nameExprp->cloneTree(false);
            disablep->addPinsp(disnp);
            AstIf* const ifp
                = new AstIf{varp->fileline(), activep, enablep->makeStmt(), disablep->makeStmt()};
            addRegistrationStmt(ifp, initp);
        }
    }

    void markRandc(AstVar* const varp, const std::string& smtName, AstBegin* const initp) {
        AstCMethodHard* const markp = new AstCMethodHard{
            varp->fileline(),
            new AstVarRef{varp->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            VCMethod::RANDOMIZER_MARK_RANDC};
        markp->dtypeSetVoid();
        AstNodeExpr* const nameExprp
            = m_nestedAccessp ? m_nestedAccessp->cloneName()
                              : new AstSFormatF{varp->fileline(), smtName, false, nullptr};
        nameExprp->dtypep(varp->dtypep());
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
        return SmtUtil::solverVarName(m_classp, refp->varp());
    }

    AstBegin* getInitp(AstVar* const varp, const bool memberrefOrStructSel,
                       AstNodeModule* const classp) const {
        if (m_inlineInitBlockp) return m_inlineInitBlockp;
        // Only this class's solver handles a foreign static; its own class still randomizes it
        if (!isForeignStatic(varp)) varp->user3(true);
        if (memberrefOrStructSel) {
            if (AstNodeFTask* const taskp
                = VN_AS(m_memberMap.findMember(classp, "randomize"), NodeFTask)) {
                return newInitBlockp(taskp);
            }
            // Inherited rand members may belong to a base class
            // that has no randomize(); use the caller's function
            if (m_memberrefInitTaskp) return newInitBlockp(m_memberrefInitTaskp);
            classp->v3fatalSrc("No randomize() in class");
        } else {
            AstNodeFTask* const taskp = VN_AS(m_memberMap.findMember(classp, "new"), NodeFTask);
            UASSERT_OBJ(taskp, classp, "No new() in class");
            return newInitBlockp(taskp);
        }
        return nullptr;
    }

    void createWriteVarForClassFields(AstClass* const elemClassp, const std::string& smtName,
                                      AstVar* const iterVarp, const bool isUnpackedClassRefArray,
                                      AstNodeExpr* const arrayRefp,
                                      AstIf* const ifNonNullp) const {
        FileLine* const fl = arrayRefp->fileline();
        const std::string idxFmt
            = isUnpackedClassRefArray ? "%0x" : keyHexFormat(iterVarp->dtypep()->skipRefp());

        for (const AstClass* cp = elemClassp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (AstNode* const mnodep : cp->memberspList()) {
                AstVar* const memberVarp = VN_CAST(mnodep, Var);
                if (!memberVarp || !memberVarp->rand().isRandomizable()) continue;
                // A static member is one variable for all the objects: a constraint reading it
                // makes it one of the solve (isForeignStatic), else the objects' randomization
                // randomizes it (V3Randomize newElemObjectsRandp)
                if (memberVarp->lifetime().isStatic()) continue;
                AstNodeDType* const memberDtp = memberVarp->dtypep()->skipRefp();
                if (VN_IS(memberDtp, ClassRefDType) || memberDtp->isNonPackedArray()) continue;
                const int memberWidth = memberDtp->width();

                AstNodeExpr* const arrayWrRefp = arrayRefp->cloneTree(false);
                if (AstVarRef* const varRefp = VN_CAST(arrayWrRefp, VarRef)) {
                    varRefp->access(VAccess::WRITE);
                } else {
                    VN_AS(arrayWrRefp, MemberRef)->access(VAccess::WRITE);
                }
                AstNodeExpr* const atWritep
                    = newSel(fl, arrayWrRefp, new AstVarRef{fl, iterVarp, VAccess::READ});
                AstMemberRef* const memberRefp = new AstMemberRef{fl, atWritep, memberVarp};

                AstCMethodHard* const writeVarp
                    = new AstCMethodHard{fl,
                                         new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule),
                                                       m_genp, VAccess::READWRITE},
                                         VCMethod::RANDOMIZER_WRITE_VAR};
                writeVarp->dtypeSetVoid();
                writeVarp->addPinsp(memberRefp);
                writeVarp->addPinsp(
                    new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(memberWidth)});
                writeVarp->addPinsp(
                    new AstSFormatF{fl, smtName + "." + idxFmt + "." + memberVarp->name(), false,
                                    new AstVarRef{fl, iterVarp, VAccess::READ}});
                writeVarp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, 0ULL});
                ifNonNullp->addThensp(writeVarp->makeStmt());
            }
        }
    }

    void createSolverArrayHandle(AstVar* const varp, AstClassRefDType* elemClassRefDtp,
                                 AstNodeExpr* const arrayRefp, const bool isUnpackedClassRefArray,
                                 const std::string& smtName) const {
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
        clearp->dtypeSetVoid();
        AstNodeStmt* const stmtsp = clearp->makeStmt();
        AstNodeStmt* const walkp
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
        loopp->addStmtsp(new AstLoopTest{
            fl, loopp, new AstLt{fl, new AstVarRef{fl, iterVarp, VAccess::READ}, sizep}});

        AstNodeExpr* const atReadp
            = newSel(fl, arrayRefp->cloneTree(false), new AstVarRef{fl, idxVarp, VAccess::READ});
        AstIf* const ifNonNullp
            = new AstIf{fl, new AstNeq{fl, atReadp, new AstConst{fl, AstConst::Null{}}}, nullptr};
        loopp->addStmtsp(ifNonNullp);

        createWriteVarForClassFields(elemClassp, smtName, idxVarp, isUnpackedClassRefArray,
                                     arrayRefp, ifNonNullp);

        loopp->addStmtsp(new AstAssign{
            fl, new AstVarRef{fl, iterVarp, VAccess::WRITE},
            new AstAdd{fl, new AstConst{fl, 1}, new AstVarRef{fl, iterVarp, VAccess::READ}}});

        // Not basic-randomized, unless the array is of a member object, which may also be
        // randomized on its own
        if (VN_IS(arrayRefp, VarRef)) varp->user3(true);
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
                = new AstCMethodHard{fl, arrayRefp->cloneTree(false), VCMethod::ASSOC_FIRST,
                                     new AstVarRef{fl, idxVarp, VAccess::READWRITE}};
            firstp->dtypeSetInt();
            AstCMethodHard* const nextp = firstp->cloneTree(false);
            nextp->method(VCMethod::ASSOC_NEXT);
            walkp->addNext(firstp->makeStmt());
            loopp->addStmtsp(nextp->makeStmt());
        }
        walkp->addNext(loopp);
        // The objects of an array of a member object reached through a null handle are not
        // registered; a constraint reading them fails as it reads through the null handle
        AstNodeExpr* pathp = nullptr;
        if (AstNodeExpr* const handlesp = newReadHandlesNonNullp(arrayRefp, pathp)) {
            stmtsp->addNext(new AstIf{fl, handlesp, walkp});
        } else {
            stmtsp->addNext(walkp);
        }
        initp->addStmtsp(stmtsp);
        VL_DO_DANGLING(arrayRefp->deleteTree(), arrayRefp);
    }

    void createSolverVarHandle(AstVar* const varp, const bool structSelOrCMeth,
                               const bool isGlobalConstrained, const bool foreignStatic,
                               const RandomizeMode randMode, AstMemberRef* const memberRefp,
                               const std::string& smtName, AstNodeModule* const classOrPackagep,
                               AstNodeModule* const classp, AstBegin* initp) {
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
        const size_t width = SmtUtil::arrayElementDTypep(varp->dtypep())->width();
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
        // A foreignMode variable with rand_mode is always registered (keeps it in the
        // solver for constraint evaluation), with its disabled state toggled so the
        // solver skips write-back when rand_mode is off. A member of a null handle is not.
        if (AstNodeExpr* const handlesp = memberRefp ? newHandlesNonNullp(memberRefp) : nullptr) {
            AstBegin* const guardedp = new AstBegin{varp->fileline(), "", nullptr, true};
            initp->addStmtsp(new AstIf{varp->fileline(), handlesp, guardedp});
            initp = guardedp;
        }
        initp->addStmtsp(methodp->makeStmt());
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
        // A foreign static is a state variable, not written back, while the randomized object
        // reaches no object of its class (IEEE 1800-2023 18.4), as while its rand_mode is off
        AstNodeExpr* const reachp = newStaticReachp(varp, memberRefp);
        if (reachp || (foreignMode && randMode.usesMode)) {
            setRandMode(varp, memberRefp, smtName, randMode, reachp, initp);
        }
        // If randc, also emit markRandc() for cyclic tracking
        if (varp->isRandC()) markRandc(varp, smtName, initp);
    }

    AstNodeExpr* createVarExprp(AstNodeVarRef* nodep, const RandomizeMode randMode,
                                const std::string& smtName, const bool isGlobalConstrained,
                                AstMemberRef* memberRefp, AstVar* const varp) {
        // Use AstSFormatF (not AstConst{String}) to prevent editFormat/V3Const
        // from reformatting the SMT variable name into a hex literal
        AstNodeExpr* exprp = new AstSFormatF{
            nodep->fileline(), m_nestedAccessp ? nodep->name() : smtName, false, nullptr};
        // An unpacked static array with its rand_mode off keeps its values, to which the solve
        // holds its elements (see VlRandomizer::emitDeclares), so it is read by name: it has no
        // single constant to stand for it
        const bool staticArray = !memberRefp && varp->lifetime().isStatic()
                                 && varp->dtypep()->skipRefp()->isNonPackedArray();
        // Likewise a foreign static is its value while the randomized object reaches no object
        // of its class (IEEE 1800-2023 18.4), its registration disabled (see setRandMode)
        AstNodeExpr* const reachp = staticArray ? nullptr : newStaticReachp(varp, memberRefp);
        if ((!randMode.usesMode && !reachp) || staticArray) {
            // Global constraints keep nodep alive for write_var processing
            if (!isGlobalConstrained) VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return exprp;
        }

        // Get const format, using memberRefp if available for correct width/value. The size
        // variable of a static array is the array's size while the array is not randomized.
        AstNodeExpr* constFormatp = nullptr;
        if (AstVar* const arrVarp = reachp ? m_staticReaches.sizedArrayp(varp) : nullptr) {
            AstNodeModule* const arrClassp = VN_AS(arrVarp->user2p(), NodeModule);
            AstVarRef* const arrRefp
                = new AstVarRef{varp->fileline(), arrClassp, arrVarp, VAccess::READ};
            arrRefp->classOrPackagep(arrClassp);
            constFormatp = getConstFormat(newArraySizep(arrRefp));
            VL_DO_DANGLING(arrRefp->deleteTree(), arrRefp);
            if (!isGlobalConstrained) VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (memberRefp) {
            constFormatp = getConstFormat(memberRefp->cloneTree(false));
        } else {
            constFormatp = getConstFormat(nodep);
        }
        if (!randMode.usesMode) {
            exprp = new AstCond{varp->fileline(), reachp, exprp, constFormatp};
            exprp->user1(true);  // Mark as formatted
            return exprp;
        }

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
        AstNodeExpr* const activep = reachp ? new AstLogAnd{varp->fileline(), reachp, atp}
                                            : static_cast<AstNodeExpr*>(atp);
        exprp = new AstCond{varp->fileline(), activep, exprp, constFormatp};
        exprp->user1(true);  // Mark as formatted
        return exprp;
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
        return offPath || indexp->exists([&](const AstNodeVarRef* refp) {
            return !handlesp.count(refp)
                   && (refp->varp()->rand().isRandomizable() || refp->varp()->isStdRandomizeArg());
        }) || indexp->exists([&](const AstMemberRef* refp) {
            return !handlesp.count(refp) && refp->varp()->rand().isRandomizable();
        });
    }

    // Element of a dynamic array or queue, counted from the front
    void visitElementSel(AstNodeSel* nodep) {
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();

        addStringNamePart(nodep->bitp(), "%x");
        const bool indexIsRand = isRandIndexOf(nodep->bitp(), nodep->fromp());
        if (indexIsRand && m_structSel && nodep->fromp()->user1()
            && VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType)) {
            unsupportedObjectRandIndex(nodep);
            return;
        }
        if (nodep->fromp()->user1()) {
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
            if (baseRefp && VN_IS(nodep->bitp(), Const)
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
            // As for AstArraySel. The size of an array selected from another is not known.
            SelGuards guards;
            VL_RESTORER(m_selGuardsp);
            if (m_structSel || m_nestedAccessp) {
                m_selGuardsp = nullptr;
            } else if (nodep->dtypep()->skipRefp()->isIntegralOrPacked()) {
                m_selGuardsp = &guards;
            }
            // VL_RESTORER restores m_selGuardsp before 'guards' goes out of scope
            // cppcheck-suppress danglingLifetime
            const bool guarded = m_selGuardsp && countableArray(nodep->fromp())
                                 && !isForeachElement(nodep->fromp(), nodep->bitp());
            const bool indexSolved = isSolvedIndex(nodep->bitp());
            const int elemWidth = nodep->width();
            const int indexWidth = nodep->bitp()->width();
            const bool indexSigned = nodep->bitp()->isSigned();
            AstNodeExpr* sizeTextp = nullptr;
            if (guarded) {
                AstNodeExpr* const arrayp = nodep->fromp();
                AstNodeExpr* const indexp = nodep->bitp();
                const int guardWidth = guardedIndexWidth(indexWidth);
                const AstVarRef* const varRefp = VN_CAST(arrayp, VarRef);
                // A solved size is a solver term, and the index may be one with it
                if (indexSolved || (varRefp && VN_IS(varRefp->varp()->user4p(), Var))) {
                    sizeTextp = newArraySizeTextp(arrayp, guardWidth);
                } else {
                    addStateSelGuard(
                        new AstLt{fl, newGuardedIndexp(indexp->cloneTreePure(false)),
                                  new AstExtend{fl, newArraySizep(arrayp), guardWidth}});
                }
                // An element through a null class handle reads zero, checked first, as the
                // checks above read through the handles
                if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                    // The outermost select's, of the whole path, visited first
                    if (!m_selGuardsp->nullTextp) {
                        m_selGuardsp->nullTextp
                            = newNullReadTextp(handlesp->cloneTreePure(false), arrayp, elemWidth);
                    }
                    AstNodeExpr*& statep = m_selGuardsp->statep;
                    statep = statep ? new AstLogAnd{fl, handlesp, statep} : handlesp;
                }
                // In the solver's 32-bit index sort, in range when selected
                if (!sizeTextp && indexp->width() != VL_IDATASIZE) {
                    VNRelinker handle;
                    indexp->unlinkFrBack(&handle);
                    handle.relink(
                        indexp->width() > VL_IDATASIZE
                            ? static_cast<AstNodeExpr*>(new AstSel{fl, indexp, 0, VL_IDATASIZE})
                            : new AstExtend{fl, indexp, VL_IDATASIZE});
                }
            }
            AstNodeExpr* const originalBitp = nodep->bitp();
            iterateChildren(nodep);
            AstNodeExpr* const bitp = nodep->bitp()->unlinkFrBack();
            AstSFormatF* newp;
            if (m_structSel) {
                // Elements' fields are named by their index in hex: so format the index value,
                // also inside the null check of a state index read through a class handle
                bitp->foreach([](AstSFormatF* const sformatfp) {
                    const std::string& fmt = sformatfp->name();
                    if (fmt == "#x%x" || fmt == "#b%b") sformatfp->name("%x");
                });
                AstNodeExpr* const argsp = AstNode::addNext(nodep->fromp()->unlinkFrBack(), bitp);
                sizep->dtypeSetInt();
                AstLogAnd* const condp = new AstLogAnd{
                    fl,
                    new AstLteS{
                        fl, new AstConst{fl, AstConst::WidthedValue{}, originalBitp->width(), 0},
                        originalBitp->cloneTreePure(false)},
                    new AstLtS{fl, originalBitp->cloneTreePure(false), sizep}};
                m_conditionp = m_conditionp ? new AstLogAnd{fl, m_conditionp, condp} : condp;
                newp = new AstSFormatF{fl, "%s.%s", false, argsp};
            } else {
                newp = createSolverArrDerefp(fl, nodep->fromp()->unlinkFrBack(), bitp);
            }
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            if (sizeTextp) addSmtSelGuard(newp, indexWidth, indexSigned, sizeTextp);
            if (m_selGuardsp == &guards) editSelGuards(newp, guards, elemWidth);
            if (origp && !hoistRandModeOverSelectAndMember(newp, origp)) {
                VL_DO_DANGLING(origp->deleteTree(), origp);
            }

        } else if (indexIsRand) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Randomization of an index to a non-random variable");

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
                if (methodp->method() == VCMethod::ASSOC_SIZE
                    || methodp->method() == VCMethod::DYN_SIZE) {
                    isSizeRef = true;
                }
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
            if (smtName == "") smtName = solverVarName(nodep);
        } else {
            // No MemberRef, StructSel, element select or CMethodHard: just variable name
            smtName = solverVarName(nodep);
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

        AstEnumDType* enumDtp = VN_CAST(nodep->dtypep()->skipRefToEnump(), EnumDType);
        if (enumDtp
            && (std::find(m_rangeConstrainedEnums.begin(), m_rangeConstrainedEnums.end(), varp)
                == m_rangeConstrainedEnums.end())) {
            AstVar* genVarp = m_genp;
            if (m_classp && m_classp->user3p()) genVarp = VN_AS(m_classp->user3p(), Var);
            UASSERT_OBJ(genVarp, nodep, "No 'randomize' variable in m_genp or m_classp");
            AstNodeExpr* enumRangeExprp = createEnumConstraint(
                nodep->fileline(), foreignStatic ? smtName : varp->name(), enumDtp, genVarp);
            AstBegin* targetp = m_inlineInitBlockp;
            if (!targetp) {
                targetp
                    = newInitBlockp(SmtUtil::getCreateConstraintSetupFunc(m_classp, m_memberMap));
            }
            targetp->addStmtsp(enumRangeExprp->makeStmt());
            m_rangeConstrainedEnums.push_back(varp);
        }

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
        // The objects of a handle array are registered by each class's randomize().
        const bool perClass
            = isGlobalConstrained || memberRefp || foreignStatic || isClassRefArray;
        const bool alreadyWritten = m_inlineInitBlockp ? m_inlineWrittenVars.count(smtName) > 0
                                    : perClass         ? m_writtenVars.count(smtName) > 0
                                                       : varp->user3();
        const bool shouldWriteVar = !alreadyWritten;
        if (shouldWriteVar) {
            // Track this variable path as written
            if (m_inlineInitBlockp)
                m_inlineWrittenVars.insert(smtName);
            else if (perClass)
                m_writtenVars.insert(smtName);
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
            // A foreign static is registered in this class's randomize(), where its rand_mode,
            // held by its own class, is applied on each call
            AstNodeModule* const classp
                = foreignStatic ? m_classp : getLeftmostVarModulep(memberRefp, varp);
            AstBegin* const initp
                = getInitp(varp, memberRefp || structSelOrCMeth || foreignStatic, classp);
            if (m_nestedAccessp) {
                // A member of an object a null handle on the path selects is not registered,
                // as for a member of a null handle (see createSolverVarHandle)
                AstNodeExpr* const nonNullp = newNonNullp(m_nestedAccessp->accessTree()->fromp());
                AstNodeStmt* writeVarStmtp = m_nestedAccessp->makeWriteVarStmt(varp, m_genp);
                if (nonNullp) writeVarStmtp = new AstIf{varp->fileline(), nonNullp, writeVarStmtp};
                addRegistrationStmt(writeVarStmtp, initp);
                if (isGlobalConstrained && memberRefp && randMode.usesMode) {
                    setRandMode(varp, memberRefp, smtName, randMode, nullptr, initp);
                }
                // If randc, also emit markRandc() for cyclic tracking
                if (varp->isRandC()) markRandc(varp, smtName, initp);
            } else {
                createSolverVarHandle(varp, structSelOrCMeth, isGlobalConstrained, foreignStatic,
                                      randMode, memberRefp, smtName, classOrPackagep, classp,
                                      initp);
            }
        } else {
            // Variable already written, clean up cloned memberRefp if any
            if (memberRefp) VL_DO_DANGLING(memberRefp->deleteTree(), memberRefp);
            // Delete nodep if it's a global constraint (not deleted yet)
            if (isGlobalConstrained && !nodep->backp()) VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        if (m_nestedAccessp) { VL_DO_DANGLING(delete m_nestedAccessp, m_nestedAccessp); }
    }
    // Build popcount expansion: (x & 1) + ((x & 2) >> 1) + ...
    // argp is consumed; caller must clone if reusing.
    AstNodeExpr* buildCountOnesExpansion(FileLine* fl, AstNodeExpr* argp) {
        const V3Number numOne{fl, argp->width(), 1};
        AstNodeExpr* sump = new AstAnd{fl, argp, new AstConst{fl, numOne}};
        sump->user1(true);
        for (int i = 1; i < argp->width(); i++) {
            V3Number numBitMask{fl, argp->width(), 0};
            numBitMask.setBit(i, 1);
            AstAnd* const andp
                = new AstAnd{fl, argp->cloneTreePure(false), new AstConst{fl, numBitMask}};
            andp->user1(true);
            AstShiftR* const shiftp
                = new AstShiftR{fl, andp,
                                new AstConst{fl, AstConst::WidthedValue{}, argp->width(),
                                             static_cast<uint32_t>(i)}};
            shiftp->user1(true);
            sump = new AstAdd{fl, sump, shiftp};
            sump->user1(true);
        }
        return sump;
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
        sump->user1(true);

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
    void handlePow(AstNodeBiop* nodep) {
        if (AstConst* const exponentp = VN_CAST(nodep->rhsp(), Const)) {
            FileLine* const fl = nodep->fileline();
            AstNodeExpr* const basep = nodep->lhsp();
            const V3Number numOne{nodep, basep->width(), 1};
            AstNodeExpr* powerp = new AstConst{fl, numOne};
            const bool baseSigned = VN_IS(nodep, PowSS) || VN_IS(nodep, PowSU);
            const int32_t exponent = baseSigned ? exponentp->toSInt() : exponentp->toUInt();
            if (exponent > 0) {
                for (int32_t i = 0; i < exponent; i++) {
                    if (baseSigned) {
                        powerp = new AstMulS{fl, powerp, basep->cloneTreePure(false)};
                    } else {
                        powerp = new AstMul{fl, powerp, basep->cloneTreePure(false)};
                    }
                    powerp->user1(true);
                }
            } else if (exponent < 0) {
                // Limit chain of divisions to max 2, because operations are on integers.
                // Two divisions are needed to preserve the sign.
                if (baseSigned) {
                    powerp = new AstDivS{fl, powerp, basep->cloneTreePure(false)};
                    powerp->user1(true);
                    powerp = new AstDivS{fl, powerp, basep->cloneTreePure(false)};
                    powerp->user1(true);
                } else {
                    powerp = new AstDiv{fl, powerp, basep->cloneTreePure(false)};
                    powerp->user1(true);
                }
            }
            nodep->replaceWith(powerp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            iterate(powerp);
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
            }
        } else {
            nodep->v3warn(
                CONSTRAINTIGN,
                "Unsupported: Power (**) expression with non-constant exponent in constraint");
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
    void visit(AstNodeBiop* nodep) override {
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->lhsp(), nodep->rhsp());
    }
    void visit(AstEq* nodep) override {
        if (!lowerRandIndexNullCheck(nodep)) visit(static_cast<AstNodeBiop*>(nodep));
    }
    void visit(AstNeq* nodep) override {
        if (!lowerRandIndexNullCheck(nodep)) visit(static_cast<AstNodeBiop*>(nodep));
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
    void visit(AstCond* nodep) override {
        // Already text: the null class handle check of one, visited again (see below)
        if (nodep->isString()) return;
        // Neither its condition nor the value of an arm, whose validity would not be selected
        VL_RESTORER(m_objIndexRejectp);
        m_objIndexRejectp = "in a conditional expression";
        if (editFormat(nodep)) return;
        if (!nodep->condp()->user1()) {
            const int width = nodep->width();
            // Do not burden the solver if cond computable: (cond ? "then" : "else")
            iterate(nodep->thenp());
            iterate(nodep->elsep());
            UASSERT_OBJ(
                nodep->thenp()->isString() && nodep->elsep()->isString(), nodep,
                "Branches of conditional expression in constraint not converted to strings");
            nodep->dtypeSetString();
            // Nor is the condition read through a null class handle (see newNullReadTextp)
            AstNodeExpr* pathp = nullptr;
            if (AstNodeExpr* const handlesp = newReadHandlesNonNullp(nodep->condp(), pathp)) {
                VNRelinker handle;
                nodep->unlinkFrBack(&handle);
                AstNodeExpr* const newp = newNullReadTextp(handlesp, pathp, width, nodep);
                newp->user1(nodep->user1());  // Translated text exactly when the conditional is
                handle.relink(newp);
            }
            return;
        }
        // Fall back to "(ite cond then else)"
        visit(static_cast<AstNodeTriop*>(nodep));
    }
    void visit(AstReplicate* nodep) override {
        // Biop, but RHS is harmful
        if (editFormat(nodep)) return;
        editSMT(nodep, nodep->srcp());
    }
    void visit(AstSel* nodep) override {
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();
        const int width = nodep->widthConst();
        const AstConst* const lsbConstp = VN_CAST(nodep->lsbp(), Const);
        if (lsbConstp && lsbConstp->num().fitsInUInt()
            && static_cast<uint64_t>(lsbConstp->toUInt()) + width
                   <= static_cast<uint64_t>(nodep->fromp()->width())) {
            const uint32_t lsb = lsbConstp->toUInt();
            editSMT(nodep, nodep->fromp(), new AstSFormatF{fl, cvtToStr(lsb), false, nullptr},
                    new AstSFormatF{fl, cvtToStr(lsb + width - 1), false, nullptr});
            return;
        }
        // Shift right by the position, as bits out of range read zero (IEEE 1800-2023 11.5.1),
        // over zeros appended below for a part-select starting below the value. The extension
        // is wide enough that neither the position nor the shift wraps.
        AstNodeExpr* fromp = nodep->fromp()->unlinkFrBack();
        AstNodeExpr* lsbp = nodep->lsbp()->unlinkFrBack();
        const int padWidth = width - 1;
        const int extWidth = std::max(fromp->width() + padWidth, lsbp->width()) + 1;
        if (padWidth) {
            fromp = new AstConcat{fl, fromp,
                                  new AstConst{fl, AstConst::WidthedValue{}, padWidth, 0}};
            fromp->user1(true);
        }
        fromp = new AstExtend{fl, fromp, extWidth};
        fromp->user1(true);
        if (lsbp->isSigned()) {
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
        nodep->replaceWith(selp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        iterate(selp);
    }
    void visit(AstStructSel* nodep) override {
        if (editFormat(nodep)) return;
        AstNodeSel* const structSelp = m_stateIndexAsBefore ? nullptr : structIndexSelp(nodep);
        if (structSelp && lowerStructMember(nodep, structSelp)) return;
        VL_RESTORER(m_stateIndexAsBefore);
        if (structSelp) m_stateIndexAsBefore = true;
        const bool outermost = !m_deferRandModeHoist;
        AstNodeExpr* const origp = outermost ? nodep->cloneTree(false) : nullptr;
        VL_RESTORER(m_structSel);
        m_structSel = true;
        AstNodeUOrStructDType* const structp = nodep->memberp()->parentp();
        if (VN_IS(structp, StructDType)) {
            AstNodeExpr* const fromp = nodep->fromp();
            // The directly-referenced member must reach the solver even when it carries no rand
            // qualifier (the constraint refers to it)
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
        const AstSFormatF* const frompFmtp = VN_CAST(nodep->fromp(), SFormatF);
        if (!frompFmtp) {
            // What it selects from was reported as unsupported; read as zero
            nodep->replaceWith(getConstFormat(
                new AstConst{fl, AstConst::WidthedValue{}, std::max(nodep->width(), 1), 0}));
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            if (origp) VL_DO_DANGLING(pushDeletep(origp), origp);
            return;
        }
        if (frompFmtp->name().rfind("%s.%s", 0) == 0) {
            // Array element name, possibly already extended by an outer struct member
            newp = new AstSFormatF{fl, frompFmtp->name() + "." + nodep->name(), false,
                                   frompFmtp->exprsp()->cloneTreePure(true)};
            if (newp->exprsp()->nextp()->name().rfind("#x", 0) == 0)
                newp->exprsp()->nextp()->name("%x");  //  for #x%x to %x
        } else {
            newp = new AstSFormatF{fl, frompFmtp->name() + "." + nodep->name(), false, nullptr};
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        if (origp && !hoistRandModeOverSelectAndMember(newp, origp)) {
            VL_DO_DANGLING(pushDeletep(origp), origp);
        }
    }
    // Format of an array index or key in SMT names, normalized to standard bit widths
    static std::string keyHexFormat(const AstNodeDType* const keyDtp) {
        if (!keyDtp->isIntegralOrPacked()) return "%32x";  // String key
        const int width = keyDtp->width();
        if (width <= 8) return "%2x";
        if (width <= 16) return "%4x";
        return "%" + std::to_string(VL_WORDS_I(width) * 8) + "x";
    }
    void addStringNamePart(AstNodeExpr* const indexp, const std::string& fmt = "%32x") {
        if (m_nestedAccessp) {
            AstNodeExpr* const bitp = indexp->cloneTreePure(false);
            AstNodeExpr* const bitFormatp = new AstSFormatF{bitp->fileline(), fmt, false, bitp};
            AstSFormatF* const herep
                = new AstSFormatF{indexp->fileline(), "%s.%s", false, bitFormatp};
            m_nestedAccessp->addVarNamePart(herep, indexp->name());
        }
    }
    void visit(AstAssocSel* nodep) override {
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();
        // Keep a pre-edit clone for the rand_mode hoist below.
        AstNodeExpr* const origp = nodep->cloneTree(false);
        AstNodeExpr* const bitp = nodep->bitp();
        const AstNodeDType* const keyDtp = bitp->dtypep()->skipRefp();
        const bool keyIsPackedString = VN_IS(bitp, CvtPackString);
        const bool keyIsString = !keyIsPackedString && keyDtp->isString();
        const bool keyIsIntegral = keyDtp->isIntegralOrPacked();
        const bool elemMemberRef = VN_IS(nodep->backp(), MemberRef);
        AstAssocArrayDType* const assocDtp
            = VN_AS(nodep->fromp()->dtypep()->skipRefp(), AssocArrayDType);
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
        if (keyIsString) {
            addStringNamePart(bitp);
            VNRelinker handle;
            AstNodeExpr* const idxp = new AstSFormatF{fl, (m_structSel ? "%32x" : "#x%32x"), false,
                                                      nodep->bitp()->unlinkFrBack(&handle)};
            handle.relink(idxp);
            newp = editSMT(nodep, nodep->fromp(), idxp);
        } else if (keyIsPackedString) {
            AstCvtPackString* const stringp = VN_AS(nodep->bitp(), CvtPackString);
            const size_t stringSize = VN_AS(stringp->lhsp(), Const)->width();
            if (stringSize > 128) {
                stringp->v3warn(
                    CONSTRAINTIGN,
                    "Unsupported: Constrained randomization of associative array keys of "
                        << stringSize << "bits, limit is 128 bits");
            }
            addStringNamePart(nodep->bitp());
            VNRelinker handle;
            AstNodeExpr* const idxp = new AstSFormatF{fl, (m_structSel ? "%32x" : "#x%32x"), false,
                                                      stringp->lhsp()->unlinkFrBack(&handle)};
            handle.relink(idxp);
            newp = editSMT(nodep, nodep->fromp(), idxp);
        } else {
            if (keyIsIntegral) {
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
        if (!newp || !hoistRandModeOverSelectAndMember(newp, origp)) {
            VL_DO_DANGLING(origp->deleteTree(), origp);
        }
    }
    // True if the element of 'fromp' at 'indexp' is one an enclosing constraint-foreach visits,
    // which it expands over as the elements are when randomized, so is in range
    bool isForeachElement(const AstNodeExpr* fromp, const AstNodeExpr* indexp) const {
        const AstVarRef* const refp = VN_CAST(indexp, VarRef);
        if (!refp || !m_foreachDims.count(refp->varp())) return false;
        const ForeachDim& foreachDim = m_foreachDims.at(refp->varp());
        for (int dim = foreachDim.dim; dim > 0; --dim) {
            if (const AstArraySel* const selp = VN_CAST(fromp, ArraySel)) {
                fromp = selp->fromp();
            } else if (isFrontElementSel(fromp)) {
                fromp = VN_AS(fromp, NodeSel)->fromp();
            } else {
                return false;
            }
        }
        return fromp->sameTree(foreachDim.arrayp);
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
    // Solver term 'textp' of 'width' bits, extended as 'isSigned' or truncated to 'toWidth'
    static AstNodeExpr* newResizedTextp(AstNodeExpr* textp, int width, bool isSigned,
                                        int toWidth) {
        if (toWidth == width) return textp;
        FileLine* const fl = textp->fileline();
        if (toWidth < width) {
            return new AstSFormatF{fl, "((_ extract " + cvtToStr(toWidth - 1) + " 0) %s)", false,
                                   textp};
        }
        const std::string extend = isSigned ? "sign" : "zero";
        return new AstSFormatF{
            fl, "((_ " + extend + "_extend " + cvtToStr(toWidth - width) + ") %s)", false, textp};
    }
    // Record that the translated element select 'selp', whose index is a solver term of 'width'
    // bits, reads zero unless that index is below 'sizeTextp', of guardedIndexWidth, and select
    // with the index in the solver's 32-bit index sort. The index is bound to a name, read by
    // both, as its text may be long, e.g. of a select by an index that is itself a select.
    void addSmtSelGuard(AstSFormatF* selp, int width, bool isSigned, AstNodeExpr* sizeTextp) {
        FileLine* const fl = selp->fileline();
        AstNodeExpr* const indexp = VN_AS(selp->exprsp()->nextp(), NodeExpr);
        const std::string name = m_uniqueNames.get("__Vk");
        AstSFormatF* const guardp
            = new AstSFormatF{fl, "(bvult %s %s)", false,
                              newResizedTextp(new AstSFormatF{fl, name, false, nullptr}, width,
                                              isSigned, guardedIndexWidth(width))};
        guardp->addExprsp(sizeTextp);
        m_selGuardsp->smtps.push_back(guardp);
        VNRelinker handle;
        indexp->unlinkFrBack(&handle);
        handle.relink(newResizedTextp(new AstSFormatF{fl, name, false, nullptr}, width, isSigned,
                                      VL_IDATASIZE));
        m_selGuardsp->lets.emplace_back(name, indexp);
    }
    // Record the range check 'condp' of a non-random index
    void addStateSelGuard(AstNodeExpr* condp) {
        AstNodeExpr*& statep = m_selGuardsp->statep;
        statep = statep ? new AstLogAnd{condp->fileline(), statep, condp} : condp;
    }
    // Make the translated integral element select 'selp' of 'width' bits read zero unless the
    // range checks 'guards' of it and the selects of its subarrays hold
    void editSelGuards(AstSFormatF* selp, const SelGuards& guards, int width) {
        FileLine* const fl = selp->fileline();
        const auto newZerop = [&]() {
            return getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, 0});
        };
        AstNodeExpr* resultp = selp;
        if (!guards.smtps.empty()) {
            std::string condFmt = "%s";
            if (guards.smtps.size() > 1) {
                condFmt = "(and";
                for (size_t i = 0; i < guards.smtps.size(); ++i) condFmt += " %s";
                condFmt += ")";
            }
            AstSFormatF* const condp = new AstSFormatF{fl, condFmt, false, nullptr};
            for (AstNodeExpr* const guardp : guards.smtps) condp->addExprsp(guardp);
            VNRelinker handle;
            resultp->unlinkFrBack(&handle);
            AstSFormatF* const itep = new AstSFormatF{fl, "(ite %s %s %s)", false, condp};
            itep->addExprsp(resultp);
            itep->addExprsp(newZerop());
            resultp = itep;
            if (!guards.lets.empty()) {
                std::string letFmt = "(let (";
                AstNodeExpr* valuesp = nullptr;
                for (size_t i = 0; i < guards.lets.size(); ++i) {
                    letFmt += "(" + guards.lets[i].first + " %s)";
                    valuesp = AstNode::addNext(valuesp, guards.lets[i].second);
                }
                AstSFormatF* const letp = new AstSFormatF{fl, letFmt + ") %s)", false, valuesp};
                letp->addExprsp(resultp);
                resultp = letp;
            }
            handle.relink(resultp);
        }
        if (guards.statep) {
            VNRelinker handle;
            resultp->unlinkFrBack(&handle);
            handle.relink(
                new AstSFormatF{fl, "%s", false,
                                new AstCond{fl, guards.statep, resultp,
                                            guards.nullTextp ? guards.nullTextp : newZerop()}});
        }
    }
    // Whether the elements of queue or dynamic array 'arrayp' can be counted where its element
    // select is checked: it is a variable, a member through class handles, or an element of
    // such an array selected by indices that are not solved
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
        } else if (isFrontElementSel(arrayp)) {
            indexp = VN_AS(arrayp, NodeSel)->bitp();
            fromp = VN_AS(arrayp, NodeSel)->fromp();
        } else {
            return false;
        }
        return !isSolvedIndex(indexp) && countableArray(fromp);
    }
    // Whether index 'indexp' is solved, as it reads a random variable or a std::randomize()
    // with-clause argument
    static bool isSolvedIndex(const AstNodeExpr* indexp) {
        return indexp->exists([](const AstNodeVarRef* const vrefp) {
            return vrefp->varp()->rand().isRandomizable() || vrefp->varp()->isStdRandomizeArg();
        });
    }
    // Condition that no class handle on the path to 'exprp' is null, from the variable outwards,
    // so no member of a null handle is read; nullptr if the path has no handle
    AstNodeExpr* newHandlesNonNullp(const AstNodeExpr* exprp) {
        // The member reads on the path, from the outermost
        std::vector<const AstMemberRef*> refps;
        for (const AstNodeExpr* pathp = exprp; pathp;) {
            if (const AstMemberRef* const refp = VN_CAST(pathp, MemberRef)) {
                refps.push_back(refp);
                pathp = refp->fromp();
            } else if (const AstNodeSel* const selp = VN_CAST(pathp, NodeSel)) {
                pathp = selp->fromp();
            } else {
                pathp = nullptr;
            }
        }
        if (refps.size() >= V3Randomize::HANDLE_FUNC_MIN) {
            if (AstNodeExpr* const funcCondp = newHandlesNonNullFuncp(refps)) return funcCondp;
        }
        AstNodeExpr* condp = nullptr;
        for (const AstMemberRef* const refp : refps) {
            FileLine* const fl = refp->fileline();
            AstNodeExpr* const neqp = new AstNeq{fl, refp->fromp()->cloneTreePure(false),
                                                 new AstConst{fl, AstConst::Null{}}};
            condp = condp ? new AstLogAnd{fl, neqp, condp} : neqp;
        }
        return condp;
    }
    // As newHandlesNonNullp, for the member reads 'refps' of a path, from the outermost: through
    // the function returning the object read (see V3Randomize::getCreateHandleFunc), as reading
    // each handle from the variable would take code growing with the square of the depth of the
    // path; nullptr if that is not a path of class handle members of a member variable of
    // m_classp
    AstNodeExpr* newHandlesNonNullFuncp(const std::vector<const AstMemberRef*>& refps) const {
        AstMemberRef* const objp = VN_CAST(refps.front()->fromp(), MemberRef);
        AstFunc* const funcp
            = objp ? V3Randomize::getCreateHandleFunc(m_memberMap, m_handleFuncs, m_classp, objp)
                   : nullptr;
        if (!funcp) return nullptr;
        FileLine* const fl = objp->fileline();
        return new AstNeq{fl, new AstFuncRef{fl, funcp}, new AstConst{fl, AstConst::Null{}}};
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
        // A read, so the text formatting the call is in stays pure
        AstCMethodHard* const readp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READ},
            VCMethod::RANDOMIZER_NULL_READ, namep};
        // A name standing in for the read, which only the text of that constraint has
        readp->addPinsp(new AstConst{fl, AstConst::String{}, m_uniqueNames.get("__Vnull")});
        readp->dtypeSetString();
        return readp;
    }
    // Condition that the state guards the current expression is under hold; nullptr if there is
    // none (see newNullCheckedReadp). A guard reading through a null class handle is an
    // evaluation error itself, so is not read, and keeps nothing out.
    AstNodeExpr* newStateGuardsHoldp(FileLine* fl) const {
        AstNodeExpr* guardsp = nullptr;
        for (size_t i = 0; i < m_stateGuardps.size(); ++i) {
            AstNodeExpr* holdp = m_stateGuardps[i]->cloneTree(false);
            AstNodeExpr* pathp = nullptr;
            if (AstNodeExpr* const handlesp = newReadHandlesNonNullp(holdp, pathp)) {
                holdp = new AstLogOr{fl, new AstLogNot{fl, handlesp}, holdp};
            }
            guardsp = guardsp ? new AstLogAnd{fl, guardsp, holdp} : holdp;
        }
        return guardsp;
    }
    // Text of a 'width' bit read of 'pathp' when the class handles on its path, 'handlesp', are
    // null: zero, but an evaluation error if a constraint has the read, not kept out by a guard
    // (see newNullReadp and newNullCheckedReadp)
    AstNodeExpr* newNullReadTextp(AstNodeExpr* handlesp, AstNodeExpr* pathp, int width,
                                  AstNodeExpr* textp = nullptr) {
        FileLine* const fl = handlesp->fileline();
        const auto newZerop = [&]() {
            return getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, width, 0});
        };
        AstNodeExpr* nullTextp = newNullReadp(pathp);
        // Nor is one a false guard keeps out, which then reads as zero
        if (AstNodeExpr* const guardsp = newStateGuardsHoldp(fl)) {
            nullTextp = new AstCond{fl, guardsp, nullTextp, newZerop()};
        }
        // 'textp', if given, is the text when the handles are not null
        AstCond* const condp = new AstCond{fl, handlesp, textp ? textp : newZerop(), nullTextp};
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
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Number of elements of queue or dynamic array 'arrayp', as a 'width' bit solver term: its
    // size variable if its size is constrained, as that is solved with the elements
    AstNodeExpr* newArraySizeTextp(AstNodeExpr* arrayp, int width) {
        FileLine* const fl = arrayp->fileline();
        const AstVarRef* const varRefp = VN_CAST(arrayp, VarRef);
        if (AstVar* const sizeVarp = varRefp ? VN_CAST(varRefp->varp()->user4p(), Var) : nullptr) {
            AstVarRef* const sizeRefp = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule),
                                                      sizeVarp, VAccess::READ};
            sizeRefp->user1(true);
            AstExtend* const extendp = new AstExtend{fl, sizeRefp, width};
            extendp->user1(true);
            return VN_AS(iterateSubtreeReturnEdits(extendp), NodeExpr);
        }
        return getConstFormat(new AstExtend{fl, newArraySizep(arrayp), width});
    }
    // The fields of the objects of an array are named by their index
    // (createWriteVarForClassFields), which a random index does not give before solving
    void unsupportedObjectRandIndex(AstNodeExpr* const selp) {
        selp->v3warn(E_UNSUPPORTED, "Unsupported: Randomized index into an array of class "
                                    "objects selecting a member.");
        selp->user1(false);
        editFormat(selp);
    }
    // Width of the index naming an element of an unpacked array of structs of that many
    // elements, as VlRandomizer::record_struct_arr registers it: a power of two of bits
    static int structIndexNameWidth(const uint32_t elements) {
        // 1 << clog2(clog2(elements) + 1)
        const int addrBits = elements > 1 ? V3Number::log2b(elements - 1) + 1 : 0;
        return addrBits ? 1 << (V3Number::log2b(addrBits) + 1) : 1;
    }
    // Name an element of an array of structs or objects the way the solver registers it
    void renameArrayExpr(AstSFormatF* const newp, const bool objectElem) const {
        if (m_structSel) {
            newp->name("%s.%s");
            // Objects are registered with an unpadded index (createWriteVarForClassFields)
            newp->exprsp()->nextp()->name(objectElem ? "%0x" : "%x");
        }
    }
    void visit(AstArraySel* nodep) override {
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();
        const bool objectElem = VN_IS(nodep->dtypep()->skipRefp(), ClassRefDType);
        // An element select reads zero out of range. The range checks of the selects of
        // subarrays apply to the integral element select, as a subarray has no zero.
        SelGuards guards;
        VL_RESTORER(m_selGuardsp);
        if (m_structSel || m_nestedAccessp) {
            m_selGuardsp = nullptr;  // Named elements
        } else if (nodep->dtypep()->skipRefp()->isIntegralOrPacked()) {
            m_selGuardsp = &guards;
        }
        const uint32_t elements
            = VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType)->elementsConst();
        const int indexWidth = nodep->bitp()->width();
        const AstConst* const constp = VN_CAST(nodep->bitp(), Const);
        // A constant index in range, or a narrow unsigned one, is always in range
        const bool guarded
            = m_selGuardsp  // cppcheck-suppress danglingLifetime
              && !isForeachElement(nodep->fromp(), nodep->bitp())
              && !(constp && indexWidth <= VL_IDATASIZE && constp->toUInt() < elements)
              && (nodep->bitp()->isSigned() || indexWidth >= VL_IDATASIZE
                  || (1ULL << indexWidth) > elements);
        const int guardWidth = guardedIndexWidth(indexWidth);
        const int elemWidth = nodep->width();
        VNRelinker handle;
        // Check if index actually references a rand variable (not just user1,
        // which can be over-marked in sum/with expansion contexts). A
        // std::randomize() with-clause argument carries no rand qualifier of
        // its own but is still part of the solve.
        const bool indexIsRand = isRandIndexOf(nodep->bitp(), nodep->fromp());
        // As for a dynamic array or queue (see visitElementSel), a random index into an array
        // not solved, reached through a class handle, is unsupported
        if (indexIsRand && !nodep->fromp()->user1() && VN_IS(nodep->fromp(), MemberRef)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Randomization of an index to a non-random variable");
            return;
        }
        if (m_nestedAccessp) {
            AstNodeExpr* const bitp = nodep->bitp()->cloneTreePure(false);
            AstNodeExpr* const bitFormatp
                = indexIsRand
                      ? new AstSFormatF{bitp->fileline(), bitp->name(), false, nullptr}
                      : new AstSFormatF{bitp->fileline(), objectElem ? "%0x" : "%x", false, bitp};
            AstSFormatF* const herep
                = new AstSFormatF{nodep->fileline(), "%s.%s", false, bitFormatp};
            if (AstSel* const selp = VN_CAST(bitp, Sel)) {
                m_nestedAccessp->addVarNamePart(herep, selp->fromp()->name());
            } else {
                m_nestedAccessp->addVarNamePart(herep, bitp->name());
            }
            if (indexIsRand) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: Randomized index in complex expression");
                m_nestedAccessp->error();
                VL_DO_DANGLING(bitp->deleteTree(), bitp);
                return;
            }
        }
        if (indexIsRand && objectElem && m_structSel) {
            unsupportedObjectRandIndex(nodep);
            return;
        }
        // Keep a pre-edit clone for the rand_mode hoist below, of a non-random index
        AstNodeExpr* const origp = indexIsRand ? nullptr : nodep->cloneTree(false);
        const bool indexSigned = nodep->bitp()->isSigned();
        AstNodeExpr* indexp = nodep->bitp()->unlinkFrBack(&handle);
        if (guarded && indexIsRand) {
            // Resized below
        } else if (indexIsRand) {
            // Index depends on rand variable -- keep as SMT symbol.
            // Array index sort is 32-bit, so zero-extend narrower indices.
            if (indexp->width() < 32) {
                AstExtend* const extendp = new AstExtend{fl, indexp, 32};
                extendp->user1(true);
                indexp = extendp;
            }
        } else {
            if (guarded) {
                addStateSelGuard(
                    new AstLt{fl, newGuardedIndexp(indexp->cloneTreePure(false)),
                              new AstConst{fl, AstConst::WidthedValue{}, guardWidth, elements}});
                // In range when selected
                if (indexWidth > VL_IDATASIZE) indexp = new AstSel{fl, indexp, 0, VL_IDATASIZE};
            }
            // An element of an array of structs is named by its index at the width the runtime
            // registers it with (VlRandomizer::record_struct_arr)
            if (m_structSel && !objectElem) {
                const int nameWidth = structIndexNameWidth(elements);
                if (indexp->width() > nameWidth) {
                    indexp = new AstSel{fl, indexp, 0, nameWidth};
                } else if (indexp->width() < nameWidth) {
                    indexp = new AstExtend{fl, indexp, nameWidth};
                }
            }
            // Index is constant or non-rand -- format as hex literal.
            indexp = new AstSFormatF{fl, "#x%8x", false, indexp};
        }
        handle.relink(indexp);
        // A struct element is named by its index, which an object select in it could not
        // require valid
        VL_RESTORER(m_objIndexRejectp);
        if (indexIsRand && m_structSel && !m_objIndexRejectp) {
            m_objIndexRejectp = "in the index of an element of an array of structs";
        }
        AstSFormatF* const newp = editSMT(nodep, nodep->fromp(), indexp);
        if (newp) {
            renameArrayExpr(newp, objectElem);
            if (guarded && indexIsRand) {
                addSmtSelGuard(newp, indexWidth, indexSigned,
                               getConstFormat(new AstConst{fl, AstConst::WidthedValue{},
                                                           guardWidth, elements}));
            }
            if (m_selGuardsp == &guards) editSelGuards(newp, guards, elemWidth);
        }
        if (origp && (!newp || !hoistRandModeOverSelectAndMember(newp, origp))) {
            VL_DO_DANGLING(origp->deleteTree(), origp);
        }
    }
    // True iff exprp is an element of a class's own instance mode array.
    static bool isRandModeGate(const AstNodeExpr* exprp) {
        const AstDynArraySel* const atp = VN_CAST(exprp, DynArraySel);
        if (!atp) return false;
        const AstVar* varp = nullptr;
        if (const AstVarRef* const refp = VN_CAST(atp->fromp(), VarRef)) {
            varp = refp->varp();
        } else if (const AstMemberRef* const memberRefp = VN_CAST(atp->fromp(), MemberRef)) {
            varp = memberRefp->varp();
        }
        if (!varp) return false;
        const AstClass* const classp = VN_CAST(varp->user2p(), Class);
        return classp && classp->user2p() == varp;
    }
    // A clone of the text textp of a member read without its rand_mode choices, which read the
    // object holding the member: the member's solver name, read also through a null handle
    static AstNodeExpr* newSolverNamep(AstNodeExpr* textp) {
        AstNodeExpr* namep = textp->cloneTree(false);
        std::vector<AstCond*> gatesp;
        namep->foreach([&](AstCond* condp) {
            if (isRandModeGate(condp->condp())) gatesp.push_back(condp);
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
                if (isRandModeGate(condp->condp())) modeCondp = condp;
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
        AstCond* const hoistp = new AstCond{fl, modep, activep, getConstFormat(origp)};
        hoistp->user1(true);  // Mark as formatted
        newp->replaceWith(hoistp);
        VL_DO_DANGLING(pushDeletep(newp), newp);
        return true;
    }
    // Whether the handles on the path objp, a chain of member and element selects, are not
    // null, nullptr if it has none
    static AstNodeExpr* newNonNullp(AstNodeExpr* objp) {
        AstNodeExpr* condp = nullptr;
        for (; objp; objp = getFromp(objp)) {
            if (!VN_IS(objp->dtypep()->skipRefp(), ClassRefDType)) continue;
            FileLine* const fl = objp->fileline();
            AstNodeExpr* const levelp
                = new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}};
            condp = condp ? new AstLogAnd{fl, levelp, condp} : levelp;
        }
        return condp;
    }
    // Whether the handles on the path objp of a member read are not null, nullptr if nothing to
    // check: also for an element the solver selects by a random index, which reads as zero if
    // null or nonexistent
    AstNodeExpr* newNullCheckp(AstNodeExpr* objp) {
        for (AstNodeExpr* levelp = objp; levelp;) {
            AstNodeExpr* idxp = nullptr;
            AstNodeExpr* fromp = nullptr;
            if (AstNodeSel* const nodeSelp = VN_CAST(levelp, NodeSel)) {
                idxp = nodeSelp->bitp();
                fromp = nodeSelp->fromp();
            } else if (AstCMethodHard* const atp = VN_CAST(levelp, CMethodHard)) {
                idxp = atp->pinsp();
                fromp = atp->fromp();
            } else if (AstMemberRef* const selp = VN_CAST(levelp, MemberRef)) {
                fromp = selp->fromp();
            }
            if (idxp && idxp->user1()) return nullptr;
            levelp = fromp;
        }
        return newNonNullp(objp);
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
        } else if (AstCMethodHard* const atp = VN_CAST(objp, CMethodHard)) {
            fromp = atp->fromp();
            idxp = atp->pinsp();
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
    // Text of a read of member nodep, whose text is textp otherwise, through handles that are
    // null unless nonNullp: recorded, as an evaluation error that fails randomize() if a
    // constraint has the read (IEEE 1800-2023 18.5.12)
    AstNodeExpr* newNullCheckedReadp(AstMemberRef* nodep, AstNodeExpr* nonNullp,
                                     AstNodeExpr* textp) {
        // An object handle is read by the read of its member, which checks it, and an array
        // of a null object reads as empty
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked()) {
            if (nonNullp) VL_DO_DANGLING(nonNullp->deleteTree(), nonNullp);
            return textp;
        }
        if (!nonNullp) return textp;
        FileLine* const fl = nodep->fileline();
        std::string fmt;
        AstNodeExpr* argsp = nullptr;
        addPathName(nodep, fmt, argsp);
        AstSFormatF* const namep = new AstSFormatF{fl, fmt, false, argsp};
        namep->dtypeSetString();
        // A read, so the text formatting the call is in stays pure
        AstCMethodHard* const readp = new AstCMethodHard{
            fl, new AstVarRef{fl, VN_AS(m_genp->user2p(), NodeModule), m_genp, VAccess::READ},
            VCMethod::RANDOMIZER_NULL_READ, namep};
        readp->addPinsp(newSolverNamep(textp));
        readp->dtypeSetString();
        // A nonexistent element, like an index out of bounds, is not read, see m_conditionp
        if (m_conditionp) {
            nonNullp
                = new AstLogOr{fl, new AstLogNot{fl, m_conditionp->cloneTree(false)}, nonNullp};
        }
        // Nor is one a false guard keeps out, which then reads as zero
        AstNodeExpr* nullTextp = readp;
        if (AstNodeExpr* const guardsp = newStateGuardsHoldp(fl)) {
            nullTextp = new AstCond{
                fl, guardsp, readp,
                getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0})};
        }
        AstCond* const condp = new AstCond{fl, nonNullp, textp, nullTextp};
        condp->user1(true);  // Mark as formatted
        return condp;
    }
    // Whether nodep is a member select of a variable through member objects only
    static bool isMemberPath(const AstNodeExpr* nodep) {
        while (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) nodep = refp->fromp();
        return VN_IS(nodep, VarRef);
    }
    // Whether an index depends on a variable being randomized. A std::randomize() with-clause
    // argument carries no rand qualifier of its own but is still part of the solve.
    static bool isRandIndex(const AstNodeExpr* indexp) {
        return indexp->exists([](const AstNodeVarRef* const vrefp) {
            return vrefp->varp()->rand().isRandomizable() || vrefp->varp()->isStdRandomizeArg();
        });
    }
    // The select of an array element, by position, or by an integral key, or nullptr
    static AstNodeSel* elementSelp(AstNodeExpr* const exprp) {
        AstNodeSel* const selp = VN_CAST(exprp, NodeSel);
        const AstQueueSel* const queueSelp = VN_CAST(selp, QueueSel);
        const AstAssocSel* const assocSelp = VN_CAST(selp, AssocSel);
        if (!VN_IS(selp, ArraySel) && !VN_IS(selp, DynArraySel)
            && !(queueSelp && !queueSelp->fromBack()) && !assocSelp) {
            return nullptr;
        }
        // An associative array by an integral key, which is compared as a bit vector
        if (assocSelp
            && !VN_AS(selp->fromp()->dtypep()->skipRefp(), AssocArrayDType)
                    ->keyDTypep()
                    ->skipRefp()
                    ->isIntegralOrPacked()) {
            return nullptr;
        }
        return selp;
    }
    // The element select of a class handle array variable at a random index whose integral
    // member refp reads, rand or state, or nullptr. Of an array not randomized, whose objects'
    // members are values, also through member objects of the objects.
    static AstNodeSel* randObjIndexSelp(const AstMemberRef* const refp) {
        AstNodeExpr* fromp = refp->fromp();
        while (const AstMemberRef* const memberp = VN_CAST(fromp, MemberRef)) {
            fromp = memberp->fromp();
        }
        AstNodeSel* const selp = elementSelp(fromp);
        if (!selp || !VN_IS(selp->dtypep()->skipRefp(), ClassRefDType)
            || !VN_IS(selp->fromp(), VarRef) || !isRandIndex(selp->bitp())
            || !refp->varp()->dtypep()->skipRefp()->isIntegralOrPacked()
            || (fromp != refp->fromp()
                && VN_AS(selp->fromp(), VarRef)->varp()->rand().isRandomizable())) {
            return nullptr;
        }
        return selp;
    }
    // The element select of an array variable of unpacked structs at a random index whose
    // integral member, possibly of a nested struct, nodep reads, or nullptr
    static AstNodeSel* structIndexSelp(const AstStructSel* const nodep) {
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked()) return nullptr;
        AstNodeExpr* fromp = nodep->fromp();
        while (const AstStructSel* const structSelp = VN_CAST(fromp, StructSel)) {
            fromp = structSelp->fromp();
        }
        AstNodeSel* const selp = elementSelp(fromp);
        if (!selp || !VN_IS(selp->dtypep()->skipRefp(), StructDType)) return nullptr;
        const AstVarRef* const arrayRefp = VN_CAST(selp->fromp(), VarRef);
        if (!arrayRefp || !isRandIndex(selp->bitp())) return nullptr;
        return selp;
    }
    // Whether refp reads a state member of an object reached from an element selected at a
    // random index of a rand array, which the mark pass marks as depending on the index (by the
    // same walk, RandomizeUtil::randArrayIndexSelp)
    static bool isRandArrayStateMember(const AstMemberRef* const refp) {
        if (refp->varp()->rand().isRandomizable()) return false;
        return RandomizeUtil::randArrayIndexSelp(refp->fromp(), isRandIndex) != nullptr;
    }
    // Whether refp reads through a random index into an array not randomized
    static bool isStateArrayRead(const AstMemberRef* const refp) {
        const AstNodeExpr* const selp
            = RandomizeUtil::randArrayIndexSelp(refp->fromp(), isRandIndex);
        return !VN_AS(selp, NodeSel)->fromp()->user1();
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
                if (!isRandObjIndexRead(refp)) return;
                // Of an array not randomized, read as where the validity is not required
                if (isStateArrayRead(refp)) {
                    m_unvalidatedReadps.insert(refp);
                } else {
                    refps.push_back(refp);
                }
            });
        }
        for (AstMemberRef* const refp : refps) rejectRandObjIndexRead(refp, contextp, formatted);
    }
    void rejectRandObjIndexRead(AstMemberRef* const refp, const char* const contextp,
                                const bool formatted) {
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
    // A random object select, as lowerRandIndexedObjectMember loops over its array
    struct ObjIndexSel final {
        FileLine* flp;  // Of the member read
        AstNodeExpr* arrayp;  // Array selected from, cloned for each loop
        AstNodeExpr* indexp;  // Random index, cloned for each loop
        AstNodeDType* loopDtp;  // Of the loop variable: int, or the key
        AstNodeDType* elemDtp;  // Of the objects
        bool objects;  // Of class objects, which may be null, else of structs
        bool assoc;  // Associative array, selected by key
        bool unpacked;  // Fixed-size unpacked array, indexed by element offset
        bool descending;  // Visited by a foreach in descending element offsets
        int lo;  // Low bound of an unpacked array, else 0
        int selWidth;  // Width of the element index
        int cmpWidth;  // Width at which the index and the element index are compared
        // Member objects from the objects to the member read, as 'sub' of 'a[k].sub.nr'
        std::vector<AstVar*> pathVarps{};
    };
    // The object reached from objp, an object of sel's array, through its path's members
    static AstNodeExpr* newObjPathp(FileLine* fl, const ObjIndexSel& sel, AstNodeExpr* objp) {
        for (AstVar* const varp : sel.pathVarps) objp = new AstMemberRef{fl, objp, varp};
        return objp;
    }
    // condp and whether the handle one member varp further along pathp is not null, with
    // pathp extended to it
    static AstNodeExpr* newPathStepNonNullp(FileLine* fl, AstNodeExpr* condp, AstNodeExpr*& pathp,
                                            AstVar* varp) {
        pathp = new AstMemberRef{fl, pathp, varp};
        return new AstLogAnd{
            fl, condp,
            new AstNeq{fl, pathp->cloneTreePure(false), new AstConst{fl, AstConst::Null{}}}};
    }
    // Whether the handles from objp, an object of sel's array, through its path are not null,
    // the nearest first
    static AstNodeExpr* newObjPathNonNullp(FileLine* fl, const ObjIndexSel& sel,
                                           AstNodeExpr* objp) {
        AstNodeExpr* condp = new AstNeq{fl, objp, new AstConst{fl, AstConst::Null{}}};
        AstNodeExpr* pathp = objp->cloneTreePure(false);
        for (AstVar* const varp : sel.pathVarps)
            condp = newPathStepNonNullp(fl, condp, pathp, varp);
        VL_DO_DANGLING(pathp->deleteTree(), pathp);
        return condp;
    }
    // One iteration of such a loop, for a non-null object
    struct ObjIndexIter final {
        AstNodeStmt* loopp;  // The loop
        AstIf* ifp;  // Its body, taken for a non-null object, with no statements yet
        AstNodeExpr* elemSelp;  // Select of the iteration's object
        AstNodeExpr* keyp;  // The object's index, formatted at the width it is compared at
    };
    // Offset of the element of foreach variable loopVarp in an array with lower bound lo, at
    // the given width, as V3WidthSel computes from an index
    static AstNodeExpr* newElementOffsetp(FileLine* fl, AstVar* loopVarp, int lo, int width) {
        AstNodeExpr* offsetp = new AstVarRef{fl, loopVarp, VAccess::READ};
        if (lo) offsetp = new AstSub{fl, offsetp, new AstConst{fl, static_cast<uint32_t>(lo)}};
        if (width < offsetp->width()) return new AstSel{fl, offsetp, 0, width};
        if (width > offsetp->width()) return new AstExtend{fl, offsetp, width};
        return offsetp;
    }
    // Index indexp at the width the index and the element index are compared at
    static AstNodeExpr* newCmpIndexp(AstNodeExpr* indexp, bool isSigned, int width) {
        if (indexp->width() >= width) return indexp;
        FileLine* const fl = indexp->fileline();
        AstNodeExpr* const newp
            = isSigned ? static_cast<AstNodeExpr*>(new AstExtendS{fl, indexp, width})
                       : new AstExtend{fl, indexp, width};
        newp->user1(indexp->user1());
        return newp;
    }
    // The index of such a select, formatted once into a text variable of blockp, as it is
    // compared with the elements'
    AstVar* newObjIndexTextp(const ObjIndexSel& sel, AstBegin* const blockp) {
        FileLine* const fl = sel.flp;
        AstVar* const textVarp = newTextVarp(sel.indexp);
        textVarp->name(m_uniqueNames.get("__VindexText"));
        blockp->addDeclsp(textVarp);
        // An unpacked array index is the unsigned offset of the element; a dynamic array or
        // queue index, or a key, as signed as declared
        AstNodeExpr* indexp = sel.indexp->cloneTreePure(false);
        // V3WidthSel offsets the index into an unpacked array not based at zero by the low
        // bound as an unsigned constant, so a narrower signed index is zero extended; as an
        // index, its value is signed
        AstNodeBiop* const offsetp = sel.lo ? VN_CAST(indexp, NodeBiop) : nullptr;
        AstExtend* const extendp = offsetp && (VN_IS(offsetp, Add) || VN_IS(offsetp, Sub))
                                           && VN_IS(offsetp->rhsp(), Const)
                                       ? VN_CAST(offsetp->lhsp(), Extend)
                                       : nullptr;
        if (extendp && extendp->lhsp()->isSigned()) {
            AstExtendS* const signedp
                = new AstExtendS{extendp->fileline(), extendp->lhsp()->unlinkFrBack()};
            signedp->dtypeFrom(extendp);
            signedp->user1(extendp->user1());
            extendp->replaceWith(signedp);
            VL_DO_DANGLING(extendp->deleteTree(), extendp);
        }
        indexp = newCmpIndexp(indexp, !sel.unpacked && sel.indexp->isSigned(), sel.cmpWidth);
        AstNodeExpr* textp;
        {
            VL_RESTORER(m_conditionp);
            m_conditionp = nullptr;
            textp = VN_AS(iterateSubtreeReturnEdits(indexp), NodeExpr);
            if (m_conditionp) VL_DO_DANGLING(pushDeletep(m_conditionp), m_conditionp);
        }
        blockp->addStmtsp(new AstAssign{fl, new AstVarRef{fl, textVarp, VAccess::WRITE}, textp});
        return textVarp;
    }
    ObjIndexIter makeObjIndexLoop(const ObjIndexSel& sel) {
        FileLine* const fl = sel.flp;
        AstVar* const loopVarp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__Vindex"), sel.loopDtp};
        AstForeachHeader* const headerp
            = new AstForeachHeader{fl, sel.arrayp->cloneTreePure(false), loopVarp};
        AstNodeExpr* const elemIndexp
            = sel.assoc ? static_cast<AstNodeExpr*>(new AstVarRef{fl, loopVarp, VAccess::READ})
                        : newElementOffsetp(fl, loopVarp, sel.lo, sel.selWidth);
        AstNodeExpr* const elemSelp = newSel(fl, sel.arrayp->cloneTreePure(false), elemIndexp);
        elemSelp->dtypep(sel.elemDtp);
        AstNodeExpr* const nonNullp = sel.objects
                                          ? newObjPathNonNullp(fl, sel, elemSelp->cloneTree(false))
                                          : new AstConst{fl, AstConst::BitTrue{}};
        AstNodeExpr* const loopIndexp
            = sel.assoc ? newCmpIndexp(new AstVarRef{fl, loopVarp, VAccess::READ},
                                       loopVarp->isSigned(), sel.cmpWidth)
                        : newElementOffsetp(fl, loopVarp, sel.lo, sel.cmpWidth);
        AstIf* const ifp = new AstIf{fl, nonNullp};
        return {new AstForeach{fl, headerp, ifp}, ifp, elemSelp, getConstFormat(loopIndexp)};
    }
    // Variable of blockp collecting the texts of a select's keys or leaves, in key order
    AstVar* newTextQueueVarp(FileLine* fl, AstBegin* const blockp, const std::string& name) {
        if (!m_textQueueDtp) {
            m_textQueueDtp = new AstQueueDType{fl, blockp->findStringDType(), nullptr};
            v3Global.rootp()->typeTablep()->addTypesp(m_textQueueDtp);
        }
        AstVar* const varp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get(name), m_textQueueDtp};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        blockp->addDeclsp(varp);
        return varp;
    }
    // Statement adding the text textp to the queue in varp, at its front if front, so the keys
    // of a loop visiting them in descending order are ascending
    static AstStmtExpr* newTextPushp(FileLine* fl, AstVar* varp, AstNodeExpr* textp, bool front) {
        AstCMethodHard* const callp = new AstCMethodHard{
            fl, new AstVarRef{fl, varp, VAccess::WRITE},
            front ? VCMethod::ARRAY_PUSH_FRONT : VCMethod::ARRAY_PUSH_BACK, textp};
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    // Text selecting, by the index in indexTextVarp, the leaf of the key in keysVarp, or
    // without keys whether k selects an object; or the leaf at the position of the index,
    // emptyp out of range
    AstNodeExpr* newObjIndexSelectp(const ObjIndexSel& sel, AstVar* keysVarp, AstVar* leavesVarp,
                                    AstVar* indexTextVarp, AstNodeExpr* emptyp) {
        FileLine* const fl = sel.flp;
        AstCFuncHard* callp;
        if (!keysVarp) {
            callp = new AstCFuncHard{fl, VCFunction::RANDOMIZER_POSITION_SELECT,
                                     new AstVarRef{fl, leavesVarp, VAccess::READ}};
            callp->addPinsp(new AstVarRef{fl, indexTextVarp, VAccess::READ});
            callp->addPinsp(new AstConst{fl, static_cast<uint32_t>(sel.cmpWidth)});
            callp->addPinsp(emptyp);
        } else if (leavesVarp) {
            callp = new AstCFuncHard{fl, VCFunction::RANDOMIZER_INDEX_SELECT,
                                     new AstVarRef{fl, keysVarp, VAccess::READ}};
            callp->addPinsp(new AstVarRef{fl, leavesVarp, VAccess::READ});
            callp->addPinsp(new AstVarRef{fl, indexTextVarp, VAccess::READ});
            callp->addPinsp(emptyp);
        } else {
            callp = new AstCFuncHard{fl, VCFunction::RANDOMIZER_INDEX_VALID,
                                     new AstVarRef{fl, keysVarp, VAccess::READ}};
            callp->addPinsp(new AstVarRef{fl, indexTextVarp, VAccess::READ});
            VL_DO_DANGLING(emptyp->deleteTree(), emptyp);
        }
        callp->dtypeSetString();
        return callp;
    }
    // A member of the object at random index k of a rand class handle array is a select among
    // the current non-null objects, built at runtime as a balanced tree of comparisons of k
    // with their indices (VlRandomizer::indexSelect), as each object's member is a solver
    // variable of its own (arr.<index>.member). A member read through a null handle or out of
    // range is an error, not a default value, so the comparison reading it also requires k to
    // select an object (VlRandomizer::indexValid).
    // The random select selp of an element of an array of class objects, or of structs, as a
    // lowering loops over the array
    static ObjIndexSel newObjIndexSel(FileLine* const fl, AstNodeSel* const selp,
                                      const bool objects) {
        const bool assoc = VN_IS(selp, AssocSel);
        AstNodeExpr* const arrayp = selp->fromp();
        AstNodeExpr* const indexp = selp->bitp();
        const AstUnpackArrayDType* const unpackDtp
            = VN_CAST(arrayp->dtypep()->skipRefp(), UnpackArrayDType);
        AstNodeDType* const loopDtp
            = assoc ? VN_AS(arrayp->dtypep()->skipRefp(), AssocArrayDType)->keyDTypep()
                    : selp->findIntDType();
        // An unpacked array is indexed at the width V3WidthSel gave the index, but at least the
        // width of its positions, so a narrower index is extended, other arrays with an int, or
        // the key
        const int selWidth
            = unpackDtp
                  ? std::max(indexp->width(),
                             V3Number::log2b(std::max(unpackDtp->elementsConst(), 2) - 1) + 1)
                  : loopDtp->width();
        return {fl,
                arrayp,
                indexp,
                loopDtp,
                selp->dtypep(),
                objects,
                assoc,
                unpackDtp != nullptr,
                unpackDtp && !unpackDtp->declRange().ascending(),
                unpackDtp ? unpackDtp->lo() : 0,
                selWidth,
                std::max(indexp->width(), selWidth)};
    }
    // Text of whether the random index of sel selects an object, which is not null: false out of
    // range, and of a missing key
    // With 'keyedDefault', a key an associative array does not hold selects its default element,
    // as a read of the element does, which may be an object
    AstSFormatF* newObjIndexExistsp(const ObjIndexSel& sel, const bool keyedDefault = false) {
        FileLine* const fl = sel.flp;
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        AstVar* const indexTextVarp = newObjIndexTextp(sel, blockp);
        if (sel.assoc && keyedDefault) return newKeyedExistsp(sel, blockp, indexTextVarp);
        AstVar* const keysVarp = sel.assoc ? newTextQueueVarp(fl, blockp, "__Vkeys") : nullptr;
        AstVar* const leavesVarp = sel.assoc ? nullptr : newTextQueueVarp(fl, blockp, "__Vleaves");
        const ObjIndexIter iter = makeObjIndexLoop(sel);
        VL_DO_DANGLING(pushDeletep(iter.elemSelp), iter.elemSelp);
        if (keysVarp) {
            iter.ifp->addThensp(newTextPushp(fl, keysVarp, iter.keyp, sel.descending));
        } else {
            VL_DO_DANGLING(iter.keyp->deleteTree(), iter.keyp);
            iter.ifp->addThensp(newTextPushp(
                fl, leavesVarp, new AstConst{fl, AstConst::String{}, "true"}, sel.descending));
            iter.ifp->addElsesp(newTextPushp(
                fl, leavesVarp, new AstConst{fl, AstConst::String{}, "false"}, sel.descending));
        }
        blockp->addStmtsp(iter.loopp);
        AstNodeExpr* const callp
            = newObjIndexSelectp(sel, keysVarp, leavesVarp, indexTextVarp,
                                 new AstConst{fl, AstConst::String{}, "false"});
        return new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, callp}};
    }
    // Text of whether the key of sel selects an object from an associative array: of a key it
    // holds, whether its element is not null, else whether its default element is not null
    AstSFormatF* newKeyedExistsp(const ObjIndexSel& sel, AstBegin* const blockp,
                                 AstVar* const indexTextVarp) {
        FileLine* const fl = sel.flp;
        AstVar* const keysVarp = newTextQueueVarp(fl, blockp, "__Vkeys");
        AstVar* const leavesVarp = newTextQueueVarp(fl, blockp, "__Vleaves");
        const ObjIndexIter iter = makeObjIndexLoop(sel);
        VL_DO_DANGLING(pushDeletep(iter.elemSelp), iter.elemSelp);
        iter.ifp->addThensp(
            newTextPushp(fl, keysVarp, iter.keyp->cloneTree(false), sel.descending));
        iter.ifp->addThensp(newTextPushp(
            fl, leavesVarp, new AstConst{fl, AstConst::String{}, "true"}, sel.descending));
        iter.ifp->addElsesp(newTextPushp(fl, keysVarp, iter.keyp, sel.descending));
        iter.ifp->addElsesp(newTextPushp(
            fl, leavesVarp, new AstConst{fl, AstConst::String{}, "false"}, sel.descending));
        blockp->addStmtsp(iter.loopp);
        AstCMethodHard* const defaultp
            = new AstCMethodHard{fl, sel.arrayp->cloneTreePure(false), VCMethod::ASSOC_AT_DEFAULT};
        defaultp->dtypeFrom(sel.arrayp->dtypep()->skipRefp()->subDTypep());
        AstCond* const defaultTextp = new AstCond{fl, newObjPathNonNullp(fl, sel, defaultp),
                                                  new AstConst{fl, AstConst::String{}, "true"},
                                                  new AstConst{fl, AstConst::String{}, "false"}};
        defaultTextp->dtypeSetString();
        // The select by key assumes the key exists
        AstSFormatF* const textp
            = new AstSFormatF{fl, "(ite %s %s %s)", false,
                              newObjIndexSelectp(sel, keysVarp, nullptr, indexTextVarp,
                                                 new AstConst{fl, AstConst::String{}, "false"})};
        textp->addExprsp(newObjIndexSelectp(sel, keysVarp, leavesVarp, indexTextVarp,
                                            new AstConst{fl, AstConst::String{}, "false"}));
        textp->addExprsp(defaultTextp);
        return new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, textp}};
    }
    // Whether nodep, a comparison with null of the object at a random index of an array of
    // class objects, is lowered to whether the index selects an object (IEEE 1800-2023 7.4.6:
    // an element out of range reads as null)
    bool lowerRandIndexNullCheck(AstNodeBiop* const nodep) {
        if (!nodep->user1()) return false;
        const AstConst* const rConstp = VN_CAST(nodep->rhsp(), Const);
        const AstConst* const lConstp = VN_CAST(nodep->lhsp(), Const);
        AstNodeExpr* const handlep = rConstp && rConstp->num().isNull()   ? nodep->lhsp()
                                     : lConstp && lConstp->num().isNull() ? nodep->rhsp()
                                                                          : nullptr;
        AstNodeSel* const selp = handlep ? elementSelp(handlep) : nullptr;
        // Only a select by a random index from an array of class handles, whose index does not
        // itself select by a random index: such an index is read as before
        if (!selp || !VN_IS(selp->dtypep()->skipRefp(), ClassRefDType)
            || !VN_IS(selp->fromp(), VarRef) || !isRandIndex(selp->bitp())
            || selp->bitp()->exists(
                [](const AstNodeSel* innerp) { return isRandIndex(innerp->bitp()); })) {
            return false;
        }
        AstSFormatF* const newp = new AstSFormatF{
            nodep->fileline(), VN_IS(nodep, Eq) ? "(__Vbv (not %s))" : "(__Vbv %s)", false,
            newObjIndexExistsp(newObjIndexSel(nodep->fileline(), selp, true), true)};
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // Whether nodep is lowered: a read of an array not randomized is not, but read as before,
    // where it is reported as unsupported for a rand array. Its comparison requires k to select
    // an object if 'validate'.
    bool lowerRandIndexedObjectMember(AstMemberRef* const nodep, const bool validate) {
        FileLine* const fl = nodep->fileline();
        AstNodeSel* const selp = randObjIndexSelp(nodep);
        AstNodeExpr* const indexp = selp->bitp();
        ObjIndexSel sel = newObjIndexSel(fl, selp, true);
        for (AstNode* pathp = nodep->fromp(); pathp != selp;
             pathp = VN_AS(pathp, MemberRef)->fromp()) {
            sel.pathVarps.insert(sel.pathVarps.begin(), VN_AS(pathp, MemberRef)->varp());
        }
        const bool arrayRand = VN_AS(sel.arrayp, VarRef)->varp()->rand().isRandomizable();
        // Not yet an index that itself selects through a random index, as an object select,
        // found as the index is formatted, whose own validity would need to be required with
        // this one's, or a struct select, which names the struct element by its index
        if (indexp->exists([](const AstStructSel* const structSelp) {
                return RandomizeUtil::randArrayIndexSelp(structSelp->fromp(), isRandIndex)
                       != nullptr;
            })) {
            if (!arrayRand) return false;
            rejectRandObjIndex(nodep, "by an index that selects through a random index too", true);
            return true;
        }
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        const uint32_t loweringsBefore = m_randIndexLowerings;
        AstVar* indexTextVarp;
        {
            VL_RESTORER(m_objIndexValidp);
            m_objIndexValidp = nullptr;
            indexTextVarp = newObjIndexTextp(sel, blockp);
            if (m_objIndexValidp) VL_DO_DANGLING(pushDeletep(m_objIndexValidp), m_objIndexValidp);
        }
        if (m_randIndexLowerings != loweringsBefore) {
            VL_DO_DANGLING(pushDeletep(blockp), blockp);
            if (!arrayRand) return false;
            rejectRandObjIndex(nodep, "by an index that selects through a random index too", true);
            return true;
        }
        ++m_randIndexLowerings;
        // An associative array's objects are selected by key, those of other arrays by
        // position, where a null object reads the value of none
        AstVar* const keysVarp = sel.assoc ? newTextQueueVarp(fl, blockp, "__Vkeys") : nullptr;
        AstVar* const leavesVarp = newTextQueueVarp(fl, blockp, "__Vleaves");
        const ObjIndexIter iter = makeObjIndexLoop(sel);
        AstMemberRef* const elemp
            = new AstMemberRef{fl, newObjPathp(fl, sel, iter.elemSelp), nodep->varp()};
        elemp->dtypeFrom(nodep);
        // A state member of each object is its value, as is any member of the objects of a
        // state array, which are not randomized
        elemp->user1(nodep->varp()->rand().isRandomizable() && arrayRand);
        iter.elemSelp->user1(true);
        if (keysVarp) {
            iter.ifp->addThensp(newTextPushp(fl, keysVarp, iter.keyp, sel.descending));
        } else {
            VL_DO_DANGLING(iter.keyp->deleteTree(), iter.keyp);
        }
        // A member with rand_mode is formatted as a choice of its name or its value
        {
            VL_RESTORER(m_conditionp);
            m_conditionp = nullptr;
            AstNodeExpr* leafp;
            if (arrayRand) {
                leafp = VN_AS(iterateSubtreeReturnEdits(elemp), NodeExpr);
            } else {
                // Formatted as a value here, as the visitor names a rand member
                leafp = new AstSFormatF{fl, "%s", false, elemp};
                editFormat(elemp);
            }
            iter.ifp->addThensp(newTextPushp(fl, leavesVarp, leafp, sel.descending));
            if (m_conditionp) VL_DO_DANGLING(pushDeletep(m_conditionp), m_conditionp);
        }
        // The value of none, never read where the comparison requires k to select an object
        AstNodeExpr* nonep
            = getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0});
        if (!keysVarp) {
            iter.ifp->addElsesp(
                newTextPushp(fl, leavesVarp, nonep->cloneTree(false), sel.descending));
        }
        blockp->addStmtsp(iter.loopp);
        // A key an associative array of objects does not hold reads its default (IEEE
        // 1800-2023 7.8.6), whose member is read if it is not null
        const bool keyedDefault = keysVarp && sel.objects;
        if (keyedDefault) {
            VL_DO_DANGLING(pushDeletep(nonep), nonep);
            AstCMethodHard* const atDefaultp = new AstCMethodHard{
                fl, sel.arrayp->cloneTreePure(false), VCMethod::ASSOC_AT_DEFAULT};
            atDefaultp->dtypeFrom(sel.elemDtp);
            AstMemberRef* const memberp = new AstMemberRef{
                fl, newObjPathp(fl, sel, atDefaultp->cloneTreePure(false)), nodep->varp()};
            memberp->dtypeFrom(nodep);
            AstCond* const condp
                = new AstCond{fl, newObjPathNonNullp(fl, sel, atDefaultp), memberp,
                              new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0}};
            condp->dtypeFrom(nodep);
            nonep = getConstFormat(condp);
        }
        // Where k's validity cannot be required, the select of an array not randomized
        // reads the value of none for a null or missing object, a key that does not exist too,
        // as does a key not held of an associative array of objects
        AstNodeExpr* const missingp
            = (!validate || keyedDefault) && keysVarp ? nonep->cloneTree(false) : nullptr;
        AstNodeExpr* selectp = newObjIndexSelectp(sel, keysVarp, leavesVarp, indexTextVarp, nonep);
        if (missingp) {
            AstSFormatF* const condp = new AstSFormatF{
                fl, "(ite %s %s %s)", false,
                newObjIndexSelectp(sel, keysVarp, nullptr, indexTextVarp,
                                   new AstConst{fl, AstConst::String{}, "false"})};
            condp->addExprsp(selectp);
            condp->addExprsp(missingp);
            selectp = condp;
        }
        if (!validate) {
            nodep->replaceWith(
                new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, selectp}});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return true;
        }
        // The validity, in a block of its own, for the comparison
        AstSFormatF* const validp = newObjIndexExistsp(sel, keyedDefault);
        if (m_objIndexValidp) {
            AstSFormatF* const bothp = new AstSFormatF{fl, "(and %s %s)", false, m_objIndexValidp};
            bothp->addExprsp(validp);
            m_objIndexValidp = bothp;
        } else {
            m_objIndexValidp = validp;
        }
        nodep->replaceWith(new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, selectp}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    // A member of the struct at random index k of an array of structs is a select among that
    // member of the current elements, built at runtime as for an object's member: their values
    // for an array not randomized, else their solver variables. An element that does not exist
    // reads the default of the struct (IEEE 1800-2023 7.4.6).
    // Whether nodep is lowered: not if its index selects through a random index too, as it is
    // then read as before
    bool lowerStructMember(AstStructSel* const nodep, AstNodeSel* const selp) {
        FileLine* const fl = nodep->fileline();
        const ObjIndexSel sel = newObjIndexSel(fl, selp, false);
        AstBegin* const blockp
            = new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), nullptr, true};
        const uint32_t loweringsBefore = m_randIndexLowerings;
        AstVar* indexTextVarp;
        {
            VL_RESTORER(m_objIndexValidp);
            m_objIndexValidp = nullptr;
            indexTextVarp = newObjIndexTextp(sel, blockp);
            if (m_objIndexValidp) VL_DO_DANGLING(pushDeletep(m_objIndexValidp), m_objIndexValidp);
        }
        AstNodeExpr* const defaultp
            = getConstFormat(new AstConst{fl, AstConst::WidthedValue{}, nodep->width(), 0});
        if (m_randIndexLowerings != loweringsBefore) {
            VL_DO_DANGLING(pushDeletep(blockp), blockp);
            VL_DO_DANGLING(pushDeletep(defaultp), defaultp);
            return false;
        }
        ++m_randIndexLowerings;
        AstVar* const keysVarp = sel.assoc ? newTextQueueVarp(fl, blockp, "__Vkeys") : nullptr;
        AstVar* const leavesVarp = newTextQueueVarp(fl, blockp, "__Vleaves");
        const ObjIndexIter iter = makeObjIndexLoop(sel);
        // The member of each element, read as its value or named as its solver variable
        AstStructSel* const elemp = nodep->cloneTree(false);
        AstStructSel* innerp = elemp;
        while (VN_IS(innerp->fromp(), StructSel)) innerp = VN_AS(innerp->fromp(), StructSel);
        AstNodeExpr* const clonedSelp = innerp->fromp();
        clonedSelp->replaceWith(iter.elemSelp);
        VL_DO_DANGLING(pushDeletep(clonedSelp), clonedSelp);
        const bool randArray = selp->fromp()->user1();
        iter.elemSelp->user1(randArray);
        for (AstStructSel* structSelp = elemp; structSelp;
             structSelp = VN_CAST(structSelp->fromp(), StructSel)) {
            structSelp->user1(randArray);
        }
        if (keysVarp) {
            iter.ifp->addThensp(newTextPushp(fl, keysVarp, iter.keyp, sel.descending));
        } else {
            VL_DO_DANGLING(iter.keyp->deleteTree(), iter.keyp);
        }
        iter.ifp->addThensp(newTextPushp(
            fl, leavesVarp, VN_AS(iterateSubtreeReturnEdits(elemp), NodeExpr), sel.descending));
        blockp->addStmtsp(iter.loopp);
        AstNodeExpr* selectp = newObjIndexSelectp(sel, keysVarp, leavesVarp, indexTextVarp,
                                                  defaultp->cloneTree(false));
        if (keysVarp) {
            // The select by key assumes the key exists; a key that does not reads the default
            AstSFormatF* const condp
                = new AstSFormatF{fl, "(ite %s %s %s)", false,
                                  newObjIndexSelectp(sel, keysVarp, nullptr, indexTextVarp,
                                                     defaultp->cloneTree(false))};
            condp->addExprsp(selectp);
            condp->addExprsp(defaultp);
            selectp = condp;
        } else {
            VL_DO_DANGLING(defaultp->deleteTree(), defaultp);
        }
        nodep->replaceWith(new AstSFormatF{fl, "%s", false, new AstExprStmt{fl, blockp, selectp}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
        return true;
    }
    void visit(AstMemberRef* nodep) override {
        VL_RESTORER(m_stateIndexAsBefore);
        // Erased at once, as the address of a read freed later may be reused
        const bool unvalidated = m_unvalidatedReadps.erase(nodep);
        if (isRandObjIndexRead(nodep) && !(m_stateIndexAsBefore && isStateArrayRead(nodep))) {
            // A soft constraint, unlike a hard one, would just be dropped for an invalid k
            const char* const whyp = m_objIndexRejectp ? m_objIndexRejectp
                                     : m_inSoftItem    ? "in a soft constraint"
                                     : !m_inComparison ? "outside a comparison"
                                     : unvalidated     ? "in an if condition or antecedent"
                                                       : nullptr;
            // An array not randomized, whose objects' members compiled as state before, is
            // also read where the validity cannot be required
            if (whyp
                && VN_AS(randObjIndexSelp(nodep)->fromp(), VarRef)
                       ->varp()
                       ->rand()
                       .isRandomizable()) {
                rejectRandObjIndex(nodep, whyp, true);
                return;
            }
            if (lowerRandIndexedObjectMember(nodep, !whyp)) return;
            m_stateIndexAsBefore = true;
        }
        if (nodep->user1() && isRandArrayStateMember(nodep)) {
            // Not lowered above: not integral, or of an object not named directly. Of an array
            // not randomized, read as before, at the value of the index before the solve.
            if (isStateArrayRead(nodep)) {
                nodep->user1(false);
                editFormat(nodep);
                return;
            }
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
        // Check if rootVar is globalConstrained
        if (nodep->varp()->rand().isRandomizable() && nodep->fromp()) {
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

            AstNodeSel* arraySelp = VN_CAST(rootNodep, ArraySel);
            if (!arraySelp) arraySelp = VN_CAST(rootNodep, AssocSel);

            if (arraySelp) {
                AstNodeDType* const arrayDtp = arraySelp->fromp()->dtypep()->skipRefp();
                AstNodeDType* const elemDtp
                    = arrayDtp->subDTypep() ? arrayDtp->subDTypep()->skipRefp() : nullptr;
                if (elemDtp && VN_IS(elemDtp, ClassRefDType)) {
                    // An element by a constant index or key of a fixed-size or associative array
                    // reached through member objects is registered alone, by its path; by another,
                    // as of a foreach, the objects of the array are, as for a dynamic array
                    // (createSolverArrayHandle)
                    const bool isSimple
                        = nodep->fromp() == rootNodep
                          && (VN_IS(arraySelp->fromp(), VarRef)
                              || ((VN_IS(arraySelp, ArraySel) || VN_IS(arraySelp, AssocSel))
                                  && isMemberPath(arraySelp->fromp())
                                  && arraySelp->bitp()->exists(
                                      [](const AstNodeVarRef*) { return true; })));
                    if (!isSimple && !m_nestedAccessp) {
                        m_nestedAccessp = new NestedAccessPath(nodep->cloneTree(false),
                                                               &m_firstExpressionInsideIndexp);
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
                    AstNodeExpr* const nonNullp = newNullCheckp(nodep->fromp());
                    AstMemberRef* const namep = nodep->cloneTree(false);
                    iterateChildren(nodep);
                    AstSFormatF* const newp = new AstSFormatF{fl, "%s." + nodep->name(), false,
                                                              nodep->fromp()->unlinkFrBack()};
                    nodep->replaceWith(newNullCheckedReadp(namep, nonNullp, newp));
                    VL_DO_DANGLING(namep->deleteTree(), namep);
                    if (!hoistRandModeOverSelectAndMember(newp, origp))
                        VL_DO_DANGLING(origp->deleteTree(), origp);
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
                    // A member of a null handle is not registered (see createSolverVarHandle),
                    // and reading it is an evaluation error (see newNullCheckedReadp)
                    AstNodeExpr* const nonNullp
                        = beforeIterate ? nullptr : newHandlesNonNullp(nodep);
                    AstMemberRef* const namep = nonNullp ? nodep->cloneTree(false) : nullptr;
                    // Global constraint - unwrap the MemberRef
                    iterateChildren(nodep);
                    if (beforeIterate) {
                        nodep->replaceWith(new AstSFormatF{fl, "%s." + nodep->name(), false,
                                                           nodep->fromp()->unlinkFrBack()});
                    } else if (namep) {
                        nodep->replaceWith(
                            newNullCheckedReadp(namep, nonNullp, nodep->fromp()->unlinkFrBack()));
                        VL_DO_DANGLING(namep->deleteTree(), namep);
                    } else {
                        nodep->replaceWith(nodep->fromp()->unlinkFrBack());
                    }
                    VL_DO_DANGLING(nodep->deleteTree(), nodep);
                    return;
                }
            }
        }
        // Handle MemberRef references created by captureRefByThis()
        if (VN_IS(nodep->fromp(), VarRef)
            && nodep->fromp()->user1()  // Depending on a randomized variable
            && nodep->user2p()  // Pointer to containing module
            && VN_AS(nodep->user2p(), NodeModule) == nodep->varp()->user2p()) {
            // Convert to VarRef
            AstVarRef* const varRefp
                = new AstVarRef{nodep->fileline(), nodep->varp(), VAccess::READ};
            varRefp->user1(nodep->varp()->rand().isRandomizable());
            varRefp->classOrPackagep(VN_AS(nodep->user2p(), NodeModule));
            nodep->replaceWith(varRefp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            visit(varRefp);
        } else if (nodep->user1() && isFrontElementSel(nodep->fromp())) {
            // Class ref array element member access (e.g., items[i].val)
            const AstNodeSel* const selp = VN_AS(nodep->fromp(), NodeSel);
            AstNodeDType* const arrayDtp = selp->fromp()->dtypep()->skipRefp();
            AstNodeDType* const elemDtp = arrayDtp->subDTypep()->skipRefp();
            if (VN_IS(elemDtp, ClassRefDType)) {
                AstNodeExpr* const origp = nodep->cloneTree(false);
                VL_RESTORER(m_structSel);
                m_structSel = true;
                AstNodeExpr* const nonNullp = newNullCheckp(nodep->fromp());
                AstMemberRef* const namep = nodep->cloneTree(false);
                {
                    VL_RESTORER(m_deferRandModeHoist);
                    m_deferRandModeHoist = true;
                    iterateChildren(nodep);
                }
                FileLine* const fl = nodep->fileline();
                AstSFormatF* newp = nullptr;
                if (AstSFormatF* const fromp = VN_CAST(nodep->fromp(), SFormatF)) {
                    if (fromp->name() == "%s.%s") {
                        newp = new AstSFormatF{fl, "%s.%s." + nodep->name(), false,
                                               fromp->exprsp()->cloneTreePure(true)};
                    } else {
                        newp = new AstSFormatF{fl, fromp->name() + "." + nodep->name(), false,
                                               nullptr};
                    }
                } else {
                    newp = new AstSFormatF{fl, nodep->name(), false, nullptr};
                }
                nodep->replaceWith(newNullCheckedReadp(namep, nonNullp, newp));
                VL_DO_DANGLING(namep->deleteTree(), namep);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                if (!hoistRandModeOverSelectAndMember(newp, origp)) {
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
            editFormat(nodep);
        }
    }
    void visit(AstSFormatF* nodep) override {}
    // Whether exprp is a guard without random variables, other than in handle comparisons
    static bool isStateGuard(const AstNodeExpr* exprp) {
        if (!exprp->user1()) return true;
        if (const AstLogNot* const notp = VN_CAST(exprp, LogNot)) {
            return isStateGuard(notp->lhsp());
        }
        if (VN_IS(exprp, LogAnd) || VN_IS(exprp, LogOr) || VN_IS(exprp, Eq) || VN_IS(exprp, Neq)) {
            const AstNodeBiop* const biopp = VN_AS(exprp, NodeBiop);
            if (VN_IS(exprp, LogAnd) || VN_IS(exprp, LogOr)) {
                return isStateGuard(biopp->lhsp()) && isStateGuard(biopp->rhsp());
            }
            return isHandle(biopp->lhsp()) && isHandle(biopp->rhsp());
        }
        return false;
    }
    static bool isHandle(const AstNodeExpr* exprp) {
        const AstConst* const constp = VN_CAST(exprp, Const);
        return (constp && constp->num().isNull())
               || VN_IS(exprp->dtypep()->skipRefp(), ClassRefDType);
    }
    // Push clones of the conjuncts of exprp that are state guards onto m_stateGuardps,
    // returning how many
    size_t pushStateGuards(AstNodeExpr* exprp, bool negate) {
        if (negate) {
            if (!isStateGuard(exprp)) return 0;
            m_stateGuardps.push_back(new AstLogNot{exprp->fileline(), exprp->cloneTree(false)});
            return 1;
        }
        if (AstLogAnd* const andp = VN_CAST(exprp, LogAnd)) {
            return pushStateGuards(andp->lhsp(), false) + pushStateGuards(andp->rhsp(), false);
        }
        if (!isStateGuard(exprp)) return 0;
        m_stateGuardps.push_back(exprp->cloneTree(false));
        return 1;
    }
    void popStateGuards(size_t count) {
        for (; count; --count) {
            AstNodeExpr* const guardp = m_stateGuardps.back();
            m_stateGuardps.pop_back();
            VL_DO_DANGLING(guardp->deleteTree(), guardp);
        }
    }
    // editSingle of itemsp, under the state guards of the condition condp, if any
    AstNodeExpr* editStateGuarded(FileLine* fl, AstNode* itemsp, AstNodeExpr* condp, bool negate) {
        if (!itemsp) return nullptr;
        const size_t pushed = pushStateGuards(condp, negate);
        AstNodeExpr* const resultp = editSingle(fl, itemsp);
        popStateGuards(pushed);
        return resultp;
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
        // Its antecedent guards its consequent
        const size_t pushed = pushStateGuards(nodep->lhsp(), false);
        visit(static_cast<AstNodeBiop*>(nodep));
        popStateGuards(pushed);
        m_objIndexValidated = m_objIndexValidations != validatedBefore;
    }
    // Move soft items of a constraint 'if' out to guarded soft constraints after 'lastp'
    void hoistGuardedSofts(AstNode*& lastp, AstConstraintIf* ifp, AstNodeExpr* outerCondp) {
        // The 'if' folds into one hard expression, so each soft item needs its own
        // 'if (guard) soft item' (IEEE 1800-2023 18.5.14). Order is kept, as later soft
        // constraints have priority.
        if (!ifp->exists([](const AstConstraintExpr* const exprp) { return exprp->isSoft(); })) {
            return;
        }
        hoistGuardedSoftItems(lastp, ifp->thensp(),
                              newGuardAnd(outerCondp, ifp->condp()->cloneTreePure(false)));
        if (ifp->elsesp()) {
            hoistGuardedSoftItems(lastp, ifp->elsesp(), newGuardAnd(outerCondp, newNotCond(ifp)));
        }
    }
    // Move soft items of a constraint 'if' branch out to guarded soft constraints
    void hoistGuardedSoftItems(AstNode*& lastp, AstNode* itemsp, AstNodeExpr* condp) {
        for (AstNode *itemp = itemsp, *nextp; itemp; itemp = nextp) {
            nextp = itemp->nextp();
            if (AstConstraintIf* const ifp = VN_CAST(itemp, ConstraintIf)) {
                hoistGuardedSofts(lastp, ifp, condp);
                continue;
            }
            const AstConstraintExpr* const exprp = VN_CAST(itemp, ConstraintExpr);
            AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach);
            if (!(exprp && exprp->isSoft())
                && !(foreachp && foreachp->exists([](const AstConstraintExpr* const softp) {
                       return softp->isSoft();
                   }))) {
                continue;
            }
            FileLine* const fl = itemp->fileline();
            itemp->replaceWith(new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitTrue{}}});
            AstNodeConstraintItem* hoistp;
            if (foreachp) {
                // 'if (c) foreach (...) body' is 'foreach (...) if (c) body'
                foreachp->addBodyp(new AstConstraintIf{fl, condp->cloneTreePure(false),
                                                       foreachp->bodyp()->unlinkFrBackWithNext(),
                                                       nullptr});
                hoistp = foreachp;
            } else {
                hoistp = new AstConstraintIf{fl, condp->cloneTreePure(false),
                                             VN_AS(itemp, NodeConstraintItem), nullptr};
            }
            lastp->addNextHere(hoistp);
            lastp = hoistp;
        }
        VL_DO_DANGLING(condp->deleteTree(), condp);
    }
    // Negated condition of a constraint 'if'
    static AstNodeExpr* newNotCond(const AstConstraintIf* ifp) {
        AstNodeExpr* const notp
            = new AstLogNot{ifp->fileline(), ifp->condp()->cloneTreePure(false)};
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
        // A scan of the condition only, which holds no constraint
        rejectRandObjIndex(nodep->condp(), "in an if condition");
        // Outside a fold, this if's branches are folded here and m_constraintVars collects
        // their names for the constraint replacing it; a nested if adds to its parent's fold
        const bool foldOwner = !m_wantSingle;
        UASSERT_OBJ(!foldOwner || m_constraintVars.empty(), nodep,
                    "Constraint names of an earlier fold were not taken over");
        if (foldOwner) m_foldNonlinear = false;  // An earlier fold may have folded to nothing
        AstNodeExpr* newp = nullptr;
        FileLine* const fl = nodep->fileline();
        // A single soft item under 'if' without 'else' stays soft, as made by hoistGuardedSofts
        const AstConstraintExpr* const softp = VN_CAST(nodep->thensp(), ConstraintExpr);
        const bool isSoft = softp && softp->isSoft() && !softp->nextp() && !nodep->elsesp();
        if (foldOwner && !isSoft) {
            AstNode* lastp = nodep;
            hoistGuardedSofts(lastp, nodep, nullptr);
        }
        AstNodeExpr* const thenp = editStateGuarded(fl, nodep->thensp(), nodep->condp(), false);
        AstNodeExpr* const elsep = editStateGuarded(fl, nodep->elsesp(), nodep->condp(), true);
        if (thenp && elsep) {
            newp = new AstCond{fl, nodep->condp()->unlinkFrBack(), thenp, elsep};
        } else if (thenp) {
            newp = new AstLogIf{fl, nodep->condp()->unlinkFrBack(), thenp};
        } else if (elsep) {
            AstNodeExpr* const condp = nodep->condp()->unlinkFrBack();
            AstNodeExpr* const notp = new AstLogNot{fl, condp};
            notp->user1(condp->user1());  // Solver-dependent exactly when the condition is.
            newp = new AstLogIf{fl, notp, elsep};
        }
        if (newp) {
            newp->dtypeSetBit();  // Result is boolean (prevents bare-var != 0 wrapping)
            newp->user1(true);  // Assume result-dependent
            AstConstraintExpr* const exprp = new AstConstraintExpr{fl, newp};
            exprp->isSoft(isSoft);
            nodep->replaceWith(exprp);
            // Iterated next (AstNode::iterateAndNext), and takes over the folded names
            if (foldOwner) m_foldTakerp = exprp;
        } else {
            nodep->unlinkFrBack();
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstGenBlock* nodep) override {
        // Dubious but this is what we used to do. Does that mean no randomzie
        // methods work under a generage block?
    }
    void visit(AstConstraintForeach* nodep) override {
        // Convert to plain foreach
        FileLine* const fl = nodep->fileline();
        VL_RESTORER_COPY(m_foreachDims);
        int dim = 0;
        for (AstNode* const elemp : nodep->headerp()->elementspList()) {
            if (const AstVar* const varp = VN_CAST(elemp, Var)) {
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
            if (AstNodeExpr* const itemp = editSingle(fl, nodep->bodyp())) {
                AstVar* const textVarp = newTextVarp(nodep);
                AstNodeStmt* const bodyp
                    = prependDistPreamble(nodep, newTermAppendp(fl, textVarp, itemp));
                AstNodeStmt* loopp = new AstForeach{fl, nodep->headerp()->unlinkFrBack(), bodyp};
                if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                    // Unless a false guard keeps it out, see newNullReadTextp
                    AstNodeExpr* nullTermp = newNullReadp(arrayp);
                    if (AstNodeExpr* const guardsp = newStateGuardsHoldp(fl)) {
                        nullTermp = new AstCond{fl, guardsp, nullTermp,
                                                new AstConst{fl, AstConst::String{}, "#b1"}};
                        nullTermp->dtypeSetString();
                    }
                    loopp
                        = new AstIf{fl, handlesp, loopp, newTermAppendp(fl, textVarp, nullTermp)};
                }
                nodep->replaceWith(newTextBuildp(fl, textVarp, "", loopp,
                                                 newTextApplyp(fl, textVarp, "bvand", "#b1")));
            } else {
                nodep->unlinkFrBack();  // The body folded to nothing, e.g. only empty sets.
            }
        } else {
            VL_RESTORER(m_foreachBodyp);
            VL_RESTORER_COPY(m_foreachIdxVars);
            for (AstNode* const elemp : nodep->headerp()->elementspList()) {
                if (const AstVar* const varp = VN_CAST(elemp, Var)) m_foreachIdxVars.insert(varp);
            }
            // A body under one condition of state, as the null check of an element whose
            // object's constraints are cloned (see cloneElementConstraints), skips elements at
            // run time, so its items are solved as outside a condition
            AstNode* itemsp = nodep->bodyp()->unlinkFrBackWithNext();
            AstNodeExpr* stateCondp = nullptr;
            AstConstraintIf* const ifp = VN_CAST(itemsp, ConstraintIf);
            if (ifp && !ifp->nextp() && !ifp->elsesp() && !ifp->condp()->user1()) {
                stateCondp = ifp->condp()->unlinkFrBack();
                itemsp = ifp->thensp()->unlinkFrBackWithNext();
                VL_DO_DANGLING(ifp->deleteTree(), ifp);
            }
            AstBegin* const holderp = SmtUtil::newItemsHolderp(fl, itemsp);
            m_foreachBodyp = holderp;
            AstNodeStmt* bodyp = prependDistPreamble(nodep, holderp);
            if (stateCondp) bodyp = new AstIf{fl, stateCondp, bodyp};
            AstNodeStmt* loopp = new AstForeach{fl, nodep->headerp()->unlinkFrBack(), bodyp};
            if (AstNodeExpr* const handlesp = newHandlesNonNullp(arrayp)) {
                loopp = new AstIf{fl, handlesp, loopp, newNullReadFailp(fl, arrayp)};
            }
            nodep->replaceWith(new AstBegin{fl, m_uniqueNames.get("__VrandBlock"), loopp, true});
            iterateAndNextNull(holderp->declsp());
            SmtUtil::replaceWithLowered(holderp);
        }
        UASSERT_OBJ(!nodep->user3p(), nodep, "Dist bucket preamble not injected into foreach");
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstConstraintBefore* nodep) override {
        // Generate solveBefore() calls for each (lhs, rhs) variable pair.
        // Do NOT iterate children -- these are variable references, not constraint expressions.
        FileLine* const fl = nodep->fileline();
        AstNodeModule* const genModp = VN_AS(m_genp->user2p(), NodeModule);

        for (AstNodeExpr* const lhsp : nodep->lhsspList()) {
            if (const AstCMethodHard* const methodp = VN_CAST(lhsp, CMethodHard)) {
                if (methodp->method() == VCMethod::ASSOC_SIZE) continue;
            }
            AstNodeExpr* const lhsTestp = buildSolveBeforeNameExpr(fl, lhsp);
            if (!lhsTestp) {
                lhsp->v3fatalSrc("Unexpected expression type in solve...before lhs");
                continue;
            }
            VL_DO_DANGLING(lhsTestp->deleteTree(), lhsTestp);
            for (AstNodeExpr* const rhsp : nodep->rhsspList()) {
                if (const AstCMethodHard* const methodp = VN_CAST(rhsp, CMethodHard)) {
                    if (methodp->method() == VCMethod::ASSOC_SIZE) continue;
                }
                AstNodeExpr* const rhsNamep = buildSolveBeforeNameExpr(fl, rhsp);
                if (!rhsNamep) {
                    rhsp->v3fatalSrc("Unexpected expression type in solve...before rhs");
                    continue;
                }
                AstCMethodHard* const callp = new AstCMethodHard{
                    fl, new AstVarRef{fl, genModp, m_genp, VAccess::READWRITE},
                    VCMethod::RANDOMIZER_SOLVE_BEFORE};
                callp->dtypeSetVoid();
                callp->addPinsp(buildSolveBeforeNameExpr(fl, lhsp));
                callp->addPinsp(rhsNamep);
                nodep->addHereThisAsNext(callp->makeStmt());
            }
        }
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void visit(AstConstraintUnique* nodep) override {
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
        AstNode* setupStmtsp = nullptr;
        // Under a condition the distinctness must instead become part of the guarded
        // constraint expression, which needs an element count known at verilation time
        std::vector<std::string> smtExprs;
        for (AstNodeExpr* const itemp : nodep->rangespList()) {
            if (AstVarRef* const varRefp = VN_CAST(itemp, VarRef)) {
                AstVar* const varp = varRefp->varp();
                AstNodeModule* const varModp = VN_AS(varp->user2p(), NodeModule);
                UASSERT_OBJ(varModp, nodep, "varp has no NodeModule set");
                AstNodeDType* const dtypep = varp->dtypep()->skipRefp();

                const static auto dynDTypeSupported
                    = [](const AstNodeDType* const dtypep) -> bool {
                    return VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, QueueDType)
                           || VN_IS(dtypep, AssocArrayDType);
                };

                // Establish it is an array before asking for its element type
                uint64_t elemWidth;
                uint32_t staticSize = 0;  // Element count, zero when only known at run time
                if (const AstUnpackArrayDType* const up = VN_CAST(dtypep, UnpackArrayDType)) {
                    const AstRange* const rangep = up->rangep();
                    UASSERT_OBJ(rangep && VN_IS(rangep->leftp(), Const)
                                    && VN_IS(rangep->rightp(), Const),
                                nodep, "Unpack array does not have a constant range");
                    staticSize = up->elementsConst();
                    if (staticSize > 100) {
                        nodep->v3warn(
                            CONSTRAINTIGN,
                            "Unsupported: Unique constraint on static arrays of size > 100");
                        continue;
                    }
                    elemWidth = static_cast<uint64_t>(varp->dtypep()->width());
                } else if (dynDTypeSupported(dtypep)) {
                    elemWidth = static_cast<uint64_t>(dtypep->subDTypep()->width());
                } else {
                    nodep->v3warn(CONSTRAINTIGN, "Unsupported: Unique constraint on "
                                                     << dtypep->prettyDTypeName(false));
                    continue;
                }

                // Ensure it is ONLY 1-D by checking that the element type is not an array/queue
                const AstNodeDType* const subp = dtypep->subDTypep()->skipRefp();
                if (VN_IS(subp, NodeArrayDType) || VN_IS(subp, QueueDType)
                    || VN_IS(subp, DynArrayDType) || VN_IS(subp, AssocArrayDType)
                    || VN_IS(subp, WildcardArrayDType)) {
                    nodep->v3warn(CONSTRAINTIGN,
                                  "Unsupported: Unique constraint on multidimensional arrays");
                    continue;
                }

                if (m_wantSingle && !staticSize) {
                    nodep->v3warn(CONSTRAINTIGN,
                                  "Unsupported: Unique constraint on dynamically sized array "
                                  "inside conditional constraint");
                    continue;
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
                // A foreign static is named and registered in this class's solve, with the
                // rand_mode of its own class, as its other references are (see
                // visit(AstNodeVarRef))
                const bool foreignStatic = isForeignStatic(varp);
                const std::string name = SmtUtil::solverVarName(m_classp, varp);
                const bool alreadyWritten = m_inlineInitBlockp
                                                ? m_inlineWrittenVars.count(name) > 0
                                            : foreignStatic ? m_writtenVars.count(name) > 0
                                                            : varp->user3();
                if (!alreadyWritten && foreignStatic) {
                    (m_inlineInitBlockp ? m_inlineWrittenVars : m_writtenVars).insert(name);
                    createSolverVarHandle(varp, false, false, true, {.asUQuad = varp->user1()},
                                          nullptr, name, varRefp->classOrPackagep(), m_classp,
                                          getInitp(varp, true, m_classp));
                } else if (!alreadyWritten) {
                    varp->user3(true);  // Solver owns it; __VBasicRand must not overwrite
                    if (m_inlineInitBlockp) m_inlineWrittenVars.insert(varp->name());
                    // Convert to C string
                    AstNodeExpr* const varnamep = new AstCExpr{
                        fl, AstCExpr::Pure{}, "\"" + varp->name() + "\"", varp->width()};

                    AstCMethodHard* const writeVarCallp = new AstCMethodHard{
                        fl, genVarRefp(VAccess::READ), VCMethod::RANDOMIZER_WRITE_VAR};
                    AstVarRef* const argVarRefp = new AstVarRef{fl, varp, VAccess::READ};
                    if (m_classp) argVarRefp->classOrPackagep(varModp);
                    writeVarCallp->addPinsp(argVarRefp);
                    writeVarCallp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, elemWidth});
                    writeVarCallp->addPinsp(varnamep);
                    writeVarCallp->addPinsp(new AstConst{fl, 1});  // Dimension
                    const RandomizeMode randMode = {.asUQuad = varp->user1()};
                    if (randMode.usesMode) {
                        writeVarCallp->addPinsp(
                            new AstConst{fl, AstConst::Unsized64{}, randMode.index});
                    }
                    writeVarCallp->dtypeSetVoid();
                    initp->addStmtsp(new AstStmtExpr{fl, writeVarCallp});
                }

                // A solver-sized container is resized between solve passes; joining the
                // size-constrained set gets its element table refreshed in between
                if (varp->user4p() && m_sizeConstrainedArraysp) {
                    m_sizeConstrainedArraysp->insert(varp);
                }

                if (m_wantSingle) {
                    // Fewer than two elements are trivially distinct
                    if (staticSize < 2) continue;
                    // Named in the text below, so the folded constraint must record it too.
                    // Visited from the if's fold, outside any constraint expression, so
                    // m_constraintVarsp is not set: add to the fold's names directly
                    m_constraintVars.insert(name);
                    std::string exprStr = "(__Vbv (distinct";
                    for (uint32_t i = 0; i < staticSize; ++i) {
                        exprStr += " (select " + name + " #x";
                        for (int shift = 28; shift >= 0; shift -= 4) {
                            exprStr += "0123456789abcdef"[(i >> shift) & 0xf];
                        }
                        exprStr += ')';
                    }
                    smtExprs.emplace_back(exprStr + "))");
                    continue;
                }

                AstNodeExpr* const namep = new AstConst{fl, AstConst::String{}, name};
                AstCMethodHard* const randUniqueCallp = new AstCMethodHard{
                    fl, genVarRefp(VAccess::READ), VCMethod::RANDOMIZER_UNIQUE, namep};
                randUniqueCallp->dtypep(nodep->findVoidDType());
                randUniqueCallp->addPinsp(new AstConst{fl, *m_uniqueConstraintIdp});
                setupStmtsp = AstNode::addNext(setupStmtsp, new AstStmtExpr{fl, randUniqueCallp});
            }
        }
        ++(*m_uniqueConstraintIdp);
        if (m_wantSingle && !smtExprs.empty()) {
            std::string exprStr = smtExprs.front();
            if (smtExprs.size() > 1) {
                exprStr = "(bvand";
                for (const std::string& oneExprp : smtExprs) exprStr += " " + oneExprp;
                exprStr += ')';
            }
            AstSFormatF* const newp = new AstSFormatF{fl, exprStr, false, nullptr};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        if (setupStmtsp) nodep->addHereThisAsNext(setupStmtsp);
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstConstraintExpr* nodep) override {
        // IEEE 1800-2023 18.5.13: 'disable soft' is a meta-level directive on
        // the constraint graph, lowered to a void RANDOMIZER_DISABLE_SOFT
        // call.  Conditional occurrences (if / foreach / implication body)
        // are rewritten by extractConditionalDisableSofts() before this
        // visitor runs, so anything we see here is unconditional.
        VL_RESTORER(m_firstExpressionInsideIndexp);
        // Outside a fold this constraint is emitted here with only its own names: those it
        // records, plus the folded names when it replaces an if (see visit(AstConstraintIf*))
        std::set<std::string> vars;
        bool foldNonlinear = false;
        if (!m_wantSingle) {
            if (nodep == m_foldTakerp) {
                vars.swap(m_constraintVars);
                std::swap(foldNonlinear, m_foldNonlinear);
                m_foldTakerp = nullptr;
            }
            UASSERT_OBJ(m_constraintVars.empty(), nodep,
                        "Constraint names carried over from another constraint");
        }
        VL_RESTORER(m_constraintVarsp);
        m_constraintVarsp = m_wantSingle ? &m_constraintVars : &vars;
        VL_RESTORER(m_inSoftItem);
        m_inSoftItem = nodep->isSoft();
        if (nodep->isDisableSoft()) {
            nodep->replaceWith(buildDisableSoftCallStmt(nodep));
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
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
        // Whether it multiplies, divides or takes the remainder of two random terms, or raises one
        // to a power, which the solver may solve faster in another logic. The constraints an if
        // folds into it are formatted already, so they are found as they are folded.
        const bool nonlinear
            = foldNonlinear || nodep->exprp()->exists([](const AstNodeBiop* biopp) {
                  if (VN_IS(biopp, Pow) || VN_IS(biopp, PowSS) || VN_IS(biopp, PowSU)
                      || VN_IS(biopp, PowUS)) {
                      return biopp->lhsp()->user1() || biopp->rhsp()->user1();
                  }
                  return (VN_IS(biopp, Mul) || VN_IS(biopp, MulS) || VN_IS(biopp, Div)
                          || VN_IS(biopp, DivS) || VN_IS(biopp, ModDiv) || VN_IS(biopp, ModDivS))
                         && biopp->lhsp()->user1() && biopp->rhsp()->user1();
              });
        iterateChildren(nodep);
        if (m_wantSingle) {
            if (nonlinear) m_foldNonlinear = true;
            nodep->replaceWith(nodep->exprp()->unlinkFrBack());
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        // Emit as soft or hard constraint per IEEE 1800-2023 18.5.13
        const VCMethod method
            = nodep->isSoft() ? VCMethod::RANDOMIZER_SOFT : VCMethod::RANDOMIZER_HARD;
        AstCMethodHard* const callp = new AstCMethodHard{
            nodep->fileline(),
            new AstVarRef{nodep->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            method, nodep->exprp()->unlinkFrBack()};
        callp->dtypeSetVoid();
        if (method == VCMethod::RANDOMIZER_HARD) {
            // hard() pin layout is asserted in EmitCFunc: the variable list is always pin 2
            callp->addPinsp(
                new AstCExpr{nodep->fileline(), AstCExpr::Pure{}, constraintVarsList(vars)});
        }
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
            prettyText = nodep->fileline()->prettySource();
            size_t pos = 0;
            while ((pos = prettyText.find('"', pos)) != std::string::npos) {
                prettyText.insert(pos, "\\");
                pos += std::strlen("\\\"");
            }
        }
        callp->addPinsp(
            new AstCExpr{nodep->fileline(), AstCExpr::Pure{}, "\"" + prettyText + "\""});
        AstNodeStmt* const stmtp = callp->makeStmt();
        nodep->replaceWith(stmtp);
        if (nonlinear) {
            AstCMethodHard* const nonlinearp = new AstCMethodHard{
                nodep->fileline(),
                new AstVarRef{nodep->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                              VAccess::READWRITE},
                VCMethod::RANDOMIZER_NONLINEAR};
            nonlinearp->dtypeSetVoid();
            stmtp->addNextHere(nonlinearp->makeStmt());
        }
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstDynArraySel* nodep) override { visitElementSel(nodep); }
    void visit(AstQueueSel* nodep) override {
        if (!nodep->fromBack()) {
            visitElementSel(nodep);
            return;
        }
        if (nodep->user1()) {
            nodep->v3warn(CONSTRAINTIGN,
                          "Unsupported: randomizing this expression, treating as state");
            nodep->user1(false);
        }
        editFormat(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        // An array method formats its items in loops of its own, which the validity of a
        // random object select would not be required in
        VL_RESTORER(m_objIndexRejectp);
        if (!m_objIndexRejectp) m_objIndexRejectp = "in an array method";
        if (editFormat(nodep)) return;
        FileLine* const fl = nodep->fileline();

        if (nodep->method() == VCMethod::ARRAY_INSIDE) {
            const bool randArr = nodep->fromp()->user1();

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
            AstNodeExpr* const idxRefp = new AstVarRef{nodep->fileline(), newVarp, VAccess::READ};
            AstForeachHeader* const headerp
                = new AstForeachHeader{fl, nodep->fromp()->cloneTreePure(false), newVarp};
            AstNodeExpr* const selp
                = newSel(nodep->fileline(), nodep->fromp()->unlinkFrBack(), idxRefp);
            selp->user1(randArr);
            AstNode* const itemp = new AstEq{fl, selp, nodep->pinsp()->unlinkFrBack()};
            itemp->user1(true);

            AstVar* const textVarp = newTextVarp(nodep);
            AstStmtExpr* const appendp
                = newTermAppendp(fl, textVarp, VN_AS(iterateSubtreeReturnEdits(itemp), NodeExpr));
            nodep->replaceWith(newTextBuildp(fl, textVarp, "",
                                             new AstForeach{fl, headerp, appendp},
                                             newTextApplyp(fl, textVarp, "bvor", "#b0")));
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
                                          + cvtToStr(arraySize)
                                          + " exceeds --constraint-array-limit of "
                                          + cvtToStr(v3Global.opt.constraintArrayLimit())
                                          + "), treating as state");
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
            if (!VN_IS(nodep->fromp(), VarRef)) {
                // Non-dynamic subarrays and member arrays are handled in other parts of code
                nodep->v3warn(CONSTRAINTIGN, "Unsupported: Array reduction constraint on dynamic "
                                             "array inside array or struct");
                return;
            }

            // Create loop variable and header
            AstVar* const loopVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, "__Vreduce", nodep->findIntDType()};
            AstForeachHeader* const headerp
                = new AstForeachHeader{fl, nodep->fromp()->cloneTreePure(false), loopVarp};

            // Determine SMT operation and compute identity elements
            const char* smtOp = nullptr;
            std::string identity;
            if (withp) {
                // For 'with' clause: use binary format, compute from result width
                const int width = nodep->dtypep()->width();
                if (nodep->method() == VCMethod::ARRAY_R_SUM) {
                    smtOp = "bvadd";
                    identity = "#b" + std::string(width, '0');
                } else if (nodep->method() == VCMethod::ARRAY_R_PRODUCT) {
                    smtOp = "bvmul";
                    identity = (width > 0) ? "#b" + std::string(width - 1, '0') + "1" : "#b0";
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
            } else {
                // For without 'with' clause: use hex format, compute from element width
                AstVarRef* const arrRefp = VN_CAST(nodep->fromp(), VarRef);
                UASSERT_OBJ(arrRefp, nodep, "Array reduction in constraint has non-VarRef source");
                AstVar* const arrVarp = arrRefp->varp();
                AstNodeDType* elemDtp = arrVarp->dtypep()->skipRefp()->subDTypep();
                const int elemWidth = elemDtp->width();
                const int hexDigits = (elemWidth + 3) / 4;

                const std::string zeroIdentity = "#x" + std::string(hexDigits, '0');
                const std::string oneIdentity = "#x" + std::string(hexDigits - 1, '0') + "1";
                const std::string allOnesIdentity = "#x" + std::string(hexDigits, 'f');

                if (nodep->method() == VCMethod::ARRAY_R_SUM) {
                    smtOp = "bvadd";
                    identity = zeroIdentity;
                } else if (nodep->method() == VCMethod::ARRAY_R_PRODUCT) {
                    smtOp = "bvmul";
                    identity = oneIdentity;
                } else if (nodep->method() == VCMethod::ARRAY_R_AND) {
                    smtOp = "bvand";
                    identity = allOnesIdentity;
                } else if (nodep->method() == VCMethod::ARRAY_R_OR) {
                    smtOp = "bvor";
                    identity = zeroIdentity;
                } else {  // ARRAY_R_XOR
                    smtOp = "bvxor";
                    identity = zeroIdentity;
                }
            }

            // Build loop body based on whether we have a 'with' clause
            AstVar* const textVarp = newTextVarp(nodep);
            AstNodeStmt* bodyp;
            if (withp) {
                // With 'with' clause: evaluate expression for each element
                const bool randArr = nodep->fromp()->user1();
                AstNodeExpr* const idxRefp = new AstVarRef{fl, loopVarp, VAccess::READ};
                AstNodeExpr* const elemSelp = newSel(fl, nodep->fromp()->unlinkFrBack(), idxRefp);
                elemSelp->user1(randArr);

                // Get the result width for the reduction
                const int resultWidth = nodep->dtypep()->width();
                const VSigning resultSigning = nodep->dtypep()->numeric();

                AstNode* perElemExprp = withp->exprp()->cloneTreePure(false);
                if (AstLambdaArgRef* const rootRefp = VN_CAST(perElemExprp, LambdaArgRef)) {
                    if (rootRefp->index()) {
                        // item.index at root -> replace with loop variable, adjust width
                        AstVarRef* const loopRefp = new AstVarRef{fl, loopVarp, VAccess::READ};
                        perElemExprp = adjustWidth(fl, loopRefp, resultWidth, resultSigning);
                    } else {
                        // item at root -> replace with array element
                        perElemExprp = elemSelp->cloneTreePure(false);
                    }
                    VL_DO_DANGLING(rootRefp->deleteTree(), rootRefp);
                } else {
                    perElemExprp->foreach([&](AstLambdaArgRef* refp) {
                        if (refp->index()) {
                            // item.index -> replace with loop variable, adjust width
                            AstVarRef* const loopRefp = new AstVarRef{fl, loopVarp, VAccess::READ};
                            AstNode* const replacementp
                                = adjustWidth(fl, loopRefp, resultWidth, resultSigning);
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

                perElemExprp->foreach([&](AstNode* nodep) {
                    // Don't mark loop variable references as randomizable
                    if (!VN_IS(nodep, Const)) {
                        if (AstNodeVarRef* const vrefp = VN_CAST(nodep, NodeVarRef)) {
                            if (vrefp->varp() != loopVarp) nodep->user1(true);
                        } else {
                            nodep->user1(true);
                        }
                    }
                });

                // Apply the operator to the text so far and the element's term
                AstNodeExpr* const openp = new AstConcatN{
                    fl, new AstConst{fl, AstConst::String{}, "(" + std::string{smtOp} + " "},
                    new AstVarRef{fl, textVarp, VAccess::READ}};
                bodyp = new AstAssign{
                    fl, new AstVarRef{fl, textVarp, VAccess::WRITE},
                    new AstConcatN{fl, openp, new AstConst{fl, AstConst::String{}, " "}}};
                bodyp->addNext(newTextAppendp(
                    fl, textVarp, VN_AS(iterateSubtreeReturnEdits(perElemExprp), NodeExpr)));
                bodyp->addNext(
                    newTextAppendp(fl, textVarp, new AstConst{fl, AstConst::String{}, ")"}));
            } else {
                // Without 'with' clause: register each element as solver variable
                AstVarRef* const arrRefp = VN_CAST(nodep->fromp(), VarRef);
                AstVar* const arrVarp = arrRefp->varp();
                const std::string smtArrayName = arrVarp->name();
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

                bodyp = newTermAppendp(fl, textVarp, varNamep);
            }

            // Build final expression
            AstForeach* const foreachp = new AstForeach{fl, headerp, bodyp};
            if (withp) {
                // For 'with' clause: the nested operator terms, built from the identity
                nodep->replaceWith(newTextBuildp(fl, textVarp, identity, foreachp,
                                                 new AstVarRef{fl, textVarp, VAccess::READ}));
            } else {
                // For without 'with' clause: the operator applied to the element terms
                nodep->replaceWith(newTextBuildp(fl, textVarp, "", foreachp,
                                                 newTextApplyp(fl, textVarp, smtOp, identity)));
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
        }

        nodep->v3warn(CONSTRAINTIGN,
                      "Unsupported: randomizing this expression, treating as state");
        nodep->user1(false);

        if (editFormat(nodep)) return;
        nodep->v3fatalSrc("Method not handled in constraints? " << nodep);
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (editFormat(nodep)) return;

        AstFunc* const funcp = VN_CAST(nodep->taskp(), Func);
        if (!funcp) {
            // Tasks have no return value and can't appear in expressions.
            // Parser rejects this, so reaching here indicates a compiler bug.
            nodep->v3fatalSrc("Unexpected task call in constraint expression");
            return;
        }

        AstNodeExpr* const retExprp = extractReturnExpr(funcp);
        if (!retExprp) {
            nodep->v3warn(CONSTRAINTIGN,
                          "Unsupported: complex function in constraint, treating as state");
            nodep->user1(false);
            if (editFormat(nodep)) return;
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
    // variable referenced by the given AstConstraintExpr.  Parser enforces
    // constraint_primary operand (verilog.y, IEEE 1800-2023 18.5.13).
    AstNodeStmt* buildDisableSoftCallStmt(AstConstraintExpr* nodep) {
        std::string varName;
        if (const AstNodeVarRef* const vrefp = VN_CAST(nodep->exprp(), NodeVarRef)) {
            // A static of another class by its name in the solve
            varName = solverVarName(vrefp);
        } else if (const AstMemberRef* const memberRefp = VN_CAST(nodep->exprp(), MemberRef)) {
            varName = SmtUtil::solverVarName(m_classp, memberRefp->varp());
        } else {
            nodep->v3fatalSrc("Unexpected expression type in disable soft");
        }
        AstCMethodHard* const callp = new AstCMethodHard{
            nodep->fileline(),
            new AstVarRef{nodep->fileline(), VN_AS(m_genp->user2p(), NodeModule), m_genp,
                          VAccess::READWRITE},
            VCMethod::RANDOMIZER_DISABLE_SOFT,
            new AstConst{nodep->fileline(), AstConst::String{}, varName}};
        callp->dtypeSetVoid();
        return callp->makeStmt();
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
                    AstIf* const hoistIfp = new AstIf{fl, outerCondp->cloneTreePure(false),
                                                      buildDisableSoftCallStmt(exprp), nullptr};
                    hoistListp = hoistListp ? AstNode::addNext(hoistListp,
                                                               static_cast<AstNode*>(hoistIfp))
                                            : static_cast<AstNode*>(hoistIfp);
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
    explicit ConstraintExprVisitor(AstClass* classp, VMemberMap& memberMap,
                                   V3RandomizeHandleFuncs& handleFuncs,
                                   StaticReachFuncs& staticReaches, AstNode* nodep,
                                   AstBegin* inlineInitp, AstVar* genp, AstVar* randModeVarp,
                                   std::set<std::string>& writtenVars,
                                   uint32_t* uniqueConstraintIdp, V3UniqueNames& uniqueNames,
                                   AstNodeFTask* memberrefInitTaskp = nullptr,
                                   VInsertionSet<AstVar*>* sizeConstrainedArraysp = nullptr,
                                   AstNodeFTask* prepareConstrainedArraysp = nullptr)
        : m_classp{classp}
        , m_inlineInitBlockp{inlineInitp}
        , m_memberrefInitTaskp{memberrefInitTaskp}
        , m_genp{genp}
        , m_randModeVarp{randModeVarp}
        , m_memberMap{memberMap}
        , m_handleFuncs{handleFuncs}
        , m_staticReaches{staticReaches}
        , m_writtenVars{writtenVars}
        , m_sizeConstrainedArraysp{sizeConstrainedArraysp}
        , m_prepareConstrainedArraysp{prepareConstrainedArraysp}
        , m_uniqueConstraintIdp{uniqueConstraintIdp}
        , m_uniqueNames{uniqueNames} {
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
        V3Stats::addStatSum("Randomize, object selects at a random index", m_randIndexLowerings);
        V3Stats::addStatSum("Randomize, comparisons requiring an object select",
                            m_objIndexValidations);
    }
};

//######################################################################
// SMT-LIB solver back-end

class SolverSmtLowering final : public V3SolverLowering {
    // STATE
    StaticReachFuncs m_staticReaches{m_memberMap, m_uniqueNames};
    int m_distNum = 0;  // Dist bucket variable counter within a class for var naming
    std::set<std::string> m_writtenVars;  // Track write_var calls per class to avoid duplicates
    std::map<AstClass*, VInsertionSet<AstVar*>> m_sizeConstrainedArrays;  // Per-class arrays
    // Classes whose randomize() runs __VBasicRand before its final solve, see basicInClassSolve
    std::unordered_set<const AstClass*> m_basicInSolveps;
    // Of a static array whose size is constrained, the classes resizing it after their solves
    std::unordered_map<const AstVar*, std::unordered_set<const AstClass*>> m_staticSizeClassps;
    // The static arrays of other classes whose sizes the constraints of each class size
    std::unordered_map<const AstClass*, std::unordered_set<const AstVar*>> m_classSizedStatics;
    uint32_t m_uniqueConstraintId = 0;  // current ID of unique call
    AstClass* m_solveClassp = nullptr;  // Class whose solve is lowered, naming foreign statics

    // METHODS
    AstVar* getStaticRandModeVar(AstClass* const classp) {
        return m_modeVars.staticRandModeVarp(classp);
    }
    AstVar* getStaticConstraintModeVar(AstClass* const classp) {
        return m_modeVars.staticConstraintModeVarp(classp);
    }
    static AstVar* getConstraintModeVar(AstClass* const classp) {
        return RandModeVars::constraintModeVarp(classp);
    }

    // Expand unique{a,b,c} with explicit elements into pairwise != constraints.
    // Whole-array unique{arr} is left for ConstraintExprVisitor's rand_unique handling.
    // Recurses into conditional and foreach bodies, so that the pairwise
    // constraints stay under the guard they were written under.
    static void expandUniqueElementList(AstNode* itemsp) {
        for (AstNode* const itemp : VNList<AstNode>{itemsp}) {
            if (const AstConstraintIf* const ifp = VN_CAST(itemp, ConstraintIf)) {
                expandUniqueElementList(ifp->thensp());
                expandUniqueElementList(ifp->elsesp());
                continue;
            }
            if (const AstConstraintForeach* const foreachp = VN_CAST(itemp, ConstraintForeach)) {
                expandUniqueElementList(foreachp->bodyp());
                continue;
            }
            AstConstraintUnique* const uniquep = VN_CAST(itemp, ConstraintUnique);
            if (!uniquep) continue;

            std::vector<AstNodeExpr*> exprItems;
            bool hasArrayVarRef = false;
            for (AstNodeExpr* const rp : uniquep->rangespList()) {
                if (const AstVarRef* const vrp = VN_CAST(rp, VarRef)) {
                    // A container's elements are made distinct by rand_unique, not pairwise
                    const AstNodeDType* const dtypep = vrp->varp()->dtypep()->skipRefp();
                    if (VN_IS(dtypep, NodeArrayDType) || VN_IS(dtypep, QueueDType)
                        || VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, AssocArrayDType)
                        || VN_IS(dtypep, WildcardArrayDType)) {
                        hasArrayVarRef = true;
                        continue;
                    }
                }
                exprItems.push_back(rp);
            }

            if (exprItems.size() >= 2) {
                FileLine* const fl = uniquep->fileline();
                for (size_t i = 0; i < exprItems.size(); i++) {
                    for (size_t j = i + 1; j < exprItems.size(); j++) {
                        AstNodeExpr* const lhsp = exprItems[i]->cloneTree(false);
                        AstNodeExpr* const rhsp = exprItems[j]->cloneTree(false);
                        AstNeq* const neqp = new AstNeq{fl, lhsp, rhsp};
                        neqp->user1(true);
                        AstConstraintExpr* const cexprp = new AstConstraintExpr{fl, neqp};
                        uniquep->addNextHere(cexprp);
                    }
                }
                if (!hasArrayVarRef) {
                    uniquep->unlinkFrBack();
                    VL_DO_DANGLING(uniquep->deleteTree(), uniquep);
                }
            } else if (exprItems.size() == 1 && !hasArrayVarRef) {
                // A set of one element is unique whatever that element holds
                uniquep->unlinkFrBack();
                VL_DO_DANGLING(uniquep->deleteTree(), uniquep);
            }
        }
    }
    void createRandomGenerator(AstClass* const classp) {
        if (classp->user3p()) return;
        if (classp->extendsp()) {
            createRandomGenerator(classp->extendsp()->classp());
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
    AstNodeStmt* wrapIfConstraintMode(AstClass* classp, AstConstraint* const constrp,
                                      AstNodeStmt* stmtp) {
        const RandomizeMode rmode = {.asUQuad = constrp->user1()};
        AstVar* const modeVarp = constrp->isStatic() ? getStaticConstraintModeVar(classp)
                                                     : getConstraintModeVar(classp);
        return RandModeVars::wrapIfMode(rmode, modeVarp, stmtp);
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
    AstNodeStmt* implementConstraintsClearAll(FileLine* const fileline, AstVar* const genp) {
        AstCMethodHard* const clearp = new AstCMethodHard{
            fileline,
            new AstVarRef{fileline, VN_AS(genp->user2p(), NodeModule), genp, VAccess::READWRITE},
            VCMethod::RANDOMIZER_CLEARALL};
        clearp->dtypeSetVoid();
        return clearp->makeStmt();
    }
    // Get or create a size variable for a constrained dynamic/queue/assoc array.
    // Returns the size variable. Sets wasCreated=true if a new variable was made.
    AstVar* createOrGetSizeVar(AstClass* const classp, AstVar* const arrVarp, FileLine* const fl,
                               AstNodeDType* const signed32DTypep, bool& wasCreated) {
        AstVar* sizeVarp = VN_CAST(arrVarp->user4p(), Var);
        wasCreated = false;
        if (!sizeVarp) {
            sizeVarp
                = new AstVar{fl, VVarType::MEMBER, SmtUtil::sizeVarName(arrVarp), signed32DTypep};
            // The size of a static array is a static of its class, one for all the objects
            AstClass* ownerp = classp;
            if (arrVarp->lifetime().isStatic()) {
                ownerp = VN_AS(arrVarp->user2p(), Class);
                sizeVarp->lifetime(VLifetime::STATIC_EXPLICIT);
                m_staticReaches.addSizeVar(sizeVarp, arrVarp);
            }
            ownerp->addMembersp(sizeVarp);
            m_memberMap.insert(ownerp, sizeVarp);
            sizeVarp->user2p(ownerp);
            arrVarp->user4p(sizeVarp);
            wasCreated = true;
        }
        return sizeVarp;
    }
    // Build a size >= 0 constraint expression (signed int size must be non-negative).
    // Returns a new AstConstraintExpr with user1 bits set for solver visibility.
    AstConstraintExpr* createSizeGteZeroConstraint(FileLine* const fl, AstVar* const sizeVarp,
                                                   AstNodeExpr* derefFromp = nullptr) {
        AstNodeExpr* sizeNodeExprp = nullptr;
        if (derefFromp) {
            sizeNodeExprp = buildMemberRefExprp(derefFromp, sizeVarp);
        } else {
            sizeNodeExprp = new AstVarRef{fl, sizeVarp, VAccess::READ};
        }
        sizeNodeExprp->user1(true);
        AstGteS* const sizeGtep = new AstGteS{fl, sizeNodeExprp, new AstConst{fl, 0}};
        sizeGtep->user1(true);
        return new AstConstraintExpr{fl, sizeGtep};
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

    void addUpdateRandVarsBody(AstClass* const nodep, AstFunc* const randomizep) {
        UASSERT_OBJ(!nodep->hasRandVarsUpdate(), nodep, "__VupdateRandVars already exists");
        AstFunc* const updatep = new AstFunc{nodep->fileline(), "__VupdateRandVars"};
        updatep->classMethod(true);
        updatep->isVirtual(true);
        updatep->keepAlive(true);
        updatep->needsSyms(false);
        nodep->addMembersp(updatep);
        nodep->hasRandVarsUpdate(true);

        for (AstClass* classp = nodep; classp;
             classp = classp->extendsp() ? classp->extendsp()->classp() : nullptr) {
            AstNodeFTask* const newp = VN_AS(m_memberMap.findMember(classp, "new"), NodeFTask);
            addUpdateRandVarsStmts(updatep, newp->stmtsp());
        }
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

    static bool distBoundRefsRandVar(const AstNode* boundp) {
        return boundp->exists(
            [](const AstVarRef* vrefp) { return vrefp->varp()->rand().isRandomizable(); });
    }

    static bool distBoundRefsModeVar(const AstNode* boundp) {
        return boundp->exists([](const AstVarRef* vrefp) {
            if (!vrefp->varp()->rand().isRandomizable()) return false;
            const RandomizeMode rmode = {.asUQuad = vrefp->varp()->user1()};
            return rmode.usesMode;
        });
    }

    // (distExpr >= lo) && (distExpr <= hi); signed comparisons for signed vars
    static AstNodeExpr* newDistRangeMembership(AstDist* distp, const AstInsideRange* irp) {
        FileLine* const fl = distp->fileline();
        const bool isSigned = distp->exprp()->isSigned();
        AstNodeExpr* const distExprGtep = distp->exprp()->cloneTreePure(false);
        AstNodeExpr* const distExprLtep = distp->exprp()->cloneTreePure(false);
        distExprGtep->user1(true);
        distExprLtep->user1(true);
        AstNodeExpr* const gep
            = isSigned ? static_cast<AstNodeExpr*>(
                             new AstGteS{fl, distExprGtep, irp->lhsp()->cloneTreePure(false)})
                       : static_cast<AstNodeExpr*>(
                             new AstGte{fl, distExprGtep, irp->lhsp()->cloneTreePure(false)});
        AstNodeExpr* const lep
            = isSigned ? static_cast<AstNodeExpr*>(
                             new AstLteS{fl, distExprLtep, irp->rhsp()->cloneTreePure(false)})
                       : static_cast<AstNodeExpr*>(
                             new AstLte{fl, distExprLtep, irp->rhsp()->cloneTreePure(false)});
        gep->user1(true);
        lep->user1(true);
        AstNodeExpr* const andp = new AstLogAnd{fl, gep, lep};
        andp->user1(true);
        return andp;
    }

    struct DistBucket final {
        AstNodeExpr* rangep;  // A single value or an InsideRange
        AstNodeExpr* weightExprp;  // Effective 64-bit weight (range weight scaled by size)
    };

    // Non-zero-weight buckets with each weight extended to 64 bits.
    std::vector<DistBucket> collectDistBuckets(AstDist* const distp) {
        FileLine* const fl = distp->fileline();
        std::vector<DistBucket> buckets;
        for (AstDistItem* const ditemp : distp->itemspList()) {
            if (const AstConst* const constp = VN_CAST(ditemp->weightp(), Const)) {
                if (constp->toUQuad() == 0) continue;
            }
            AstNodeExpr* weightExprp
                = new AstExtend{fl, ditemp->weightp()->cloneTreePure(false), 64};
            // := on a range weights every element, so scale by the range size.
            if (!ditemp->isWhole()) {
                if (const AstInsideRange* const irp = VN_CAST(ditemp->rangep(), InsideRange)) {
                    const AstConst* const lop = VN_CAST(irp->lhsp(), Const);
                    const AstConst* const hip = VN_CAST(irp->rhsp(), Const);
                    AstNodeExpr* rangeSizep;
                    if (lop && hip) {
                        const uint64_t rangeSize = hip->toUQuad() - lop->toUQuad() + 1;
                        rangeSizep = new AstConst{fl, AstConst::Unsized64{}, rangeSize};
                    } else {
                        rangeSizep = new AstAdd{
                            fl, new AstConst{fl, AstConst::Unsized64{}, 1},
                            new AstSub{fl,
                                       new AstExtend{fl, irp->rhsp()->cloneTreePure(false), 64},
                                       new AstExtend{fl, irp->lhsp()->cloneTreePure(false), 64}}};
                    }
                    weightExprp = new AstMul{fl, weightExprp, rangeSizep};
                }
            }
            buckets.push_back({ditemp->rangep(), weightExprp});
        }
        return buckets;
    }

    // Membership test for one bucket: a range comparison or an equality.
    static AstNodeExpr* newDistMembershipTerm(AstDist* distp, AstNodeExpr* rangep) {
        if (const AstInsideRange* const irp = VN_CAST(rangep, InsideRange)) {
            return newDistRangeMembership(distp, irp);
        }
        FileLine* const fl = distp->fileline();
        AstNodeExpr* const eqExprp = distp->exprp()->cloneTreePure(false);
        eqExprp->user1(true);
        AstNodeExpr* const eqp = new AstEq{fl, eqExprp, rangep->cloneTreePure(false)};
        eqp->user1(true);
        return eqp;
    }

    // Hard constraint that the dist value stays inside the union of its ranges
    // (IEEE 1800-2023 18.5.3: values outside the set must never appear).
    AstConstraintExpr* buildDistMembership(AstDist* distp,
                                           const std::vector<DistBucket>& buckets) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* unionExprp = nullptr;
        for (const auto& bucket : buckets) {
            AstNodeExpr* const memberp = newDistMembershipTerm(distp, bucket.rangep);
            if (!unionExprp) {
                unionExprp = memberp;
            } else {
                unionExprp = new AstLogOr{fl, memberp, unionExprp};
                unionExprp->user1(true);
            }
        }
        return new AstConstraintExpr{fl, unionExprp};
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
        if (!varp->rand().isRandomizable()) {
            return new AstConst{fl, AstConst::BitTrue{}, ownerLevel};
        }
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

    // Membership union of the dist set, with runtime-zero weights excluded.
    AstConstraintExpr* buildFrozenMembership(AstDist* distp,
                                             const std::vector<DistBucket>& buckets) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* unionExprp = nullptr;
        for (const auto& bucket : buckets) {
            AstNodeExpr* termp = newDistMembershipTerm(distp, bucket.rangep);
            // A weight that is zero only at runtime excludes the bucket's values too.
            const bool runtimeWeight
                = bucket.weightExprp->exists([](const AstNodeVarRef*) { return true; });
            if (runtimeWeight) {
                AstNeq* const nzp = new AstNeq{fl, bucket.weightExprp->cloneTreePure(false),
                                               new AstConst{fl, AstConst::Unsized64{}, 0}};
                nzp->user1(true);
                termp = new AstLogAnd{fl, termp, nzp};
                termp->user1(true);
            }
            if (unionExprp) {
                unionExprp = new AstLogOr{fl, unionExprp, termp};
                unionExprp->user1(true);
            } else {
                unionExprp = termp;
            }
        }
        return new AstConstraintExpr{fl, unionExprp};
    }

    // Weighted chain while the dist value can still be freshly drawn, membership
    // once it is frozen; membership only when it can never be re-drawn.
    AstNodeConstraintItem* gateFrozenDist(AstNodeConstraintItem* chainp, AstDist* distp,
                                          const std::vector<DistBucket>& buckets,
                                          AstVar* randModeVarp) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* gatep = newDistGate(distp->exprp(), randModeVarp, fl);
        if (VN_IS(gatep, Const)) {
            const bool drawable = !VN_AS(gatep, Const)->isZero();
            VL_DO_DANGLING(pushDeletep(gatep), gatep);
            if (drawable) return chainp;
            VL_DO_DANGLING(pushDeletep(chainp), chainp);
            return buildFrozenMembership(distp, buckets);
        }
        // A constraint 'if' condition is boolean, and the gate may be a wider mode word
        return new AstConstraintIf{fl, new AstRedOr{fl, gatep}, chainp,
                                   buildFrozenMembership(distp, buckets)};
    }

    AstNodeExpr* newUniformRangePick(AstDist* distp, const AstInsideRange* irp) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* const distExprCopyp = distp->exprp()->cloneTreePure(false);
        distExprCopyp->user1(true);
        const int distWidth = distp->exprp()->width();
        const AstConst* const lopCp = VN_CAST(irp->lhsp(), Const);
        const AstConst* const hipCp = VN_CAST(irp->rhsp(), Const);
        AstNodeExpr* rangeSzp;
        if (lopCp && hipCp) {
            const uint64_t rsz = hipCp->toUQuad() - lopCp->toUQuad() + 1;
            rangeSzp = new AstConst{fl, AstConst::Unsized64{}, rsz};
        } else {
            const bool isSigned = irp->lhsp()->isSigned();
            AstNodeExpr* const lo64p
                = isSigned ? static_cast<AstNodeExpr*>(
                                 new AstExtendS{fl, irp->lhsp()->cloneTreePure(false), 64})
                           : static_cast<AstNodeExpr*>(
                                 new AstExtend{fl, irp->lhsp()->cloneTreePure(false), 64});
            AstNodeExpr* const hi64p
                = isSigned ? static_cast<AstNodeExpr*>(
                                 new AstExtendS{fl, irp->rhsp()->cloneTreePure(false), 64})
                           : static_cast<AstNodeExpr*>(
                                 new AstExtend{fl, irp->rhsp()->cloneTreePure(false), 64});
            rangeSzp = new AstAdd{fl, new AstConst{fl, AstConst::Unsized64{}, 1ULL},
                                  new AstSub{fl, hi64p, lo64p}};
        }
        AstNodeExpr* const rand64p = new AstRand{fl, nullptr, false};
        rand64p->dtypeSetUInt64();
        AstNodeExpr* const offsetp
            = new AstCCast{fl, new AstModDiv{fl, rand64p, rangeSzp}, distWidth};
        AstNodeExpr* const valuep = new AstAdd{fl, irp->lhsp()->cloneTreePure(false), offsetp};
        AstNodeExpr* const eqp = new AstEq{fl, distExprCopyp, valuep};
        eqp->user1(true);
        return eqp;
    }

    // Soft weighted bucket chain: select a bucket by bucketVar against cumulative weights.
    AstConstraintExpr* buildWeightedBucketChain(AstDist* distp,
                                                const std::vector<DistBucket>& buckets,
                                                AstVar* bucketVarp,
                                                const std::vector<AstNodeExpr*>& cumSums) {
        FileLine* const fl = distp->fileline();
        AstNodeExpr* chainp = nullptr;
        for (int i = static_cast<int>(buckets.size()) - 1; i >= 0; --i) {
            AstNodeExpr* constraintExprp;
            const AstInsideRange* const irp = VN_CAST(buckets[i].rangep, InsideRange);
            if (irp && (distBoundRefsRandVar(irp->lhsp()) || distBoundRefsRandVar(irp->rhsp()))) {
                constraintExprp = newDistRangeMembership(distp, irp);
            } else if (irp) {
                constraintExprp = newUniformRangePick(distp, irp);
            } else {
                AstNodeExpr* const distExprCopyp = distp->exprp()->cloneTreePure(false);
                distExprCopyp->user1(true);
                constraintExprp
                    = new AstEq{fl, distExprCopyp, buckets[i].rangep->cloneTreePure(false)};
                constraintExprp->user1(true);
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
        return chainExprp;
    }

    // Replace AstDist with weighted bucket selection via AstConstraintIf chain.
    // Supports both constant and variable weight expressions.
    void lowerDistConstraints(AstTask* taskp, AstNodeConstraintItem* constrItemsp,
                              AstVar* randModeVarp, AstConstraintForeach* foreachp = nullptr) {
        // When inside a foreach, bucket preamble stmts are stored in foreachp->user3p()
        // (as a linked list) so visit(AstConstraintForeach*) can inject them into the
        // real AstForeach body. Outside a foreach, they go directly into taskp. The
        // variables are always declared in taskp, assigned before use in each iteration.
        AstNodeStmt* foreachTailp = nullptr;
        auto addStmt = [&](AstNodeStmt* nodep) {
            if (foreachp) {
                if (!foreachTailp) {
                    foreachp->user3p(nodep);
                    foreachTailp = nodep;
                } else {
                    foreachTailp->addNext(nodep);
                    foreachTailp = nodep;
                }
            } else {
                taskp->addStmtsp(nodep);
            }
        };

        for (AstNodeConstraintItem* const itemp : VNList<AstNodeConstraintItem>{constrItemsp}) {
            // dist can appear inside an if/else or foreach constraint.
            if (AstConstraintIf* const cifp = VN_CAST(itemp, ConstraintIf)) {
                lowerDistConstraints(taskp, cifp->thensp(), randModeVarp, foreachp);
                if (cifp->elsesp()) {
                    lowerDistConstraints(taskp, cifp->elsesp(), randModeVarp, foreachp);
                }
                continue;
            }
            if (AstConstraintForeach* const cfep = VN_CAST(itemp, ConstraintForeach)) {
                lowerDistConstraints(taskp, cfep->bodyp(), randModeVarp, cfep);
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
                if (VN_IS(chainEndp, Dist)) {
                    AstConstraintIf* const liftedp = liftLogIfChainToConstraintIf(topLogIfp);
                    constrExprp->replaceWith(liftedp);
                    VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
                    lowerDistConstraints(taskp, liftedp->thensp(), randModeVarp, foreachp);
                    continue;
                }
            }

            AstDist* const distp = VN_CAST(constrExprp->exprp(), Dist);
            if (!distp) continue;

            FileLine* const fl = distp->fileline();

            std::vector<DistBucket> buckets = collectDistBuckets(distp);

            if (buckets.empty()) {
                // All weights are zero: dist is vacuously true (unconstrained)
                AstConstraintExpr* const truep
                    = new AstConstraintExpr{fl, new AstConst{fl, AstConst::BitTrue{}}};
                constrExprp->replaceWith(truep);
                VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
                continue;
            }

            AstConstraintExpr* const membershipp = buildDistMembership(distp, buckets);

            // Build totalWeight expression: w[0] + w[1] + ... + w[N-1]
            AstNodeExpr* totalWeightExprp = nullptr;
            for (auto& bucket : buckets) {
                if (!totalWeightExprp) {
                    totalWeightExprp = bucket.weightExprp->cloneTreePure(false);
                } else {
                    totalWeightExprp = new AstAdd{fl, totalWeightExprp,
                                                  bucket.weightExprp->cloneTreePure(false)};
                    totalWeightExprp->dtypeSetUInt64();
                }
            }

            // Store totalWeight in temp var (evaluated once, used twice)
            const int distId = m_distNum++;
            const std::string totalName = "__Vdist_total" + cvtToStr(distId);
            AstVar* const totalVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, totalName, taskp->findUInt64DType()};
            totalVarp->noSubst(true);
            totalVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            totalVarp->funcLocal(true);
            totalVarp->isInternal(true);
            taskp->addDeclsp(totalVarp);
            addStmt(
                new AstAssign{fl, new AstVarRef{fl, totalVarp, VAccess::WRITE}, totalWeightExprp});

            // bucketVar = (rand64() % totalWeight) + 1
            const std::string bucketName = "__Vdist_bucket" + cvtToStr(distId);
            AstVar* const bucketVarp
                = new AstVar{fl, VVarType::BLOCKTEMP, bucketName, taskp->findUInt64DType()};
            bucketVarp->noSubst(true);
            bucketVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            bucketVarp->funcLocal(true);
            bucketVarp->isInternal(true);
            taskp->addDeclsp(bucketVarp);

            AstNodeExpr* const randp = new AstRand{fl, nullptr, false};
            randp->dtypeSetUInt64();
            addStmt(new AstAssign{
                fl, new AstVarRef{fl, bucketVarp, VAccess::WRITE},
                new AstAdd{
                    fl, new AstConst{fl, AstConst::Unsized64{}, 1},
                    new AstModDiv{fl, randp, new AstVarRef{fl, totalVarp, VAccess::READ}}}});

            // Build cumulative sum expressions forward: cumSum[i] = w[0]+...+w[i]
            std::vector<AstNodeExpr*> cumSums;
            AstNodeExpr* runningSump = nullptr;
            for (size_t i = 0; i < buckets.size(); ++i) {
                if (!runningSump) {
                    runningSump = buckets[i].weightExprp->cloneTreePure(false);
                } else {
                    runningSump = new AstAdd{fl, runningSump,
                                             buckets[i].weightExprp->cloneTreePure(false)};
                    runningSump->dtypeSetUInt64();
                }
                cumSums.push_back(runningSump->cloneTreePure(true));
            }

            AstNodeConstraintItem* chainp
                = buildWeightedBucketChain(distp, buckets, bucketVarp, cumSums);

            chainp = gateFrozenDist(chainp, distp, buckets, randModeVarp);

            constrExprp->replaceWith(chainp);
            VL_DO_DANGLING(pushDeletep(constrExprp), constrExprp);
            // Hard membership precedes the soft bucket chain in the constraint list.
            chainp->addHereThisAsNext(membershipp);

            // Clean up nodes used only as clone templates (never inserted into tree)
            for (auto& bucket : buckets) {
                VL_DO_DANGLING(pushDeletep(bucket.weightExprp), bucket.weightExprp);
            }
            VL_DO_DANGLING(pushDeletep(runningSump), runningSump);
            // Last cumSum is unused (last bucket is unconditional default)
            pushDeletep(cumSums.back());
        }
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

    // Statement keeping the registration of static array arrVarp of another class than the one
    // whose solve is lowered disabled while the object reaches no object of its class (IEEE
    // 1800-2023 18.4), as where it is registered first; nullptr if it is not such an array. The
    // generator is genp, of genModp unless a local.
    AstNodeStmt* newForeignArrayDisablep(FileLine* fl, AstNodeModule* genModp, AstVar* genp,
                                         AstVar* arrVarp) {
        if (!SmtUtil::isForeignStatic(m_solveClassp, arrVarp)) return nullptr;
        AstVarRef* const genRefp = genModp ? new AstVarRef{fl, genModp, genp, VAccess::READWRITE}
                                           : new AstVarRef{fl, genp, VAccess::READWRITE};
        AstCMethodHard* const enablep
            = new AstCMethodHard{fl, genRefp, VCMethod::RANDOMIZER_CLEAR_VAR_DISABLED};
        enablep->dtypeSetVoid();
        AstSFormatF* const namep
            = new AstSFormatF{fl, SmtUtil::foreignStaticName(arrVarp), false, nullptr};
        namep->dtypeSetString();
        enablep->addPinsp(namep);
        AstCMethodHard* const disablep = enablep->cloneTree(false);
        disablep->method(VCMethod::RANDOMIZER_SET_VAR_DISABLED);
        AstClass* const arrClassp = VN_AS(arrVarp->user2p(), Class);
        return new AstIf{fl, m_staticReaches.newCallp(fl, m_solveClassp, arrClassp),
                         enablep->makeStmt(), disablep->makeStmt()};
    }
    // Add write_var calls for each array element after resizing it with array-size constraint
    void addArrayElemRefresh(FileLine* const fl, AstVar* const arrVarp, AstFunc* const randomizep,
                             AstVar* const genp) {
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

        AstNodeModule* const classp = VN_AS(arrVarp->user2p(), NodeModule);
        AstVarRef* const varRefp = new AstVarRef{fl, classp, arrVarp, VAccess::WRITE};
        varRefp->classOrPackagep(classp);
        methodp->addPinsp(varRefp);

        const size_t width = SmtUtil::arrayElementDTypep(arrVarp->dtypep())->width();

        methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, width});
        const std::string name = SmtUtil::solverVarName(m_solveClassp, arrVarp);
        AstNodeExpr* const varnamep
            = new AstCExpr{fl, AstCExpr::Pure{}, "\"" + name + "\"", arrVarp->width()};
        varnamep->dtypep(arrVarp->dtypep());
        methodp->addPinsp(varnamep);
        methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, unpackedDims});
        const RandomizeMode rmode = {.asUQuad = arrVarp->user1()};
        if (rmode.usesMode) {
            methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, rmode.index});
        }

        randomizep->addStmtsp(methodp->makeStmt());
        if (AstNodeStmt* const disablep = newForeignArrayDisablep(fl, genModp, genp, arrVarp)) {
            randomizep->addStmtsp(disablep);
        }
    }

    AstNodeStmt* newPinSizeVariable(FileLine* const fl, AstVar* const arrVarp,
                                    AstVar* const genp) {
        AstNodeModule* const genModp = VN_AS(genp->user2p(), NodeModule);
        AstVar* const sizeVarp = VN_AS(arrVarp->user4p(), Var);
        AstCMethodHard* const pinp
            = new AstCMethodHard{fl, new AstVarRef{fl, genModp, genp, VAccess::READWRITE},
                                 VCMethod::RANDOMIZER_PIN_VAR};
        pinp->dtypeSetVoid();
        const std::string name = SmtUtil::solverVarName(m_solveClassp, sizeVarp);
        AstCExpr* const namep = new AstCExpr{fl, AstCExpr::Pure{}, "\"" + name + "\""};
        namep->dtypeSetUInt32();
        pinp->addPinsp(namep);
        pinp->addPinsp(
            new AstConst{fl, AstConst::Unsized64{}, static_cast<uint64_t>(sizeVarp->width())});
        // sizeVarp may live in a base class when the constrained array is inherited; route the
        // reference through its declaring class so V3Scope can resolve it.
        AstVarRef* const sizeVarRefp = new AstVarRef{fl, sizeVarp, VAccess::READ};
        sizeVarRefp->classOrPackagep(VN_AS(sizeVarp->user2p(), NodeModule));
        pinp->addPinsp(sizeVarRefp);
        return pinp->makeStmt();
    }

    void addFrozenSizePin(FileLine* const fl, AstVar* const arrVarp, AstFunc* const randomizep,
                          AstVar* const genp, AstVar* const randModeVarp) {
        const RandomizeMode rmode = {.asUQuad = arrVarp->user1()};
        if (!rmode.usesMode) return;
        AstVar* const sizeVarp = VN_AS(arrVarp->user4p(), Var);
        AstNodeModule* const arrClassp = VN_AS(arrVarp->user2p(), NodeModule);
        AstNodeModule* const sizeClassp = VN_AS(sizeVarp->user2p(), NodeModule);
        AstVarRef* const sizeWritep = new AstVarRef{fl, sizeClassp, sizeVarp, VAccess::WRITE};
        const VCMethod sizeMethod = VN_IS(arrVarp->dtypep()->skipRefp(), AssocArrayDType)
                                        ? VCMethod::ASSOC_SIZE
                                        : VCMethod::DYN_SIZE;
        AstCMethodHard* const currentSizep = new AstCMethodHard{
            fl, new AstVarRef{fl, arrClassp, arrVarp, VAccess::READ}, sizeMethod};
        currentSizep->dtypep(sizeVarp->dtypep());
        randomizep->addStmtsp(new AstAssign{fl, sizeWritep, currentSizep});
        AstNodeExpr* const modep = newModeBitRead(arrVarp, nullptr, randModeVarp, fl);
        randomizep->addStmtsp(
            new AstIf{fl, new AstLogNot{fl, modep}, newPinSizeVariable(fl, arrVarp, genp)});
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

    static void copyVariableRegistrations(AstFunc* const sourcep, AstFunc* const targetp) {
        for (AstNodeStmt* const stmtp : sourcep->stmtspList()) {
            bool hasRegistration = false;
            bool foundClearConstraints = false;
            // stmtp is possibly begin containing a few statements
            stmtp->foreach([&](AstCMethodHard* methodp) {
                if (methodp->method() == VCMethod::RANDOMIZER_WRITE_VAR
                    || methodp->method() == VCMethod::RANDOMIZER_MARK_RANDC) {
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

    static AstCExpr* newSolverCallp(AstVar* const genp) {
        AstCExpr* const callp = new AstCExpr{genp->fileline()};
        callp->dtypeSetBit();
        callp->add(new AstVarRef{genp->fileline(), VN_CAST(genp->user2p(), NodeModule), genp,
                                 VAccess::READWRITE});
        callp->add(".next(__Vm_rng)");
        return callp;
    }

    // Copy the arrays the size phase of randomizep resizes, returning the statements assigning
    // them back, for a final solve that fails (IEEE 1800-2023 18.6.3)
    AstNodeStmt* newResizeUndop(AstFunc* const randomizep, const AstClass* const classp,
                                const VInsertionSet<AstVar*>& arrayps) {
        AstNodeStmt* undosp = nullptr;
        for (AstVar* const arrVarp : arrayps) {
            // Arrays of member objects are not resized by the size phase
            if (!AstClass::isClassExtendedFrom(classp, VN_CAST(arrVarp->user2p(), Class)))
                continue;
            if (!VN_IS(arrVarp->dtypep()->skipRefp(), DynArrayDType)
                && !VN_IS(arrVarp->dtypep()->skipRefp(), QueueDType)) {
                continue;
            }
            FileLine* const fl = arrVarp->fileline();
            AstNodeModule* const arrClassp = VN_AS(arrVarp->user2p(), NodeModule);
            const auto newArrayRefp = [&](VAccess access) {
                AstVarRef* const refp = new AstVarRef{fl, arrClassp, arrVarp, access};
                refp->classOrPackagep(arrClassp);
                return refp;
            };
            AstVar* const savedp = new AstVar{fl, VVarType::BLOCKTEMP,
                                              m_uniqueNames.get("__Vresized"), arrVarp->dtypep()};
            savedp->funcLocal(true);
            savedp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            randomizep->addDeclsp(savedp);
            randomizep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, savedp, VAccess::WRITE},
                                                newArrayRefp(VAccess::READ)});
            undosp = AstNode::addNext(undosp,
                                      new AstAssign{fl, newArrayRefp(VAccess::WRITE),
                                                    new AstVarRef{fl, savedp, VAccess::READ}});
        }
        return undosp;
    }
    AstVar* addSizeSolvep(AstFunc* const randomizep, AstVar* const genp,
                          AstVar* const randModeVarp,
                          const VInsertionSet<AstVar*>& sizeArrayVars) {
        FileLine* const fl = randomizep->fileline();
        AstVar* const sizeOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vsize_ok",
                                              randomizep->findBasicDType(VBasicDTypeKwd::BIT)};
        sizeOkVarp->funcLocal(true);
        randomizep->addDeclsp(sizeOkVarp);
        // A disabled array keeps its current size. Pin its size proxy before solving so
        // an incompatible size constraint fails instead of resizing the frozen array.
        for (AstVar* const arrVarp : sizeArrayVars) {
            addFrozenSizePin(fl, arrVarp, randomizep, genp, randModeVarp);
        }
        randomizep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, sizeOkVarp, VAccess::WRITE},
                                            newSolverCallp(genp)});
        return sizeOkVarp;
    }

    // Rebuild constraints after resize
    void addConstraintRebuild(AstFunc* const randomizep, AstVar* const setupGenp,
                              AstVar* const solveGenp, const VInsertionSet<AstVar*>& sizeArrayVars,
                              AstNodeStmt* const setupStmtsp) {
        FileLine* const fl = randomizep->fileline();
        for (AstVar* const arrVarp : sizeArrayVars) {
            addArrayElemRefresh(fl, arrVarp, randomizep, setupGenp);
        }
        randomizep->addStmtsp(implementConstraintsClear(fl, setupGenp));
        randomizep->addStmtsp(setupStmtsp);
        for (AstVar* const arrVarp : sizeArrayVars) {
            randomizep->addStmtsp(newPinSizeVariable(fl, arrVarp, solveGenp));
        }
    }

public:
    // CONSTRUCTORS
    SolverSmtLowering(VMemberMap& memberMap, V3RandomizeHandleFuncs& handleFuncs,
                      V3UniqueNames& uniqueNames, const RandModeVars& modeVars, VNDeleter& deleter,
                      const ClonedConstraints& clonedConstraints)
        : V3SolverLowering{memberMap, handleFuncs, uniqueNames,
                           modeVars,  deleter,     clonedConstraints} {}
    ~SolverSmtLowering() override = default;

    // V3SolverLowering
    void prepareClass(AstClass* classp) override { createRandomGenerator(classp); }
    void finish() override { m_staticReaches.makeBodies(); }
    void startClass(AstClass* classp) override {
        m_staticReaches.addClass(classp);
        m_writtenVars.clear();  // Each class has its own set of written variables
    }
    void lowerConstraintMethod(AstNodeModule* modp, AstConstraint* constrp,
                               AstCMethodHard* nodep) override {
        // Replace '.size()' of a constrained array with a solver size variable
        FileLine* const fl = nodep->fileline();
        if (nodep->fromp()->user1() && !SmtUtil::isSolveBeforeItem(nodep)
            && (nodep->method() == VCMethod::ASSOC_SIZE
                || nodep->method() == VCMethod::DYN_SIZE)) {
            AstClass* const classp = VN_AS(modp, Class);
            AstVarRef* const queueVarRefp = VN_CAST(nodep->fromp(), VarRef);
            if (!queueVarRefp) {
                // Warning from ConstraintExprVisitor will be thrown
                return;
            }
            AstVar* const queueVarp = queueVarRefp->varp();
            bool wasCreated = false;
            AstVar* const sizeVarp
                = createOrGetSizeVar(classp, queueVarp, fl, nodep->findIntDType(), wasCreated);
            if (SmtUtil::isForeignStatic(classp, queueVarp)) {
                m_classSizedStatics[classp].emplace(queueVarp);
            }
            // A static array, one for all the objects, is resized by each class solving its size
            const bool newStaticSizer = queueVarp->lifetime().isStatic()
                                        && m_staticSizeClassps[queueVarp].emplace(classp).second;
            if (wasCreated || newStaticSizer) {
                // Associative arrays have no resize(); only generate resize
                // for dynamic arrays and queues
                if (!VN_IS(queueVarp->dtypep()->skipRefp(), AssocArrayDType)) {
                    AstTask* resizerTaskp = VN_AS(constrp->user3p(), Task);
                    if (!resizerTaskp) {
                        resizerTaskp = newResizeConstrainedArrayTask(classp, constrp->name());
                        constrp->user3p(resizerTaskp);
                    }
                    AstVarRef* const sizeVarRefp = new AstVarRef{
                        fl, VN_AS(sizeVarp->user2p(), NodeModule), sizeVarp, VAccess::READ};
                    AstCMethodHard* const resizep = new AstCMethodHard{
                        fl, nodep->fromp()->unlinkFrBack(), VCMethod::DYN_RESIZE, sizeVarRefp};
                    resizep->dtypep(nodep->findVoidDType());
                    AstNodeStmt* resizeStmtp = new AstStmtExpr{fl, resizep};
                    // A static array of another class keeps its size while the object reaches
                    // no object of that class (IEEE 1800-2023 18.4)
                    if (SmtUtil::isForeignStatic(classp, queueVarp)) {
                        resizeStmtp = new AstIf{fl,
                                                m_staticReaches.newCallp(
                                                    fl, classp, VN_AS(queueVarp->user2p(), Class)),
                                                resizeStmtp};
                    }
                    resizerTaskp->addStmtsp(resizeStmtp);
                }

                // Since size variable is signed int, we need additional constraint
                // to make sure it is always >= 0.
                constrp->addItemsp(createSizeGteZeroConstraint(fl, sizeVarp));
            }
            AstVarRef* const sizeVarRefp = new AstVarRef{fl, VN_AS(sizeVarp->user2p(), NodeModule),
                                                         sizeVarp, VAccess::READ};
            sizeVarRefp->user1(true);
            nodep->replaceWith(sizeVarRefp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
        }
    }
    // The arrays of arrVarps but the static arrays of other classes that neither a constraint of
    // classp or of a class it extends nor, if given, a with-block (withSizedps) sizes
    VInsertionSet<AstVar*> sizedHere(const AstClass* classp,
                                     const VInsertionSet<AstVar*>& arrVarps,
                                     const std::unordered_set<const AstVar*>* withSizedps) const {
        VInsertionSet<AstVar*> keptps;
        for (AstVar* const arrVarp : arrVarps) {
            bool sized = !SmtUtil::isForeignStatic(classp, arrVarp)
                         || (withSizedps && withSizedps->count(arrVarp));
            for (const AstClass* cp = classp; cp && !sized;
                 cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
                const auto it = m_classSizedStatics.find(cp);
                sized = it != m_classSizedStatics.end() && it->second.count(arrVarp);
            }
            if (sized) keptps.insert(arrVarp);
        }
        return keptps;
    }
    // Whether arrVarps has a static array of a class other than classp
    static bool sizesForeignStatic(const AstClass* classp,
                                   const VInsertionSet<AstVar*>& arrVarps) {
        return std::any_of(arrVarps.begin(), arrVarps.end(), [&](const AstVar* arrVarp) {
            return SmtUtil::isForeignStatic(classp, arrVarp);
        });
    }
    AstNodeExpr* lowerClassRandomize(AstClass* nodep, AstFunc* randomizep,
                                     AstVar* randModeVarp) override {
        VL_RESTORER(m_solveClassp);
        m_solveClassp = nodep;
        m_distNum = 0;
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* beginValp = nullptr;
        AstVar* genp = SmtUtil::getRandomGenerator(nodep);
        if (genp) {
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
                    resizeAllTaskp->addStmtsp(resizeTaskRefp->makeStmt());
                }

                if (constrp->itemsp()) expandUniqueElementList(constrp->itemsp());
                if (constrp->itemsp()) {
                    lowerDistConstraints(taskp, constrp->itemsp(), randModeVarp);
                }
                VInsertionSet<AstVar*>& sizeArrays = m_sizeConstrainedArrays[classp];
                if (constrp->itemsp()) {
                    AstBegin* const holderp = SmtUtil::newItemsHolderp(
                        constrp->fileline(), constrp->itemsp()->unlinkFrBackWithNext());
                    AstNodeStmt* stmtsp = wrapIfConstraintMode(nodep, constrp, holderp);
                    // The constraints of objects of null handles are not solved (IEEE 1800-2023
                    // 18.4, 18.5.8)
                    const auto cloneIt = m_clonedConstraints.find(constrp);
                    if (cloneIt != m_clonedConstraints.end()) {
                        if (AstNodeExpr* const activep = newPathNonNullp(cloneIt->second)) {
                            stmtsp = new AstIf{constrp->fileline(), activep, stmtsp};
                        }
                    }
                    taskp->addStmtsp(stmtsp);
                    ConstraintExprVisitor{classp,
                                          m_memberMap,
                                          m_handleFuncs,
                                          m_staticReaches,
                                          holderp->declsp(),
                                          nullptr,
                                          genp,
                                          randModeVarp,
                                          m_writtenVars,
                                          &m_uniqueConstraintId,
                                          m_uniqueNames,
                                          randomizep,
                                          &sizeArrays,
                                          prepareArraysTaskp};
                    SmtUtil::replaceWithLowered(holderp);
                }
            });
            // A static array of another class is resized here only where a constraint of this
            // class or of a class it extends sizes it: else its size variable is of the
            // constraints of another class, which this solve does not register
            const auto sizedIt = m_sizeConstrainedArrays.find(nodep);
            if (sizedIt != m_sizeConstrainedArrays.end()) {
                sizedIt->second = sizedHere(nodep, sizedIt->second, nullptr);
            }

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
            }
            // For derived classes: clone write_var calls from parent's randomize()
            // and save every array that has is size-constrained array to generate
            // array element refresh later
            VInsertionSet<AstVar*> sizeArrayVars;
            if (nodep->extendsp()) {
                AstClass* parentClassp = nodep->extendsp()->classp();
                collectSizeConstrainedArrays(parentClassp, sizeArrayVars);
                while (parentClassp) {
                    AstFunc* const parentRandomizep
                        = VN_CAST(m_memberMap.findMember(parentClassp, "randomize"), Func);
                    if (parentRandomizep) copyVariableRegistrations(parentRandomizep, randomizep);
                    parentClassp
                        = parentClassp->extendsp() ? parentClassp->extendsp()->classp() : nullptr;
                }
            }
            randomizep->addStmtsp(implementConstraintsClear(fl, genp));

            const auto sizeArraysIt = m_sizeConstrainedArrays.find(nodep);
            if (sizeArraysIt != m_sizeConstrainedArrays.end()) {
                for (AstVar* const arrVarp : sizeArraysIt->second) sizeArrayVars.insert(arrVarp);
            }
            AstTask* const setupAllTaskp
                = SmtUtil::getCreateConstraintSetupFunc(nodep, m_memberMap);
            if (!sizeArrayVars.empty() && prepareArraysTaskp->stmtsp()) {
                AstNodeStmt* const preparep = (new AstTaskRef{fl, prepareArraysTaskp})->makeStmt();
                // A size-constrained array always has a preceding write_var registration.
                for (AstNode* const stmtp : randomizep->stmtspList()) {  // LCOV_EXCL_BR_LINE
                    bool writesArray = false;
                    stmtp->foreach([&](AstCMethodHard* methodp) {
                        writesArray |= methodp->method() == VCMethod::RANDOMIZER_WRITE_VAR;
                    });
                    if (!writesArray) continue;
                    stmtp->addHereThisAsNext(preparep);
                    break;
                }
            }
            AstTaskRef* const setupTaskRefp = new AstTaskRef{fl, setupAllTaskp};
            randomizep->addStmtsp(setupTaskRefp->makeStmt());

            if (!sizeArrayVars.empty()) {
                // Basic randomization of the objects, after the solves of a size phase, would
                // randomize again a static array of another class the solves solve, through an
                // object of its class held, or a member of a rand member object only the
                // holder's constraints constrain. So where a size phase solves such an array, it
                // runs after the resize and before the final solve, which has the last word.
                const bool basicInSolve = sizesForeignStatic(nodep, sizeArrayVars);
                // Before the first solve, which writes the solution
                AstNodeStmt* const undosp = newResizeUndop(randomizep, nodep, sizeArrayVars);
                AstVar* const sizeOkVarp
                    = addSizeSolvep(randomizep, genp, randModeVarp, sizeArrayVars);
                if (AstTask* const resizeAllTaskp
                    = VN_AS(m_memberMap.findMember(nodep, "__Vresize_constrained_arrays"), Task)) {
                    randomizep->addStmtsp(
                        new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                  (new AstTaskRef{fl, resizeAllTaskp})->makeStmt(), nullptr});
                }
                if (basicInSolve) {
                    m_basicInSolveps.emplace(nodep);
                    AstFunc* const basicRandomizep = V3Randomize::newRandomizeFunc(
                        m_memberMap, nodep, BASIC_RANDOMIZE_FUNC_NAME);
                    randomizep->addStmtsp(
                        new AstAssign{fl, new AstVarRef{fl, randomizep->fvarp(), VAccess::WRITE},
                                      new AstFuncRef{fl, basicRandomizep}});
                }
                addConstraintRebuild(randomizep, genp, genp, sizeArrayVars,
                                     (new AstTaskRef{fl, setupAllTaskp})->makeStmt());

                AstVar* const finalOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfinal_ok",
                                                       nodep->findBasicDType(VBasicDTypeKwd::BIT)};
                finalOkVarp->funcLocal(true);
                randomizep->addDeclsp(finalOkVarp);
                randomizep->addStmtsp(new AstAssign{
                    fl, new AstVarRef{fl, finalOkVarp, VAccess::WRITE}, newSolverCallp(genp)});
                if (undosp) {
                    randomizep->addStmtsp(new AstIf{
                        fl, new AstLogNot{fl, new AstVarRef{fl, finalOkVarp, VAccess::READ}},
                        undosp});
                }

                beginValp = new AstAnd{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ},
                                       new AstVarRef{fl, finalOkVarp, VAccess::READ}};
                if (basicInSolve) {
                    beginValp = new AstAnd{
                        fl, new AstVarRef{fl, randomizep->fvarp(), VAccess::READ}, beginValp};
                }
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

        addUpdateRandVarsBody(nodep, randomizep);
        return beginValp;
    }
    bool basicInClassSolve(AstClass* nodep) override { return m_basicInSolveps.count(nodep); }
    void addAfterClassSolve(AstClass* nodep, AstFunc* randomizep) override {
        const auto sizeArraysIt = m_sizeConstrainedArrays.find(nodep);
        const bool needsSizePhase
            = sizeArraysIt != m_sizeConstrainedArrays.end() && !sizeArraysIt->second.empty();
        // Size-only resize fallback (no element constraint, so no two-pass phase).
        // Must run after the solver .next() that sets the size variable.
        if (needsSizePhase) return;
        if (AstTask* const resizeAllTaskp
            = VN_AS(m_memberMap.findMember(nodep, "__Vresize_constrained_arrays"), Task)) {
            AstTaskRef* const resizeTaskRefp = new AstTaskRef{nodep->fileline(), resizeAllTaskp};
            randomizep->addStmtsp(resizeTaskRefp->makeStmt());
        }
    }
    void lowerInlineRandomize(AstNodeFTaskRef* nodep, AstClass* classp, AstFunc* randomizeFuncp,
                              AstNode* capturedTreep, const AstVar* thisVarp,
                              AstNodeExpr* basicRandomizeFuncCallp) override {
        VL_RESTORER(m_solveClassp);
        m_solveClassp = classp;
        AstVar* const classGenp = SmtUtil::getRandomGenerator(classp);
        AstVar* const localGenp
            = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, "randomizer",
                         classp->findBasicDType(VBasicDTypeKwd::RANDOM_GENERATOR)};
        localGenp->funcLocal(true);

        // Add constraints clearing code
        if (classGenp) {
            // Clone write_var calls from main randomize() for path-connected variables
            AstFunc* const mainRandomizep
                = VN_CAST(m_memberMap.findMember(classp, "randomize"), Func);
            if (mainRandomizep) copyVariableRegistrations(mainRandomizep, randomizeFuncp);
            randomizeFuncp->addStmtsp(
                implementConstraintsClear(randomizeFuncp->fileline(), classGenp));
        }

        randomizeFuncp->addDeclsp(localGenp);

        // Copy (derive) class constraints if present
        if (classGenp) {
            AstTask* const constrSetupFuncp
                = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
            AstTaskRef* const callp = new AstTaskRef{nodep->fileline(), constrSetupFuncp};
            randomizeFuncp->addStmtsp(callp->makeStmt());
            randomizeFuncp->addStmtsp(new AstAssign{
                nodep->fileline(), new AstVarRef{nodep->fileline(), localGenp, VAccess::WRITE},
                new AstVarRef{nodep->fileline(), VN_AS(classGenp->user2p(), NodeModule), classGenp,
                              VAccess::READ}});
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
        randomizeFuncp->addStmtsp(setupBlockp);

        // Pre-scan captured tree for .size on dynamic/assoc arrays and replace
        // with size variables, using shared createOrGetSizeVar helper.
        // After CaptureVisitor, fromp() of .size is AstMemberRef (not VarRef),
        // so extract the underlying variable from the MemberRef chain.
        // Collect the class-wide resize call and the with-block's own resize
        // statements to run after a successful solver call.
        AstNodeStmt* resizeStmtsp = nullptr;
        VInsertionSet<AstVar*> inlineSizedArrays;  // Arrays of the class this with-block sizes
        std::unordered_set<const AstVar*> withSizedps;  // Every array this with-block sizes
        if (AstTask* const resizeAllTaskp
            = VN_AS(m_memberMap.findMember(classp, "__Vresize_constrained_arrays"), Task)) {
            resizeStmtsp = (new AstTaskRef{nodep->fileline(), resizeAllTaskp})->makeStmt();
        }
        {
            std::unordered_set<const AstVar*> blockResizedps;  // Arrays this with-block resizes
            std::vector<AstCMethodHard*> sizeMethodps;
            capturedTreep->foreachAndNext([&](AstCMethodHard* methodp) {
                if ((methodp->method() == VCMethod::DYN_SIZE
                     || methodp->method() == VCMethod::ASSOC_SIZE)
                    && !SmtUtil::isSolveBeforeItem(methodp)) {
                    sizeMethodps.push_back(methodp);
                }
            });
            for (AstCMethodHard* const methodp : sizeMethodps) {
                // Extract array variable from fromp (VarRef or MemberRef after capture)
                AstVar* arrVarp = nullptr;
                AstNodeExpr* const rootExprp = methodp->fromp();
                if (AstMemberRef* memberRefp = VN_CAST(rootExprp, MemberRef)) {
                    arrVarp = memberRefp->varp();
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
                    }
                } else if (AstVarRef* const varRefp = VN_CAST(rootExprp, VarRef)) {
                    arrVarp = varRefp->varp();
                }
                if (!arrVarp) continue;
                // Only handle rand-declared dynamic/assoc array variables
                if (!arrVarp->rand().isRandomizable()) continue;
                // Do not randomize associative array size (IEEE 18.4)
                if (VN_IS(arrVarp->dtypep()->skipRefp(), AssocArrayDType)) continue;
                // The size of an array of an object not randomized, e.g. of a handle of the
                // caller, is a state value
                if (VN_IS(rootExprp, MemberRef) && !rootExprp->user1()) continue;
                FileLine* const fl = methodp->fileline();
                bool wasCreated = false;
                AstClass* const varClassp = VN_AS(arrVarp->user2p(), Class);
                AstVar* const sizeVarp = createOrGetSizeVar(varClassp, arrVarp, fl,
                                                            methodp->findIntDType(), wasCreated);
                withSizedps.emplace(arrVarp);
                // Those of member objects keep the one-phase solve; a static one is one variable
                // for all the objects, solved here like one of the class
                if (AstClass::isClassExtendedFrom(classp, varClassp)
                    || arrVarp->lifetime().isStatic()) {
                    inlineSizedArrays.insert(arrVarp);
                }
                // arrVarp and sizeVarp may live in a base class when the
                // array is inherited; route VarRefs through their declaring
                // class so V3Scope can resolve them.
                // Each with-block resizes the array, also when an earlier one created its size
                if (blockResizedps.emplace(arrVarp).second) {
                    AstNodeExpr* const resizeVarRefp = buildMemberRefExprp(rootExprp, arrVarp);
                    AstNodeExpr* const sizeExprp = buildMemberRefExprp(rootExprp, sizeVarp);
                    // Append size >= 0 constraint so ConstraintExprVisitor processes it
                    capturedTreep->addNext(createSizeGteZeroConstraint(fl, sizeVarp, rootExprp));
                    AstCMethodHard* const resizep
                        = new AstCMethodHard{fl, resizeVarRefp, VCMethod::DYN_RESIZE, sizeExprp};
                    resizep->dtypep(methodp->findVoidDType());
                    AstNodeStmt* resizeStmtp = new AstStmtExpr{fl, resizep};
                    // A static array of another class, a state variable while the object reaches
                    // no object of its class (IEEE 1800-2023 18.4), whose size is then the
                    // array's (see ConstraintExprVisitor::newStaticReachp), keeps its size then
                    if (SmtUtil::isForeignStatic(classp, arrVarp)) {
                        resizeStmtp = new AstIf{
                            fl, m_staticReaches.newCallp(fl, classp, varClassp), resizeStmtp};
                    }
                    resizeStmtsp = AstNode::addNext(resizeStmtsp, resizeStmtp);
                }
                AstNodeExpr* const sizeNodeExprp = buildMemberRefExprp(rootExprp, sizeVarp);
                methodp->replaceWith(sizeNodeExprp);
                VL_DO_DANGLING(methodp->deleteTree(), methodp);
            }
        }

        // A pristine copy of the with-block's own constraint tree, taken before any
        // mutation, in case a size phase (below) needs to re-lower it a second time
        // against post-resize arrays.
        AstBegin* const capturedClonep = holderp->cloneTree(false);

        // Arrays that gain a size var from THIS with-block's own inline .size()==expr
        // constraint (as opposed to a class-level one) and are also referenced by a
        // unique{} constraint here; see the m_sizeConstrainedArraysp comment in
        // ConstraintExprVisitor::visit(AstConstraintUnique). Merged below with any
        // class-level size-constrained arrays.
        VInsertionSet<AstVar*> allSizeArrays;
        expandUniqueElementList(holderp->declsp());
        ConstraintExprVisitor{
            classp,        m_memberMap, m_handleFuncs, m_staticReaches, holderp->declsp(),
            setupBlockp,   localGenp,   randModeVarp,  m_writtenVars,   &m_uniqueConstraintId,
            m_uniqueNames, nullptr,     &allSizeArrays};
        SmtUtil::replaceWithLowered(holderp);

        // A with-block touching a size-constrained array (class-level, or made so by
        // its own inline .size()==expr above) needs the same two-phase solve as the
        // plain randomize() path above: solve once to pin down sizes, resize, then
        // rebuild and solve again so unique{}/element constraints see the arrays'
        // final (post-resize) length rather than their pre-solve (usually empty) one.
        FileLine* const fl = nodep->fileline();
        collectSizeConstrainedArrays(classp, allSizeArrays);
        // Also an array this with-block sizes, so that the class constraints see its new
        // elements
        allSizeArrays.insert(inlineSizedArrays.begin(), inlineSizedArrays.end());
        allSizeArrays = sizedHere(classp, allSizeArrays, &withSizedps);
        const bool needsSizePhase = !allSizeArrays.empty();
        AstVar* const retVarp = randomizeFuncp->fvarp();

        if (needsSizePhase) {
            // Before __VBasicRand and the first solve, which write the arrays
            AstNodeStmt* const undosp = newResizeUndop(randomizeFuncp, classp, allSizeArrays);
            // Call __VBasicRand and stash its result FIRST, as its own statement,
            // before either solve. The single-statement form below (basicRandomizeFuncCallp
            // combined inline with the solver call) relies on statement hoisting emitting
            // __VBasicRand before the (one) solve call, so the solver's answer -- not
            // __VBasicRand's fallback fill of every rand array element -- is what sticks.
            // With two explicit solves as separate statements, that implicit ordering no
            // longer holds (the hoisted __VBasicRand call would land right before the LAST
            // statement that references it, i.e. after the final solve), so it is made
            // explicit here instead.
            AstVar* const basicOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vbasic_ok",
                                                   classp->findBasicDType(VBasicDTypeKwd::BIT)};
            basicOkVarp->funcLocal(true);
            randomizeFuncp->addDeclsp(basicOkVarp);
            randomizeFuncp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, basicOkVarp, VAccess::WRITE}, basicRandomizeFuncCallp});

            AstVar* const finalOkVarp = new AstVar{fl, VVarType::BLOCKTEMP, "__Vfinal_ok",
                                                   classp->findBasicDType(VBasicDTypeKwd::BIT)};
            finalOkVarp->funcLocal(true);
            randomizeFuncp->addDeclsp(finalOkVarp);

            // First pass: solve to determine sizes
            AstVar* const sizeOkVarp
                = addSizeSolvep(randomizeFuncp, localGenp, randModeVarp, allSizeArrays);

            // Resize constrained arrays before rebuilding constraints: both any
            // class-wide resize task (class-level size constraints) and this
            // with-block's own inline-size resize statements.
            if (resizeStmtsp) {
                AstIf* const ifp
                    = new AstIf{fl, new AstVarRef{fl, sizeOkVarp, VAccess::READ}, resizeStmtsp};
                randomizeFuncp->addStmtsp(ifp);
            }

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
            if (classGenp) {
                randomizeFuncp->addStmtsp(implementConstraintsClear(fl, classGenp));
                AstTask* const constrSetupFuncp2
                    = SmtUtil::getCreateConstraintSetupFunc(classp, m_memberMap);
                randomizeFuncp->addStmtsp((new AstTaskRef{fl, constrSetupFuncp2})->makeStmt());
                randomizeFuncp->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, localGenp, VAccess::WRITE},
                                  new AstVarRef{fl, VN_AS(classGenp->user2p(), NodeModule),
                                                classGenp, VAccess::READ}});
            }

            // Refresh array element tables after resize, on localGenp -- AFTER the
            // classGenp copy above, so this overwrites whatever (possibly now-stale,
            // pre-resize) entry that copy brought in. write_var's compile-time,
            // once-ever registration (AstVar::user3()) does not re-run on the second
            // lowering pass below, so it is redone here by hand, same as the
            // class-level pattern above.
            for (AstVar* const arrVarp : allSizeArrays) {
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

                const size_t width = SmtUtil::arrayElementDTypep(arrVarp->dtypep())->width();
                methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, width});
                AstNodeExpr* const varnamep = new AstCExpr{
                    fl, AstCExpr::Pure{}, "\"" + SmtUtil::solverVarName(classp, arrVarp) + "\"",
                    arrVarp->width()};
                varnamep->dtypep(arrVarp->dtypep());
                methodp->addPinsp(varnamep);
                methodp->addPinsp(new AstConst{fl, AstConst::Unsized64{}, dimension});

                randomizeFuncp->addStmtsp(methodp->makeStmt());
                if (AstNodeStmt* const disablep
                    = newForeignArrayDisablep(fl, nullptr, localGenp, arrVarp)) {
                    randomizeFuncp->addStmtsp(disablep);
                }
            }

            expandUniqueElementList(capturedClonep->declsp());
            AstBegin* const elementSetupBlockp
                = new AstBegin{fl, "__Vsetup_constraints", capturedClonep, true};
            randomizeFuncp->addStmtsp(elementSetupBlockp);
            ConstraintExprVisitor{classp,
                                  m_memberMap,
                                  m_handleFuncs,
                                  m_staticReaches,
                                  capturedClonep->declsp(),
                                  elementSetupBlockp,
                                  localGenp,
                                  randModeVarp,
                                  m_writtenVars,
                                  &m_uniqueConstraintId,
                                  m_uniqueNames,
                                  nullptr};
            SmtUtil::replaceWithLowered(capturedClonep);

            // Pin the sizes so the final solve can't move them
            for (AstVar* const arrVarp : allSizeArrays) {
                randomizeFuncp->addStmtsp(newPinSizeVariable(fl, arrVarp, localGenp));
            }

            // Final solve: element values with sizes pinned
            AstCExpr* const solverCall2p = newSolverCallp(localGenp);
            randomizeFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, finalOkVarp, VAccess::WRITE}, solverCall2p});
            if (undosp) {
                randomizeFuncp->addStmtsp(new AstIf{
                    fl, new AstLogNot{fl, new AstVarRef{fl, finalOkVarp, VAccess::READ}}, undosp});
            }

            randomizeFuncp->addStmtsp(new AstAssign{
                fl, new AstVarRef{fl, retVarp, VAccess::WRITE},
                new AstAnd{fl,
                           new AstAnd{fl, new AstVarRef{fl, basicOkVarp, VAccess::READ},
                                      new AstVarRef{fl, sizeOkVarp, VAccess::READ}},
                           new AstVarRef{fl, finalOkVarp, VAccess::READ}}});
        } else {
            VL_DO_DANGLING(capturedClonep->deleteTree(), capturedClonep);

            // Call the solver and set return value
            AstCExpr* const solverCallp = newSolverCallp(localGenp);
            randomizeFuncp->addStmtsp(
                new AstAssign{fl, new AstVarRef{fl, retVarp, VAccess::WRITE},
                              new AstAnd{fl, basicRandomizeFuncCallp, solverCallp}});

            // Resize constrained arrays only when solver succeeds
            if (resizeStmtsp) {
                AstIf* const ifp
                    = new AstIf{fl, new AstVarRef{fl, retVarp, VAccess::READ}, resizeStmtsp};
                randomizeFuncp->addStmtsp(ifp);
            }
        }
    }
    AstNodeExpr* lowerStdRandomizeWith(AstNodeFTaskRef* nodep, AstFunc* randomizeFuncp,
                                       AstNode* capturedTreep, AstVar* stdrandp) override {
        FileLine* const fl = nodep->fileline();
        // Clear old constraints and variables for std::randomize with clause
        randomizeFuncp->addStmtsp(
            implementConstraintsClearAll(randomizeFuncp->fileline(), stdrandp));
        AstBegin* const holderp = SmtUtil::newItemsHolderp(fl, capturedTreep);
        AstBegin* const setupBlockp = new AstBegin{fl, "__Vsetup_constraints", holderp, true};
        randomizeFuncp->addStmtsp(setupBlockp);
        {
            expandUniqueElementList(holderp->declsp());
            ConstraintExprVisitor{
                nullptr,           m_memberMap,           m_handleFuncs, m_staticReaches,
                holderp->declsp(), setupBlockp,           stdrandp,      nullptr,
                m_writtenVars,     &m_uniqueConstraintId, m_uniqueNames, nullptr};
            SmtUtil::replaceWithLowered(holderp);
        }
        AstCExpr* const solverCallp = new AstCExpr{fl};
        solverCallp->dtypeSetBit();
        solverCallp->add(new AstVarRef{fl, stdrandp, VAccess::READWRITE});
        solverCallp->add(".next()");
        return solverCallp;
    }
    AstNodeExpr* lowerCheckOnly(AstClass* classp, AstFunc* funcp) override {
        FileLine* const fl = classp->fileline();
        AstVar* const classGenp = SmtUtil::getRandomGenerator(classp);
        if (!classGenp) return new AstConst{fl, AstConst::WidthedValue{}, 32, 1};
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
V3SolverSmt::newLowering(VMemberMap& memberMap, V3RandomizeHandleFuncs& handleFuncs,
                         V3UniqueNames& uniqueNames, const RandModeVars& modeVars,
                         VNDeleter& deleter, const ClonedConstraints& clonedConstraints) const {
    return std::unique_ptr<V3SolverLowering>{new SolverSmtLowering{
        memberMap, handleFuncs, uniqueNames, modeVars, deleter, clonedConstraints}};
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
