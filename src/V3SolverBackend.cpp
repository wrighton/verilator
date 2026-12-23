// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Interface between randomize() lowering and constraint solvers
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
// V3Randomize is split into a solver-neutral front end (V3Randomize.cpp) and
// a constraint solver back-end. The back-end for the run is a V3SolverBackend
// held by V3Global, which creates a V3SolverLowering for each V3Randomize pass.
//
// The front end owns pre/post_randomize callbacks, rand_mode/constraint_mode
// state, __VBasicRand (randomization of unconstrained variables), argument
// handling and the capture of inline 'with' expressions. A back-end owns
// everything emitted to solve the constraints of a randomize site: a class
// randomize(), a randomize() with {...}, a std::randomize() with {...} and a
// randomize(null). Each site is lowered by a single hook, which the front end
// calls at a fixed point of its own lowering.
//
// Contract between the front end and a back-end's V3SolverLowering:
//  * Input: the AST marked by RandomizeMarkVisitor (AstNodeExpr::user1() set
//    on expressions depending on a randomized variable), the constraint blocks
//    of the class, the rand_mode/constraint_mode state (RandomizeMode in
//    user1() of the variables and constraints, the mode arrays in
//    RandModeVars), and, for inline sites, the captured 'with' items.
//  * Variable ownership: __VBasicRand skips variables with AstVar::user3()
//    set. The front end sets it on variables named in a class's own
//    constraints; a back-end sets it on any other variable it assigns, before
//    the front end emits __VBasicRand for the class.
//  * Output: a site hook either returns the solver result for the front end
//    to assign, or for inline sites assigns the function's return value
//    itself. __VBasicRand runs only after a successful solve (IEEE 1800-2023
//    18.6.3), emitted by the back-end after any function-call solve rounds.
//    All other statements go into the given function, or into members the
//    back-end creates.
//  * Constraint items are consumed: the front end deletes every AstConstraint
//    once all sites are lowered, so a back-end may unlink or rewrite items.
//  * A back-end runs within the V3Randomize pass, and may use the AstNode
//    user fields that pass documents.
//
// RandDispatch decides which objects held by rand class handles are merged into
// the solve by their own class at run time (see VlRandomizer::merge_nested),
// rather than solved by clones of the constraints of the handle's class: the
// objects of a class whose derived classes declare constraints or rand class
// handles, of a self-reaching class, one whose objects reach objects of it
// through rand class handles by the handles' declared classes, and of the
// classes addDispatch adds, reached along many paths. Each object merged is
// merged once in a setup, into the randomizer of the call (see
// VlRandomizer::nested_into). The merge of an object of a class whose objects
// may reach objects of its class, also through objects of derived classes, or
// of a class that such a dispatching class merges, is keyed: the objects it
// reaches are named by keys in reach order, as such merges are as deep as the
// objects are many (see keysMerges).
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3SolverBackend.h"

#include "V3Graph.h"
#include "V3LinkLValue.h"
#include "V3MemberMap.h"
#include "V3UniqueNames.h"

#include <algorithm>
#include <cctype>
#include <functional>

AstVar* RandModeVars::randModeVarp(AstNodeModule* classp) {
    while (classp) {
        if (classp->user2p()) return VN_AS(classp->user2p(), Var);
        AstClass* const cp = VN_CAST(classp, Class);
        if (!cp || !cp->extendsp()) return nullptr;
        classp = cp->extendsp()->classp();
    }
    return nullptr;
}

AstNodeExpr* RandModeVars::newStaticModeReadp(FileLine* const fl, AstVar* const modeVarp,
                                              const uint32_t index) {
    AstNodeModule* const modp = VN_AS(modeVarp->user2p(), NodeModule);
    AstCMethodHard* const sizep = new AstCMethodHard{
        fl, new AstVarRef{fl, modp, modeVarp, VAccess::READ}, VCMethod::DYN_SIZE, nullptr};
    sizep->dtypeSetUInt32();
    AstDynArraySel* const atp = new AstDynArraySel{
        fl, new AstVarRef{fl, modp, modeVarp, VAccess::READ}, new AstConst{fl, index}};
    atp->dtypeSetUInt32();
    AstCond* const condp = new AstCond{fl, new AstEq{fl, sizep, new AstConst{fl, 0}},
                                       new AstConst{fl, AstConst::WidthedValue{}, 32, 1}, atp};
    condp->dtypeSetUInt32();
    return condp;
}

AstNodeStmt* RandModeVars::wrapIfMode(const RandomizeMode mode, AstVar* modeVarp,
                                      AstNodeStmt* stmtp) {
    FileLine* const fl = stmtp->fileline();
    if (mode.usesMode) {
        // user2p can be either AstClass or AstClassPackage (for static constraints)
        AstNodeModule* const modp = VN_AS(modeVarp->user2p(), NodeModule);
        AstDynArraySel* const atp = new AstDynArraySel{
            fl, new AstVarRef{fl, modp, modeVarp, VAccess::READ}, new AstConst{fl, mode.index}};
        atp->dtypeSetUInt32();
        return new AstIf{fl, atp, stmtp};
    }
    return stmtp;
}

AstVar* RandModeVars::staticConstraintModeVarp(const AstConstraint* constrp) const {
    const auto it = m_staticConstraintModeOf.find(constrp);
    return it != m_staticConstraintModeOf.end() ? it->second : nullptr;
}

AstVar* RandModeVars::staticRandModeVarp(AstClass* classp) const {
    const auto it = m_staticRandModeVars.find(classp);
    if (it != m_staticRandModeVars.end()) return it->second;
    if (AstClassExtends* const extendsp = classp->extendsp()) {
        return staticRandModeVarp(extendsp->classp());
    }
    return nullptr;
}

AstVar* RandModeVars::constraintModeVarp(AstClass* classp) {
    if (classp->user4p()) return VN_AS(classp->user4p(), Var);
    if (AstClassExtends* const extendsp = classp->extendsp()) {
        return constraintModeVarp(extendsp->classp());
    }
    return nullptr;
}

AstVar* ElemRandModes::modeVarp(AstVar* arrVarp) {
    if (!m_arrays.count(arrVarp)) return nullptr;
    AstVar*& modeVarp = m_modeVars[arrVarp];
    if (modeVarp) return modeVarp;
    // Keyed by element offset, kept across resizes, holding 1 for the elements with
    // rand_mode off
    FileLine* const fl = arrVarp->fileline();
    if (!m_dtypep) {
        m_dtypep = new AstAssocArrayDType{fl, arrVarp->findBitDType(), arrVarp->findUInt32DType()};
        m_dtypep->dtypep(m_dtypep);
        v3Global.rootp()->typeTablep()->addTypesp(m_dtypep);
    }
    AstClass* const classp = VN_AS(arrVarp->user2p(), Class);
    modeVarp = new AstVar{fl, VVarType::MEMBER, "__Vrandmode__" + arrVarp->name(), m_dtypep};
    modeVarp->user2p(classp);
    classp->addMembersp(modeVarp);
    return modeVarp;
}

//######################################################################
// RandomizeUtil implementation

AstNodeDType* RandomizeUtil::arrayElementDTypep(AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefToEnump();
    while (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefToEnump();
    return dtypep;
}

AstNodeExpr* RandomizeUtil::newElemOffsetp(FileLine* const fl, const AstNodeDType* const arrDtp,
                                           AstNodeExpr* const idxp) {
    const AstUnpackArrayDType* const unpackDtp = VN_CAST(arrDtp->skipRefp(), UnpackArrayDType);
    if (!unpackDtp) return idxp;
    AstNodeExpr* const offsetp
        = new AstSub{fl, idxp, new AstConst{fl, static_cast<uint32_t>(unpackDtp->lo())}};
    offsetp->dtypeSetUInt32();
    return offsetp;
}

AstNodeExpr* RandomizeUtil::newIdxSelp(FileLine* const fl, AstNodeExpr* const arrp,
                                       AstVar* const idxVarp) {
    AstNodeDType* const arrDtp = arrp->dtypep()->skipRefp();
    // foreach gives the declared index, a select takes the offset
    AstNodeExpr* const offsetp
        = RandomizeUtil::newElemOffsetp(fl, arrDtp, new AstVarRef{fl, idxVarp, VAccess::READ});
    if (VN_IS(arrDtp, UnpackArrayDType)) return new AstArraySel{fl, arrp, offsetp};
    if (VN_IS(arrDtp, QueueDType)) return new AstQueueSel{fl, arrp, offsetp};
    if (VN_IS(arrDtp, AssocArrayDType)) return new AstAssocSel{fl, arrp, offsetp};
    if (VN_IS(arrDtp, WildcardArrayDType)) return new AstWildcardSel{fl, arrp, offsetp};
    return new AstDynArraySel{fl, arrp, offsetp};
}

AstNodeExpr* RandomizeUtil::newElemSelp(FileLine* const fl, AstNodeExpr* arrp,
                                        const std::vector<AstVar*>& idxVarps) {
    for (AstVar* const idxVarp : idxVarps) arrp = RandomizeUtil::newIdxSelp(fl, arrp, idxVarp);
    return arrp;
}

bool RandomizeUtil::isClassHandleArray(const AstVar* varp) {
    return varp->dtypep()->skipRefp()->isNonPackedArray()
           && VN_IS(RandomizeUtil::arrayElementDTypep(varp->dtypep()), ClassRefDType);
}

const AstClass* RandomizeUtil::nonRandHandleClassp(const AstNodeExpr* handlep) {
    const AstVar* varp = nullptr;
    if (const AstMemberRef* const refp = VN_CAST(handlep, MemberRef)) {
        varp = refp->varp();
    } else if (const AstVarRef* const refp = VN_CAST(handlep, VarRef)) {
        varp = refp->varp();
    }
    if (!varp || varp->rand().isRandomizable()) return nullptr;
    const AstClassRefDType* const classRefp = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
    return classRefp ? classRefp->classp() : nullptr;
}

AstVar* RandomizeUtil::randHandleVarp(const AstNodeExpr* handlep) {
    if (!handlep || !handlep->isClassHandleValue()) return nullptr;
    AstVar* varp = nullptr;
    if (const AstMemberRef* const refp = VN_CAST(handlep, MemberRef)) {
        varp = refp->varp();
    } else if (const AstNodeVarRef* const refp = VN_CAST(handlep, NodeVarRef)) {
        varp = refp->varp();
    }
    return varp && varp->rand().isRandomizable() ? varp : nullptr;
}

bool RandomizeUtil::holdsClassHandles(const AstNodeDType* dtypep) {
    dtypep = dtypep->skipRefp();
    if (VN_IS(dtypep, ClassRefDType)) return true;
    if (const AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
        for (const AstMemberDType* itemp = sdtypep->membersp(); itemp;
             itemp = VN_AS(itemp->nextp(), MemberDType))
            if (holdsClassHandles(itemp->subDTypep())) return true;
        return false;
    }
    return dtypep->isNonPackedArray() && holdsClassHandles(dtypep->subDTypep());
}

bool RandomizeUtil::isRandPath(const AstNodeExpr* exprp) {
    while (true) {
        if (const AstStructSel* const selp = VN_CAST(exprp, StructSel)) {
            if (!selp->memberp()->rand().isRandomizable()) return false;
            exprp = selp->fromp();
        } else if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
            if (!refp->varp()->rand().isRandomizable()) return false;
            exprp = refp->fromp();
        } else if (const AstNodeSel* const nodeSelp = VN_CAST(exprp, NodeSel)) {
            exprp = nodeSelp->fromp();
        } else if (const AstNodeVarRef* const varRefp = VN_CAST(exprp, NodeVarRef)) {
            return varRefp->varp()->rand().isRandomizable();
        } else {
            return true;  // The object randomized, as an inline constraint selects it
        }
    }
}

// Whether exprp, an index, reads only class members and constants, not through class handles
// or calling functions, so it may be evaluated anywhere a constraint is set up
static bool isPlainIndex(const AstNodeExpr* exprp) {
    return !exprp->exists([](const AstNode* nodep) {
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            return !refp->varp()->isClassMember() && !refp->varp()->isParam();
        }
        return !VN_IS(nodep, Const) && !VN_IS(nodep, NodeBiop) && !VN_IS(nodep, NodeUniop)
               && !VN_IS(nodep, Extend) && !VN_IS(nodep, Sel);
    });
}

// Whether nodep reads a rand member through a non-rand class handle reached through class
// members, or elements of arrays of them at plain indices, only, as other selects, calls or
// null checks of their own need reading the path once, under the null guards of the read (see
// V3SolverSmt editStateMemberRead)
static bool isMemberPathRead(const AstMemberRef* nodep) {
    if (!nodep->varp()->rand().isRandomizable() || !nodep->fromp()->isClassHandleValue()
        || RandomizeUtil::isRandPath(nodep->fromp())) {
        return false;
    }
    for (const AstNodeExpr* exprp = nodep->fromp(); !VN_IS(exprp, NodeVarRef);) {
        if (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) {
            exprp = refp->fromp();
        } else if (const AstArraySel* const selp = VN_CAST(exprp, ArraySel)) {
            if (!isPlainIndex(selp->bitp())) return false;
            exprp = selp->fromp();
        } else {
            return false;
        }
    }
    return true;
}

bool RandomizeUtil::isObjectRead(const AstMemberRef* nodep) {
    return nodep->dtypep()->skipRefp()->isIntegralOrPacked() && nodep->width() <= VL_QUADSIZE
           && isMemberPathRead(nodep);
}

bool RandomizeUtil::isSkippedObjectRead(const AstMemberRef* nodep) {
    const AstNodeDType* const dtypep = nodep->dtypep()->skipRefp();
    // Not of a class handle, or an array of them, whose objects are randomized where they are
    const AstNodeDType* const elemDTypep
        = dtypep->subDTypep() ? dtypep->subDTypep()->skipRefp() : nullptr;
    if (VN_IS(dtypep, ClassRefDType) || (elemDTypep && VN_IS(elemDTypep, ClassRefDType))) {
        return false;
    }
    return !(dtypep->isIntegralOrPacked() && nodep->width() <= VL_QUADSIZE)
           && isMemberPathRead(nodep);
}

bool RandomizeUtil::readsByObject(const AstNode* itemsp) {
    return itemsp->existsAndNext(
        [](const AstMemberRef* refp) { return isObjectRead(refp) || isSkippedObjectRead(refp); });
}

bool RandomizeUtil::readsByObject(AstNetlist* nodep) {
    // The with-block of a randomize() reads the members of the object randomized through its
    // own references, which are not class handle variables until it is lowered
    const auto withReads = [](const AstWith* withp) {
        return withp->exists([](const AstMemberRef* refp) {
            return refp->varp()->rand().isRandomizable() && refp->fromp()->isClassHandleValue()
                   && !isRandPath(refp->fromp());
        });
    };
    return nodep->exists([](const AstConstraint* constrp) {
        return constrp->itemsp() && readsByObject(constrp->itemsp());
    }) || nodep->exists([&](const AstNodeFTaskRef* refp) {
        return refp->withp() && withReads(refp->withp());
    });
}

const AstStructSel* RandomizeUtil::solvedStructHandlep(const AstNodeExpr* exprp,
                                                       const RandDispatch& dispatch) {
    while (const AstMemberRef* const refp = VN_CAST(exprp, MemberRef)) exprp = refp->fromp();
    const AstStructSel* const handlep = VN_CAST(exprp, StructSel);
    if (!handlep) return nullptr;
    const AstClassRefDType* const refDtp = VN_CAST(handlep->dtypep()->skipRefp(), ClassRefDType);
    if (!refDtp) return nullptr;
    const AstNodeExpr* rootp = handlep->fromp();
    while (const AstStructSel* const selp = VN_CAST(rootp, StructSel)) rootp = selp->fromp();
    // The root must be a member of the object randomized, also as an inline constraint
    // selects it.
    const AstMemberRef* const rootRefp = VN_CAST(rootp, MemberRef);
    if ((!VN_IS(rootp, VarRef) && !(rootRefp && VN_IS(rootRefp->fromp(), LambdaArgRef)))
        || !isRandPath(handlep)) {
        return nullptr;
    }
    const bool holds = refDtp->classp()->existsMember([](const AstClass*, const AstVar* varp) {
        return varp->rand().isRandomizable() && holdsClassHandles(varp->dtypep());
    });
    return holds || dispatch.hasDispatchingDescendant(refDtp->classp()) ? nullptr : handlep;
}

std::vector<RandomizeUtil::HolderPath>
RandomizeUtil::holderPaths(AstClass* classp, const AstClass* readClassp, bool requireGlobal,
                           size_t& candidatesr, bool ownHandles) {
    std::vector<HolderPath> pathps;
    candidatesr = 0;
    const auto found = [&](const HolderPath& path) {
        if (path.size() == 1) ++candidatesr;
        if (readClassp && pathps.size() == RAND_HOLDERS_MAX) return;
        if (requireGlobal) {
            for (const AstVar* const varp : path) {
                if (!varp->globalConstrained()) return;
            }
        }
        pathps.push_back(path);
    };
    // Of any class if readClassp is nullptr
    const auto holds = [&](const AstClass* toClassp) {
        return !readClassp || AstClass::isClassExtendedFrom(toClassp, readClassp);
    };
    // Breadth first, so a shorter path is compared first; each path with the classes on it
    std::vector<std::pair<HolderPath, std::vector<AstClass*>>> level;
    level.emplace_back(HolderPath{}, std::vector<AstClass*>{classp});
    size_t visits = 0;
    const size_t depthMax = ownHandles ? 1 : RAND_HOLDER_DEPTH;
    for (size_t depth = 0; depth < depthMax && !level.empty(); ++depth) {
        std::vector<std::pair<HolderPath, std::vector<AstClass*>>> next;
        for (const auto& item : level) {
            item.second.back()->foreachMember([&](AstClass* const, AstVar* const varp) {
                // All of classp's own, as many as it has, then up to RAND_HOLDER_VISITS more
                if (!varp->rand().isRandomizable()) return;
                if (depth > 0 && visits >= RAND_HOLDER_VISITS) return;
                const AstClassRefDType* const classRefp
                    = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
                if (!classRefp) return;
                AstClass* const toClassp = classRefp->classp();
                if (depth > 0) ++visits;
                HolderPath path = item.first;
                path.push_back(varp);
                if (holds(toClassp)) found(path);
                // Not through a class twice
                if (std::find(item.second.begin(), item.second.end(), toClassp)
                    != item.second.end()) {
                    return;
                }
                std::vector<AstClass*> classps = item.second;
                classps.push_back(toClassp);
                next.emplace_back(std::move(path), std::move(classps));
            });
        }
        level = std::move(next);
        // The object itself after its own handles, which RAND_HOLDERS_MAX applies to first
        if (depth == 0 && readClassp && !ownHandles && holds(classp)) found(HolderPath{});
    }
    return pathps;
}

// The random index select into an array, random or not as randArray, that exprp reads through
static AstNodeExpr*
randIndexSelImpp(AstNodeExpr* exprp, bool randArray,
                 const std::function<bool(const AstNodeExpr* indexp)>& isRandIndexp) {
    // exprp is the select itself, or reached from it through member and element selects and
    // array methods, e.g. 'arr[idx].q.size()'. Each step is to the first operand, fromp.
    for (AstNodeExpr* curp = exprp;;) {
        AstNodeExpr* fromp;
        AstNodeExpr* indexp = nullptr;
        if (AstArraySel* const arraySelp = VN_CAST(curp, ArraySel)) {
            fromp = arraySelp->fromp();
            indexp = arraySelp->bitp();
        } else if (AstAssocSel* const assocSelp = VN_CAST(curp, AssocSel)) {
            fromp = assocSelp->fromp();
            indexp = assocSelp->bitp();
        } else if (AstDynArraySel* const selp = VN_CAST(curp, DynArraySel)) {
            fromp = selp->fromp();
            indexp = selp->bitp();
        } else if (AstQueueSel* const selp = VN_CAST(curp, QueueSel)) {
            fromp = selp->fromp();
            if (!selp->fromBack()) indexp = selp->bitp();
        } else if (AstCMethodHard* const methodp = VN_CAST(curp, CMethodHard)) {
            fromp = methodp->fromp();
        } else if (AstStructSel* const structSelp = VN_CAST(curp, StructSel)) {
            fromp = structSelp->fromp();
        } else if (AstMemberRef* const memberRefp = VN_CAST(curp, MemberRef)) {
            fromp = memberRefp->fromp();
        } else {
            return nullptr;
        }
        if (indexp && (fromp->user1() != 0) == randArray && isRandIndexp(indexp)) return curp;
        curp = fromp;
    }
}

AstNodeExpr* RandomizeUtil::randIndexSelp(AstNodeExpr* exprp,
                                          bool (*isRandIndexp)(const AstNodeExpr* indexp)) {
    return randIndexSelImpp(exprp, false, isRandIndexp);
}

AstNodeExpr* RandomizeUtil::randArrayIndexSelp(
    AstNodeExpr* exprp, const std::function<bool(const AstNodeExpr* indexp)>& isRandIndexp) {
    return randIndexSelImpp(exprp, true, isRandIndexp);
}

AstNodeExpr* RandomizeUtil::newElemModeOffp(AstNodeExpr* const modesp, AstNodeExpr* const indexp) {
    AstAssocSel* const selp
        = new AstAssocSel{indexp->fileline(), modesp, indexp->cloneTree(false)};
    selp->dtypeSetBit();
    return selp;
}

AstNodeExpr* RandomizeUtil::newMemberRefp(FileLine* const fl, AstNodeExpr* const objp,
                                          AstVar* const varp) {
    if (objp) return new AstMemberRef{fl, objp->cloneTreePure(false), varp};
    return new AstVarRef{fl, VN_AS(varp->user2p(), Class), varp, VAccess::READ};
}

AstClass* RandDispatch::randHandleClassp(const AstVar* varp) {
    if (!varp->rand().isRandomizable()) return nullptr;
    const AstClassRefDType* const classRefp = VN_CAST(varp->dtypep()->skipRefp(), ClassRefDType);
    return classRefp ? classRefp->classp() : nullptr;
}

bool RandDispatch::declaresDispatch(const AstClass* classp) {
    return classp->existsMember([&](const AstClass* declClassp, const AstNode* memberp) {
        const AstVar* const varp = VN_CAST(memberp, Var);
        return declClassp == classp
               && (VN_IS(memberp, Constraint) || (varp && randHandleClassp(varp)));
    });
}

namespace {
// A class, as a vertex of the graph whose strongly connected components are the classes whose
// objects reach objects of them (see RandDispatch::findSelfReaching).
class RandDispatchVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(RandDispatchVertex, V3GraphVertex)
    const AstClass* const m_classp;  // The class

public:
    RandDispatchVertex(V3Graph* const graphp, const AstClass* const classp)
        : V3GraphVertex{graphp}
        , m_classp{classp} {}
    std::string name() const override VL_MT_STABLE { return m_classp->name(); }
};
}  // namespace

void RandDispatch::findSelfReaching(const std::vector<const AstClass*>& classps,
                                    const HandleClassMap& handleClassps) {
    // An edge from each class to the class of each of its rand class handles, declared or
    // inherited: a class in a cycle has objects reaching objects of it by the handles' classes.
    // With an edge also from each class to the classes derived from it, as a handle of a class
    // may hold an object of a derived class, a class in a cycle may have objects reaching
    // objects of it through objects of derived classes.
    for (const bool derived : {false, true}) {
        V3Graph graph;
        std::unordered_map<const AstClass*, RandDispatchVertex*> vertexps;
        for (const AstClass* const classp : classps) {
            vertexps.emplace(classp, new RandDispatchVertex{&graph, classp});
        }
        const auto addEdge = [&](RandDispatchVertex* const fromp, const AstClass* const toClassp) {
            const auto it = vertexps.find(toClassp);
            UASSERT_OBJ(it != vertexps.end(), toClassp,
                        "Class missing from the netlist's classes");
            new V3GraphEdge{&graph, fromp, it->second, 1};
        };
        for (const AstClass* const classp : classps) {
            RandDispatchVertex* const fromp = vertexps.at(classp);
            for (const AstClass* const toClassp : handleClassps.at(classp)) {
                addEdge(fromp, toClassp);
            }
            if (!derived) continue;
            const auto it = m_derivedps.find(classp);
            if (it == m_derivedps.end()) continue;
            for (const AstClass* const derivedp : it->second) addEdge(fromp, derivedp);
        }
        graph.stronglyConnected(&V3GraphEdge::followAlwaysTrue);
        for (const auto& pair : vertexps) {
            if (!pair.second->color()) continue;
            (derived ? m_reachingps : m_selfReachingps).emplace(pair.first);
            if (derived) m_cycleps.emplace(pair.first, pair.second->color());
        }
    }
}

const std::vector<const AstClass*>& RandDispatch::handleClasses(const AstClass* classp,
                                                                HandleClassMap& handleClassps) {
    const auto found = handleClassps.find(classp);
    if (found != handleClassps.end()) return found->second;
    // Those of its base class, and of the rand class handles it declares, each once
    std::vector<const AstClass*> toClassps;
    std::unordered_set<const AstClass*> seenps;
    for (const AstClassExtends* extp = classp->extendsp(); extp;
         extp = VN_AS(extp->nextp(), ClassExtends)) {
        for (const AstClass* const toClassp : handleClasses(extp->classp(), handleClassps)) {
            if (seenps.emplace(toClassp).second) toClassps.push_back(toClassp);
        }
    }
    for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
        const AstVar* const varp = VN_CAST(itemp, Var);
        const AstClass* const toClassp = varp ? randHandleClassp(varp) : nullptr;
        if (toClassp && seenps.emplace(toClassp).second) toClassps.push_back(toClassp);
    }
    return handleClassps.emplace(classp, std::move(toClassps)).first->second;
}

void RandDispatch::addDispatchBases(const AstClass* classp,
                                    std::unordered_set<const AstClass*>& basesr) {
    const AstClassExtends* const extendsp = classp->extendsp();
    if (!extendsp) return;
    basesr.insert(extendsp->classp());
    addDispatchBases(extendsp->classp(), basesr);
}

void RandDispatch::addMerged(const AstClass* classp) {
    if (m_mergedps.insert(classp).second) m_pending.push_back(classp);
}

void RandDispatch::mergePending() {
    const AstClass* const classp = m_pending.back();
    m_pending.pop_back();
    for (const AstClass* const derivedp : m_derivedps[classp]) addMerged(derivedp);
    for (const AstClass* const handleClassp : handleClasses(classp, m_handleClassps)) {
        addMerged(handleClassp);
    }
}

// Whether methodp reads the size of a rand array, also of an element of one through selects and
// the methods reading elements
static bool isRandArraySize(const AstCMethodHard* methodp) {
    if (methodp->method() != VCMethod::DYN_SIZE && methodp->method() != VCMethod::ASSOC_SIZE) {
        return false;
    }
    const AstNodeExpr* fromp = methodp->fromp();
    while (true) {
        if (const AstNodeSel* const selp = VN_CAST(fromp, NodeSel)) {
            fromp = selp->fromp();
        } else if (const AstCMethodHard* const atp = VN_CAST(fromp, CMethodHard)) {
            fromp = atp->fromp();
        } else {
            break;
        }
    }
    // Only of a rand array read through rand members: read through a class handle not rand, or
    // as a function's result, it is a state value (IEEE 1800-2023 18.4, 18.5.8)
    return (VN_IS(fromp, VarRef) || VN_IS(fromp, MemberRef) || VN_IS(fromp, StructSel))
           && RandomizeUtil::isRandPath(fromp);
}

const char* RandDispatch::unmergeableWhy(const AstClass* classp) {
    // SMT symbols the constraints may use, which an SMT let binding of the name of a variable
    // of a merged object would hide (see VlRandomizer::merge_nested)
    static const std::unordered_set<std::string> s_smtSymbols{
        "_",      "and",         "bvadd",        "bvand",      "bvashr",
        "bvcomp", "bvlshr",      "bvmul",        "bvnand",     "bvneg",
        "bvnor",  "bvnot",       "bvor",         "bvsdiv",     "bvsge",
        "bvsgt",  "bvshl",       "bvsle",        "bvslt",      "bvsmod",
        "bvsrem", "bvsub",       "bvudiv",       "bvuge",      "bvugt",
        "bvule",  "bvult",       "bvurem",       "bvxnor",     "bvxor",
        "concat", "distinct",    "exists",       "extract",    "false",
        "forall", "ite",         "let",          "not",        "or",
        "repeat", "rotate_left", "rotate_right", "select",     "sign_extend",
        "store",  "true",        "xor",          "zero_extend"};
    // Nor the sizes of rand arrays, which the object's own randomize() solves first; the size
    // of another array is a state value (IEEE 1800-2023 18.4)
    const bool sizes = classp->existsMember([](const AstClass*, const AstConstraint* constrp) {
        return constrp->exists(
            [](const AstCMethodHard* methodp) { return isRandArraySize(methodp); });
    });
    if (sizes) return "constrains the size of an array";
    // Nor arrays of class handles, whose objects' constraints are cloned into each class
    // randomizing them, not set up by the class holding the array
    const bool handleArray = classp->existsMember([](const AstClass*, const AstVar* varp) {
        if (!varp->rand().isRandomizable()) return false;
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        return dtypep->isNonPackedArray() && VN_IS(dtypep->subDTypep()->skipRefp(), ClassRefDType);
    });
    if (handleArray) return "has a rand array of class handles";
    // Nor the symbols of SMT, as of indexed literals, bv0 of (_ bv0 7), which a let binding of
    // the same name makes invalid
    const bool smtName = classp->existsMember([](const AstClass*, const AstVar* varp) {
        if (!varp->rand().isRandomizable()) return false;
        const std::string& name = varp->name();
        const bool indexSymbol = name.size() > 2 && name.compare(0, 2, "bv") == 0
                                 && std::all_of(name.begin() + 2, name.end(), [](char c) {
                                        return std::isdigit(static_cast<unsigned char>(c));
                                    });
        return indexSymbol || s_smtSymbols.count(name);
    });
    if (smtName) return "has a rand variable named as an SMT-LIB symbol";
    return nullptr;
}

std::unordered_set<const AstClass*>
RandDispatch::mergedClosure(const std::unordered_set<const AstClass*>& dispatchps) {
    m_mergedps.clear();
    for (const AstClass* const classp : dispatchps) addMerged(classp);
    while (!m_pending.empty()) mergePending();
    return std::move(m_mergedps);
}

RandDispatch::RandDispatch(AstNetlist* netlistp) {
    // A class whose objects may be of a derived class declaring constraints or rand class
    // handles needs the object's own constraints, so its handles dispatch
    std::unordered_set<const AstClass*> candidateps;
    std::vector<const AstClass*> classps;
    netlistp->foreach([&](const AstClass* classp) {
        classps.push_back(classp);
        if (declaresDispatch(classp)) addDispatchBases(classp, m_hasDispatchingDescendantps);
        if (classp->extendsp()) m_derivedps[classp->extendsp()->classp()].push_back(classp);
    });
    // So does a class whose objects reach objects of it through rand class handles, as the
    // objects a solve reaches are not bounded by the classes (IEEE 1800-2023 18.5.12)
    for (const AstClass* const classp : classps) handleClasses(classp, m_handleClassps);
    findSelfReaching(classps, m_handleClassps);
    candidateps = m_hasDispatchingDescendantps;
    for (const AstClass* const classp : classps) {
        if (m_selfReachingps.count(classp)) candidateps.insert(classp);
    }
    // Merged: the dispatching classes, their derived classes, and the classes of their rand
    // class handles, and so on (mergedClosure); unless one of those cannot be merged. So a
    // candidate dispatches unless it reaches a class that cannot be merged by those relations,
    // found for all classes by one walk back from such classes, linear in the classes and
    // their relations; also for the candidates addDispatch gives later.
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> fromps;
    std::vector<const AstClass*> unmergeableps;
    for (const AstClass* const classp : classps) {
        if (const char* const whyp = unmergeableWhy(classp)) {
            unmergeableps.push_back(classp);
            m_unmergedps.emplace(classp, std::make_pair(classp, whyp));
        }
        const auto it = m_derivedps.find(classp);
        if (it != m_derivedps.end()) {
            for (const AstClass* const derivedp : it->second) fromps[derivedp].push_back(classp);
        }
        for (const AstClass* const toClassp : m_handleClassps.at(classp)) {
            fromps[toClassp].push_back(classp);
        }
    }
    while (!unmergeableps.empty()) {
        const AstClass* const classp = unmergeableps.back();
        unmergeableps.pop_back();
        const auto it = fromps.find(classp);
        if (it == fromps.end()) continue;
        const auto reached = m_unmergedps.at(classp);
        for (const AstClass* const fromp : it->second) {
            if (m_unmergedps.emplace(fromp, reached).second) unmergeableps.push_back(fromp);
        }
    }
    for (const AstClass* const classp : candidateps) {
        if (!m_unmergedps.count(classp)) m_dispatchps.insert(classp);
    }
    m_mergedps = mergedClosure(m_dispatchps);
    findKeyed();
    m_handleClassps.clear();
}

std::vector<const AstClass*>
RandDispatch::addDispatch(const std::vector<const AstClass*>& classps) {
    // Each dispatches unless its closure reaches a class that cannot be merged, found for all
    // classes by one walk (see the constructor), so one that cannot be merged keeps no other
    // from being merged
    std::vector<const AstClass*> addedps;
    for (const AstClass* const classp : classps) {
        if (m_dispatchps.count(classp) || m_unmergedps.count(classp)) continue;
        m_dispatchps.insert(classp);
        addedps.push_back(classp);
    }
    if (!addedps.empty()) {
        m_mergedps = mergedClosure(m_dispatchps);
        findKeyed();
    }
    return addedps;
}

void RandDispatch::findKeyed() {
    // Those a dispatching class whose objects may reach objects of it, also through objects of
    // derived classes, merges, and the merged classes whose objects may
    std::unordered_set<const AstClass*> seedps;
    for (const AstClass* const classp : m_dispatchps) {
        if (m_selfReachingps.count(classp) || m_reachingps.count(classp)) seedps.insert(classp);
    }
    std::unordered_set<const AstClass*> mergedps = std::move(m_mergedps);
    m_keyedps = mergedClosure(seedps);
    m_mergedps = std::move(mergedps);
    for (const AstClass* const classp : m_reachingps) {
        if (m_mergedps.count(classp)) m_keyedps.insert(classp);
    }
}

void RandDispatch::addDerived(const AstClass* classp,
                              std::unordered_set<const AstClass*>& classesr) const {
    if (!classesr.insert(classp).second) return;
    const auto it = m_derivedps.find(classp);
    if (it == m_derivedps.end()) return;
    for (const AstClass* const derivedp : it->second) addDerived(derivedp, classesr);
}

std::unordered_set<const AstClass*> RandDispatch::reachedClasses(const AstClass* classp) const {
    // An object of a class may be of a derived class, with its handles too
    std::unordered_set<const AstClass*> reachedps;
    addDerived(classp, reachedps);
    std::vector<const AstClass*> pendingps{reachedps.begin(), reachedps.end()};
    while (!pendingps.empty()) {
        const AstClass* const nextp = pendingps.back();
        pendingps.pop_back();
        for (const AstClass* cp = nextp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (const AstNode* memberp = cp->membersp(); memberp; memberp = memberp->nextp()) {
                const AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->rand().isRandomizable()) continue;
                const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
                if (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
                const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
                if (!classRefp) continue;
                std::unordered_set<const AstClass*> addedps;
                addDerived(classRefp->classp(), addedps);
                for (const AstClass* const addedp : addedps) {
                    if (reachedps.insert(addedp).second) pendingps.push_back(addedp);
                }
            }
        }
    }
    return reachedps;
}

void RandDispatch::findOwnJoin(AstClass* classp, const std::vector<AstVar*>& candidateps,
                               const std::unordered_map<const AstClass*, size_t>& reachCounts,
                               const JointFind& find) {
    if (candidateps.empty()) return;
    // The rand class handles whose objects classp's own solve solves, as its constraints, or
    // the constraints cloned into it, read through them
    std::unordered_set<const AstVar*> readps;
    classp->foreachMember([&](const AstClass*, AstConstraint* constrp) {
        constrp->foreach([&](AstMemberRef* refp) {
            if (const AstNodeVarRef* const varRefp = VN_CAST(refp->baseFromp(true), NodeVarRef)) {
                readps.insert(varRefp->varp());
            }
        });
    });
    std::vector<AstVar*> globalps;
    std::unordered_set<const AstClass*> globalReachps;
    bool cycle = false;
    classp->foreachMember([&](const AstClass*, AstVar* varp) {
        if (!varp->globalConstrained() || !readps.count(varp)) return;
        const AstClass* const handleClassp = randHandleClassp(varp);
        if (!handleClassp || handleClassp->isInterfaceClass()) return;
        for (const AstClass* const reachedp : find.reachOf(handleClassp)) {
            if (reachedp == classp || AstClass::isClassExtendedFrom(reachedp, classp)
                || AstClass::isClassExtendedFrom(classp, reachedp)) {
                cycle = true;
            }
            globalReachps.insert(reachedp);
        }
        globalps.push_back(varp);
    });
    if (cycle || globalps.empty()) return;
    // Those that may reach an object the solve solves, or that another of them does
    std::vector<AstVar*> memberps;
    bool meetsGlobal = false;
    for (AstVar* const varp : candidateps) {
        const std::unordered_set<const AstClass*>& reachedps
            = find.reachOf(randHandleClassp(varp));
        const bool global
            = std::any_of(reachedps.begin(), reachedps.end(),
                          [&](const AstClass* reachedp) { return globalReachps.count(reachedp); });
        if (global
            || std::any_of(reachedps.begin(), reachedps.end(), [&](const AstClass* reachedp) {
                   const auto it = reachCounts.find(reachedp);
                   return it != reachCounts.end() && it->second > 1;
               })) {
            memberps.push_back(varp);
        }
        meetsGlobal |= global;
    }
    if (!meetsGlobal) return;
    std::unordered_set<const AstClass*> closureps;
    for (AstVar* const varp : memberps) {
        const std::unordered_set<const AstClass*>& reachedps
            = find.reachOf(randHandleClassp(varp));
        closureps.insert(reachedps.begin(), reachedps.end());
    }
    if (!std::all_of(closureps.begin(), closureps.end(), find.joinable)) return;
    for (const AstClass* const reachedp : closureps) {
        m_jointReachps.insert(reachedp);
        std::unordered_set<const AstClass*> familyps;
        addDerived(reachedp, familyps);
        if (std::any_of(familyps.begin(), familyps.end(), find.constrained)) {
            m_jointMergedps.insert(reachedp);
        }
    }
    // Walked only, to find an object reached twice
    m_jointReachps.insert(globalReachps.begin(), globalReachps.end());
    m_ownJoinps.emplace(classp, OwnJoin{std::move(globalps), std::move(memberps)});
}

void RandDispatch::findJointSolves(AstNetlist* netlistp) {
    std::unordered_map<const AstClass*, std::unordered_set<const AstClass*>> reaches;
    const auto reachOf
        = [&](const AstClass* classp) -> const std::unordered_set<const AstClass*>& {
        const auto it = reaches.find(classp);
        if (it != reaches.end()) return it->second;
        return reaches.emplace(classp, reachedClasses(classp)).first->second;
    };
    const auto constrained = [](const AstClass* classp) {
        return classp->existsMember(
            [](const AstClass*, const AstNode* memberp) { return VN_IS(memberp, Constraint); });
    };
    // Whether the objects of a class reached can be solved in one solve: merged by their own
    // class if it declares or inherits constraints, and not of a cycle of rand class handles,
    // whose objects are flagged while randomized instead
    const auto joinable = [&](const AstClass* classp) {
        if (constrained(classp) && !isMergeable(classp)) return false;
        for (const AstClass* cp = classp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (const AstNode* memberp = cp->membersp(); memberp; memberp = memberp->nextp()) {
                const AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->rand().isRandomizable()) continue;
                const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
                if (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
                const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
                if (classRefp && reachOf(classRefp->classp()).count(classp)) return false;
            }
        }
        return true;
    };
    // Whether the solve of an object of classp solves other objects too: those of its rand
    // class handles that its constraints read, or that are merged into it
    const auto solvesOthers = [&](const AstClass* classp) {
        const bool merged = isMerged(classp);
        for (const AstClass* cp = classp; cp;
             cp = cp->extendsp() ? cp->extendsp()->classp() : nullptr) {
            for (const AstNode* memberp = cp->membersp(); memberp; memberp = memberp->nextp()) {
                const AstVar* const varp = VN_CAST(memberp, Var);
                if (!varp || !varp->rand().isRandomizable()) continue;
                const AstNodeDType* dtypep = varp->dtypep()->skipRefp();
                if (dtypep->isNonPackedArray()) dtypep = dtypep->subDTypep()->skipRefp();
                const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
                if (!classRefp) continue;
                if (varp->globalConstrained() || merged || dispatches(classRefp->classp())) {
                    return true;
                }
            }
        }
        return false;
    };
    const JointFind find{reachOf, joinable, constrained};
    netlistp->foreach([&](AstClass* classp) {
        if (classp->isInterfaceClass()) return;
        std::vector<AstVar*> candidateps;
        classp->foreachMember([&](const AstClass*, AstVar* varp) {
            if (varp->globalConstrained()) return;  // Solved by classp's constraints
            const AstClass* const handleClassp = randHandleClassp(varp);
            if (!handleClassp || handleClassp->isInterfaceClass()) return;
            const std::unordered_set<const AstClass*>& reachedps = reachOf(handleClassp);
            for (const AstClass* const reachedp : reachedps) {
                if (reachedp == classp || AstClass::isClassExtendedFrom(reachedp, classp)
                    || AstClass::isClassExtendedFrom(classp, reachedp)) {
                    return;
                }
            }
            candidateps.push_back(varp);
        });
        // Those reaching a class another one reaches, so may reach one object: by the number of
        // them reaching each class, linear in them
        std::unordered_map<const AstClass*, size_t> reachCounts;
        for (AstVar* const varp : candidateps) {
            for (const AstClass* const reachedp : reachOf(randHandleClassp(varp))) {
                ++reachCounts[reachedp];
            }
        }
        findOwnJoin(classp, candidateps, reachCounts, find);
        std::vector<AstVar*> memberps;
        for (AstVar* const varp : candidateps) {
            const std::unordered_set<const AstClass*>& reachedps = reachOf(randHandleClassp(varp));
            if (std::any_of(reachedps.begin(), reachedps.end(),
                            [&](const AstClass* reachedp) { return reachCounts[reachedp] > 1; })) {
                memberps.push_back(varp);
            }
        }
        if (memberps.empty()) return;
        // The classes of all the objects such a solve may reach
        std::unordered_set<const AstClass*> closureps;
        for (AstVar* const varp : memberps) {
            const std::unordered_set<const AstClass*>& reachedps = reachOf(randHandleClassp(varp));
            closureps.insert(reachedps.begin(), reachedps.end());
        }
        if (!std::all_of(closureps.begin(), closureps.end(), joinable)) return;
        // Not if no solve of an object reached solves another object, as then a shared object
        // is solved by its own randomize() alone, once per call (see VlRandomizeCall)
        if (std::none_of(closureps.begin(), closureps.end(), solvesOthers)) return;
        for (const AstClass* const reachedp : closureps) {
            m_jointReachps.insert(reachedp);
            std::unordered_set<const AstClass*> familyps;
            addDerived(reachedp, familyps);
            if (std::any_of(familyps.begin(), familyps.end(), constrained)) {
                m_jointMergedps.insert(reachedp);
            }
        }
        m_jointps.emplace(classp, std::move(memberps));
    });
}

std::string RandDispatch::unmergedWhy(const AstClass* classp) const {
    const auto it = m_unmergedps.find(classp);
    if (it == m_unmergedps.end()) return "";
    const AstClass* const reachedp = it->second.first;
    if (reachedp == classp) return std::string{"as the class "} + it->second.second;
    return "as the class reaches objects of class " + reachedp->prettyNameQ() + ", which "
           + it->second.second;
}

std::vector<std::vector<AstVar*>> RandDispatch::mergedPaths(AstClass* classp) const {
    std::vector<std::vector<AstVar*>> paths;
    if (m_mergedps.empty()) return paths;
    std::vector<AstVar*> path;
    std::unordered_set<const AstClass*> activeps{classp};
    const std::function<void(AstClass*)> walkp = [&](AstClass* holderp) {
        holderp->foreachMember([&](AstClass*, AstVar* varp) {
            AstClass* const handleClassp = randHandleClassp(varp);
            // Others are randomized by their own randomize(), so of their object's class
            if (!handleClassp || !varp->globalConstrained()) return;
            path.push_back(varp);
            if (mergesHandle(holderp, handleClassp)) {
                paths.push_back(path);
            } else if (activeps.insert(handleClassp).second) {
                walkp(handleClassp);
                activeps.erase(handleClassp);
            }
            path.pop_back();
        });
    };
    walkp(classp);
    return paths;
}

//######################################################################
// V3SolverLowering

// Builds the methods of classes copying the random variables of the object into variables of
// it, and those of the objects of its rand class handles by their methods, and assigning them
// back, or discarding the copies. As they are virtual, an object of a derived class copies its
// own variables too, and the code grows with the number of classes, not with the number of paths
// to the objects. A flag of the object, set by copying and cleared by assigning back or
// discarding, makes each object copied once, also if reached again through a cycle of handles.
// The handles are copied too, and the objects assigned back or discarded are those of the
// copies, so each object copied has its flag cleared, also if a callback detaches it during the
// call, and an object a callback attaches is not assigned values copied by an earlier call.
class RandomSaves final {
    VMemberMap& m_memberMap;  // Members of the classes
    const V3SolverLowering::DerivedClassMap& m_derived;  // Directly derived classes
    std::unordered_set<const AstClass*>& m_builtr;  // Classes with the methods
    const std::unordered_set<const AstVar*>& m_stateVarps;  // Other members copied

    AstTask* getCreateTask(AstClass* classp, const char* name) {
        AstTask* taskp = VN_CAST(m_memberMap.findMember(classp, name), Task);
        if (taskp) return taskp;
        taskp = new AstTask{classp->fileline(), name};
        taskp->classMethod(true);
        taskp->isVirtual(classp->isExtended());
        // Rand class handles may hold objects of the same class, such as a tree of objects
        taskp->recursive(true);
        classp->addMembersp(taskp);
        m_memberMap.insert(classp, taskp);
        return taskp;
    }
    // The variable of the object holding the copy of varp, declared by declClassp
    AstVar* getCreateCopyVarp(AstClass* declClassp, AstVar* varp) {
        return getCreateCopyVarp(declClassp, "__Vsaved_" + varp->name(), varp->dtypep(),
                                 varp->fileline());
    }
    // The variable of the object, declared by declClassp, holding a copy of type dtypep
    AstVar* getCreateCopyVarp(AstClass* declClassp, const std::string& name, AstNodeDType* dtypep,
                              FileLine* fl) {
        AstVar* copyp = VN_CAST(m_memberMap.findMember(declClassp, name), Var);
        if (copyp) return copyp;
        copyp = new AstVar{fl, VVarType::MEMBER, name, dtypep};
        declClassp->addMembersp(copyp);
        m_memberMap.insert(declClassp, copyp);
        return copyp;
    }
    // The flag of the object, in the base-most class, so the same for every class of the object
    AstVar* getCreateFlagVarp(AstClass* classp) {
        AstClass* const basep = classp->baseMostClassp();
        AstVar* flagp = VN_CAST(m_memberMap.findMember(basep, FLAG_VAR_NAME), Var);
        if (flagp) return flagp;
        flagp = new AstVar{basep->fileline(), VVarType::MEMBER, FLAG_VAR_NAME,
                           basep->findBitDType()};
        basep->addMembersp(flagp);
        m_memberMap.insert(basep, flagp);
        return flagp;
    }
    // Run the statements of taskp only if the flag is clear when copying, or set otherwise,
    // and set or clear it
    void addFlagGuard(AstClass* classp, AstTask* taskp, bool saving) {
        FileLine* const fl = taskp->fileline();
        AstVar* const flagp = getCreateFlagVarp(classp);
        AstClass* const basep = classp->baseMostClassp();
        AstNodeStmt* const stmtsp
            = taskp->stmtsp() ? taskp->stmtsp()->unlinkFrBackWithNext() : nullptr;
        AstNodeExpr* condp = new AstVarRef{fl, basep, flagp, VAccess::READ};
        if (saving) condp = new AstLogNot{fl, condp};
        AstNodeStmt* const setp
            = new AstAssign{fl, new AstVarRef{fl, basep, flagp, VAccess::WRITE},
                            new AstConst{fl, AstConst::BitTrue{}, saving}};
        taskp->addStmtsp(new AstIf{fl, condp, AstNode::addNextNull(setp, stmtsp)});
    }
    void buildMethods(AstClass* classp) {
        AstTask* const savep = getCreateTask(classp, SAVE_FUNC_NAME);
        AstTask* const restorep = getCreateTask(classp, RESTORE_FUNC_NAME);
        AstTask* const discardp = getCreateTask(classp, DISCARD_FUNC_NAME);
        // An interface class has no variables; the class of the object, implementing it,
        // overrides the methods
        if (!classp->isInterfaceClass()) {
            addClassVars(classp, savep, restorep, discardp);
            addFlagGuard(classp, savep, true);
            addFlagGuard(classp, restorep, false);
            addFlagGuard(classp, discardp, false);
        }
        // An object of a derived class copies its own variables by its override
        const auto it = m_derived.find(classp);
        if (it != m_derived.end()) buildList(it->second);
    }
    void buildList(const std::vector<AstClass*>& classps) {
        for (AstClass* const classp : classps) build(classp);
    }
    // Add the copies of the variables declClassp and its base classes declare
    void addClassVars(AstClass* declClassp, AstTask* savep, AstTask* restorep, AstTask* discardp) {
        for (AstNode* const memberp : declClassp->memberspList()) {
            addMember(declClassp, memberp, savep, restorep, discardp);
        }
        AstClass* const basep = declClassp->baseClassp();
        if (basep) addClassVars(basep, savep, restorep, discardp);
    }
    void addMember(AstClass* declClassp, AstNode* memberp, AstTask* savep, AstTask* restorep,
                   AstTask* discardp) {
        AstVar* const varp = VN_CAST(memberp, Var);
        if (!varp) return;
        if (varp->rand().isRandomizable()) {
            addVar(declClassp, varp, savep, restorep, discardp);
        } else if (m_stateVarps.count(varp)) {
            addValueCopy(declClassp, varp, savep, restorep);
        }
    }
    void addVar(AstClass* declClassp, AstVar* varp, AstTask* savep, AstTask* restorep,
                AstTask* discardp) {
        FileLine* const fl = varp->fileline();
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        const AstUnpackArrayDType* const arrDTypep = VN_CAST(dtypep, UnpackArrayDType);
        const AstClassRefDType* const objDTypep = VN_CAST(dtypep, ClassRefDType);
        const AstClassRefDType* const elemDTypep
            = arrDTypep ? VN_CAST(arrDTypep->subDTypep()->skipRefp(), ClassRefDType) : nullptr;
        // Of an array of handles of any dimensions, the handles' type
        const AstClassRefDType* const nestedElemDTypep
            = VN_CAST(RandomizeUtil::arrayElementDTypep(varp->dtypep()), ClassRefDType);
        if (objDTypep) {
            // The objects of rand handles are kept too; randomize() does not change the
            // handles themselves
            AstVar* const copyp = addCopy(declClassp, varp, savep);
            addObject(new AstVarRef{fl, declClassp, copyp, VAccess::READ}, objDTypep->classp(),
                      savep, restorep, discardp);
        } else if (elemDTypep) {
            // Of a fixed-size array of handles, each element's
            AstVar* const copyp = addCopy(declClassp, varp, savep);
            addElements(declClassp, copyp, arrDTypep->elementsConst(), elemDTypep->classp(), savep,
                        restorep, discardp);
        } else if (arrDTypep && fixedHandleArrayClassp(arrDTypep)) {
            // Of a fixed-size array of fixed-size arrays of handles, each element's
            AstVar* const copyp = addCopy(declClassp, varp, savep);
            addNestedElements(new AstVarRef{fl, declClassp, copyp, VAccess::READ}, arrDTypep,
                              savep, restorep, discardp);
        } else if (!RandomizeUtil::holdsClassHandles(dtypep) || isClearable(dtypep)
                   || nestedElemDTypep) {
            AstVar* const copyp = addValueCopy(declClassp, varp, savep, restorep);
            // Of an array of handles with a dynamic, queue or associative dimension, the objects
            // it holds are kept too, as are those of a fixed-size array: the ones of the copy,
            // which the array holds again when restored. Kept at every call, also when their class
            // cannot fail: the objects the solve may constrain are randomized before the holder's
            // solve, which can still fail after them.
            if (nestedElemDTypep) {
                AstClass* const elemClassp = nestedElemDTypep->classp();
                build(elemClassp);
                savep->addStmtsp(
                    newCopyObjectsCallp(declClassp, copyp, elemClassp, SAVE_FUNC_NAME));
                restorep->addStmtsp(
                    newCopyObjectsCallp(declClassp, copyp, elemClassp, RESTORE_FUNC_NAME));
                discardp->addStmtsp(
                    newCopyObjectsCallp(declClassp, copyp, elemClassp, DISCARD_FUNC_NAME));
            }
            // A copy holding class handles is emptied when no longer needed, or it would keep
            // their objects alive, and through a cycle of handles back to the object, the object
            if (RandomizeUtil::holdsClassHandles(dtypep)) {
                for (AstTask* const taskp : {restorep, discardp})
                    taskp->addStmtsp(newClearp(declClassp, copyp));
            }
        } else if (const AstStructDType* const structp = VN_CAST(dtypep, StructDType)) {
            // Of an unpacked struct, its rand members, so as not to hold copies of the handles
            std::vector<AstMemberDType*> path;
            addStructMembers(declClassp, varp, structp, path, savep, restorep, discardp);
        }
        // Other values holding class handles, as arrays of structs, are not copied, nor restored
    }
    // The member of varp of declClassp at path, through unpacked struct members
    static AstNodeExpr* newMemberPathp(AstClass* declClassp, AstVar* varp,
                                       const std::vector<AstMemberDType*>& path, VAccess access) {
        FileLine* const fl = varp->fileline();
        AstNodeExpr* exprp = new AstVarRef{fl, declClassp, varp, access};
        for (AstMemberDType* const memberp : path) exprp = new AstStructSel{fl, exprp, memberp};
        return exprp;
    }
    // Add the copies of the rand members of structp, the unpacked struct of varp at path, holding
    // class handles: of a member not holding any, the value; of a member handle, its object's
    // variables; of a member struct, its members'
    void addStructMembers(AstClass* declClassp, AstVar* varp, const AstStructDType* structp,
                          std::vector<AstMemberDType*>& path, AstTask* savep, AstTask* restorep,
                          AstTask* discardp) {
        FileLine* const fl = varp->fileline();
        for (AstMemberDType* memberp = structp->membersp(); memberp;
             memberp = VN_AS(memberp->nextp(), MemberDType)) {
            if (!memberp->rand().isRandomizable()) continue;
            const AstNodeDType* const subp = memberp->subDTypep()->skipRefp();
            path.push_back(memberp);
            std::string name = "__Vsaved_" + varp->name();
            for (const AstMemberDType* const pathp : path) name += "__" + pathp->name();
            if (!RandomizeUtil::holdsClassHandles(subp)) {
                AstVar* const copyp
                    = getCreateCopyVarp(declClassp, name, memberp->subDTypep(), fl);
                savep->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, declClassp, copyp, VAccess::WRITE},
                                  newMemberPathp(declClassp, varp, path, VAccess::READ)});
                restorep->addStmtsp(
                    new AstAssign{fl, newMemberPathp(declClassp, varp, path, VAccess::WRITE),
                                  new AstVarRef{fl, declClassp, copyp, VAccess::READ}});
            } else if (const AstClassRefDType* const objDTypep = VN_CAST(subp, ClassRefDType)) {
                AstVar* const copyp
                    = getCreateCopyVarp(declClassp, name, memberp->subDTypep(), fl);
                savep->addStmtsp(
                    new AstAssign{fl, new AstVarRef{fl, declClassp, copyp, VAccess::WRITE},
                                  newMemberPathp(declClassp, varp, path, VAccess::READ)});
                addObject(new AstVarRef{fl, declClassp, copyp, VAccess::READ}, objDTypep->classp(),
                          savep, restorep, discardp);
            } else if (const AstStructDType* const subStructp = VN_CAST(subp, StructDType)) {
                addStructMembers(declClassp, varp, subStructp, path, savep, restorep, discardp);
            }
            path.pop_back();
        }
    }
    // Whether a value of dtypep is emptied by a method
    static bool isClearable(const AstNodeDType* dtypep) {
        return VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, QueueDType)
               || VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, WildcardArrayDType);
    }
    // One index per dimension of copyp, outermost first. With toClearable, stop before the first
    // dynamic, queue or associative dimension.
    static std::vector<AstVar*> newCopyIdxVarps(AstVar* copyp, bool toClearable) {
        // Named apart for the two loops of a function, one calling the objects, one clearing
        const std::string prefix = copyp->name() + (toClearable ? "__Vc" : "__Vi");
        FileLine* const fl = copyp->fileline();
        std::vector<AstVar*> idxVarps;
        for (const AstNodeDType* dtypep = copyp->dtypep()->skipRefp();
             dtypep->isNonPackedArray() && !(toClearable && isClearable(dtypep));
             dtypep = dtypep->subDTypep()->skipRefp()) {
            const AstAssocArrayDType* const assocDtp = VN_CAST(dtypep, AssocArrayDType);
            AstNodeDType* const idxDtp = assocDtp ? assocDtp->keyDTypep()
                                         : VN_IS(dtypep, WildcardArrayDType)
                                             ? copyp->findStringDType()
                                             : copyp->findIntDType();
            AstVar* const idxVarp = new AstVar{
                fl, VVarType::BLOCKTEMP,
                prefix + (idxVarps.empty() ? "" : std::to_string(idxVarps.size())), idxDtp};
            idxVarp->funcLocal(true);
            idxVarp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            idxVarps.push_back(idxVarp);
        }
        return idxVarps;
    }
    // The statement stmtp, in a loop over copyp with idxVarps
    static AstNodeStmt* newCopyForeachp(AstClass* declClassp, AstVar* copyp,
                                        const std::vector<AstVar*>& idxVarps, AstNodeStmt* stmtp) {
        if (idxVarps.empty()) return stmtp;
        FileLine* const fl = copyp->fileline();
        AstVar* idxVarsp = nullptr;
        for (AstVar* const idxVarp : idxVarps) idxVarsp = AstNode::addNextNull(idxVarsp, idxVarp);
        AstForeachHeader* const headerp = new AstForeachHeader{
            fl, new AstVarRef{fl, declClassp, copyp, VAccess::READ}, idxVarsp};
        return new AstForeach{fl, headerp, stmtp};
    }
    // Call the method name of each object, of elemClassp or a derived class, that the copy
    // copyp of an array of handles holds, of any dimensions
    AstNodeStmt* newCopyObjectsCallp(AstClass* declClassp, AstVar* copyp, AstClass* elemClassp,
                                     const char* name) {
        FileLine* const fl = copyp->fileline();
        const std::vector<AstVar*> idxVarps = newCopyIdxVarps(copyp, false);
        AstNodeExpr* const elemp = RandomizeUtil::newElemSelp(
            fl, new AstVarRef{fl, declClassp, copyp, VAccess::READ}, idxVarps);
        AstNodeStmt* const callp = newObjectCallp(elemp, elemClassp, name, false);
        VL_DO_DANGLING(elemp->deleteTree(), elemp);
        return newCopyForeachp(declClassp, copyp, idxVarps, callp);
    }
    // Empty the copy copyp, or, under its fixed-size dimensions, each of its elements that is a
    // dynamic array, a queue or an associative array
    static AstNodeStmt* newClearp(AstClass* declClassp, AstVar* copyp) {
        FileLine* const fl = copyp->fileline();
        const std::vector<AstVar*> idxVarps = newCopyIdxVarps(copyp, true);
        AstNodeExpr* const elemp = RandomizeUtil::newElemSelp(
            fl, new AstVarRef{fl, declClassp, copyp, VAccess::WRITE}, idxVarps);
        const AstNodeDType* const dtypep = elemp->dtypep()->skipRefp();
        const bool assoc = VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, WildcardArrayDType);
        AstCMethodHard* const clearp
            = new AstCMethodHard{fl, elemp, assoc ? VCMethod::ASSOC_CLEAR : VCMethod::DYN_CLEAR};
        clearp->dtypeSetVoid();
        return newCopyForeachp(declClassp, copyp, idxVarps, clearp->makeStmt());
    }
    // The class of the objects of dtypep, a fixed-size array of handles, also of fixed-size
    // arrays of them, or nullptr
    static AstClass* fixedHandleArrayClassp(const AstNodeDType* dtypep) {
        while (const AstUnpackArrayDType* const arrp = VN_CAST(dtypep, UnpackArrayDType)) {
            dtypep = arrp->subDTypep()->skipRefp();
        }
        const AstClassRefDType* const objDTypep = VN_CAST(dtypep, ClassRefDType);
        return objDTypep ? objDTypep->classp() : nullptr;
    }
    // Keep the objects of the elements of fromp, of dtypep, a fixed-size array of handles or of
    // fixed-size arrays of them, consuming fromp
    void addNestedElements(AstNodeExpr* fromp, const AstNodeDType* dtypep, AstTask* savep,
                           AstTask* restorep, AstTask* discardp) {
        if (const AstClassRefDType* const objDTypep = VN_CAST(dtypep, ClassRefDType)) {
            addObject(fromp, objDTypep->classp(), savep, restorep, discardp);
            return;
        }
        const AstUnpackArrayDType* const arrDTypep = VN_AS(dtypep, UnpackArrayDType);
        for (int i = 0; i < arrDTypep->elementsConst(); ++i) {
            addNestedElements(new AstArraySel{fromp->fileline(), fromp->cloneTree(false), i},
                              arrDTypep->subDTypep()->skipRefp(), savep, restorep, discardp);
        }
        VL_DO_DANGLING(fromp->deleteTree(), fromp);
    }
    void addElements(AstClass* declClassp, AstVar* varp, int elements, AstClass* elemClassp,
                     AstTask* savep, AstTask* restorep, AstTask* discardp) {
        for (int i = 0; i < elements; ++i) {
            addElement(declClassp, varp, i, elemClassp, savep, restorep, discardp);
        }
    }
    void addElement(AstClass* declClassp, AstVar* varp, int i, AstClass* elemClassp,
                    AstTask* savep, AstTask* restorep, AstTask* discardp) {
        FileLine* const fl = varp->fileline();
        addObject(new AstArraySel{fl, new AstVarRef{fl, declClassp, varp, VAccess::READ}, i},
                  elemClassp, savep, restorep, discardp);
    }
    // The copy of varp of declClassp, assigned when copying. A static variable is copied by each
    // object, so whichever objects are null
    AstVar* addCopy(AstClass* declClassp, AstVar* varp, AstTask* savep) {
        FileLine* const fl = varp->fileline();
        AstVar* const copyp = getCreateCopyVarp(declClassp, varp);
        savep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, declClassp, copyp, VAccess::WRITE},
                                       new AstVarRef{fl, declClassp, varp, VAccess::READ}});
        return copyp;
    }
    // As addCopy, and the copy assigned back to varp
    AstVar* addValueCopy(AstClass* declClassp, AstVar* varp, AstTask* savep, AstTask* restorep) {
        FileLine* const fl = varp->fileline();
        AstVar* const copyp = addCopy(declClassp, varp, savep);
        restorep->addStmtsp(new AstAssign{fl, new AstVarRef{fl, declClassp, varp, VAccess::WRITE},
                                          new AstVarRef{fl, declClassp, copyp, VAccess::READ}});
        return copyp;
    }
    // Call the methods of the object of the handle copy objp, of objClassp or a derived class, if
    // not null, then, when assigning back or discarding, null the copy, so it does not keep the
    // object alive; delete objp
    void addObject(AstNodeExpr* objp, AstClass* objClassp, AstTask* savep, AstTask* restorep,
                   AstTask* discardp) {
        build(objClassp);
        savep->addStmtsp(newObjectCallp(objp, objClassp, SAVE_FUNC_NAME, false));
        restorep->addStmtsp(newObjectCallp(objp, objClassp, RESTORE_FUNC_NAME, true));
        discardp->addStmtsp(newObjectCallp(objp, objClassp, DISCARD_FUNC_NAME, true));
        VL_DO_DANGLING(objp->deleteTree(), objp);
    }
    AstNodeStmt* newObjectCallp(AstNodeExpr* objp, AstClass* objClassp, const char* name,
                                bool clear) {
        FileLine* const fl = objp->fileline();
        AstTask* const taskp = getCreateTask(objClassp, name);
        AstMethodCall* const callp = new AstMethodCall{fl, objp->cloneTree(false), name};
        callp->taskp(taskp);
        callp->dtypeSetVoid();
        AstNodeStmt* const stmtsp = callp->makeStmt();
        if (clear) {
            AstNodeExpr* const lhsp = objp->cloneTree(false);
            V3LinkLValue::linkLValueSet(lhsp);
            stmtsp->addNext(new AstAssign{fl, lhsp, new AstConst{fl, AstConst::Null{}}});
        }
        return new AstIf{
            fl, new AstNeq{fl, objp->cloneTree(false), new AstConst{fl, AstConst::Null{}}},
            stmtsp};
    }

public:
    static constexpr const char* SAVE_FUNC_NAME = "__VsaveRand";
    static constexpr const char* RESTORE_FUNC_NAME = "__VrestoreRand";
    static constexpr const char* DISCARD_FUNC_NAME = "__VdiscardRand";
    static constexpr const char* FLAG_VAR_NAME = "__VsavedRand";

    RandomSaves(VMemberMap& memberMap, const V3SolverLowering::DerivedClassMap& derived,
                std::unordered_set<const AstClass*>& builtr,
                const std::unordered_set<const AstVar*>& stateVarps)
        : m_memberMap{memberMap}
        , m_derived{derived}
        , m_builtr{builtr}
        , m_stateVarps{stateVarps} {}
    // Build the methods of classp, once
    void build(AstClass* classp) {
        if (m_builtr.emplace(classp).second) buildMethods(classp);
    }
    // Call of the method name of this object, of classp or a derived class
    AstNodeStmt* newThisCallp(AstClass* classp, const char* name) {
        return (new AstTaskRef{classp->fileline(), getCreateTask(classp, name)})->makeStmt();
    }
    // Reference to the flag of this object, of classp or a derived class
    AstVarRef* newThisFlagRefp(AstClass* classp, VAccess access) {
        return new AstVarRef{classp->fileline(), classp->baseMostClassp(),
                             getCreateFlagVarp(classp), access};
    }
    bool built(const AstClass* classp) const { return m_builtr.count(classp); }
    // Value of VlRandomizeCall::Origin::MEMBER_WALK, fixed by the runtime
    static constexpr uint32_t ORIGIN_MEMBER_WALK = 2;
    // Leave the post phase of the class randomize() of classp, the statements of postIfp, to the
    // call holding the copies of the object, if any: the object's flag is set then, and that
    // call's post phase reaches the object
    void deferPost(AstClass* classp, AstIf* postIfp, AstVar* originVarp) {
        FileLine* const fl = postIfp->fileline();
        AstNodeExpr* const heldp = newThisFlagRefp(classp, VAccess::READ);
        // Only a call by the walk of an object holding it, VlRandomizeCall::Origin::MEMBER_WALK:
        // a call by user code runs it before returning
        AstNodeExpr* const walkedp = new AstEq{
            fl, new AstVarRef{fl, originVarp, VAccess::READ},
            new AstConst{fl, AstConst::WidthedValue{}, originVarp->width(), ORIGIN_MEMBER_WALK}};
        AstNodeExpr* const leftp = new AstLogAnd{fl, walkedp, heldp};
        postIfp->addThensp(
            new AstIf{fl, new AstLogNot{fl, leftp}, postIfp->thensp()->unlinkFrBackWithNext()});
    }
};

AstTask* RandSetupTasks::getCreate(AstClass* classp) {
    const auto pair = m_taskOf.emplace(classp, nullptr);
    if (!pair.second) return pair.first->second;
    AstTask* const taskp = new AstTask{classp->fileline(), "__Vrand_setup"};
    taskp->classMethod(true);
    classp->addMembersp(taskp);
    m_memberMap.insert(classp, taskp);
    pair.first->second = taskp;
    m_taskps.emplace_back(classp, taskp);
    return taskp;
}

AstNodeStmt* V3SolverLowering::addFailureRestore(AstFunc* funcp, AstClass* classp) {
    if (!m_derivedBuilt) {
        m_derivedBuilt = true;
        v3Global.rootp()->foreach([&](AstClass* derivedp) { addDerivedClass(derivedp); });
    }
    RandomSaves saves{m_memberMap, m_derivedClassps, m_savedClasses, m_savedStateVarps};
    m_restoreClassps.push_back(classp);
    // A randomize() of an object already copied by the call randomizing another one, as its
    // member, leaves its copies to that call
    FileLine* const fl = funcp->fileline();
    AstVar* const ownerp = new AstVar{fl, VVarType::BLOCKTEMP, m_uniqueNames.get("__VsavedHere"),
                                      classp->findBitDType()};
    ownerp->funcLocal(true);
    ownerp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
    funcp->addDeclsp(ownerp);
    funcp->addStmtsp(
        new AstAssign{fl, new AstVarRef{fl, ownerp, VAccess::WRITE},
                      new AstLogNot{fl, saves.newThisFlagRefp(classp, VAccess::READ)}});
    funcp->addStmtsp(saves.newThisCallp(classp, RandomSaves::SAVE_FUNC_NAME));
    return new AstIf{fl, new AstVarRef{fl, ownerp, VAccess::READ},
                     new AstIf{fl, new AstVarRef{fl, funcp->fvarp(), VAccess::READ},
                               saves.newThisCallp(classp, RandomSaves::DISCARD_FUNC_NAME),
                               saves.newThisCallp(classp, RandomSaves::RESTORE_FUNC_NAME)}};
}
void V3SolverLowering::buildFailureRestores() {
    RandomSaves saves{m_memberMap, m_derivedClassps, m_savedClasses, m_savedStateVarps};
    for (AstClass* const classp : m_restoreClassps) saves.build(classp);
}
void V3SolverLowering::deferNestedPost(AstClass* classp, AstIf* postIfp, AstVar* originVarp) {
    RandomSaves saves{m_memberMap, m_derivedClassps, m_savedClasses, m_savedStateVarps};
    // Only an object whose variables a call holding it copies has its post phase left to it
    if (saves.built(classp) && !classp->isInterfaceClass()) {
        saves.deferPost(classp, postIfp, originVarp);
        m_walkedClasses.insert(classp);
    }
}
void V3SolverLowering::markWalkCalls() {
    // A handle of a class whose objects, of it or a derived class, may leave their post phases
    std::unordered_set<const AstClass*> leavingps;
    for (const AstClass* classp : m_walkedClasses) {
        for (; classp && leavingps.insert(classp).second; classp = classp->baseClassp()) {}
    }
    for (const auto& call : m_walkCalls) {
        if (!leavingps.count(call.first)) continue;
        AstNodeStmt* const markp = call.second;
        markp->replaceWith(new AstCStmt{markp->fileline(), "VlRandomizeCall::walkCall();"});
        VL_DO_DANGLING(markp->deleteTree(), markp);
    }
    m_walkCalls.clear();
}
void V3SolverLowering::addDerivedClass(AstClass* classp) {
    // Also the classes implementing an interface class
    for (const AstClassExtends* const extendsp : classp->extendspList()) {
        m_derivedClassps[extendsp->classp()].push_back(classp);
    }
}
