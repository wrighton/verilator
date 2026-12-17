// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Convert forceable signals, process force/release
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
//  V3Force's Transformations:
//
//  For each forceable var/net "<name>":
//    - Create <name>__VforceVec (VlForceVec) to track active force ranges
//    - Create <name>__VforceRHS<ID> vars to hold RHS shadow values
//    - Add continuous assignments: <name>__VforceRHS<ID> = RHS
//
//  For each `force <name>[range] = <RHS>` with ID:
//    - <name>__VforceVec.addForce(lsb, msb, &__VforceRHS, rhsLsb)
//
//  For each `release <name>[range]`:
//    - If not continuously driven: <name> = VlForceVec::read(<name>, __VforceVec)
//    - <name>__VforceVec.release(lsb, msb)
//
//  For each read of <name>:
//    - Replace with: VlForceVec::read(<name>, __VforceVec)
//
//  A member of a variable that is not bitwise, as of an unpacked structure, is forced at the
//  index of its path. A packed part, a packed member or an element of an array member, is
//  forced by bit ranges of the element at the part's index, as a vector is.
//
//  An element of an unpacked array of unpacked structures of plain data (see isPlainDataDType)
//  is forced, as are its members, as byte ranges of the element, so a member apart from the
//  others. Forces of other parts of elements that are not bitwise are unsupported.
//
//  A variable the VPI can force has public force controls, which its readers use. For the
//  forces in code of such a variable, the force value keeps following their RHS:
//    - Each such force has an owner index, 1 and up. The per-bit owner index of the force
//      value, 0 if none, is held in bit planes <name>__VforceOwner<bit>
//    - <name>__VforceVpi has the bits the VPI forced last, which no force in code owns
//    - A force sets the owner index of its bits and clears their VPI-forced bits; a release
//      clears both
//    - On a change of a force's RHS shadow, its owned bits of the force value take its value
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Force.h"

#include "V3SharedTmps.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"
#include "V3VNUserAllocator.h"

VL_DEFINE_DEBUG_FUNCTIONS;

// Which RHS shadows a force-aware read depends on
struct RhsReadDeps final {
    const AstVarScope* m_writtenVscp = nullptr;  // Shadow written by the reading statement
    int m_lsb = 0;  // Lowest bit or array element the read selects
    int m_msb = std::numeric_limits<int>::max();  // Highest bit or element the read selects
    bool m_continuous = false;  // Read by a continuous assignment
};

class ForceState final {
public:
    struct ForceRange VL_NOT_FINAL {
        int m_rangeLsb = 0;  // VlForceVec range: bit index or array element index
        int m_rangeMsb = 0;  // VlForceVec range: bit index or array element index
        int m_padLsb = 0;  // Bit positions for RHS padding
        int m_padMsb = 0;  // Bit positions for RHS padding
        int m_partWidth = 0;  // Width of the packed part forced by bit ranges, 0 if none
    };

    struct ForceInfo final : ForceRange {
        // MEMBERS
        int m_forceId = 0;  // Unique (per signal) variable of this force assignment
        bool m_hasArraySel = false;  // If this has an array select on LHS
        bool m_isExternal = false;  // Synthetic force for the public force controls
        bool m_skipRdRefresh = false;  // finalizeRhsVars's force-rd-update block refreshes forceRd
        AstVarScope* m_rhsVarVscp = nullptr;  // Scope of the var containing RHSID
        AstVarScope* m_activeVscp = nullptr;  // Enables evaluation of a live function RHS
        AstNodeExpr* m_rhsExprp = nullptr;  // Expression on RHS of this force assignment
        bool m_hasOpaquePath = false;  // Forces a member of a variable that is not bitwise
        // Owner index of the public force value bits this force keeps in sync with its RHS;
        // nonzero for a force in code of an externally forceable variable
        uint32_t m_ownerId = 0;

        ForceInfo() = default;
        ForceInfo(int rangeLsb, int rangeMsb, int padLsb, int padMsb, int forceId,
                  bool hasArraySel, AstVarScope* rhsVarVscp, AstNodeExpr* rhsExprp)
            : m_forceId{forceId}
            , m_hasArraySel{hasArraySel}
            , m_rhsVarVscp{rhsVarVscp}
            , m_rhsExprp{rhsExprp} {
            m_rangeLsb = rangeLsb;
            m_rangeMsb = rangeMsb;
            m_padLsb = padLsb;
            m_padMsb = padMsb;
        }
    };

    // The members of a variable that is not bitwise forced by path, with their path indices.
    // Those of a variable read through a virtual interface are shared by all of its scopes, as
    // the interface selects the scope at runtime.
    struct ForcePaths final {
        std::unordered_map<string, int> m_pathToIndex;
        std::vector<AstNodeExpr*> m_pathps;  // Path of each path index from 1, owned
        bool m_wholeForced = false;  // The whole of the variable is forced in some scope
        ~ForcePaths() {
            for (AstNodeExpr*& pathp : m_pathps) VL_DO_DANGLING(pathp->deleteTree(), pathp);
        }
    };

    struct VarForceInfo final {
        AstVarScope* m_forceVecVscp = nullptr;  // Scope of the __VforceVec (VlForceVec) variable
        // Scope of the __VforceDeps variable, made for the first read using it
        mutable AstVarScope* m_forceDepsVscp = nullptr;
        // Number of references to RHS shadows continuous reads of all forces made before it
        mutable std::size_t m_contReadRefs = 0;
        AstVarScope* m_forceRdVscp = nullptr;  // Scope of the __VforceRd (read-back) variable
        AstVarScope* m_forceEnVscp = nullptr;  // Scope of the __VforceEn (force enable) variable
        AstVarScope* m_forceValVscp = nullptr;  // Scope of the __VforceVal (force value) variable
        // Scopes of the bit planes of the owner index of the force value bits, lowest first
        std::vector<AstVarScope*> m_ownerVscps;
        AstVarScope* m_forceVpiVscp = nullptr;  // Scope of the __VforceVpi variable
        // Scope of the force value as the forces in code last wrote it
        AstVarScope* m_forceValSyncedVscp = nullptr;
        AstVarScope* m_varVscp = nullptr;  // Scope of the forced (original) variable
        AstVar* m_varp = nullptr;  // The forced (original) variable
        AstScope* m_scopep = nullptr;  // Scope containing the forced variable
        std::unordered_map<AstAssignForce*, ForceInfo> m_forces;
        ForcePaths* m_pathsp = nullptr;  // Forced members of the variable
        std::set<int> m_pathIndices;  // Indices of the members forced in this scope, ascending
        // Index of the forces of this variable, to find those a read selects. Built when the
        // number of forces last changed.
        mutable std::vector<const ForceInfo*> m_forcesByRange;  // The forces, by ascending range
        mutable std::vector<int> m_maxMsbTree;  // Highest range end in each span of them
        mutable std::size_t m_indexedForces = 0;  // Number of forces the index was built from
        mutable int m_maxForceLsb = 0;  // Highest range start of the forces
        mutable int m_minForceMsb = 0;  // Lowest range end of the forces

    private:
        void buildRangeIndex() const {
            if (m_indexedForces == m_forces.size()) return;
            m_indexedForces = m_forces.size();
            m_forcesByRange.clear();
            m_forcesByRange.reserve(m_forces.size());
            for (const auto& it : m_forces) m_forcesByRange.push_back(&it.second);
            std::sort(m_forcesByRange.begin(), m_forcesByRange.end(),
                      [](const ForceInfo* ap, const ForceInfo* bp) {
                          if (ap->m_rangeLsb != bp->m_rangeLsb) {
                              return ap->m_rangeLsb < bp->m_rangeLsb;
                          }
                          return ap->m_forceId < bp->m_forceId;
                      });
            // A binary tree over the forces, each node holding the highest range end below it,
            // so a query skips a span of forces that cannot reach the read
            m_maxMsbTree.assign(4 * m_forcesByRange.size() + 4, -1);
            if (!m_forcesByRange.empty()) buildMaxMsb(1, 0, m_forcesByRange.size());
            m_maxForceLsb = std::numeric_limits<int>::min();
            m_minForceMsb = std::numeric_limits<int>::max();
            for (const ForceInfo* const finfop : m_forcesByRange) {
                m_maxForceLsb = std::max(m_maxForceLsb, finfop->m_rangeLsb);
                m_minForceMsb = std::min(m_minForceMsb, finfop->m_rangeMsb);
            }
        }

        // Fill the highest range end of 'node', covering the sorted forces 'begin' to 'end'
        int buildMaxMsb(std::size_t node, std::size_t begin, std::size_t end) const {
            if (end - begin == 1) return m_maxMsbTree[node] = m_forcesByRange[begin]->m_rangeMsb;
            const std::size_t mid = (begin + end) / 2;
            return m_maxMsbTree[node] = std::max(buildMaxMsb(2 * node, begin, mid),
                                                 buildMaxMsb(2 * node + 1, mid, end));
        }

        // Add the forces of 'node', covering the sorted forces 'nodeBegin' to 'nodeEnd', that
        // can supply bits or elements at or above 'lsb', of those before 'limit'
        void forcesReaching(std::size_t node, std::size_t nodeBegin, std::size_t nodeEnd,
                            std::size_t limit, int lsb, std::vector<const ForceInfo*>& out) const {
            if (nodeBegin >= limit || m_maxMsbTree[node] < lsb) return;
            if (nodeEnd - nodeBegin == 1) {
                out.push_back(m_forcesByRange[nodeBegin]);
                return;
            }
            const std::size_t mid = (nodeBegin + nodeEnd) / 2;
            forcesReaching(2 * node, nodeBegin, mid, limit, lsb, out);
            forcesReaching(2 * node + 1, mid, nodeEnd, limit, lsb, out);
        }

        static void buildForcePathKeyRecurse(AstNodeExpr* nodep, string& out) {
            if (VN_IS(nodep, VarRef) || VN_IS(nodep, MemberRef)) return;
            if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
                buildForcePathKeyRecurse(selp->fromp(), out);
                out += "|S" + cvtToStr(selp->lsbConst()) + ":" + cvtToStr(selp->widthConst());
                return;
            }
            if (AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
                AstNodeExpr* const fromp = selp->fromp();
                buildForcePathKeyRecurse(fromp, out);
                out += "|T" + selp->name();
                return;
            }
            if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
                buildForcePathKeyRecurse(selp->fromp(), out);
                const AstConst* const indexp = VN_CAST(selp->bitp(), Const);
                UASSERT_OBJ(indexp, selp, "Unsupported: force on non-constant array select");
                out += "|A" + cvtToStr(indexp->toSInt());
                return;
            }
            nodep->v3fatalSrc("Unsupported: opaque force path selector "
                              << nodep->prettyTypeNameQ());
        }

    public:
        // A key of the selections of the path 'nodep' from its variable, or member of a
        // virtual interface
        static string forcePathKey(AstNodeExpr* nodep) {
            string out;
            buildForcePathKeyRecurse(nodep, out);
            return out;
        }
        // Whether the path of key 'key' is within, not equal to, the path of key 'outer'
        static bool isWithinPathKey(const string& key, const string& outer) {
            return key.size() > outer.size() && key[outer.size()] == '|'
                   && key.compare(0, outer.size(), outer) == 0;
        }

        // Path index 0 is the whole variable
        int getOrCreateForcePathIndex(AstNodeExpr* nodep) {
            const auto pair = m_pathsp->m_pathToIndex.emplace(
                forcePathKey(nodep), static_cast<int>(m_pathsp->m_pathps.size()) + 1);
            if (pair.second) m_pathsp->m_pathps.push_back(nodep->cloneTreePure(false));
            m_pathIndices.emplace(pair.first->second);
            return pair.first->second;
        }
        AstNodeExpr* pathp(int index) const { return m_pathsp->m_pathps[index - 1]; }
        // The path indices of the paths within the path at 'index', all if 0, the whole
        // variable, in ascending order
        std::vector<int> enclosedPathIndices(int index) const {
            std::vector<int> indices;
            const string key = index ? forcePathKey(pathp(index)) : "";
            for (const int pathIndex : m_pathIndices) {
                const string pathKey = forcePathKey(pathp(pathIndex));
                if (isWithinPathKey(pathKey, key)) indices.push_back(pathIndex);
            }
            std::sort(indices.begin(), indices.end());
            return indices;
        }

        // Whether every force has a range that can supply some of bits or elements 'lsb' to 'msb'
        bool allForcesInRange(int lsb, int msb) const {
            buildRangeIndex();
            return !m_forcesByRange.empty() && m_maxForceLsb <= msb && m_minForceMsb >= lsb;
        }

        // The forces whose range can supply bits or elements 'lsb' to 'msb', in force order
        std::vector<const ForceInfo*> forcesInRange(int lsb, int msb) const {
            buildRangeIndex();
            std::vector<const ForceInfo*> forceps;
            if (m_forcesByRange.empty()) return forceps;
            // Forces starting above the read supply none of it
            const std::size_t limit = static_cast<std::size_t>(
                std::upper_bound(m_forcesByRange.begin(), m_forcesByRange.end(), msb,
                                 [](int bit, const ForceInfo* ap) { return bit < ap->m_rangeLsb; })
                - m_forcesByRange.begin());
            forcesReaching(1, 0, m_forcesByRange.size(), limit, lsb, forceps);
            std::sort(forceps.begin(), forceps.end(),
                      [](const ForceInfo* ap, const ForceInfo* bp) {
                          return ap->m_forceId < bp->m_forceId;
                      });
            return forceps;
        }

        int findForcePathIndex(AstNodeExpr* nodep) const {
            const auto it = m_pathsp->m_pathToIndex.find(forcePathKey(nodep));
            return it != m_pathsp->m_pathToIndex.end() ? it->second : -1;
        }
    };

    struct ForceHelperVars final {
        AstVar* m_rdVarp = nullptr;  // The __VforceRd (read-back) variable
        AstVar* m_enVarp = nullptr;  // The __VforceEn (force enable) variable
        AstVar* m_valVarp = nullptr;  // The __VforceVal (force value) variable
        AstVar* m_vpiVarp = nullptr;  // The __VforceVpi (bits forced through the VPI) variable
    };

    struct ArraySelInfo final {
        std::vector<AstArraySel*> m_sels;  // Array selects collected along the path, outer first
        bool m_hasBitSel = false;  // Bit-select was found along the path too
    };

    struct ForceRangeInfo final : ForceRange {
        bool m_hasArraySel = false;  // LHS has an array select
        ArraySelInfo m_arrayInfo;  // Array-select information collected for the LHS
    };

private:
    using ScopeVarCache = std::unordered_map<const AstVar*, AstVarScope*>;

    // NODE STATE
    //  AstVarRef::user1      -> bool.  Not to replace reference
    //  AstMemberRef::user1   -> bool.  Not to replace member read
    //  AstAssignForce::user2 -> bool.  Force is synthetic (externally forceable)
    //  AstVar::user3         -> ForceHelperVars via m_forceHelperVarsByVar
    const VNUser1InUse m_user1InUse;
    const VNUser2InUse m_user2InUse;

public:
    using ForceHelperVarsByVar = VNUser3Allocator<AstVar, ForceHelperVars>;
    // Raw-variable reads never to replace, even in the other pass (see markPermanentlyProtected)
    using ProtectedVarRefSet = std::unordered_set<const AstVarRef*>;
    // AstVarScopes with force-rd-update logic already generated, by either pass
    using BuiltVarScopeSet = std::unordered_set<const AstVarScope*>;

private:
    ForceHelperVarsByVar& m_forceHelperVarsByVar;
    std::vector<VarForceInfo> m_varInfos;  // Indexed by stable variable ID
    mutable AstCDType* m_forceDepsDtypep = nullptr;  // The VlForceDeps type, once needed
    std::unordered_map<AstVarScope*, int> m_varToId;
    std::unordered_map<const AstVar*, AstVar*>
        m_forceVecVars;  // Shared declarations across scopes
    std::unordered_set<const AstVar*> m_memberReadVars;  // Variables read through an interface
    std::unordered_map<const AstVar*, ForcePaths> m_sharedPaths;  // Of m_memberReadVars
    std::unordered_map<const AstVarScope*, ForcePaths> m_scopePaths;  // Of other variables
    std::unordered_set<AstVar*> m_clockedWrites;
    std::unordered_map<AstVar*, std::vector<ForceInfo*>> m_rhsDepToForces;
    std::unordered_map<AstScope*, ScopeVarCache> m_scopeVarCaches;
    bool m_doingAssign = false;  // If true, we're processing procedural continuous assign
                                 // statements instead of force statements
    ProtectedVarRefSet& m_permanentlyProtected;
    BuiltVarScopeSet& m_forceRdUpdateBuilt;
    VDouble0 m_statSyncedForceVars;  // Statistic tracking

public:
    ForceState(bool doingAssign, ForceHelperVarsByVar& forceHelperVarsByVar,
               ProtectedVarRefSet& permanentlyProtected, BuiltVarScopeSet& forceRdUpdateBuilt)
        : m_forceHelperVarsByVar{forceHelperVarsByVar}
        , m_doingAssign{doingAssign}
        , m_permanentlyProtected{permanentlyProtected}
        , m_forceRdUpdateBuilt{forceRdUpdateBuilt} {}
    ~ForceState() {
        if (!m_doingAssign) {
            V3Stats::addStat("Force, public values synced with forces in code",
                             m_statSyncedForceVars);
        }
    }
    VL_UNCOPYABLE(ForceState);
    mutable int m_composedCount = 0;  // Number of composed reads made, to name their variables
    // Variables whose elements are not forced as bytes (see bytesElemp), as a force or release
    // selects bits of an element of an array member, which is forced at its own flattened index
    std::unordered_set<const AstVarScope*> m_bitPathVscps;

    // STATIC METHODS
    // forceVec.release(index, index) of the path at 'index' of a variable that is not bitwise
    static AstNodeStmt* newPathReleasep(const VarForceInfo& varInfo, FileLine* flp, int index) {
        AstCMethodHard* const callp
            = new AstCMethodHard{flp, new AstVarRef{flp, varInfo.m_forceVecVscp, VAccess::WRITE},
                                 VCMethod::FORCE_RELEASE, makeConst32(flp, index)};
        callp->addPinsp(makeConst32(flp, index));
        callp->dtypeSetVoid();
        return callp->makeStmt();
    }
    static AstConst* makeZeroConst(AstNode* nodep, int width) {
        V3Number zero{nodep, width};
        zero.setAllBits0();
        return new AstConst{nodep->fileline(), zero};
    }

    static AstConst* makeConst32(FileLine* flp, int value) {
        return new AstConst{flp, AstConst::WidthedValue{}, 32, static_cast<uint32_t>(value)};
    }

    static AstConst* makeRangeMaskConst(AstNode* nodep, int width, int lsb, int msb) {
        V3Number mask{nodep, width};
        mask.setAllBits0();
        for (int bit = lsb; bit <= msb; ++bit) mask.setBit(bit, 1);
        return new AstConst{nodep->fileline(), mask};
    }

    // Mask of the force value bits a force or release of a variable covers
    static AstNodeExpr* makeOwnMask(AstNode* nodep, AstVar* varp, const ForceRange& range) {
        if (!isBitwiseDType(varp)) return makeRangeMaskConst(nodep, 1, 0, 0);
        return makeRangeMaskConst(nodep, varp->width(), range.m_rangeLsb, range.m_rangeMsb);
    }

    // Statements making 'ownerId' the owner index of the force value bits in 'range', which
    // the VPI then no longer forces
    static AstNodeStmt* makeOwnerStmts(FileLine* flp, AstNode* nodep, AstVar* varp,
                                       const VarForceInfo& varInfo, const ForceRange& range,
                                       uint32_t ownerId) {
        if (varInfo.m_ownerVscps.empty()) return nullptr;
        AstNodeStmt* stmtsp = nullptr;
        const auto addMaskAssign = [&](AstVarScope* vscp, bool set) {
            // vscp = vscp | mask; or vscp = vscp & ~mask;
            AstNodeExpr* const oldp = new AstVarRef{flp, vscp, VAccess::READ};
            AstNodeExpr* const maskp = makeOwnMask(nodep, varp, range);
            AstNodeExpr* const newp = set ? static_cast<AstNodeExpr*>(new AstOr{flp, oldp, maskp})
                                          : new AstAnd{flp, oldp, new AstNot{flp, maskp}};
            stmtsp = AstNode::addNextNull(
                stmtsp, new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, newp});
        };
        for (size_t bit = 0; bit < varInfo.m_ownerVscps.size(); ++bit) {
            addMaskAssign(varInfo.m_ownerVscps[bit], (ownerId >> bit) & 1);
        }
        addMaskAssign(varInfo.m_forceVpiVscp, false);
        return stmtsp;
    }

    static AstNodeExpr* zeroPadToBaseWidth(AstNodeExpr* exprp, int baseWidth, int padLsb,
                                           int padMsb) {
        if (baseWidth <= 0) return exprp;
        const int lowPad = padLsb;
        const int highPad = baseWidth - (padMsb + 1);
        if (lowPad > 0) {
            exprp = new AstConcat{exprp->fileline(), exprp, makeZeroConst(exprp, lowPad)};
        }
        if (highPad > 0) {
            exprp = new AstConcat{exprp->fileline(), makeZeroConst(exprp, highPad), exprp};
        }
        return exprp;
    }

    static bool isUnpackedArrayDType(const AstNodeDType* dtypep) {
        return VN_IS(dtypep->skipRefp(), UnpackArrayDType);
    }

    static bool isBitwiseDType(const AstNode* nodep) {
        const AstBasicDType* const basicp = nodep->dtypep()->skipRefp()->basicp();
        return basicp && !basicp->isDouble() && !basicp->isString() && !basicp->isOpaque();
    }

    // Whether a value of 'dtypep' is plain data, so copied as its bytes
    static bool isPlainDataDType(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (dtypep->isIntegralOrPacked()) return true;
        if (const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType)) {
            return isPlainDataDType(arrayp->subDTypep());
        }
        if (const AstStructDType* const structp = VN_CAST(dtypep, StructDType)) {
            for (const AstMemberDType* itemp = structp->membersp(); itemp;
                 itemp = VN_AS(itemp->nextp(), MemberDType)) {
                if (!isPlainDataDType(itemp->subDTypep())) return false;
            }
            return true;
        }
        const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType);
        return basicp && basicp->isDouble();
    }

    // The selection in 'pathp' of a whole element of the unpacked array variable it selects
    // from, if 'pathp' is that element or within it
    static AstNodeExpr* elementOfp(AstNodeExpr* pathp) {
        const int depth = pathDepth(pathp);
        AstNodeExpr* basep = pathp;
        for (int i = 0; i < depth; ++i) basep = selectFromp(basep);
        // A selection from something else, as a method call, is not of a variable's element
        const AstVarRef* const refp = VN_CAST(basep, VarRef);
        AstUnpackArrayDType* const arrayp
            = refp ? VN_CAST(refp->varp()->dtypep()->skipRefp(), UnpackArrayDType) : nullptr;
        if (!arrayp) return nullptr;
        // Whole unpacked arrays are forced, released and read by their elements (see V3Slice)
        int below = depth - static_cast<int>(arrayp->unpackDimensions().size());
        UASSERT_OBJ(below >= 0, pathp, "Force path selects more than an element");
        AstNodeExpr* elemp = pathp;
        for (; below; --below) elemp = selectFromp(elemp);
        return elemp;
    }

    // Whether 'pathp' selects bits within the element 'elemp' it is within
    static bool selectsBits(AstNodeExpr* pathp, const AstNodeExpr* elemp) {
        for (; pathp != elemp; pathp = selectFromp(pathp)) {
            if (VN_IS(pathp, Sel)) return true;
        }
        return false;
    }

    // The element 'pathp' is, or is within, if the elements of its unpacked array variable are
    // unpacked structures of plain data
    static AstNodeExpr* plainStructElemp(AstNodeExpr* pathp) {
        AstNodeExpr* const elemp = elementOfp(pathp);
        if (!elemp) return nullptr;
        const AstStructDType* const structp = VN_CAST(elemp->dtypep()->skipRefp(), StructDType);
        if (!structp || isBitwiseDType(elemp) || !isPlainDataDType(structp)) return nullptr;
        return elemp;
    }

    // Whether 'pathp' selects an element of an array member of the element 'elemp' it is within
    static bool selectsArrayElement(AstNodeExpr* pathp, const AstNodeExpr* elemp) {
        for (; pathp != elemp; pathp = selectFromp(pathp)) {
            if (VN_IS(pathp, ArraySel)) return true;
        }
        return false;
    }

    // The element 'pathp' is, or is a member of, if the elements of its unpacked array variable
    // are unpacked structures of plain data. Their forces are byte ranges of the element, so of
    // a member apart from the others.
    AstNodeExpr* bytesElemp(AstNodeExpr* pathp) const {
        AstNodeExpr* const elemp = plainStructElemp(pathp);
        if (!elemp || selectsBits(pathp, elemp)) return nullptr;
        return m_bitPathVscps.count(getOneVarRef(pathp)->varScopep()) ? nullptr : elemp;
    }

    // Whether a value of 'dtypep' holds a string or a dynamically sized array, whose copy is not
    // of its bytes
    static bool holdsDynamicallySized(const AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (dtypep->isDynamicallySized()) return true;
        if (const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType)) {
            return holdsDynamicallySized(arrayp->subDTypep());
        }
        if (const AstNodeUOrStructDType* const structp = VN_CAST(dtypep, NodeUOrStructDType)) {
            for (const AstMemberDType* itemp = structp->membersp(); itemp;
                 itemp = VN_AS(itemp->nextp(), MemberDType)) {
                if (holdsDynamicallySized(itemp->subDTypep())) return true;
            }
        }
        return false;
    }

    // Why a force of 'lhsp' is unsupported, if it is: a force of bits of a member of an element
    // of an unpacked array of structures of plain data, or of a member of an element holding
    // values that are not copied as bytes, which is forced at the element's index, so would be
    // read as a whole element from the storage of the member's forced value
    static const char* unsupportedForceReason(AstNodeExpr* lhsp) {
        const AstNodeExpr* const elemp = elementOfp(lhsp);
        if (!elemp || elemp == lhsp || isBitwiseDType(elemp)) return nullptr;
        // A part of an element of an array member is forced at its own flattened index
        if (selectsArrayElement(lhsp, elemp)) return nullptr;
        if (plainStructElemp(lhsp)) {
            if (!selectsBits(lhsp, elemp)) return nullptr;
            return "Unsupported: force of a bit-select or part-select of a member of an element "
                   "of an unpacked array of unpacked structures.";
        }
        if (holdsDynamicallySized(elemp->dtypep())) {
            return "Unsupported: force of a part of an element of an unpacked array of "
                   "structures holding strings or dynamically sized arrays.";
        }
        return nullptr;
    }

    // A copy of 'pathp' to take the address of, which is not a read of its variable's value
    static AstNodeExpr* newAddressedPathp(AstNodeExpr* pathp) {
        AstNodeExpr* const clonep = pathp->cloneTreePure(false);
        AstVarRef* const refp = getOneVarRef(clonep);
        refp->access(VAccess::READ);
        markNonReplaceable(refp);
        return clonep;
    }

    // The first byte, or the last if 'last', of 'pathp' in the element 'elemp' (see bytesElemp).
    // As C++ expressions, since only the C++ compiler knows the layout of the structure.
    static AstNodeExpr* newElemBytep(AstNodeExpr* pathp, AstNodeExpr* elemp, bool last) {
        AstCExpr* const exprp = new AstCExpr{pathp->fileline(), AstCExpr::Pure{}};
        exprp->add("static_cast<int>(reinterpret_cast<const char*>(&(");
        exprp->add(newAddressedPathp(pathp));
        exprp->add(")) - reinterpret_cast<const char*>(&(");
        exprp->add(newAddressedPathp(elemp));
        exprp->add("))");
        if (last) {
            exprp->add(" + sizeof(");
            exprp->add(newAddressedPathp(pathp));
            exprp->add(") - 1");
        }
        exprp->add(")");
        exprp->dtypeSetUInt32();
        return exprp;
    }

    // The number of bytes of the element 'elemp' (see bytesElemp)
    static AstNodeExpr* newElemSizep(AstNodeExpr* elemp) {
        AstCExpr* const exprp = new AstCExpr{elemp->fileline(), AstCExpr::Pure{}};
        exprp->add("static_cast<int>(sizeof(");
        exprp->add(newAddressedPathp(elemp));
        exprp->add("))");
        exprp->dtypeSetUInt32();
        return exprp;
    }

    // The member 'pathp' of the element 'elemp', selected from 'newElemp' instead
    static AstNodeExpr* newRebasedMemberp(AstNodeExpr* pathp, const AstNodeExpr* elemp,
                                          AstNodeExpr* newElemp) {
        AstNodeExpr* const clonep = pathp->cloneTreePure(false);
        const AstNodeExpr* selp = clonep;
        for (const AstNodeExpr* origp = pathp; selectFromp(origp) != elemp;
             origp = selectFromp(origp)) {
            selp = selectFromp(selp);
        }
        AstNodeExpr* const oldp = selectFromp(selp);
        oldp->replaceWith(newElemp);
        VL_DO_DANGLING(oldp->deleteTree(), oldp);
        return clonep;
    }

    static AstNodeExpr* castToNodeDType(AstNodeExpr* exprp, AstNode* dtypeFromp) {
        const AstNodeDType* const dtypep = dtypeFromp->dtypep()->skipRefp();
        const AstBasicDType* const basicp = dtypep->basicp();
        if (!basicp || basicp->isDouble() || basicp->isString() || basicp->isOpaque()
            || dtypep->isWide() || isUnpackedArrayDType(dtypep)) {
            return exprp;
        }
        return new AstCCast{exprp->fileline(), exprp, dtypeFromp};
    }

    static void markNonReplaceable(AstVarRef* const nodep) { nodep->user1SetOnce(); }
    bool isNotReplaceable(const AstVarRef* const nodep) const {
        return nodep->user1() || m_permanentlyProtected.count(nodep) > 0;
    }
    // Like markNonReplaceable(), but persists into the other of the force/assign pass too
    void markPermanentlyProtected(AstVarRef* const nodep) const {
        markNonReplaceable(nodep);
        m_permanentlyProtected.insert(nodep);
    }

    static std::vector<ForceInfo*> forceInfosInIdOrder(VarForceInfo& info) {
        std::vector<ForceInfo*> forceps;
        forceps.reserve(info.m_forces.size());
        for (auto& it : info.m_forces) forceps.push_back(&it.second);
        std::sort(forceps.begin(), forceps.end(), [](const ForceInfo* ap, const ForceInfo* bp) {
            return ap->m_forceId < bp->m_forceId;
        });
        return forceps;
    }

    static std::vector<const ForceInfo*> forceInfosInIdOrder(const VarForceInfo& info) {
        std::vector<const ForceInfo*> forceps;
        forceps.reserve(info.m_forces.size());
        for (const auto& it : info.m_forces) forceps.push_back(&it.second);
        std::sort(forceps.begin(), forceps.end(), [](const ForceInfo* ap, const ForceInfo* bp) {
            return ap->m_forceId < bp->m_forceId;
        });
        return forceps;
    }

    static bool isOpaquePathSelector(const AstNode* nodep) {
        return VN_IS(nodep, Sel) || VN_IS(nodep, NodeSel) || VN_IS(nodep, StructSel);
    }

    // The expression an opaque path selector selects from
    static AstNodeExpr* selectFromp(const AstNode* nodep) {
        if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) return selp->fromp();
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) return selp->fromp();
        return VN_AS(nodep, NodeSel)->fromp();
    }

    // Number of selections of the path 'pathp' from its variable or member
    static int pathDepth(const AstNodeExpr* pathp) {
        int depth = 0;
        for (; isOpaquePathSelector(pathp); pathp = selectFromp(pathp)) ++depth;
        return depth;
    }

    static bool isOutermostOpaquePathSelector(const AstNode* nodep) {
        if (!isOpaquePathSelector(nodep)) return false;
        // Above it, not before it in a list, as of the arguments of a call; the index of a
        // select above is a path of its own
        const AstNode* const abovep = nodep->firstAbovep();
        return !abovep || !isOpaquePathSelector(abovep) || selectFromp(abovep) != nodep;
    }

    // The packed part of a structure variable that the path 'pathp' is or selects bits of, if
    // any. Its forces are bit ranges of the element at the part's path index, as for a vector.
    static AstNodeExpr* packedPartp(AstNodeExpr* pathp) {
        if (isUnpackedArrayDType(getOneVarRef(pathp)->varp()->dtypep())) return nullptr;
        AstNodeExpr* partp = pathp;
        while (const AstSel* const selp = VN_CAST(partp, Sel)) partp = selp->fromp();
        if (VN_IS(partp, VarRef) || !partp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            return nullptr;
        }
        return partp;
    }

    static AstVarRef* getOneVarRef(AstNodeExpr* forceStmtp) {
        AstNode* const basep = forceStmtp->baseFromp(true);
        if (AstSampled* sampledp = VN_CAST(basep, Sampled))
            if (AstNodeExpr* exprp = VN_CAST(sampledp->exprp(), NodeExpr))
                return getOneVarRef(exprp);
        AstVarRef* const varRefp = VN_CAST(basep, VarRef);
        UASSERT_OBJ(varRefp, forceStmtp, "Force/release expression has no VarRef at its base");
        return varRefp;
    }

    static AstNodeExpr* buildNestedArraySel(FileLine* flp, AstNodeExpr* fromp,
                                            const std::vector<int>& indicies) {
        AstNodeExpr* curp = fromp;
        for (const int idx : indicies) curp = new AstArraySel{flp, curp, idx};
        return curp;
    }

    template <typename Fn>
    static AstNodeStmt* foreachUnpackedLeaf(const std::vector<AstUnpackArrayDType*>& dims,
                                            Fn buildLeaf) {
        AstNodeStmt* headp = nullptr;
        AstNodeStmt* tailp = nullptr;
        if (dims.empty()) return nullptr;
        int total = 1;
        for (const AstUnpackArrayDType* const dp : dims) total *= dp->elementsConst();
        if (total <= 0) return nullptr;
        std::vector<int> idx(dims.size(), 0);
        for (int flat = 0; flat < total; ++flat) {
            AstNodeStmt* const stmtp = buildLeaf(idx, flat);
            if (!headp) {
                headp = stmtp;
            } else {
                tailp->addNext(stmtp);
            }
            tailp = stmtp;
            for (int d = static_cast<int>(dims.size()) - 1; d >= 0; --d) {
                if (++idx[d] < dims[d]->elementsConst()) break;
                idx[d] = 0;
            }
        }
        return headp;
    }

    ForceRangeInfo getForceRangeInfo(AstNodeExpr* lhsp, AstVar* varp,
                                     bool requireConstRangeSelect) {
        ForceRangeInfo info;
        // Elements of an array member of a variable that is not an array are on its path
        if (isUnpackedArrayDType(varp->dtypep())) {
            AstNodeExpr* const elemp = bytesElemp(lhsp);
            info.m_arrayInfo = getArraySelInfo(elemp ? elemp : lhsp);
        }
        info.m_hasArraySel = !info.m_arrayInfo.m_sels.empty();

        info.m_padMsb = isBitwiseDType(varp) ? (varp->width() - 1) : 0;

        if (const AstSel* const outerSelp = VN_CAST(lhsp, Sel)) {
            int totalLsb = 0;
            for (AstNodeExpr* curp = lhsp; const AstSel* const selp = VN_CAST(curp, Sel);
                 curp = selp->fromp()) {
                if (requireConstRangeSelect) {
                    UASSERT_OBJ(VN_IS(selp->lsbp(), Const), lhsp,
                                "Unsupported: force on non-const range select");
                }
                totalLsb += selp->lsbConst();
            }
            info.m_padLsb = totalLsb;
            info.m_padMsb = totalLsb + outerSelp->widthConst() - 1;
        }

        info.m_rangeLsb = info.m_padLsb;
        info.m_rangeMsb = info.m_padMsb;
        if (info.m_hasArraySel) {
            // Unpacked array selections are tracked as a single flattened element index
            // inside VlForceVec, regardless of how many unpacked dimensions the source uses.
            std::vector<int> indices;
            indices.reserve(info.m_arrayInfo.m_sels.size());
            for (AstArraySel* const selp : info.m_arrayInfo.m_sels) {
                UASSERT_OBJ(VN_IS(selp->bitp(), Const), selp,
                            "Unsupported: force on non-constant array select");
                indices.push_back(VN_AS(selp->bitp(), Const)->toSInt());
            }
            info.m_rangeLsb = flattenIndex(indices, arraySelDimSizes(info.m_arrayInfo));

            info.m_rangeMsb = info.m_rangeLsb;
        } else if (isUnpackedArrayDType(varp->dtypep())) {
            lhsp->v3fatalSrc("Whole unpacked-array force/release should have been lowered via "
                             "element selections");
        }
        if (!isBitwiseDType(varp) && !info.m_hasArraySel && VN_IS(lhsp, VarRef)) {
            getOrCreateVarInfo(getOneVarRef(lhsp)->varScopep()).m_pathsp->m_wholeForced = true;
        }
        if (!isBitwiseDType(varp) && !info.m_hasArraySel && !VN_IS(lhsp, VarRef)) {
            // Non-bitwise member/struct paths cannot use a real bit range, so map each distinct
            // source path onto a synthetic index in VlForceVec and use that index consistently
            // for force, release, and readback. A packed part is forced by bit ranges of the
            // element at its index, as a vector is, including through selections of it.
            AstNodeExpr* const partp = packedPartp(lhsp);
            VarForceInfo& varInfo = getOrCreateVarInfo(getOneVarRef(lhsp)->varScopep());
            const int index = varInfo.getOrCreateForcePathIndex(partp ? partp : lhsp);
            info.m_rangeLsb = index;
            info.m_rangeMsb = index;
            if (partp) info.m_partWidth = partp->width();
            if (partp == lhsp) info.m_padMsb = partp->width() - 1;
        }
        return info;
    }

    // The __VforceDeps of a variable, written after the RHS shadows of all its forces are read.
    // Made for the first read using it, from the const reads, as the range index is.
    // Continuous assignments reading what all forces may supply are ordered after the captures
    // through it, written apart from the captures, so that a cycle through it also passes
    // through a captured value, on which it can be broken.
    // always_comb begin
    //   (void)forceRHS[0], ..., (void)forceRHS[n - 1];
    //   forceDeps.touch();
    // end
    AstVarScope* getForceDepsVscp(const VarForceInfo& info) const {
        if (info.m_forceDepsVscp) return info.m_forceDepsVscp;
        AstVar* const varp = info.m_varp;
        AstScope* const scopep = info.m_scopep;
        FileLine* const flp = varp->fileline();
        if (!m_forceDepsDtypep) {
            m_forceDepsDtypep = new AstCDType{flp, "VlForceDeps"};
            v3Global.rootp()->typeTablep()->addTypesp(m_forceDepsDtypep);
        }
        AstVar* const depsVarp
            = new AstVar{flp, VVarType::MEMBER,
                         varp->name() + (doingAssign() ? "_VassignDeps" : "__VforceDeps") + "__"
                             + scopep->nameDotless(),
                         m_forceDepsDtypep};
        depsVarp->funcLocal(false);
        depsVarp->isInternal(true);
        varp->addNextHere(depsVarp);
        info.m_forceDepsVscp = new AstVarScope{flp, scopep, depsVarp};
        scopep->addVarsp(info.m_forceDepsVscp);

        AstCExpr* const readsp = new AstCExpr{flp};
        readsp->dtypeSetVoid();
        const char* sepp = "(void)(";
        for (const ForceInfo* const finfop : forceInfosInIdOrder(info)) {
            AstVarRef* const refp = new AstVarRef{flp, finfop->m_rhsVarVscp, VAccess::READ};
            markNonReplaceable(refp);
            readsp->add(sepp);
            readsp->add(refp);
            readsp->add(")");
            sepp = ", (void)(";
        }
        AstNodeStmt* const stmtsp = readsp->makeStmt();
        // touch() is a no-op at runtime, that writes __VforceDeps for scheduling
        AstCMethodHard* const touchCallp = new AstCMethodHard{
            flp, new AstVarRef{flp, info.m_forceDepsVscp, VAccess::WRITE}, VCMethod::FORCE_TOUCH};
        touchCallp->dtypeSetVoid();
        stmtsp->addNext(touchCallp->makeStmt());
        AstSenTree* const senTreep = new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Combo{}}};
        AstActive* const activep = new AstActive{flp, "force-deps-update", senTreep};
        activep->senTreeStorep(activep->sentreep());
        activep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, stmtsp});
        scopep->addBlocksp(activep);
        return info.m_forceDepsVscp;
    }

    // VlForceVec stores pointers to RHS shadows, so expose those reads to scheduling: of the
    // forces that may supply the selected bits or elements, except the shadow written by the
    // reading statement itself, which it does not depend on. A lowered continuous assignment,
    // which writes no shadow and has no statement to reorder its read with, reading what all
    // forces may supply reads instead their __VforceDeps, so its cost does not grow with their
    // number. As the update of __VforceDeps costs as much as several tens of references to
    // shadows, the reads reference the shadows, as they did before, while that keeps them within
    // 64 references.
    AstNodeExpr* addRhsValueReads(const VarForceInfo& varInfo, AstNodeExpr* exprp,
                                  const RhsReadDeps& deps = {}) const {
        static constexpr std::size_t DEPS_MIN_REFS = 64;
        const bool allForces = [&] {
            if (!deps.m_continuous || !varInfo.allForcesInRange(deps.m_lsb, deps.m_msb)) {
                return false;
            }
            if (varInfo.m_contReadRefs + varInfo.m_forces.size() > DEPS_MIN_REFS) return true;
            varInfo.m_contReadRefs += varInfo.m_forces.size();
            return false;
        }();
        const std::vector<const ForceInfo*> forceps
            = allForces ? std::vector<const ForceInfo*>{}
                        : varInfo.forcesInRange(deps.m_lsb, deps.m_msb);
        if (!allForces && forceps.empty()) return exprp;

        AstCExpr* const cexprp = new AstCExpr{exprp->fileline(), AstCExpr::Pure{}};
        cexprp->dtypeFrom(exprp);
        cexprp->add("(");
        if (allForces) {
            AstVarRef* const refp
                = new AstVarRef{exprp->fileline(), getForceDepsVscp(varInfo), VAccess::READ};
            markNonReplaceable(refp);
            cexprp->add("(void)(");
            cexprp->add(refp);
            cexprp->add("), ");
        }
        for (const ForceInfo* const finfop : forceps) {
            UASSERT_OBJ(finfop->m_rhsVarVscp, exprp, "No RHS var for forced variable");
            if (finfop->m_rhsVarVscp == deps.m_writtenVscp) continue;
            AstVarRef* const refp
                = new AstVarRef{exprp->fileline(), finfop->m_rhsVarVscp, VAccess::READ};
            markNonReplaceable(refp);
            cexprp->add("(void)(");
            cexprp->add(refp);
            cexprp->add("), ");
        }
        cexprp->add(exprp);
        cexprp->add(")");
        return cexprp;
    }

    AstNodeExpr* createForceReadCall(const VarForceInfo& varInfo, FileLine* flp, VCMethod method,
                                     AstNodeExpr* originalExprp, AstNode* dtypeFromp,
                                     AstNodeExpr* indexExprp, const RhsReadDeps& deps = {}) const {
        UASSERT(varInfo.m_forceVecVscp, "No forceVec for forced variable");

        // Protect only the read this call replaces, which would otherwise be replaced
        // again and recurse.  Everything else in the expression is an ordinary read and
        // must still see its own force, including an index read of the same array as in
        // 'mem[mem[0]]'.
        markNonReplaceable(getOneVarRef(originalExprp));
        AstNodeExpr* const origValp
            = addRhsValueReads(varInfo, castToNodeDType(originalExprp, dtypeFromp), deps);

        AstCMethodHard* const callp = new AstCMethodHard{
            flp, new AstVarRef{flp, varInfo.m_forceVecVscp, VAccess::READ}, method, origValp};
        if (indexExprp) callp->addPinsp(indexExprp);
        callp->dtypeFrom(dtypeFromp);
        return callp;
    }

    AstNodeExpr* createForceRdExpression(const VarForceInfo& varInfo, FileLine* flp,
                                         const RhsReadDeps& deps = {}) const {
        UASSERT(varInfo.m_varVscp, "No base var scope for forced variable");
        AstVar* const varp = varInfo.m_varVscp->varp();
        if (VN_IS(varp->dtypeSkipRefp(), UnpackArrayDType)) {
            // Array element forces live in the force vector, including partial-element forces.
            // The assign pass reuses the force-read shadow, as for an array element read.
            if (doingAssign()) { return new AstVarRef{flp, varInfo.m_forceRdVscp, VAccess::READ}; }
            // Whole-array force reads introduce artificial scheduling cycles.
            varp->fileline()->modifyWarnOff(V3ErrorCode::UNOPTFLAT, true);
            AstVarRef* const baseRefp = new AstVarRef{flp, varInfo.m_varVscp, VAccess::READ};
            markPermanentlyProtected(baseRefp);
            return createForceReadCall(varInfo, flp, VCMethod::FORCE_READ, baseRefp, varp, nullptr,
                                       deps);
        }
        AstVarRef* const baseRefp = new AstVarRef{flp, varInfo.m_varVscp, VAccess::READ};
        markPermanentlyProtected(baseRefp);
        AstNodeExpr* const enRefp = new AstVarRef{flp, varInfo.m_forceEnVscp, VAccess::READ};
        AstNodeExpr* const valRefp = new AstVarRef{flp, varInfo.m_forceValVscp, VAccess::READ};
        if (isBitwiseDType(varp)) {
            return new AstOr{
                flp, new AstAnd{flp, enRefp, valRefp},
                new AstAnd{flp, new AstNot{flp, enRefp->cloneTreePure(false)}, baseRefp}};
        }
        return new AstCond{flp, enRefp, valRefp, baseRefp};
    }

    AstNodeStmt* createForceRdUpdateStmt(const VarForceInfo& varInfo) const {
        UASSERT(varInfo.m_forceRdVscp, "No forceRd for forced variable");
        AstVar* const varp = varInfo.m_varVscp->varp();
        if (VN_IS(varp->dtypeSkipRefp(), UnpackArrayDType)) {
            return createForceRdUpdateStmtUnpacked(varInfo);
        }
        FileLine* const flp = varInfo.m_varVscp->fileline();
        AstNodeStmt* const stmtsp
            = new AstAssign{flp, new AstVarRef{flp, varInfo.m_forceRdVscp, VAccess::WRITE},
                            createForceRdExpression(varInfo, flp)};
        // Reads of a member of a variable that is not bitwise use the force vector too
        if (!isBitwiseDType(varp)) addExternalRhsRefresh(stmtsp, varInfo, flp);
        return stmtsp;
    }

    AstNodeStmt* createForceRdUpdateStmtUnpacked(const VarForceInfo& varInfo) const {
        FileLine* const flp = varInfo.m_varVscp->fileline();
        AstVar* const varp = varInfo.m_varVscp->varp();
        AstUnpackArrayDType* const arrDtypep = VN_AS(varp->dtypep()->skipRefp(), UnpackArrayDType);
        const std::vector<AstUnpackArrayDType*> dims = arrDtypep->unpackDimensions();
        AstNodeStmt* const stmtsp = foreachUnpackedLeaf(
            dims, [&](const std::vector<int>& idx, int /*flat*/) -> AstNodeStmt* {
                AstVarRef* const baseRefp = new AstVarRef{flp, varInfo.m_varVscp, VAccess::READ};
                markPermanentlyProtected(baseRefp);
                AstNodeExpr* const baseSelp = buildNestedArraySel(flp, baseRefp, idx);
                AstNodeExpr* const enSelp = buildNestedArraySel(
                    flp, new AstVarRef{flp, varInfo.m_forceEnVscp, VAccess::READ}, idx);
                AstNodeExpr* const valSelp = buildNestedArraySel(
                    flp, new AstVarRef{flp, varInfo.m_forceValVscp, VAccess::READ}, idx);
                AstNodeExpr* const readExprp = new AstOr{
                    flp, new AstAnd{flp, enSelp, valSelp},
                    new AstAnd{flp, new AstNot{flp, enSelp->cloneTreePure(false)}, baseSelp}};
                AstNodeExpr* const rdLhsSelp = buildNestedArraySel(
                    flp, new AstVarRef{flp, varInfo.m_forceRdVscp, VAccess::WRITE}, idx);
                return new AstAssign{flp, rdLhsSelp, readExprp};
            });
        addExternalRhsRefresh(stmtsp, varInfo, flp);
        return stmtsp;
    }

    // Whole-array reads, and reads of members of a variable that is not bitwise, use the force
    // vector, whose external-force entries point to RHS shadows. Refresh those after stmtsp,
    // alongside forceRd, so blocking writes are visible before the next statement. Only
    // synthetic expressions are safe to reevaluate here.
    void addExternalRhsRefresh(AstNodeStmt* stmtsp, const VarForceInfo& varInfo,
                               FileLine* flp) const {
        for (const ForceInfo* const finfop : forceInfosInIdOrder(varInfo)) {
            if (!finfop->m_isExternal) continue;
            stmtsp->addNext(new AstAssign{flp,
                                          new AstVarRef{flp, finfop->m_rhsVarVscp, VAccess::WRITE},
                                          finfop->m_rhsExprp->cloneTreePure(false)});
        }
    }

    VarForceInfo& getOrCreateVarInfo(AstVarScope* vscp) {
        const auto it = m_varToId.find(vscp);
        if (it != m_varToId.end()) return m_varInfos[it->second];

        m_varToId.emplace(vscp, m_varInfos.size());
        m_varInfos.emplace_back();
        VarForceInfo& info = m_varInfos.back();
        info.m_varVscp = vscp;
        info.m_varp = vscp->varp();
        info.m_scopep = vscp->scopep();
        info.m_pathsp
            = isMemberRead(info.m_varp) ? &m_sharedPaths[info.m_varp] : &m_scopePaths[vscp];

        AstVar* const varp = info.m_varp;
        if (!varp->isForceable()) return info;

        FileLine* const flp = varp->fileline();
        ForceHelperVars& helperVars = m_forceHelperVarsByVar(varp);
        const bool helperVarsBuilt = helperVars.m_rdVarp != nullptr;
        UASSERT_OBJ(helperVarsBuilt == (helperVars.m_enVarp != nullptr)
                        && helperVarsBuilt == (helperVars.m_valVarp != nullptr),
                    varp, "Incomplete force helper set");
        if (!helperVarsBuilt) {
            const bool unpacked = isUnpackedArrayDType(varp->dtypep());
            const VVarType enValType = unpacked ? VVarType::WIRE : VVarType::VAR;
            AstNodeDType* const enDtypep
                = unpacked || isBitwiseDType(varp) ? varp->dtypep() : varp->findBitDType();
            helperVars.m_rdVarp
                = new AstVar{flp, VVarType::WIRE, varp->name() + "__VforceRd", varp->dtypep()};
            helperVars.m_rdVarp->sigPublic(true);
            varp->forceRdVarp(helperVars.m_rdVarp);
            helperVars.m_enVarp
                = new AstVar{flp, enValType, varp->name() + "__VforceEn", enDtypep};
            helperVars.m_enVarp->sigUserRWPublic(true);
            varp->forceEnVarp(helperVars.m_enVarp);
            helperVars.m_valVarp
                = new AstVar{flp, enValType, varp->name() + "__VforceVal", varp->dtypep()};
            helperVars.m_valVarp->sigUserRWPublic(true);
            varp->forceValVarp(helperVars.m_valVarp);
            varp->addNextHere(helperVars.m_rdVarp);
            varp->addNextHere(helperVars.m_enVarp);
            varp->addNextHere(helperVars.m_valVarp);
        }

        info.m_forceRdVscp = findScopeVar(info.m_scopep, helperVars.m_rdVarp);
        info.m_forceEnVscp = findScopeVar(info.m_scopep, helperVars.m_enVarp);
        info.m_forceValVscp = findScopeVar(info.m_scopep, helperVars.m_valVarp);
        if (info.m_forceRdVscp || info.m_forceEnVscp || info.m_forceValVscp) {
            UASSERT_OBJ(info.m_forceRdVscp && info.m_forceEnVscp && info.m_forceValVscp, vscp,
                        "Incomplete pre-existing force helper set");
        } else {
            info.m_forceRdVscp = new AstVarScope{flp, info.m_scopep, helperVars.m_rdVarp};
            info.m_forceEnVscp = new AstVarScope{flp, info.m_scopep, helperVars.m_enVarp};
            info.m_forceValVscp = new AstVarScope{flp, info.m_scopep, helperVars.m_valVarp};
            info.m_scopep->addVarsp(info.m_forceRdVscp);
            info.m_scopep->addVarsp(info.m_forceEnVscp);
            info.m_scopep->addVarsp(info.m_forceValVscp);
        }
        return info;
    }

    void markClockedWrite(AstVar* varp) { m_clockedWrites.insert(varp); }
    bool hasClockedWrite(AstVar* varp) const { return m_clockedWrites.count(varp); }

    bool doingAssign() const { return m_doingAssign; }

    const VarForceInfo* getVarInfo(AstVarScope* vscp) const {
        const auto it = m_varToId.find(vscp);
        return it != m_varToId.end() ? &m_varInfos[it->second] : nullptr;
    }

    AstVar* forceVecVarp(const AstVar* varp) const {
        const auto it = m_forceVecVars.find(varp);
        return it != m_forceVecVars.end() ? it->second : nullptr;
    }
    // A virtual interface selects the instance of a member at runtime, so all scopes of a
    // variable read through one share its force vector declaration and path indices
    void addMemberRead(const AstVar* varp) { m_memberReadVars.emplace(varp); }
    bool isMemberRead(const AstVar* varp) const { return m_memberReadVars.count(varp); }
    const ForcePaths& sharedPaths(const AstVar* varp) const {
        const auto it = m_sharedPaths.find(varp);
        UASSERT_OBJ(it != m_sharedPaths.end(), varp, "No forced members of variable");
        return it->second;
    }

    AstVarScope* findScopeVar(AstScope* scopep, const AstVar* varp) {
        ScopeVarCache& cache = m_scopeVarCaches[scopep];
        if (cache.empty()) {
            for (AstVarScope* const vscp : scopep->varspList()) {
                cache.emplace(vscp->varp(), vscp);
            }
        }
        const auto it = cache.find(varp);
        return it != cache.end() ? it->second : nullptr;
    }
    void addForceAssignment(AstVar* varp, AstVarScope* vscp, AstNodeExpr* rhsExprp,
                            AstAssignForce* forceStmtp, const ForceRange& range, bool hasArraySel,
                            bool skipRdRefresh = false) {
        v3Global.setUsesForce();
        varp->setForcedByCode();

        VarForceInfo& info = getOrCreateVarInfo(vscp);
        const int forceId = info.m_forces.size();
        FileLine* const flp = varp->fileline();
        AstScope* const scopep = vscp->scopep();
        // Allocate one force vector per variable, no matter how many individual force
        // statements later target slices/elements of that variable.
        if (!info.m_forceVecVscp) {
            AstVar* forceVecVarp = this->forceVecVarp(varp);
            if (!forceVecVarp) {
                AstCDType* const forceVecDtypep = new AstCDType{flp, "VlForceVec"};
                v3Global.rootp()->typeTablep()->addTypesp(forceVecDtypep);

                forceVecVarp
                    = new AstVar{flp, VVarType::MEMBER,
                                 varp->name() + (m_doingAssign ? "_VassignVec" : "__VforceVec")
                                     + "__" + scopep->nameDotless(),
                                 forceVecDtypep};
                forceVecVarp->funcLocal(false);
                forceVecVarp->isInternal(true);
                varp->addNextHere(forceVecVarp);
                if (varp->dtypep()->skipRefp()->isIntegralOrPacked() || isMemberRead(varp)) {
                    m_forceVecVars.emplace(varp, forceVecVarp);
                }
            }
            // A virtual interface selects an instance at runtime, so all instances must
            // use the same member declaration, with separate storage in each instance.
            info.m_forceVecVscp = new AstVarScope{flp, scopep, forceVecVarp};
            scopep->addVarsp(info.m_forceVecVscp);
        }

        auto pair = info.m_forces.emplace(
            forceStmtp, ForceInfo{range.m_rangeLsb, range.m_rangeMsb, range.m_padLsb,
                                  range.m_padMsb, forceId, hasArraySel, nullptr, rhsExprp});
        ForceInfo& finfo = pair.first->second;
        finfo.m_isExternal = forceStmtp->user2();
        if (AstVarRef* const activep = forceStmtp->activep()) {
            finfo.m_activeVscp = activep->varScopep();
        }
        finfo.m_hasOpaquePath
            = !isBitwiseDType(varp) && !hasArraySel && !VN_IS(forceStmtp->lhsp(), VarRef);
        finfo.m_skipRdRefresh = skipRdRefresh;
        finfo.m_partWidth = range.m_partWidth;
        if (doingAssign()) {
            std::vector<AstVar*> depVarps;
            finfo.m_rhsExprp->foreach([&](AstVarRef* const refp) {
                if (!refp->access().isReadOnly()) return;
                AstVar* const depVarp = refp->varp();
                if (depVarp
                    && std::find(depVarps.begin(), depVarps.end(), depVarp) == depVarps.end()) {
                    depVarps.push_back(depVarp);
                }
            });
            for (AstVar* const depVarp : depVarps) m_rhsDepToForces[depVarp].push_back(&finfo);
        }

        UINFO(3, "Added force ID " << forceId << " for " << varp->name() << " ["
                                   << range.m_rangeMsb << ":" << range.m_rangeLsb << "]\n");
    }

    static void collectArraySelInfo(AstNodeExpr* exprp, ArraySelInfo& info) {
        if (const auto* const selp = VN_CAST(exprp, Sel)) {
            info.m_hasBitSel = true;
            collectArraySelInfo(selp->fromp(), info);
        } else if (auto* const selp = VN_CAST(exprp, ArraySel)) {
            collectArraySelInfo(selp->fromp(), info);
            info.m_sels.push_back(selp);
        } else if (const auto* const memberp = VN_CAST(exprp, StructSel)) {
            collectArraySelInfo(memberp->fromp(), info);
        }
    }

    static ArraySelInfo getArraySelInfo(AstNodeExpr* exprp) {
        ArraySelInfo info;
        collectArraySelInfo(exprp, info);
        return info;
    }

    static std::vector<int> arraySelDimSizes(const ArraySelInfo& info) {
        std::vector<int> dims;
        dims.reserve(info.m_sels.size());
        for (AstArraySel* const selp : info.m_sels) {
            AstNodeDType* const dtypep = selp->fromp()->dtypep()->skipRefp();
            const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
            UASSERT_OBJ(arrayp, selp, "Array select is not on unpacked array");
            dims.push_back(arrayp->declRange().elements());
        }
        return dims;
    }

    static int flattenIndex(const std::vector<int>& indices, const std::vector<int>& dimSizes) {
        UASSERT(indices.size() == dimSizes.size(), "Array index and dimension size mismatch");
        int index = 0;
        int stride = 1;
        for (int i = static_cast<int>(indices.size()) - 1; i >= 0; --i) {
            index += indices[i] * stride;
            stride *= dimSizes[i];
        }
        return index;
    }

    static AstNodeExpr* buildFlattenIndexExpr(FileLine* flp, const ArraySelInfo& info) {
        const std::vector<int> dimSizes = arraySelDimSizes(info);
        bool allConst = true;
        for (const AstArraySel* const selp : info.m_sels) {
            if (!VN_IS(selp->bitp(), Const)) {
                allConst = false;
                break;
            }
        }
        if (allConst) {
            std::vector<int> constIndices;
            constIndices.reserve(info.m_sels.size());
            for (AstArraySel* const selp : info.m_sels) {
                constIndices.push_back(VN_AS(selp->bitp(), Const)->toSInt());
            }
            return makeConst32(flp, flattenIndex(constIndices, dimSizes));
        }
        // A read may select the element at run time, so compute the same flattened index
        // as flattenIndex() does, but as an expression.  Only a force target has to be a
        // constant element; 'array[i]' with a variable 'i' is an ordinary read.
        AstNodeExpr* resultp = nullptr;
        int stride = 1;
        for (int i = static_cast<int>(info.m_sels.size()) - 1; i >= 0; --i) {
            AstNodeExpr* termp = info.m_sels[i]->bitp()->cloneTreePure(false);
            // V3Width sizes an array index to at most 32 bits, so widening is all that
            // is needed to keep the arithmetic below width matched.
            if (termp->width() < 32) termp = new AstExtend{flp, termp, 32};
            if (stride != 1) termp = new AstMul{flp, termp, makeConst32(flp, stride)};
            resultp = resultp ? new AstAdd{flp, resultp, termp} : termp;
            stride *= dimSizes[i];
        }
        return resultp;
    }

    static AstCExpr* newRhsAddrp(FileLine* flp, const ForceInfo& finfo) {
        UASSERT(finfo.m_rhsVarVscp, "RHS var scope not assigned");
        AstCExpr* const addrp = new AstCExpr{flp, AstCExpr::Pure{}};
        addrp->add("&(");
        addrp->add(new AstVarRef{flp, finfo.m_rhsVarVscp, VAccess::READ});
        addrp->add(")");
        return addrp;
    }

    // A variable of the scope of 'info', named after its variable
    AstVarScope* createHelperVar(const VarForceInfo& info, const string& suffix,
                                 AstNodeDType* dtypep) {
        AstVar* const varp = info.m_varp;
        FileLine* const flp = varp->fileline();
        AstVar* const newVarp
            = new AstVar{flp, VVarType::VAR,
                         varp->name() + suffix + "__" + info.m_scopep->nameDotless(), dtypep};
        newVarp->noSubst(true);
        varp->addNextHere(newVarp);
        AstVarScope* const vscp = new AstVarScope{flp, info.m_scopep, newVarp};
        info.m_scopep->addVarsp(vscp);
        return vscp;
    }

    // A force in code of an externally forceable variable sets the public force controls,
    // which its readers use. Its RHS keeps being evaluated (IEEE 1800-2023 10.6.2), so the
    // force value is kept in sync with it, for the bits whose owner index is the force's
    void createForceOwners(VarForceInfo& info) {
        AstVar* const varp = info.m_varp;
        if (doingAssign() || !info.m_forceValVscp || isUnpackedArrayDType(varp->dtypep())) return;
        uint32_t ownerId = 0;
        for (ForceInfo* const finfop : forceInfosInIdOrder(info)) {
            if (finfop->m_isExternal || finfop->m_hasArraySel || finfop->m_hasOpaquePath) continue;
            finfop->m_ownerId = ++ownerId;
        }
        if (!ownerId) return;
        ++m_statSyncedForceVars;
        AstNodeDType* const enDtypep = info.m_forceEnVscp->dtypep();
        if (canSeeForceValWrites(varp)) {
            info.m_forceValSyncedVscp
                = createHelperVar(info, "__VforceValSynced", info.m_forceValVscp->dtypep());
        }
        for (uint32_t ids = ownerId; ids; ids >>= 1) {
            info.m_ownerVscps.push_back(createHelperVar(
                info, "__VforceOwner" + std::to_string(info.m_ownerVscps.size()), enDtypep));
        }
        AstVar*& vpiVarp = m_forceHelperVarsByVar(varp).m_vpiVarp;
        if (!vpiVarp) {
            vpiVarp = new AstVar{varp->fileline(), VVarType::VAR, varp->name() + "__VforceVpi",
                                 enDtypep};
            vpiVarp->sigUserRWPublic(true);
            varp->forceVpiVarp(vpiVarp);
            varp->addNextHere(vpiVarp);
        }
    }

    // Whether writes to the force value from outside can be seen, as its bits compare
    static bool canSeeForceValWrites(const AstVar* varp) {
        return isBitwiseDType(varp) || varp->isDouble();
    }

    // Bits of the force value written from outside the forces in code since they last wrote it
    AstNodeExpr* createForceValChanged(const VarForceInfo& info, FileLine* flp) const {
        AstNodeExpr* const valp = new AstVarRef{flp, info.m_forceValVscp, VAccess::READ};
        AstNodeExpr* const syncedp = new AstVarRef{flp, info.m_forceValSyncedVscp, VAccess::READ};
        if (isBitwiseDType(info.m_varp)) return new AstXor{flp, valp, syncedp};
        // Compare the bits, as a NaN differs from itself
        return new AstNeq{flp, new AstRealToBits{flp, valp}, new AstRealToBits{flp, syncedp}};
    }

    // Statements keeping the force value bits a force in code owns in sync with its RHS
    AstNodeStmt* createForceValSyncStmts(const VarForceInfo& info, const ForceInfo& finfo) const {
        AstVar* const varp = info.m_varp;
        FileLine* const flp = varp->fileline();
        AstNodeStmt* stmtsp = nullptr;
        if (info.m_forceValSyncedVscp) {
            // The bits written from outside are forced from outside, as through the VPI
            // forceVpi = forceVpi | changed(forceVal, forceValSynced);
            stmtsp = new AstAssign{
                flp, new AstVarRef{flp, info.m_forceVpiVscp, VAccess::WRITE},
                new AstOr{flp, new AstVarRef{flp, info.m_forceVpiVscp, VAccess::READ},
                          createForceValChanged(info, flp)}};
        }
        // own = forceEn & ~forceVpi & (ownerIndex == ownerId);
        AstNodeExpr* ownp
            = new AstAnd{flp, new AstVarRef{flp, info.m_forceEnVscp, VAccess::READ},
                         new AstNot{flp, new AstVarRef{flp, info.m_forceVpiVscp, VAccess::READ}}};
        for (size_t bit = 0; bit < info.m_ownerVscps.size(); ++bit) {
            AstNodeExpr* const planep = new AstVarRef{flp, info.m_ownerVscps[bit], VAccess::READ};
            ownp = new AstAnd{flp, ownp,
                              ((finfo.m_ownerId >> bit) & 1)
                                  ? planep
                                  : static_cast<AstNodeExpr*>(new AstNot{flp, planep})};
        }
        AstVarRef* const rhsp = new AstVarRef{flp, finfo.m_rhsVarVscp, VAccess::READ};
        markNonReplaceable(rhsp);
        AstVarRef* const valWritep = new AstVarRef{flp, info.m_forceValVscp, VAccess::WRITE};
        // Bitwise: forceVal = (forceVal & ~own) | (rhs_padded & own);
        // Otherwise: if (own) forceVal = rhs;
        AstNodeStmt* const syncp
            = isBitwiseDType(varp)
                  ? static_cast<AstNodeStmt*>(new AstAssign{
                        flp, valWritep,
                        new AstOr{
                            flp,
                            new AstAnd{flp, new AstVarRef{flp, info.m_forceValVscp, VAccess::READ},
                                       new AstNot{flp, ownp->cloneTreePure(false)}},
                            new AstAnd{flp,
                                       zeroPadToBaseWidth(rhsp, varp->width(), finfo.m_padLsb,
                                                          finfo.m_padMsb),
                                       ownp}}})
                  : new AstIf{flp, ownp,
                              new AstAssign{flp, valWritep, castToNodeDType(rhsp, varp)}};
        stmtsp = AstNode::addNextNull(stmtsp, syncp);
        if (info.m_forceValSyncedVscp) {
            // forceValSynced = forceVal;
            stmtsp->addNext(
                new AstAssign{flp, new AstVarRef{flp, info.m_forceValSyncedVscp, VAccess::WRITE},
                              new AstVarRef{flp, info.m_forceValVscp, VAccess::READ}});
        }
        return stmtsp;
    }

    // For each block temporary, the forces whose RHS reads it, each with the information of the
    // variable that force targets
    using ForceReaders
        = std::unordered_map<const AstVarScope*,
                             std::vector<std::pair<const VarForceInfo*, const ForceInfo*>>>;
    // Whether force 'finfo' of 'info' still owns some of its range
    static AstNodeExpr* newOwnsRangep(FileLine* flp, const VarForceInfo& info,
                                      const ForceInfo& finfo) {
        AstCMethodHard* const hasp
            = new AstCMethodHard{flp, new AstVarRef{flp, info.m_forceVecVscp, VAccess::READ},
                                 VCMethod::FORCE_HAS, makeConst32(flp, finfo.m_forceId)};
        hasp->addPinsp(makeConst32(flp, finfo.m_rangeLsb));
        hasp->addPinsp(makeConst32(flp, finfo.m_rangeMsb));
        hasp->dtypeSetBit();
        return hasp;
    }
    // Whether the live RHS of the forces of 'info' that 'ownsp' tests is evaluated: while one of
    // them owns some of its range, as its RHS then acts as a continuous assignment (IEEE 1800-2023
    // 10.6). A forced block temporary holds the value of a concatenation split into forces of its
    // parts that read it (V3Const), so its value is also only needed while one of those owns some
    // bits. Takes 'ownsp'.
    static AstNodeExpr* newActivep(FileLine* flp, const VarForceInfo& info, AstNodeExpr* ownsp,
                                   const ForceReaders& readers) {
        if (info.m_varp->varType() != VVarType::BLOCKTEMP) return ownsp;
        AstNodeExpr* readp = new AstConst{flp, AstConst::BitFalse{}};
        const auto it = readers.find(info.m_varVscp);
        if (it != readers.end()) {
            for (const auto& reader : it->second) {
                readp
                    = new AstLogOr{flp, readp, newOwnsRangep(flp, *reader.first, *reader.second)};
            }
        }
        return new AstLogAnd{flp, ownsp, readp};
    }

    // Replace the reads of each variable of 'enableps' by the processes of its scope with its
    // expression; 'enableIds' is the index of each variable in 'enableps'
    static void
    replaceEnableReads(const std::vector<std::pair<AstVarScope*, AstNodeExpr*>>& enableps,
                       const std::unordered_map<const AstVarScope*, size_t>& enableIds) {
        std::vector<AstScope*> scopeps;
        std::unordered_set<const AstScope*> seenps;
        for (const auto& it : enableps) {
            if (seenps.emplace(it.first->scopep()).second) scopeps.push_back(it.first->scopep());
        }
        for (AstScope* const scopep : scopeps) {
            std::vector<AstVarRef*> refps;
            for (AstNode* blockp = scopep->blocksp(); blockp; blockp = blockp->nextp()) {
                const AstActive* const activep = VN_CAST(blockp, Active);
                if (!activep || !activep->procsp()) continue;
                activep->procsp()->foreachAndNext([&](AstVarRef* refp) {
                    if (refp->access().isReadOnly() && enableIds.count(refp->varScopep())) {
                        refps.push_back(refp);
                    }
                });
            }
            for (AstVarRef* const refp : refps) {
                const size_t id = enableIds.at(refp->varScopep());
                refp->replaceWith(enableps[id].second->cloneTreePure(false));
                VL_DO_DANGLING(refp->deleteTree(), refp);
            }
        }
    }

    void finalizeRhsVars() {
        if (!doingAssign()) {
            for (VarForceInfo& info : m_varInfos) createForceOwners(info);
            for (VarForceInfo& info : m_varInfos) {
                AstVar* const vpiVarp = info.m_varp->forceVpiVarp();
                if (!vpiVarp) continue;
                info.m_forceVpiVscp = new AstVarScope{vpiVarp->fileline(), info.m_scopep, vpiVarp};
                info.m_scopep->addVarsp(info.m_forceVpiVscp);
            }
        }
        ForceReaders readers;
        // The variable enabling each live function RHS (V3Task) with its expression, and the
        // index of each variable
        std::vector<std::pair<AstVarScope*, AstNodeExpr*>> enableps;
        std::unordered_map<const AstVarScope*, size_t> enableIds;
        std::vector<const VarForceInfo*> enableInfops;  // The forced variable of each enable
        for (const VarForceInfo& info : m_varInfos) {
            for (const ForceInfo* const finfop : forceInfosInIdOrder(info)) {
                finfop->m_rhsExprp->foreach([&](const AstVarRef* refp) {
                    if (refp->varp()->varType() == VVarType::BLOCKTEMP) {
                        readers[refp->varScopep()].emplace_back(&info, finfop);
                    }
                });
            }
        }
        for (VarForceInfo& info : m_varInfos) {
            AstVar* const varp = info.m_varp;
            if (info.m_forces.empty()) continue;

            AstScope* const scopep = info.m_scopep;
            UASSERT_OBJ(scopep, varp, "Missing scope for force RHS vars");

            FileLine* const flp = varp->fileline();
            const std::vector<ForceInfo*> forceps = forceInfosInIdOrder(info);

            for (ForceInfo* const finfop : forceps) {
                ForceInfo& finfo = *finfop;
                UASSERT_OBJ(finfo.m_rhsExprp, varp, "Missing RHS expression for ForceInfo");

                // Create per-force temporary storage for the captured RHS value. Forces reading
                // each other's targets form a cycle through these shadows, which is broken like
                // any other, so do not warn about it, as for whole-array force reads.
                FileLine* const rhsFlp = new FileLine{flp};
                rhsFlp->modifyWarnOff(V3ErrorCode::UNOPTFLAT, true);
                AstVar* const rhsVarp = new AstVar{
                    rhsFlp, VVarType::VAR,
                    varp->name() + (doingAssign() ? "_VassignRHS" : "__VforceRHS")
                        + std::to_string(finfo.m_forceId) + "__" + scopep->nameDotless(),
                    finfo.m_rhsExprp->dtypep()};
                rhsVarp->noSubst(true);
                rhsVarp->sigPublic(true);
                rhsVarp->setForcedByCode();
                varp->addNextHere(rhsVarp);
                finfo.m_rhsVarVscp = new AstVarScope{rhsFlp, scopep, rhsVarp};
                scopep->addVarsp(finfo.m_rhsVarVscp);

                // The RHS expression may call a method on a receiver that only exists
                // while the force owns some of its original range. The copies of a force
                // statement unrolled from a loop share the updater of its RHS.
                if (finfo.m_activeVscp) {
                    AstNodeExpr* const ownsp = newOwnsRangep(flp, info, finfo);
                    const auto pair = enableIds.emplace(finfo.m_activeVscp, enableps.size());
                    if (pair.second) {
                        enableps.emplace_back(finfo.m_activeVscp, ownsp);
                        enableInfops.push_back(&info);
                    } else {
                        AstNodeExpr*& exprp = enableps[pair.first->second].second;
                        exprp = new AstLogOr{flp, exprp, ownsp};
                    }
                }

                // always_comb forceRHS[id] = rhsExpr;
                AstAssign* const rhsAssignp = new AstAssign{
                    flp, new AstVarRef{flp, finfo.m_rhsVarVscp, VAccess::WRITE}, finfo.m_rhsExprp};
                AstAlways* const alwaysp
                    = new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, rhsAssignp};
                AstSenTree* const senTreep
                    = new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Combo{}}};
                AstActive* const activep = new AstActive{flp, "force-rhs-update", senTreep};
                activep->senTreeStorep(activep->sentreep());
                activep->addProcsp(alwaysp);
                scopep->addBlocksp(activep);
            }

            if (info.m_forceRdVscp) {
                if (!m_forceRdUpdateBuilt.insert(info.m_varVscp).second) continue;
                AstActive* const activeInitp = new AstActive{
                    flp, "force-init",
                    new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Static{}}}};
                activeInitp->senTreeStorep(activeInitp->sentreep());
                AstNodeStmt* initStmtp = nullptr;
                if (AstUnpackArrayDType* const arrDtypep
                    = VN_CAST(varp->dtypeSkipRefp(), UnpackArrayDType)) {
                    const std::vector<AstUnpackArrayDType*> dims = arrDtypep->unpackDimensions();
                    const int innerWidth = dims.back()->subDTypep()->skipRefp()->width();
                    initStmtp = foreachUnpackedLeaf(
                        dims, [&](const std::vector<int>& idx, int /*flat*/) -> AstNodeStmt* {
                            AstNodeExpr* const lhsp = buildNestedArraySel(
                                flp, new AstVarRef{flp, info.m_forceEnVscp, VAccess::WRITE}, idx);
                            return new AstAssign{flp, lhsp, makeZeroConst(varp, innerWidth)};
                        });
                } else {
                    initStmtp = new AstAssign{
                        flp, new AstVarRef{flp, info.m_forceEnVscp, VAccess::WRITE},
                        makeZeroConst(varp, info.m_forceEnVscp->width())};
                    std::vector<AstVarScope*> zeroVscps = info.m_ownerVscps;
                    if (info.m_forceVpiVscp) zeroVscps.push_back(info.m_forceVpiVscp);
                    for (AstVarScope* const vscp : zeroVscps) {
                        initStmtp->addNext(new AstAssign{flp,
                                                         new AstVarRef{flp, vscp, VAccess::WRITE},
                                                         makeZeroConst(varp, vscp->width())});
                    }
                    if (info.m_forceValSyncedVscp) {
                        initStmtp->addNext(new AstAssign{
                            flp, new AstVarRef{flp, info.m_forceValSyncedVscp, VAccess::WRITE},
                            new AstVarRef{flp, info.m_forceValVscp, VAccess::READ}});
                    }
                }
                initStmtp->addNext(createForceRdUpdateStmt(info));
                activeInitp->addProcsp(new AstInitial{flp, initStmtp});
                scopep->addBlocksp(activeInitp);

                AstSenItem* itemsp = nullptr;
                auto addSenItem = [&](AstVarScope* vscp) {
                    if (!vscp) return;
                    AstSenItem* const nextp = new AstSenItem{
                        flp, VEdgeType::ET_CHANGED, new AstVarRef{flp, vscp, VAccess::READ}};
                    nextp->forceUpdate(true);
                    if (itemsp) {
                        itemsp->addNext(nextp);
                    } else {
                        itemsp = nextp;
                    }
                };
                addSenItem(info.m_forceEnVscp);
                addSenItem(info.m_forceValVscp);
                AstVarRef* const origSenRefp = new AstVarRef{flp, info.m_varVscp, VAccess::READ};
                markPermanentlyProtected(origSenRefp);
                AstSenItem* const origItemp
                    = new AstSenItem{flp, VEdgeType::ET_CHANGED, origSenRefp};
                origItemp->forceUpdate(true);
                if (!itemsp) varp->v3fatalSrc("force-rd-update missing force-enable sen item");
                itemsp->addNext(origItemp);
                for (ForceInfo* const finfop : forceps) {
                    if (!finfop->m_isExternal && !finfop->m_ownerId) {
                        addSenItem(finfop->m_rhsVarVscp);
                    }
                }

                AstActive* const activep
                    = new AstActive{flp, "force-rd-update", new AstSenTree{flp, itemsp}};
                activep->senTreeStorep(activep->sentreep());
                activep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr,
                                                 createForceRdUpdateStmt(info)});
                scopep->addBlocksp(activep);

                // Separate from the read-back update, which the sync then triggers once
                for (ForceInfo* const finfop : forceps) {
                    if (!finfop->m_ownerId) continue;
                    itemsp = nullptr;
                    addSenItem(finfop->m_rhsVarVscp);
                    AstActive* const syncActivep
                        = new AstActive{flp, "force-val-sync", new AstSenTree{flp, itemsp}};
                    syncActivep->senTreeStorep(syncActivep->sentreep());
                    syncActivep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr,
                                                         createForceValSyncStmts(info, *finfop)});
                    scopep->addBlocksp(syncActivep);
                }
            }
        }
        for (size_t i = 0; i < enableps.size(); ++i) {
            AstNodeExpr*& exprp = enableps[i].second;
            exprp = newActivep(exprp->fileline(), *enableInfops[i], exprp, readers);
        }
        for (const auto& it : enableps) {
            FileLine* const flp = it.first->fileline();
            AstActive* const activep
                = new AstActive{flp, "force-rhs-active",
                                new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Combo{}}}};
            activep->senTreeStorep(activep->sentreep());
            activep->addProcsp(
                new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr,
                              new AstAssign{flp, new AstVarRef{flp, it.first, VAccess::WRITE},
                                            it.second->cloneTreePure(false)}});
            it.first->scopep()->addBlocksp(activep);
        }
        // The updater of the RHS (V3Task) can run before the block above after a release in the
        // same time step, so it computes the enable itself; the variable stays for the
        // sensitivities reading it
        replaceEnableReads(enableps, enableIds);
        for (const auto& it : enableps) it.second->deleteTree();
    }

    AstNode* createRhsUpdatesForWrite(FileLine* flp, AstVar* writtenVarp) const {
        if (!doingAssign()) return nullptr;

        const auto it = m_rhsDepToForces.find(writtenVarp);
        if (it == m_rhsDepToForces.end()) return nullptr;

        AstNode* headp = nullptr;
        AstNode* tailp = nullptr;
        for (const ForceInfo* const finfop : it->second) {
            UASSERT_OBJ(finfop->m_rhsVarVscp, writtenVarp, "No RHS var for forced variable");
            UASSERT_OBJ(finfop->m_rhsExprp, writtenVarp, "Missing RHS expression");
            AstAssign* const updatep
                = new AstAssign{flp, new AstVarRef{flp, finfop->m_rhsVarVscp, VAccess::WRITE},
                                finfop->m_rhsExprp->cloneTreePure(false)};
            if (tailp) {
                tailp->addNextHere(updatep);
            } else {
                headp = updatep;
            }
            tailp = updatep;
        }
        return headp;
    }

    const ForceInfo& getForceInfo(AstAssignForce* forceStmtp) const {
        AstVarScope* const vscp = getOneVarRef(forceStmtp->lhsp())->varScopep();
        const VarForceInfo* const varInfop = getVarInfo(vscp);
        UASSERT(varInfop, "Force info not found for variable");
        auto it2 = varInfop->m_forces.find(forceStmtp);
        UASSERT(it2 != varInfop->m_forces.end(), "Force statement not found");
        return it2->second;
    }

    static bool selOverlapsAnyForce(const VarForceInfo& varInfo, int selLsb, int selMsb) {
        for (const auto& pair : varInfo.m_forces) {
            if (pair.second.m_rangeLsb <= selMsb && pair.second.m_rangeMsb >= selLsb) return true;
        }
        return false;
    }

    // The path pathp with the variable it selects from replaced by basep
    static AstNodeExpr* newRebasedPathp(AstNodeExpr* pathp, AstNodeExpr* basep) {
        AstNodeExpr* const clonep = pathp->cloneTreePure(false);
        AstNodeExpr* fromp = clonep;
        while (!VN_IS(selectFromp(fromp), VarRef)) fromp = selectFromp(fromp);
        AstNodeExpr* const refp = selectFromp(fromp);
        refp->replaceWith(basep);
        VL_DO_DANGLING(refp->deleteTree(), refp);
        return clonep;
    }
    // A read of the forced value of a variable that is not bitwise: of the force of the whole,
    // index 0, with the forces of members over it, those enclosing others first. A force of the
    // whole or of a member ends the forces of the members within it (enclosedPathIndices), so
    // the latest force of each part applies.
    AstNodeExpr* createForceComposedReadExpression(const VarForceInfo& varInfo,
                                                   AstVarRef* originalRefp,
                                                   const RhsReadDeps& deps = {}) const {
        AstNodeExpr* const wholep = createForceReadExpression(varInfo, originalRefp, deps);
        AstVar* const varp = varInfo.m_varp;
        if (isBitwiseDType(varp) || isUnpackedArrayDType(varp->dtypep())
            || varInfo.m_pathIndices.empty()) {
            return wholep;
        }
        FileLine* const flp = originalRefp->fileline();
        AstVar* const tmpVarp
            = new AstVar{flp, VVarType::MODULETEMP,
                         varp->name() + (doingAssign() ? "__VassignComposed" : "__VforceComposed")
                             + cvtToStr(m_composedCount++),
                         varp->dtypep()};
        varp->addNextHere(tmpVarp);
        AstVarScope* const tmpVscp = new AstVarScope{flp, varInfo.m_scopep, tmpVarp};
        varInfo.m_scopep->addVarsp(tmpVscp);
        AstNodeStmt* const stmtsp
            = new AstAssign{flp, new AstVarRef{flp, tmpVscp, VAccess::WRITE}, wholep};
        std::vector<std::pair<int, int>> paths;  // Depth and index of each path
        for (const int index : varInfo.m_pathIndices) {
            paths.emplace_back(pathDepth(varInfo.pathp(index)), index);
        }
        std::sort(paths.begin(), paths.end());
        for (const std::pair<int, int>& path : paths) {
            AstNodeExpr* const pathp = varInfo.pathp(path.second);
            // tmp.path = forceVec.readIndex(tmp.path, index);
            AstCMethodHard* const callp = new AstCMethodHard{
                flp, new AstVarRef{flp, varInfo.m_forceVecVscp, VAccess::READ},
                VCMethod::FORCE_READ_INDEX,
                newRebasedPathp(pathp, new AstVarRef{flp, tmpVscp, VAccess::READ})};
            callp->addPinsp(makeConst32(flp, path.second));
            callp->dtypeFrom(pathp);
            stmtsp->addNext(new AstAssign{
                flp, newRebasedPathp(pathp, new AstVarRef{flp, tmpVscp, VAccess::WRITE}), callp});
        }
        return new AstExprStmt{flp, stmtsp, new AstVarRef{flp, tmpVscp, VAccess::READ}};
    }
    AstNodeExpr* createForceReadExpression(const VarForceInfo& varInfo, AstVarRef* originalRefp,
                                           const RhsReadDeps& deps = {}) const {
        FileLine* const flp = originalRefp->fileline();
        AstVarRef* const refp = originalRefp->cloneTreePure(false);
        refp->access(VAccess::READ);
        return createForceReadCall(varInfo, flp, VCMethod::FORCE_READ, refp, refp->varp(), nullptr,
                                   deps);
    }

    // Build a selected force read. Takes ownership of the prepared value and index.
    AstNodeExpr* createForceReadSelExpression(const VarForceInfo& varInfo, AstNodeExpr* valuep,
                                              AstNodeExpr* lsbp, AstNodeExpr* selPathp) const {
        FileLine* const flp = selPathp->fileline();
        AstCMethodHard* const callp = new AstCMethodHard{
            flp, new AstVarRef{flp, varInfo.m_forceVecVscp, VAccess::READ},
            VCMethod::FORCE_READ_SEL, makeConst32(flp, varInfo.m_varp->width())};
        callp->addPinsp(valuep);
        callp->addPinsp(lsbp);
        callp->addPinsp(makeConst32(flp, selPathp->width()));
        callp->dtypeFrom(selPathp);
        return callp;
    }

    AstNodeExpr* createForceReadIndexExpression(const VarForceInfo& varInfo,
                                                AstNodeExpr* originalExprp,
                                                AstNodeExpr* indexExprp,
                                                const RhsReadDeps& deps = {}) const {
        FileLine* const flp = originalExprp->fileline();
        AstNodeExpr* const exprp = originalExprp->cloneTreePure(false);
        // Must be an LValue to a static variable
        VN_AS(exprp->getVAccessTargetRecurse(), VarRef)->access(VAccess::READ);
        return createForceReadCall(varInfo, flp, VCMethod::FORCE_READ_INDEX, exprp, originalExprp,
                                   indexExprp, deps);
    }

    static AstNodeExpr* rebuildSelPath(AstNodeExpr* pathp, AstNodeExpr* baseExprp) {
        if (const AstSel* const selp = VN_CAST(pathp, Sel)) {
            AstNodeExpr* const fromp = rebuildSelPath(selp->fromp(), baseExprp);
            AstSel* const outp
                = new AstSel{selp->fileline(), fromp, selp->lsbConst(), selp->widthConst()};
            outp->dtypeFrom(selp);
            return outp;
        }
        return baseExprp;
    }
};

// Split deassign concat LHS before converting to release internals.
static void splitDeassign(AstDeassign* nodep) {
    AstConcat* const concatp = VN_CAST(nodep->lhsp(), Concat);
    if (!concatp) return;

    FileLine* const flp = nodep->fileline();
    AstDeassign* const newLp = new AstDeassign{flp, concatp->lhsp()->unlinkFrBack()};
    AstDeassign* const newRp = new AstDeassign{flp, concatp->rhsp()->unlinkFrBack()};
    AstNodeExpr* const conp = concatp->unlinkFrBack();
    nodep->replaceWith(newLp);
    newLp->addNextHere(newRp);
    VL_DO_DANGLING(nodep->deleteTree(), nodep);
    VL_DO_DANGLING(conp->deleteTree(), conp);

    splitDeassign(newLp);
    splitDeassign(newRp);
}

//######################################################################
// ForceMemberReadVisitor - Find the variables read as members of virtual interfaces

class ForceMemberReadVisitor final : public VNVisitorConst {
    ForceState& m_state;  // Force state shared across passes

    void visit(AstMemberRef* nodep) override {
        if (nodep->access().isReadOrRW()
            && VN_IS(nodep->fromp()->dtypep()->skipRefp(), IfaceRefDType)) {
            m_state.addMemberRead(nodep->varp());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    ForceMemberReadVisitor(AstNetlist* nodep, ForceState& state)
        : m_state{state} {
        iterateConst(nodep);
    }
};

//######################################################################
// ForceUnsupportedVisitor - Report and remove forces and releases of unsupported parts, and find
// the variables whose elements are not forced as bytes

class ForceUnsupportedVisitor final : public VNVisitor {
    ForceState& m_state;  // Force state shared across passes
    // Elements of structures of plain data forced, by variable, by the key of their path
    std::unordered_map<const AstVarScope*, std::unordered_set<std::string>> m_forcedElems;
    bool m_collect = true;  // Collecting the forced elements, before reporting

    // Whether a force of the element 'elemp' is in the design. Its selections are constant, as
    // those of a force or release target must be (IEEE 1800-2023 10.6.2, see V3Width).
    bool isForced(AstNodeExpr* elemp) const {
        const auto it = m_forcedElems.find(ForceState::getOneVarRef(elemp)->varScopep());
        return it != m_forcedElems.end()
               && it->second.count(ForceState::VarForceInfo::forcePathKey(elemp));
    }
    void remove(AstNodeStmt* nodep, AstNodeExpr* lhsp, const char* reasonp) {
        lhsp->v3warn(E_UNSUPPORTED, reasonp);
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    // Record that a force or release of 'lhsp' selects bits of an element of an array member
    void collectBitPath(AstNodeExpr* lhsp) {
        const AstNodeExpr* const elemp = ForceState::plainStructElemp(lhsp);
        if (elemp && ForceState::selectsBits(lhsp, elemp)
            && ForceState::selectsArrayElement(lhsp, elemp)) {
            m_state.m_bitPathVscps.emplace(ForceState::getOneVarRef(lhsp)->varScopep());
        }
    }
    void visit(AstAssignForce* nodep) override {
        AstNodeExpr* const lhsp = nodep->lhsp();
        if (m_collect) {
            collectBitPath(lhsp);
            if (AstNodeExpr* const elemp = ForceState::plainStructElemp(lhsp)) {
                m_forcedElems[ForceState::getOneVarRef(lhsp)->varScopep()].emplace(
                    ForceState::VarForceInfo::forcePathKey(elemp));
            }
        } else if (const char* const reasonp = ForceState::unsupportedForceReason(lhsp)) {
            remove(nodep, lhsp, reasonp);
        }
    }
    void visit(AstRelease* nodep) override {
        AstNodeExpr* const lhsp = nodep->lhsp();
        if (m_collect) {
            collectBitPath(lhsp);
            return;
        }
        // A release of bits of a member of an element that no force forces leaves it as it is
        AstNodeExpr* const elemp = ForceState::plainStructElemp(lhsp);
        if (elemp && ForceState::selectsBits(lhsp, elemp)
            && !ForceState::selectsArrayElement(lhsp, elemp)
            && !m_state.m_bitPathVscps.count(ForceState::getOneVarRef(lhsp)->varScopep())
            && isForced(elemp)) {
            remove(nodep, lhsp,
                   "Unsupported: release of a bit-select or part-select of a member of a forced "
                   "element of an unpacked array of unpacked structures.");
        }
    }
    void visit(AstNodeExpr*) override {}
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    ForceUnsupportedVisitor(AstNetlist* nodep, ForceState& state)
        : m_state{state} {
        iterateAndNextNull(nodep->modulesp());
        m_collect = false;
        iterateAndNextNull(nodep->modulesp());
    }
};

//######################################################################
// ForceDiscoveryVisitor - Discover force statements

class ForceDiscoveryVisitor final : public VNVisitorConst {
    ForceState& m_state;  // Force state shared across passes
    bool m_inClockedActive = false;  // Under a clocked always block

    void buildForceableUnpackedArray(AstVarScope* const nodep,
                                     AstUnpackArrayDType* const arrDtypep) {
        AstVar* const varp = nodep->varp();
        const std::vector<AstUnpackArrayDType*> dims = arrDtypep->unpackDimensions();
        UASSERT_OBJ(!dims.empty(), varp,
                    "buildForceableUnpackedArray called with non-unpacked dtype");
        const AstNodeDType* const leafDtypep = dims.back()->subDTypep()->skipRefp();
        const AstBasicDType* const innerBasicp = leafDtypep->basicp();
        if (!innerBasicp || !ForceState::isBitwiseDType(innerBasicp)) {
            varp->v3warn(E_UNSUPPORTED,
                         "Unsupported: Forcing unpacked arrays of non-bitwise inner type: "
                             << varp->name());  // (#4735)
            return;
        }

        FileLine* const flp = varp->fileline();
        const int innerWidth = leafDtypep->width();

        ForceState::VarForceInfo& info = m_state.getOrCreateVarInfo(nodep);
        AstVarScope* const enVscp = info.m_forceEnVscp;
        AstVarScope* const valVscp = info.m_forceValVscp;

        AstSenItem* const itemsp = new AstSenItem{flp, VEdgeType::ET_CHANGED,
                                                  new AstVarRef{flp, enVscp, VAccess::READ}};
        itemsp->forceUpdate(true);
        AstActive* const activep = new AstActive{flp, "force-update", new AstSenTree{flp, itemsp}};
        activep->senTreeStorep(activep->sentreep());

        AstNodeStmt* const alwaysBodyHeadp = ForceState::foreachUnpackedLeaf(
            dims, [&](const std::vector<int>& idx, int flat) -> AstNodeStmt* {
                AstVarRef* const origRefp = new AstVarRef{flp, nodep, VAccess::READ};
                ForceState::markNonReplaceable(origRefp);
                AstNodeExpr* const origSelp = ForceState::buildNestedArraySel(flp, origRefp, idx);
                AstNodeExpr* const enSelp = ForceState::buildNestedArraySel(
                    flp, new AstVarRef{flp, enVscp, VAccess::READ}, idx);
                AstNodeExpr* const valSelp = ForceState::buildNestedArraySel(
                    flp, new AstVarRef{flp, valVscp, VAccess::READ}, idx);
                AstNodeExpr* const forceExprp = new AstOr{
                    flp, new AstAnd{flp, enSelp, valSelp},
                    new AstAnd{flp, new AstNot{flp, enSelp->cloneTreePure(false)}, origSelp}};
                AstNodeExpr* const lhsSelp = ForceState::buildNestedArraySel(
                    flp, new AstVarRef{flp, nodep, VAccess::WRITE}, idx);

                AstAssignForce* const forceAssignp = new AstAssignForce{flp, lhsSelp, forceExprp};
                forceAssignp->user2(true);

                AstNodeExpr* const rhsClonep = forceExprp->cloneTreePure(false);
                rhsClonep->foreach([varp](AstVarRef* const rp) {
                    if (rp->varp() == varp) ForceState::markNonReplaceable(rp);
                });
                ForceState::ForceRange range;
                range.m_rangeLsb = flat;
                range.m_rangeMsb = flat;
                range.m_padMsb = innerWidth - 1;
                m_state.addForceAssignment(varp, nodep, rhsClonep, forceAssignp, range,
                                           /*hasArraySel=*/true, /*skipRdRefresh=*/true);
                return forceAssignp;
            });
        activep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, alwaysBodyHeadp});
        nodep->scopep()->addBlocksp(activep);
    }

    void visit(AstAssignForce* nodep) override {
        if (nodep->user2()) return;  // External force statements are pre-registered.
        UINFO(2, "Discovering force statement: " << nodep << "\n");

        AstVarRef* const lhsVarRefp = m_state.getOneVarRef(nodep->lhsp());
        AstVar* const forcedVarp = lhsVarRefp->varp();
        UASSERT(forcedVarp, "VarRef missing Varp");

        // Resolve force bookkeeping range/padding for the LHS shape.
        ForceState::ForceRangeInfo rangeInfo
            = m_state.getForceRangeInfo(nodep->lhsp(), forcedVarp, true);

        // Keep narrow rhs, VlForceVec blends unpacked-array bit-select forces at read time
        AstNodeExpr* const rhsExprp = nodep->rhsp()->cloneTreePure(false);

        m_state.addForceAssignment(forcedVarp, lhsVarRefp->varScopep(), rhsExprp, nodep, rangeInfo,
                                   rangeInfo.m_hasArraySel);
    }

    void visit(AstAssign* nodep) override {
        if (m_state.doingAssign() && m_inClockedActive) {
            if (AstVarRef* const lhsp = VN_CAST(nodep->lhsp(), VarRef)) {
                m_state.markClockedWrite(lhsp->varp());
            }
        }
        iterateChildrenConst(nodep);
    }

    void visit(AstActive* nodep) override {
        VL_RESTORER(m_inClockedActive);
        m_inClockedActive = nodep->hasClocked();
        iterateChildrenConst(nodep);
    }

    void visit(AstVarScope* nodep) override {
        if (nodep->varp()->isForceable()) {
            // assignAll() runs after forceAll() and traverses the same netlist with a fresh
            // ForceState. Reuse already-created public helper vars instead of regenerating
            // duplicate __Vforce* members for every forceable signal.
            if (m_state.doingAssign()) {
                m_state.getOrCreateVarInfo(nodep);
                iterateChildrenConst(nodep);
                return;
            }

            if (AstUnpackArrayDType* const arrDtypep
                = VN_CAST(nodep->varp()->dtypeSkipRefp(), UnpackArrayDType)) {
                buildForceableUnpackedArray(nodep, arrDtypep);
                iterateChildrenConst(nodep);
                return;
            }

            const AstBasicDType* const bdtypep = nodep->varp()->basicp();
            if (bdtypep && bdtypep->keyword() == VBasicDTypeKwd::STRING) {
                nodep->varp()->v3error(
                    "Forcing strings is not permitted: " << nodep->varp()->name());
            }

            // Build the per-signal force update logic.
            AstVar* const varp = nodep->varp();
            FileLine* const flp = varp->fileline();
            ForceState::VarForceInfo& info = m_state.getOrCreateVarInfo(nodep);
            AstVarScope* const enVscp = info.m_forceEnVscp;
            AstVarScope* const valVscp = info.m_forceValVscp;

            // Build an update block triggered by force-enable changes.
            AstSenItem* const itemsp = new AstSenItem{flp, VEdgeType::ET_CHANGED,
                                                      new AstVarRef{flp, enVscp, VAccess::READ}};
            itemsp->forceUpdate(true);
            AstActive* const activep
                = new AstActive{flp, "force-update", new AstSenTree{flp, itemsp}};
            activep->senTreeStorep(activep->sentreep());

            // Build expression selecting forced value when enabled, otherwise original value.
            // forceExpr = (isBitwise) ? ((en & val) | (~en & orig)) : (en ? val : orig);
            AstVarRef* const refp = new AstVarRef{flp, nodep, VAccess::READ};
            ForceState::markNonReplaceable(refp);
            AstVarRef* const enRefp = new AstVarRef{flp, enVscp, VAccess::READ};
            AstVarRef* const valRefp = new AstVarRef{flp, valVscp, VAccess::READ};
            const AstBasicDType* const basicp = varp->dtypep()->skipRefp()->basicp();
            AstNodeExpr* const forceExprp
                = basicp && basicp->isRanged()
                      ? static_cast<AstNodeExpr*>(new AstOr{
                            flp, new AstAnd{flp, enRefp, valRefp},
                            new AstAnd{flp, new AstNot{flp, enRefp->cloneTreePure(false)}, refp}})
                      : static_cast<AstNodeExpr*>(new AstCond{flp, enRefp, valRefp, refp});
            AstAssignForce* const forceAssignp
                = new AstAssignForce{flp, new AstVarRef{flp, nodep, VAccess::WRITE}, forceExprp};
            forceAssignp->user2(true);
            activep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, forceAssignp});
            nodep->scopep()->addBlocksp(activep);

            // Clone the RHS for tracking and preserve original var refs as non-replaceable.
            AstNodeExpr* const rhsClonep = forceExprp->cloneTreePure(false);
            rhsClonep->foreach([varp](AstVarRef* const refp) {
                if (refp->varp() == varp) ForceState::markNonReplaceable(refp);
            });

            // Compute full assignment range (including unpacked arrays) for force bookkeeping.
            const bool bitwiseVar = ForceState::isBitwiseDType(varp);
            ForceState::ForceRange range;
            range.m_rangeMsb = bitwiseVar ? (varp->width() - 1) : 0;
            range.m_padMsb = range.m_rangeMsb;
            if (ForceState::isUnpackedArrayDType(varp->dtypep())) {
                nodep->v3fatalSrc("Forceable unpacked arrays should have been rejected earlier");
            }
            m_state.addForceAssignment(varp, nodep, rhsClonep, forceAssignp, range, false);
        }
        iterateChildrenConst(nodep);
    }

    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    explicit ForceDiscoveryVisitor(AstNetlist* nodep, ForceState& state)
        : m_state{state} {
        iterateAndNextConstNull(nodep->modulesp());
    }
};

//######################################################################
// ForceConvertVisitor - Convert force/release statements

class ForceConvertVisitor final : public VNVisitor {
    ForceState& m_state;  // Force state shared across passes
    VDouble0 m_releaseReadSels;  // Statistic tracking

    void visit(AstAssignForce* nodep) override {
        UINFO(2, "Converting force statement: " << nodep << "\n");

        AstNodeExpr* const lhsp = nodep->lhsp();
        AstVarRef* const lhsVarRefp = m_state.getOneVarRef(lhsp);
        AstVar* const forcedVarp = lhsVarRefp->varp();

        const ForceState::ForceInfo& info = m_state.getForceInfo(nodep);
        const ForceState::VarForceInfo* const varInfop
            = m_state.getVarInfo(lhsVarRefp->varScopep());
        UASSERT_OBJ(varInfop && varInfop->m_forceVecVscp, nodep, "Force info not set up");

        FileLine* const flp = nodep->fileline();

        // Assign RHS shadow value immediately so force takes effect in the same timestep.
        UASSERT_OBJ(info.m_rhsVarVscp, nodep, "No RHS var for forced variable");
        AstAssign* const rhsAssignp
            = new AstAssign{flp, new AstVarRef{flp, info.m_rhsVarVscp, VAccess::WRITE},
                            nodep->rhsp()->cloneTreePure(false)};

        AstAssign* valAssignp = nullptr;
        AstAssign* enAssignp = nullptr;
        const bool bitwiseForcedVar = ForceState::isBitwiseDType(forcedVarp);
        // When an externally forceable signal is also forced in (System)Verilog code
        // keep the public __VforceEn/__VforceVal signals in sync with the procedural force too.
        // Don't do this for array selections, nor for parts of a variable that is not bitwise,
        // whose public enable is for the whole variable; those are only in VlForceVec.
        if (!nodep->user2() && varInfop->m_forceEnVscp && varInfop->m_forceValVscp
            && !info.m_hasArraySel && (bitwiseForcedVar || VN_IS(lhsp, VarRef))) {
            // The force-aware RHS value, which the shadow just took
            AstVarRef* const shadowRefp = new AstVarRef{flp, info.m_rhsVarVscp, VAccess::READ};
            ForceState::markNonReplaceable(shadowRefp);
            AstNodeExpr* baseExprp = shadowRefp;
            if (bitwiseForcedVar) {
                baseExprp = ForceState::zeroPadToBaseWidth(baseExprp, forcedVarp->width(),
                                                           info.m_padLsb, info.m_padMsb);
            }
            if (bitwiseForcedVar) {
                // forceVal = (forceVal & ~mask(range)) | (rhs_padded & mask(range));
                // forceEn  = forceEn | mask(range);
                AstConst* const maskConstp = ForceState::makeRangeMaskConst(
                    nodep, forcedVarp->width(), info.m_rangeLsb, info.m_rangeMsb);
                AstNodeExpr* const valReadp
                    = new AstVarRef{flp, varInfop->m_forceValVscp, VAccess::READ};
                AstNodeExpr* const valWritep
                    = new AstVarRef{flp, varInfop->m_forceValVscp, VAccess::WRITE};
                AstNodeExpr* const notMaskp = new AstNot{flp, maskConstp};
                AstNodeExpr* const maskedOldp = new AstAnd{flp, valReadp, notMaskp};
                AstNodeExpr* const newValp = new AstOr{flp, maskedOldp, baseExprp};
                valAssignp = new AstAssign{flp, valWritep, newValp};

                AstNodeExpr* const enReadp
                    = new AstVarRef{flp, varInfop->m_forceEnVscp, VAccess::READ};
                AstNodeExpr* const enWritep
                    = new AstVarRef{flp, varInfop->m_forceEnVscp, VAccess::WRITE};
                AstNodeExpr* const newEnp
                    = new AstOr{flp, enReadp, maskConstp->cloneTreePure(false)};
                enAssignp = new AstAssign{flp, enWritep, newEnp};
            } else {
                AstConst* const oneConstp = ForceState::makeRangeMaskConst(nodep, 1, 0, 0);
                AstNodeExpr* const rhsValp = ForceState::castToNodeDType(baseExprp, forcedVarp);
                valAssignp = new AstAssign{
                    flp, new AstVarRef{flp, varInfop->m_forceValVscp, VAccess::WRITE}, rhsValp};
                enAssignp = new AstAssign{
                    flp, new AstVarRef{flp, varInfop->m_forceEnVscp, VAccess::WRITE}, oneConstp};
            }
        }

        // Verilog pseudocode:
        //   forceVec.addForce(range_lsb, range_msb, &forceRHS[id], rhs_lsb);
        const AstSel* const selLhsp = VN_CAST(lhsp, Sel);
        // A whole element of a bitwise array is forced as the bit range of all its bits, so a
        // release of some of its bits frees them
        const bool wholeElem = !nodep->user2() && info.m_hasArraySel && VN_IS(lhsp, ArraySel)
                               && ForceState::isBitwiseDType(forcedVarp)
                               && info.m_padMsb - info.m_padLsb + 1 == lhsp->width();
        const bool arrayBitSel
            = info.m_partWidth > 0 || wholeElem
              || (info.m_hasArraySel && selLhsp && ForceState::getArraySelInfo(lhsp).m_hasBitSel
                  && ForceState::isBitwiseDType(selLhsp->fromp())
                  && (info.m_padMsb - info.m_padLsb + 1) < selLhsp->fromp()->width());
        AstNodeExpr* const elemp = nodep->user2() ? nullptr : m_state.bytesElemp(lhsp);
        AstCMethodHard* const addForceCallp
            = new AstCMethodHard{flp, new AstVarRef{flp, varInfop->m_forceVecVscp, VAccess::WRITE},
                                 elemp ? VCMethod::FORCE_ADD_BYTES : VCMethod::FORCE_ADD,
                                 ForceState::makeConst32(flp, info.m_rangeLsb)};
        addForceCallp->addPinsp(ForceState::makeConst32(flp, info.m_rangeMsb));
        addForceCallp->addPinsp(ForceState::newRhsAddrp(flp, info));
        if (elemp) {
            // forceVec.addForceBytes(index, index, &forceRHS[id], first_byte, first_byte,
            //                        last_byte, element_bytes, id);
            addForceCallp->addPinsp(ForceState::newElemBytep(lhsp, elemp, false));
            addForceCallp->addPinsp(ForceState::newElemBytep(lhsp, elemp, false));
            addForceCallp->addPinsp(ForceState::newElemBytep(lhsp, elemp, true));
            addForceCallp->addPinsp(ForceState::newElemSizep(elemp));
        } else {
            addForceCallp->addPinsp(
                ForceState::makeConst32(flp, arrayBitSel ? info.m_padLsb : info.m_rangeLsb));
        }
        if (arrayBitSel) {
            addForceCallp->addPinsp(ForceState::makeConst32(flp, info.m_padLsb));
            addForceCallp->addPinsp(ForceState::makeConst32(flp, info.m_padMsb));
            addForceCallp->addPinsp(
                ForceState::makeConst32(flp, info.m_partWidth ? info.m_partWidth
                                             : wholeElem      ? lhsp->width()
                                                              : selLhsp->fromp()->width()));
        }
        addForceCallp->addPinsp(ForceState::makeConst32(flp, info.m_forceId));
        addForceCallp->dtypeSetVoid();
        AstNodeStmt* const stmtp = addForceCallp->makeStmt();

        AstNode* tailp = rhsAssignp;
        if (valAssignp) {
            tailp->addNextHere(valAssignp);
            tailp = valAssignp;
        }
        if (enAssignp) {
            tailp->addNextHere(enAssignp);
            tailp = enAssignp;
        }
        if (info.m_ownerId) {
            // This force now owns its bits of the force value, which the VPI no longer forces
            tailp->addNextHere(ForceState::makeOwnerStmts(flp, nodep, forcedVarp, *varInfop, info,
                                                          info.m_ownerId));
            while (tailp->nextp()) tailp = tailp->nextp();
            if (varInfop->m_forceValSyncedVscp) {
                // forceValSynced = (forceValSynced & ~mask) | (forceVal & mask);
                AstNodeExpr* newSyncedp
                    = new AstVarRef{flp, varInfop->m_forceValVscp, VAccess::READ};
                if (bitwiseForcedVar) {
                    AstNodeExpr* const maskp = ForceState::makeOwnMask(nodep, forcedVarp, info);
                    newSyncedp = new AstOr{
                        flp,
                        new AstAnd{
                            flp, new AstVarRef{flp, varInfop->m_forceValSyncedVscp, VAccess::READ},
                            new AstNot{flp, maskp}},
                        new AstAnd{flp, newSyncedp, maskp->cloneTreePure(false)}};
                }
                tailp->addNextHere(new AstAssign{
                    flp, new AstVarRef{flp, varInfop->m_forceValSyncedVscp, VAccess::WRITE},
                    newSyncedp});
                tailp = tailp->nextp();
            }
        }
        if (!bitwiseForcedVar && !info.m_hasArraySel && !nodep->user2()) {
            // A force of the whole of a variable that is not bitwise, at index 0, or of a
            // member, at its path index, overrides the forces of the members within it. The
            // force mirroring the public force stays under the forces in code.
            for (const int index : varInfop->enclosedPathIndices(info.m_rangeLsb)) {
                AstNodeStmt* const releaseStmtp
                    = ForceState::newPathReleasep(*varInfop, flp, index);
                tailp->addNextHere(releaseStmtp);
                tailp = releaseStmtp;
            }
        }
        tailp->addNextHere(stmtp);
        if (varInfop->m_forceRdVscp && !info.m_skipRdRefresh) {
            stmtp->addNextHere(m_state.createForceRdUpdateStmt(*varInfop));
        }
        nodep->replaceWith(rhsAssignp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // Shadows the readback of a release depends on: those supplying the released bits or
    // elements if its range is constant, otherwise all
    static RhsReadDeps releaseDeps(const AstNodeExpr* lhsp,
                                   const ForceState::ForceRangeInfo& rangeInfo) {
        if (const AstSel* const selp = VN_CAST(lhsp, Sel)) {
            if (!VN_IS(selp->lsbp(), Const)) return RhsReadDeps{};
        }
        for (const AstArraySel* const selp : rangeInfo.m_arrayInfo.m_sels) {
            if (!VN_IS(selp->bitp(), Const)) return RhsReadDeps{};
        }
        RhsReadDeps deps;
        deps.m_lsb = rangeInfo.m_rangeLsb;
        deps.m_msb = rangeInfo.m_rangeMsb;
        return deps;
    }

    void visit(AstRelease* nodep) override {
        UINFO(2, "Converting release statement: " << nodep << "\n");

        AstNodeExpr* const lhsp = nodep->lhsp();
        AstVarRef* const lhsVarRefp = m_state.getOneVarRef(lhsp);
        AstVar* const releasedVarp = lhsVarRefp->varp();

        const ForceState::VarForceInfo* const varInfop
            = m_state.getVarInfo(lhsVarRefp->varScopep());
        if (!varInfop) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        UASSERT_OBJ(!varInfop->m_forces.empty(), nodep, "Var info for variable with no forces");

        FileLine* const flp = nodep->fileline();

        const ForceState::ForceRangeInfo rangeInfo
            = m_state.getForceRangeInfo(lhsp, releasedVarp, false);

        const AstSel* const selLhsp = VN_CAST(lhsp, Sel);
        const bool arrayBitSel
            = rangeInfo.m_partWidth > 0
              || (rangeInfo.m_hasArraySel && selLhsp && rangeInfo.m_arrayInfo.m_hasBitSel
                  && ForceState::isBitwiseDType(selLhsp->fromp())
                  && (rangeInfo.m_padMsb - rangeInfo.m_padLsb + 1) < selLhsp->fromp()->width());
        // A member of an element of plain data, released apart from the others
        AstNodeExpr* const elemp = m_state.bytesElemp(lhsp);
        AstNodeExpr* const memberElemp = elemp != lhsp ? elemp : nullptr;
        AstCMethodHard* const releaseCallp = new AstCMethodHard{
            flp, new AstVarRef{flp, varInfop->m_forceVecVscp, VAccess::WRITE},
            memberElemp ? VCMethod::FORCE_RELEASE_BYTES : VCMethod::FORCE_RELEASE,
            ForceState::makeConst32(flp, rangeInfo.m_rangeLsb)};
        releaseCallp->addPinsp(ForceState::makeConst32(flp, rangeInfo.m_rangeMsb));
        if (arrayBitSel) {
            releaseCallp->addPinsp(ForceState::makeConst32(flp, rangeInfo.m_padLsb));
            releaseCallp->addPinsp(ForceState::makeConst32(flp, rangeInfo.m_padMsb));
        } else if (memberElemp) {
            // forceVec.releaseBytes(index, index, first_byte, last_byte);
            releaseCallp->addPinsp(ForceState::newElemBytep(lhsp, memberElemp, false));
            releaseCallp->addPinsp(ForceState::newElemBytep(lhsp, memberElemp, true));
        }
        releaseCallp->dtypeSetVoid();
        // forceVec.release(range_lsb, range_msb [, bit_lsb, bit_msb]);
        AstNodeStmt* const releasep = releaseCallp->makeStmt();
        if (!ForceState::isBitwiseDType(releasedVarp) && !rangeInfo.m_hasArraySel) {
            // Releasing the whole of a variable that is not bitwise, or a member, releases the
            // members within it too
            for (const int index : varInfop->enclosedPathIndices(rangeInfo.m_rangeLsb)) {
                releasep->addNext(ForceState::newPathReleasep(*varInfop, flp, index));
            }
        }

        AstAssign* clearEnp = nullptr;
        // Releases must also clear the external/public force-enable, but only for
        // directly forceable variables and only for the cases that use that external force.
        if (releasedVarp->isForceable() && varInfop->m_forceEnVscp && !rangeInfo.m_hasArraySel
            && (ForceState::isBitwiseDType(releasedVarp) || VN_IS(lhsp, VarRef))) {
            AstNodeExpr* const enWritep
                = new AstVarRef{flp, varInfop->m_forceEnVscp, VAccess::WRITE};
            if (ForceState::isBitwiseDType(releasedVarp)) {
                const int varWidth = releasedVarp->width();
                if (rangeInfo.m_rangeLsb == 0 && rangeInfo.m_rangeMsb == varWidth - 1) {
                    clearEnp
                        = new AstAssign{flp, enWritep, ForceState::makeZeroConst(nodep, varWidth)};
                } else {
                    // forceEn = forceEn & ~mask(range);
                    AstNodeExpr* const enReadp
                        = new AstVarRef{flp, varInfop->m_forceEnVscp, VAccess::READ};
                    AstConst* const maskConstp = ForceState::makeRangeMaskConst(
                        nodep, varWidth, rangeInfo.m_rangeLsb, rangeInfo.m_rangeMsb);
                    AstNodeExpr* const newEnp
                        = new AstAnd{flp, enReadp, new AstNot{flp, maskConstp}};
                    clearEnp = new AstAssign{flp, enWritep, newEnp};
                }
            } else {
                clearEnp = new AstAssign{flp, enWritep, ForceState::makeZeroConst(nodep, 1)};
            }
        }

        const AstSel* const selp = VN_CAST(lhsp, Sel);
        AstNodeExpr* const basep = selp ? selp->fromp() : lhsp;

        AstNode* stmtListp = releasep;
        if (clearEnp) {
            clearEnp->addNextHere(stmtListp);
            stmtListp = clearEnp;
        }
        // No force owns the released bits, nor does the VPI force them
        if (AstNodeStmt* const ownerp
            = ForceState::makeOwnerStmts(flp, nodep, releasedVarp, *varInfop, rangeInfo, 0)) {
            AstNode::addNext<AstNode, AstNode>(ownerp, stmtListp);
            stmtListp = ownerp;
        }

        // IEEE 1800-2023 10.6.2: When released, if the variable is not continuously driven,
        // it maintains its current value until the next procedural assignment.
        const bool fullBitwiseRelease
            = ForceState::isBitwiseDType(releasedVarp) && !rangeInfo.m_hasArraySel && !selp
              && rangeInfo.m_rangeLsb == 0 && rangeInfo.m_rangeMsb == releasedVarp->width() - 1;
        if (!releasedVarp->isContinuously()
            && !(m_state.doingAssign() && m_state.hasClockedWrite(releasedVarp)
                 && fullBitwiseRelease)) {
            // Member/struct paths on non-bitwise types do not lower to a plain VarRef/bit range,
            // so their current forced value is recovered via the same synthetic path index.
            // if (!continuously_driven) lhs = force_read_current(lhs_path);
            // forceVec.release(range);
            const bool hasOpaquePath = !ForceState::isBitwiseDType(releasedVarp)
                                       && !rangeInfo.m_hasArraySel && !VN_IS(lhsp, VarRef);
            const RhsReadDeps deps = releaseDeps(lhsp, rangeInfo);
            AstNodeExpr* forceReadp = nullptr;
            if (hasOpaquePath) {
                // The path in the forced value of the variable
                forceReadp = ForceState::newRebasedPathp(
                    lhsp, m_state.createForceComposedReadExpression(*varInfop, lhsVarRefp, deps));
            } else if (rangeInfo.m_hasArraySel) {
                forceReadp = m_state.createForceReadIndexExpression(
                    *varInfop, memberElemp ? memberElemp : basep,
                    ForceState::buildFlattenIndexExpr(flp, rangeInfo.m_arrayInfo), deps);
                if (memberElemp) {
                    // The member in the forced value of its element
                    forceReadp = ForceState::newRebasedMemberp(lhsp, memberElemp, forceReadp);
                }
                if (selp) { forceReadp = ForceState::rebuildSelPath(lhsp, forceReadp); }
            } else if (selp && releasedVarp->isWide() && !varInfop->m_forceRdVscp) {
                // Read back only the released bits
                AstVarRef* const readRefp = lhsVarRefp->cloneTreePure(false);
                readRefp->access(VAccess::READ);
                ForceState::markNonReplaceable(readRefp);
                forceReadp = m_state.createForceReadSelExpression(
                    *varInfop, m_state.addRhsValueReads(*varInfop, readRefp, deps),
                    ForceState::makeConst32(flp, rangeInfo.m_rangeLsb), lhsp);
                ++m_releaseReadSels;
            } else {
                forceReadp
                    = selp ? ForceState::rebuildSelPath(lhsp, m_state.createForceReadExpression(
                                                                  *varInfop, lhsVarRefp, deps))
                           : m_state.createForceComposedReadExpression(*varInfop, lhsVarRefp);
            }
            AstAssign* const assignp = new AstAssign{flp, lhsp->cloneTreePure(false), forceReadp};
            // Not a blocking assignment of the variable, see V3Delayed
            assignp->lhsp()->foreach([](AstNodeVarRef* refp) {
                if (refp->access().isWriteOrRW()) refp->releaseWrite(true);
            });
            assignp->addNextHere(stmtListp);
            stmtListp = assignp;
        }

        if (varInfop->m_forceRdVscp)
            stmtListp->addNext(m_state.createForceRdUpdateStmt(*varInfop));

        nodep->replaceWith(stmtListp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    ForceConvertVisitor(AstNetlist* nodep, ForceState& state)
        : m_state{state} {
        iterateAndNextNull(nodep->modulesp());
    }
    ~ForceConvertVisitor() override {
        V3Stats::addStat(m_state.doingAssign() ? "Deassign read-back sels"
                                               : "Release read-back sels",
                         m_releaseReadSels);
    }
};

//######################################################################
// ForceReplaceVisitor - Replace variable reads with force-aware reads

class ForceReplaceVisitor final : public VNVisitor {
    // NODE STATE
    //  AstVar::user4p       -> AstVar*.  The __VforceRemat variable holding its forced value
    //  AstVarScope::user4p  -> AstVarScope*.  The __VforceRemat variable holding its forced value
    const VNUser4InUse m_user4InUse;

    const ForceState& m_state;  // Force state shared across passes
    VDouble0 m_nonOverlappingForceSels;  // Statistic tracking
    AstNodeStmt* m_stmtp = nullptr;  // Current statement
    // Variable written by the current statement, if a plain variable assignment
    const AstVarScope* m_writtenVscp = nullptr;
    const AstSel* m_selp = nullptr;  // Bit select whose value is being read
    AstScope* m_scopep = nullptr;  // Current scope
    bool m_inLogic = false;  // Under logic
    bool m_inContAssign = false;  // Under a continuous assignment
    V3SharedTmps m_memberTmps;  // Values of members read through virtual interfaces

    // METHODS
    // Shadows a read of the current statement depends on, of all forces that may supply it
    RhsReadDeps readDeps() const {
        RhsReadDeps deps{m_writtenVscp};
        deps.m_continuous = m_inContAssign;
        return deps;
    }
    // Shadows a select depends on: those supplying its bits if constant, otherwise all
    RhsReadDeps selDeps(const AstSel* selp) const {
        RhsReadDeps deps = readDeps();
        if (const AstConst* const lsbConstp = VN_CAST(selp->lsbp(), Const)) {
            deps.m_lsb = lsbConstp->toSInt();
            deps.m_msb = deps.m_lsb + selp->widthConst() - 1;
        }
        return deps;
    }
    // Shadows a variable read depends on, narrowed by the bit select reading it
    RhsReadDeps varRefDeps(const AstVarRef* refp) const {
        if (m_selp && m_selp->fromp() == refp && ForceState::isBitwiseDType(refp->varp())) {
            return selDeps(m_selp);
        }
        return readDeps();
    }
    // Shadows an array element read of the given flattened index depends on
    RhsReadDeps indexDeps(const AstNodeExpr* indexExprp) const {
        RhsReadDeps deps = readDeps();
        if (const AstConst* const indexConstp = VN_CAST(indexExprp, Const)) {
            deps.m_lsb = deps.m_msb = indexConstp->toSInt();
        }
        return deps;
    }
    void iterateLogic(AstNode* nodep) {
        VL_RESTORER(m_inLogic);
        m_inLogic = true;
        iterateChildren(nodep);
    }

    // Return the __VforceRemat variable of the given variable
    static AstVar* getRematVarp(AstVar* varp) {
        if (AstVar* const rematVarp = VN_AS(varp->user4p(), Var)) return rematVarp;
        FileLine* const flp = varp->fileline();
        const std::string name = varp->name() + "__VforceRemat";
        AstVar* const rematVarp = new AstVar{flp, VVarType::VAR, name, varp->dtypep()};
        varp->addNextHere(rematVarp);
        varp->user4p(rematVarp);
        return rematVarp;
    }

    // Return the __VforceRemat variable of the given variable, which is computed by 'readp'
    AstVarScope* getRematVscp(AstVarScope* vscp, AstNodeExpr* readp) {
        if (AstVarScope* const rematVscp = VN_AS(vscp->user4p(), VarScope)) {
            VL_DO_DANGLING(pushDeletep(readp), readp);
            return rematVscp;
        }
        FileLine* const flp = readp->fileline();
        AstScope* const scopep = vscp->scopep();
        AstVarScope* const rematVscp = new AstVarScope{flp, scopep, getRematVarp(vscp->varp())};
        scopep->addVarsp(rematVscp);
        vscp->user4p(rematVscp);
        // always_comb <name>__VforceRemat = <force aware read>;
        AstVarRef* const lhsp = new AstVarRef{flp, rematVscp, VAccess::WRITE};
        AstAssign* const assignp = new AstAssign{flp, lhsp, readp};
        AstSenTree* const senTreep = new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Combo{}}};
        AstActive* const activep = new AstActive{flp, "force-remat-update", senTreep};
        activep->senTreeStorep(senTreep);
        activep->addProcsp(new AstAlways{flp, VAlwaysKwd::ALWAYS, nullptr, assignp});
        scopep->addBlocksp(activep);
        return rematVscp;
    }

    // VISITORS
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstAssign* nodep) override {
        VL_RESTORER(m_stmtp);
        VL_RESTORER(m_writtenVscp);
        m_stmtp = nodep;
        iterate(nodep->lhsp());
        if (const AstVarRef* const lhsp = VN_CAST(nodep->lhsp(), VarRef)) {
            m_writtenVscp = lhsp->varScopep();
        }
        iterate(nodep->rhsp());
        if (AstVarRef* const lhsp = VN_CAST(nodep->lhsp()->baseFromp(true), VarRef)) {
            if (AstNode* const updatep
                = m_state.createRhsUpdatesForWrite(nodep->fileline(), lhsp->varp())) {
                nodep->addNextHere(updatep);
            }
        }
    }
    void visit(AstAssignCont* nodep) override {
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        iterateAndNextNull(nodep->timingControlp());
        iterate(nodep->rhsp());
    }
    void visit(AstDeassign*) override {}
    void visit(AstCFunc* nodep) override { iterateLogic(nodep); }
    void visit(AstNodeProcedure* nodep) override { iterateLogic(nodep); }
    void visit(AstAlways* nodep) override {
        if (nodep->keyword() == VAlwaysKwd::CONT_ASSIGN) {
            VL_RESTORER(m_inContAssign);
            m_inContAssign = true;
            iterateChildren(nodep);
            return;
        }
        iterateLogic(nodep);
    }
    void visit(AstSenItem* nodep) override { iterateLogic(nodep); }
    void visit(AstSel* nodep) override {
        if (ForceState::isOutermostOpaquePathSelector(nodep) && replaceMemberPathRead(nodep)) {
            return;
        }
        VL_RESTORER(m_selp);
        m_selp = nodep;
        // Preserve the selected-read fast path for a packed virtual-interface member.
        if (AstMemberRef* const memberp = VN_CAST(nodep->fromp(), MemberRef)) {
            if (memberp->access().isReadOnly() && memberp->isWide()) {
                if (AstVar* const vecVarp = m_state.forceVecVarp(memberp->varp())) {
                    iterateAndNextNull(memberp->fromp());
                    iterateAndNextNull(nodep->lsbp());
                    FileLine* const flp = nodep->fileline();
                    AstMemberRef* const rawp = memberp->cloneTreePure(false);
                    rawp->user1SetOnce();
                    AstCMethodHard* const readp = new AstCMethodHard{
                        flp,
                        new AstMemberRef{flp, memberp->fromp()->cloneTreePure(false), vecVarp},
                        VCMethod::FORCE_READ_SEL, ForceState::makeConst32(flp, memberp->width())};
                    readp->addPinsp(rawp);
                    readp->addPinsp(nodep->lsbp()->cloneTreePure(false));
                    readp->addPinsp(ForceState::makeConst32(flp, nodep->width()));
                    readp->dtypeFrom(nodep);
                    nodep->replaceWith(readp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }
        }
        // Replace Sel on a wide with readSelI/Q/W to avoid materializing the full value
        AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
        if (!refp || m_state.isNotReplaceable(refp) || !refp->access().isReadOnly()) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }

        AstVar* const varp = refp->varp();
        const ForceState::VarForceInfo* const varInfop = m_state.getVarInfo(refp->varScopep());
        if (!varInfop || varInfop->m_forceRdVscp || varInfop->m_forces.empty()
            || !ForceState::isBitwiseDType(varp) || !varp->dtypep()->isWide()) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }

        if (const AstConst* const lsbConstp = VN_CAST(nodep->lsbp(), Const)) {
            const int selLsb = lsbConstp->toSInt();
            const int selMsb = selLsb + nodep->width() - 1;
            if (!varp->isSigPublic()
                && !ForceState::selOverlapsAnyForce(*varInfop, selLsb, selMsb)) {
                ++m_nonOverlappingForceSels;
                ForceState::markNonReplaceable(refp);
                visit(static_cast<AstNode*>(nodep));
                return;
            }
        }

        ForceState::markNonReplaceable(refp);
        AstVarRef* const refClonep = refp->cloneTreePure(false);
        ForceState::markNonReplaceable(refClonep);
        AstNodeExpr* const callp = m_state.createForceReadSelExpression(
            *varInfop, m_state.addRhsValueReads(*varInfop, refClonep, selDeps(nodep)),
            nodep->lsbp()->cloneTreePure(false), nodep);
        nodep->replaceWith(callp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstArraySel* nodep) override {
        if (ForceState::isOutermostOpaquePathSelector(nodep) && replaceMemberPathRead(nodep)) {
            return;
        }
        if (const AstArraySel* const backSelp = VN_CAST(nodep->backp(), ArraySel)) {
            // Only the outermost selection of the array path should become a force-aware
            // read; inner selections along 'fromp' fold into the final flattened index.
            // A selection used as the index is a read in its own right, as in
            // 'mem[mem[0]]', so it must not be skipped here.
            if (backSelp->fromp() == nodep) {
                iterateChildren(nodep);
                return;
            }
        }
        // An element of an array member of a variable that is not bitwise
        if (ForceState::isOutermostOpaquePathSelector(nodep) && replaceOpaquePathRead(nodep)) {
            return;
        }
        if (replaceMemberElementRead(nodep)) return;

        AstNode* const basep = nodep->baseFromp(true);
        AstVarRef* const baseRefp = VN_CAST(basep, VarRef);
        if (!baseRefp) {
            iterateChildren(nodep);
            return;
        }
        AstVar* const varp = baseRefp->varp();
        const ForceState::VarForceInfo* const varInfop = m_state.getVarInfo(baseRefp->varScopep());
        // Skip non-forceable reads, reads we intentionally protected earlier, and intermediate
        // selections that still evaluate to an unpacked array rather than a scalar element.
        if (m_state.isNotReplaceable(baseRefp) || !varInfop
            || !ForceState::isUnpackedArrayDType(varp->dtypep())
            || VN_IS(nodep->dtypep()->skipRefp(), UnpackArrayDType)) {
            iterateChildren(nodep);
            return;
        }

        if (!baseRefp->access().isReadOnly()) {
            iterateChildren(nodep);
            return;
        }
        if (m_state.doingAssign() && varInfop->m_forceRdVscp) {
            baseRefp->varp(varInfop->m_forceRdVscp->varp());
            baseRefp->varScopep(varInfop->m_forceRdVscp);
            iterateChildren(nodep);
            return;
        }
        // A selection within an element forced as bytes is of the forced value of the element
        if (AstNodeExpr* const elemp = m_state.bytesElemp(nodep)) {
            if (elemp != nodep) {
                iterateChildren(nodep);
                return;
            }
        }
        const ForceState::ArraySelInfo arrayInfo = ForceState::getArraySelInfo(nodep);
        // Substitute forced reads inside the index expressions before anything is cloned,
        // so the fallback value and the flattened index use the same, force-aware index.
        // An index is an ordinary read, including when it reads the same array as in
        // 'mem[mem[0]]'.
        for (AstArraySel* const selp : arrayInfo.m_sels) iterateAndNextNull(selp->bitp());
        AstNodeExpr* const indexExprp
            = ForceState::buildFlattenIndexExpr(nodep->fileline(), arrayInfo);
        AstNodeExpr* const readExprp = m_state.createForceReadIndexExpression(
            *varInfop, nodep, indexExprp, indexDeps(indexExprp));
        nodep->replaceWith(readExprp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // Replace a read through a virtual interface of an element of a forced unpacked array by a
    // read of the force of that element. False if 'nodep' is not such a read.
    bool replaceMemberElementRead(AstArraySel* nodep) {
        AstNodeExpr* basep = nodep;
        while (const AstArraySel* const selp = VN_CAST(basep, ArraySel)) basep = selp->fromp();
        AstMemberRef* const memberp = VN_CAST(basep, MemberRef);
        if (!memberp || memberp->user1() || !memberp->access().isReadOnly()
            || VN_IS(nodep->dtypep()->skipRefp(), UnpackArrayDType)) {
            return false;
        }
        AstVar* const vecVarp = m_state.forceVecVarp(memberp->varp());
        if (!vecVarp) return false;
        const ForceState::ArraySelInfo arrayInfo = ForceState::getArraySelInfo(nodep);
        for (AstArraySel* const selp : arrayInfo.m_sels) iterateAndNextNull(selp->bitp());
        iterateAndNextNull(memberp->fromp());
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const indexp = ForceState::buildFlattenIndexExpr(flp, arrayInfo);
        memberp->user1SetOnce();  // Do not force-read the raw value again
        AstCMethodHard* const readp = new AstCMethodHard{flp, newVecReadp(memberp, vecVarp),
                                                         VCMethod::FORCE_READ_INDEX, nullptr};
        readp->dtypeFrom(nodep);
        nodep->replaceWith(readp);
        readp->addPinsp(nodep);
        readp->addPinsp(indexp);
        return true;
    }

    void visit(AstRtmdVar* nodep) override {
        if (!nodep->refp()) return;
        AstVarScope* const vscp = nodep->vscp();
        // A read of a forced variable is replaced with the force aware read expression
        AstNode* const newp = iterateSubtreeReturnEdits(nodep->refp());
        if (VN_IS(newp, VarRef)) return;
        // Descriptors read values from variables, so rematerialize it into one
        AstNodeExpr* const readp = VN_AS(newp->unlinkFrBack(), NodeExpr);
        AstVarScope* const rematVscp = getRematVscp(vscp, readp);
        nodep->refp(new AstVarRef{nodep->fileline(), rematVscp, VAccess::READ});
    }

    void visit(AstMemberRef* nodep) override {
        iterateChildren(nodep);
        if (nodep->user1() || !nodep->access().isReadOnly()) return;
        AstVar* const forceVecVarp = m_state.forceVecVarp(nodep->varp());
        if (!forceVecVarp) return;
        // The whole of a variable that is not bitwise, with the forces of its members
        if (!nodep->dtypep()->skipRefp()->isIntegralOrPacked()
            && !ForceState::isUnpackedArrayDType(nodep->varp()->dtypep())) {
            const bool replaced = replaceMemberPathRead(nodep);
            UASSERT_OBJ(replaced, nodep, "Member read not replaced");
            return;
        }

        FileLine* const flp = nodep->fileline();
        AstMemberRef* const vecp
            = new AstMemberRef{flp, nodep->fromp()->cloneTreePure(false), forceVecVarp};
        AstMemberRef* const rawp = nodep->cloneTreePure(false);
        rawp->user1SetOnce();  // Do not recursively force-read the raw value again
        AstNodeExpr* const valuep = ForceState::castToNodeDType(rawp, nodep);
        AstCMethodHard* const readp = new AstCMethodHard{flp, vecp, VCMethod::FORCE_READ, valuep};
        readp->dtypeFrom(nodep);
        nodep->replaceWith(readp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void visit(AstVarRef* nodep) override {
        if (m_state.isNotReplaceable(nodep)) return;
        // The array an ArraySel selects from is left to visit(AstArraySel), which builds
        // the force-aware read for the whole select. The index is an ordinary read and
        // must still be substituted here, so check which child this is.
        if (const AstArraySel* const backSelp = VN_CAST(nodep->backp(), ArraySel)) {
            if (backSelp->fromp() == nodep) return;
        }

        const ForceState::VarForceInfo* const varInfop = m_state.getVarInfo(nodep->varScopep());
        if (!varInfop) return;

        if (varInfop->m_forceRdVscp) {
            if (nodep->access().isRW()) {
                if (m_inLogic) {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Signals used via read-write reference cannot be "
                                  "forced");
                }
                return;
            }
            if (nodep->access().isReadOnly()) {
                // Inline the effective value so a blocking update to a continuous driver is
                // visible immediately. The __VforceRd shadow is updated only on the next event.
                // Parts of a variable that is not bitwise forced in code are only in VlForceVec,
                // over its public force there.
                const bool partsForced = !ForceState::isBitwiseDType(nodep->varp())
                                         && !varInfop->m_pathIndices.empty();
                AstNodeExpr* const readp
                    = partsForced
                          ? m_state.createForceComposedReadExpression(*varInfop, nodep, readDeps())
                          : m_state.createForceRdExpression(*varInfop, nodep->fileline(),
                                                            readDeps());
                nodep->replaceWith(readp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                return;
            }
            if (m_inLogic && m_stmtp) {
                m_stmtp->addNextHere(m_state.createForceRdUpdateStmt(*varInfop));
            }
            return;
        }

        // For opaque member/struct paths we rewrite the outer path node instead of the base
        // VarRef, so leave the base reference alone and let visit(AstNode*) handle it.
        if (nodep->backp() && (VN_IS(nodep->backp(), Sel) || VN_IS(nodep->backp(), StructSel))
            && !ForceState::isBitwiseDType(nodep->varp())
            && !ForceState::isUnpackedArrayDType(nodep->varp()->dtypep())) {
            return;
        }

        UASSERT_OBJ(!varInfop->m_forces.empty(), nodep, "Var info for variable with no forces");

        if (nodep->access().isRW()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Signals used via read-write reference cannot be forced");
        } else if (nodep->access().isReadOnly()) {
            ForceState::markNonReplaceable(nodep);
            AstNodeExpr* const readExprp
                = m_state.createForceComposedReadExpression(*varInfop, nodep, varRefDeps(nodep));
            nodep->replaceWith(readExprp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }
    void visit(AstNode* nodep) override {
        if (ForceState::isOutermostOpaquePathSelector(nodep)
            && (replaceMemberPathRead(VN_AS(nodep, NodeExpr))
                || replaceOpaquePathRead(VN_AS(nodep, NodeExpr)))) {
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstScope* nodep) override {
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        iterateChildren(nodep);
    }

    // The member of a virtual interface that the opaque path 'exprp' selects from, if any
    static AstMemberRef* pathMemberp(AstNodeExpr* exprp) {
        while (ForceState::isOpaquePathSelector(exprp)) exprp = ForceState::selectFromp(exprp);
        return VN_CAST(exprp, MemberRef);
    }
    // Whether the selection 'nodep' is constant, so a force path can select the same
    static bool isPathSelection(const AstNode* nodep) {
        if (VN_IS(nodep, StructSel)) return true;
        if (const AstArraySel* const selp = VN_CAST(nodep, ArraySel)) {
            return VN_IS(selp->bitp(), Const);
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) return VN_IS(selp->lsbp(), Const);
        return false;
    }
    // A read of the force vector of the instance that 'memberp' is of
    static AstNodeExpr* newVecReadp(const AstMemberRef* memberp, AstVar* vecVarp) {
        FileLine* const flp = memberp->fileline();
        return new AstMemberRef{flp, memberp->fromp()->cloneTreePure(false), vecVarp};
    }
    // Replace 'exprp', in the tree, by its value in a force read from 'vecp' at path 'index'
    static AstNodeExpr* wrapReadIndex(AstNodeExpr* exprp, AstNodeExpr* vecp, int index) {
        FileLine* const flp = exprp->fileline();
        VNRelinker relinker;
        exprp->unlinkFrBack(&relinker);
        AstCMethodHard* const readp
            = new AstCMethodHard{flp, vecp, VCMethod::FORCE_READ_INDEX, exprp};
        readp->addPinsp(ForceState::makeConst32(flp, index));
        readp->dtypeFrom(exprp);
        relinker.relink(readp);
        return readp;
    }
    // A clone of the force path 'pathp', of more than 'depth' selections, with its first
    // 'depth' selections replaced by 'basep'
    static AstNodeExpr* newPathSuffixp(AstNodeExpr* pathp, int depth, AstNodeExpr* basep) {
        AstNodeExpr* const clonep = pathp->cloneTreePure(false);
        AstNodeExpr* innerp = clonep;
        for (int n = ForceState::pathDepth(clonep); n > depth + 1; --n) {
            innerp = ForceState::selectFromp(innerp);
        }
        AstNodeExpr* const fromp = ForceState::selectFromp(innerp);
        fromp->replaceWith(basep);
        VL_DO_DANGLING(fromp->deleteTree(), fromp);
        return clonep;
    }
    // Replace a read through a virtual interface of the opaque path 'exprp', the outermost of
    // its selects, from a forced variable that is not bitwise by a read of its forced value.
    // The interface selects the instance at runtime, so this reads the forces of the paths of
    // any instance that the path is within, is, or contains, each from the force vector of the
    // instance read. False if exprp is not such a read.
    bool replaceMemberPathRead(AstNodeExpr* exprp) {
        AstMemberRef* const memberp = pathMemberp(exprp);
        if (!memberp || memberp->user1() || !memberp->access().isReadOnly()) return false;
        AstVar* const varp = memberp->varp();
        AstVar* const vecVarp = m_state.forceVecVarp(varp);
        if (!vecVarp || ForceState::isBitwiseDType(varp)
            || ForceState::isUnpackedArrayDType(varp->dtypep())) {
            return false;
        }
        // The selections from the member, outermost last, and their indices, read as they are
        std::vector<AstNodeExpr*> selps;
        for (AstNodeExpr* np = exprp; np != memberp; np = ForceState::selectFromp(np)) {
            selps.insert(selps.begin(), np);
            if (AstSel* const selp = VN_CAST(np, Sel)) {
                iterateAndNextNull(selp->lsbp());
            } else if (AstNodeSel* const selp = VN_CAST(np, NodeSel)) {
                iterateAndNextNull(selp->bitp());
            }
        }
        iterateAndNextNull(memberp->fromp());
        // Keys of the selections that a force path can select
        std::vector<string> keys;
        while (keys.size() < selps.size() && isPathSelection(selps[keys.size()])) {
            keys.push_back(ForceState::VarForceInfo::forcePathKey(selps[keys.size()]));
        }
        const ForceState::ForcePaths& paths = m_state.sharedPaths(varp);
        FileLine* const flp = exprp->fileline();
        // The member, with a force of the whole of it
        AstMemberRef* const rawp = memberp->cloneTreePure(false);
        rawp->user1SetOnce();  // Do not force-read the raw value again
        AstNodeExpr* curp = rawp;
        if (paths.m_wholeForced) {
            curp = new AstCMethodHard{flp, newVecReadp(memberp, vecVarp), VCMethod::FORCE_READ,
                                      ForceState::castToNodeDType(rawp, memberp)};
            curp->dtypeFrom(memberp);
        }
        memberp->replaceWith(curp);
        // The selections that a force path can select, with the forces of those paths
        const size_t depth = keys.size();
        const string key = keys.empty() ? "" : keys.back();
        for (size_t n = 0; n < depth; ++n) {
            curp = selps[n];
            const auto it = paths.m_pathToIndex.find(keys[n]);
            if (it != paths.m_pathToIndex.end()) {
                curp = wrapReadIndex(curp, newVecReadp(memberp, vecVarp), it->second);
            }
        }
        // The forces of the paths within the last of them, those enclosing others first
        std::vector<std::pair<int, int>> within;  // Depth and index of each path
        for (const auto& it : paths.m_pathToIndex) {
            if (ForceState::VarForceInfo::isWithinPathKey(it.first, key)) {
                within.emplace_back(ForceState::pathDepth(paths.m_pathps[it.second - 1]),
                                    it.second);
            }
        }
        if (!within.empty()) {
            std::sort(within.begin(), within.end());
            AstVarScope* const tmpVscp = m_memberTmps.make(flp, m_scopep, curp->dtypep());
            VNRelinker relinker;
            curp->unlinkFrBack(&relinker);
            AstNodeStmt* const stmtsp
                = new AstAssign{flp, new AstVarRef{flp, tmpVscp, VAccess::WRITE}, curp};
            for (const std::pair<int, int>& path : within) {
                AstNodeExpr* const pathp = paths.m_pathps[path.second - 1];
                AstCMethodHard* const readp = new AstCMethodHard{
                    flp, newVecReadp(memberp, vecVarp), VCMethod::FORCE_READ_INDEX,
                    newPathSuffixp(pathp, static_cast<int>(depth),
                                   new AstVarRef{flp, tmpVscp, VAccess::READ})};
                readp->addPinsp(ForceState::makeConst32(flp, path.second));
                readp->dtypeFrom(pathp);
                stmtsp->addNext(
                    new AstAssign{flp,
                                  newPathSuffixp(pathp, static_cast<int>(depth),
                                                 new AstVarRef{flp, tmpVscp, VAccess::WRITE}),
                                  readp});
            }
            relinker.relink(
                new AstExprStmt{flp, stmtsp, new AstVarRef{flp, tmpVscp, VAccess::READ}});
        }
        VL_DO_DANGLING(pushDeletep(memberp), memberp);
        return true;
    }

    // Replace a read of the opaque path exprp, the outermost of its selects, from a forced
    // variable that is not bitwise by a read of the path in the forced value of the variable.
    // False if exprp is not such a read.
    bool replaceOpaquePathRead(AstNodeExpr* exprp) {
        AstVarRef* const baseRefp = VN_CAST(exprp->baseFromp(true), VarRef);
        if (!baseRefp || !baseRefp->access().isReadOnly() || m_state.isNotReplaceable(baseRefp)) {
            return false;
        }
        const AstVar* const varp = baseRefp->varp();
        if (ForceState::isBitwiseDType(varp) || ForceState::isUnpackedArrayDType(varp->dtypep())) {
            return false;
        }
        const ForceState::VarForceInfo* const varInfop = m_state.getVarInfo(baseRefp->varScopep());
        if (!varInfop) return false;
        ForceState::markNonReplaceable(baseRefp);
        baseRefp->replaceWith(
            m_state.createForceComposedReadExpression(*varInfop, baseRefp, readDeps()));
        VL_DO_DANGLING(pushDeletep(baseRefp), baseRefp);
        return true;
    }

public:
    explicit ForceReplaceVisitor(AstNetlist* nodep, const ForceState& state)
        : m_state{state}
        , m_memberTmps{state.doingAssign() ? "__VassignMember" : "__VforceMember",
                       VVarType::MODULETEMP} {
        iterateAndNextNull(nodep->modulesp());
    }
    ~ForceReplaceVisitor() override {
        V3Stats::addStat("Non-overlapping force sels", m_nonOverlappingForceSels);
    }
};
//######################################################################
//

//######################################################################
// V3Force - Main entry point

static void forceAllImpl(AstNetlist* nodep, ForceState::ForceHelperVarsByVar& helperVars,
                         ForceState::ProtectedVarRefSet& permanentlyProtected,
                         ForceState::BuiltVarScopeSet& forceRdUpdateBuilt) {
    UINFO(2, __FUNCTION__ << ":\n");
    if (!v3Global.hasForceableSignals()) return;
    // The state owns nodes it frees when destroyed, so destroy it before checking the tree
    {
        ForceState state{false, helperVars, permanentlyProtected, forceRdUpdateBuilt};
        { ForceUnsupportedVisitor{nodep, state}; }
        { ForceMemberReadVisitor{nodep, state}; }
        { ForceDiscoveryVisitor{nodep, state}; }
        state.finalizeRhsVars();
        { ForceConvertVisitor{nodep, state}; }
        { ForceReplaceVisitor{nodep, state}; }
    }
    V3Global::dumpCheckGlobalTree("force", 0, dumpTreeEitherLevel() >= 3);
}

static void assignAllImpl(AstNetlist* nodep, ForceState::ForceHelperVarsByVar& helperVars,
                          ForceState::ProtectedVarRefSet& permanentlyProtected,
                          ForceState::BuiltVarScopeSet& forceRdUpdateBuilt) {
    UINFO(2, __FUNCTION__ << ":\n");
    if (!v3Global.hasAssignDeassign()) return;

    std::vector<AstDeassign*> deassignps;
    nodep->foreach([&](AstDeassign* deassignp) { deassignps.push_back(deassignp); });
    for (AstDeassign* const deassignp : deassignps) splitDeassign(deassignp);

    std::vector<AstAssignCont*> assignContps;
    deassignps.clear();
    nodep->foreach([&](AstNodeStmt* nodep) {
        if (AstAssignCont* const assignContp = VN_CAST(nodep, AssignCont)) {
            assignContps.push_back(assignContp);
        } else if (AstDeassign* const deassignp = VN_CAST(nodep, Deassign)) {
            deassignps.push_back(deassignp);
        }
    });

    for (AstAssignCont* const assignp : assignContps) {
        assignp->replaceWith(new AstAssignForce{assignp->fileline(),
                                                assignp->lhsp()->unlinkFrBack(),
                                                assignp->rhsp()->unlinkFrBack()});
        VL_DO_DANGLING(assignp->deleteTree(), assignp);
    }
    for (AstDeassign* const deassignp : deassignps) {
        deassignp->replaceWith(
            new AstRelease{deassignp->fileline(), deassignp->lhsp()->cloneTreePure(true)});
        VL_DO_DANGLING(deassignp->deleteTree(), deassignp);
    }
    // The state owns nodes it frees when destroyed, so destroy it before checking the tree
    {
        ForceState state{true, helperVars, permanentlyProtected, forceRdUpdateBuilt};
        { ForceMemberReadVisitor{nodep, state}; }
        { ForceDiscoveryVisitor{nodep, state}; }
        state.finalizeRhsVars();
        { ForceConvertVisitor{nodep, state}; }
        { ForceReplaceVisitor{nodep, state}; }
    }
    V3Global::dumpCheckGlobalTree("assign-deassign", 0, dumpTreeEitherLevel() >= 3);
}

void V3Force::forceAndAssignAll(AstNetlist* nodep) {
    const VNUser3InUse user3InUse;
    ForceState::ForceHelperVarsByVar helperVars;
    ForceState::ProtectedVarRefSet permanentlyProtected;
    ForceState::BuiltVarScopeSet forceRdUpdateBuilt;
    forceAllImpl(nodep, helperVars, permanentlyProtected, forceRdUpdateBuilt);
    assignAllImpl(nodep, helperVars, permanentlyProtected, forceRdUpdateBuilt);
}
