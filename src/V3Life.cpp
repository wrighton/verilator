// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Lifelicate variable assignment elimination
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
// LIFE TRANSFORMATIONS:
//      Build control-flow graph with assignments and var usages
//      All modules:
//          ASSIGN(x,...), ASSIGN(x,...) => delete first one
//          We also track across if statements:
//          ASSIGN(X,...) IF( ..., ASSIGN(X,...), ASSIGN(X,...)) => deletes first
//          We don't do the opposite yet though (remove assigns in if followed by outside if)
//      Each block has a unique generation. A variable's entry made in another block's
//      generation, and moved to this block from a block below, reads as a complex assignment.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Life.h"

#include "V3Const.h"
#include "V3Sched.h"
#include "V3Stats.h"

#include <unordered_map>
#include <unordered_set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Structure for global state

// Calls changing a LifeVarEntry, of all LifeStates so far, to check they stay linear in the
// accesses
static uint64_t s_lifeEntryWork = 0;

class LifeState final {
    // STATE
public:
    VDouble0 m_statAssnDel;  // Statistic tracking
    VDouble0 m_statAssnCon;  // Statistic tracking
    VDouble0 m_statWithChecks;  // Statistic tracking
    VDouble0 m_statWithBuckets;  // Statistic tracking
    // Variables also accessed through a class handle or virtual interface, so possibly
    // through another of their AstVarScopes than referenced
    std::unordered_set<const AstVar*> m_memberSelVarps;
    // The variables a fire of each event variable reads, see V3Sched::eventIffReads
    const std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>> m_eventIffReads;
    uint64_t m_lastGeneration = 0;  // Generation of the last LifeBlock made
    uint64_t m_lastSeq = 0;  // Sequence number of the last assignment or alias access made

    // CONSTRUCTORS
    explicit LifeState(AstNetlist* netlistp)
        : m_eventIffReads{V3Sched::eventIffReads(netlistp)} {
        netlistp->foreach(
            [&](const AstMemberRef* selp) { m_memberSelVarps.insert(selp->varp()); });
    }
    ~LifeState() {
        V3Stats::addStatSum("Optimizations, Lifetime assign deletions", m_statAssnDel);
        V3Stats::addStatSum("Optimizations, Lifetime constant prop", m_statAssnCon);
        // The work of finding the purity of 'with' clauses, to check it stays linear
        V3Stats::addStatSum("Lifetime, With purity checks", m_statWithChecks);
        V3Stats::addStatSum("Lifetime, With purity buckets", m_statWithBuckets);
        V3Stats::addStatSum("Lifetime, Entry changes", s_lifeEntryWork);
        s_lifeEntryWork = 0;
    }
};

//######################################################################
// Structure for each variable encountered

class LifeVarEntry final {
    // Last assignment to this varscope, nullptr if no longer relevant
    AstNodeStmt* m_assignp = nullptr;  // Last simple assignment
    AstConst* m_constp = nullptr;  // Known constant value
    uint64_t m_generation = 0;  // Generation of the LifeBlock this entry is up to date with
    uint64_t m_seq = 0;  // Sequence number of the last simple assignment (LifeState::m_lastSeq)
    bool m_isNew = true;  // Is just created
    // First access was a set (and thus block above may have a set that can be deleted
    bool m_setBeforeUse = false;
    // Was ever assigned (and thus above block may not preserve constant propagation)
    bool m_everSet = false;

public:
    LifeVarEntry() = default;
    ~LifeVarEntry() = default;

    void init(bool setBeforeUse) {
        UASSERT(m_isNew, "Not a new entry");
        m_isNew = false;
        m_setBeforeUse = setBeforeUse;
    }
    string ascii() const {  // LCOV_EXCL_START
        std::ostringstream os;
        os << "[Life ";
        if (m_isNew) os << " isNew";
        if (m_setBeforeUse) os << " setBeforeUse";
        if (m_everSet) os << " everSet";
        if (m_assignp) os << " assignp=" << AstNode::nodeAddr(m_assignp);
        if (m_constp) os << " constp=" << AstNode::nodeAddr(m_constp);
        os << "]";
        return os.str();
    }  // LCOV_EXCL_STOP

    // Bring up to date with a LifeBlock's generation
    void update(const uint64_t generation) {
        if (m_generation == generation) return;
        m_generation = generation;
        if (m_isNew) return;
        // Made in a block below, then moved to this one (see LifeBlock::lifeToAbove), which does
        // not know what happened to the variable below
        complexAssign();
        m_setBeforeUse = false;
    }
    void simpleAssign(AstNodeStmt* nodep, uint64_t seq) {  // New simple A=.... assignment
        UASSERT_OBJ(!m_isNew, nodep, "Uninitialized new entry");
        ++s_lifeEntryWork;
        m_assignp = nodep;
        m_seq = seq;
        m_constp = nullptr;
        m_everSet = true;
        if (AstNodeAssign* const assp = VN_CAST(nodep, Assign)) {
            if (VN_IS(assp->rhsp(), Const)) {
                m_constp = VN_AS(assp->rhsp(), Const);
                UINFO(9, "assign-const " << assp->rhsp() << " = " << m_constp);
            }
        }
    }
    void complexAssign() {  // A[x]=... or some complicated assignment
        UASSERT(!m_isNew, "Uninitialized new entry");
        ++s_lifeEntryWork;
        m_assignp = nullptr;
        m_constp = nullptr;
        m_everSet = true;
    }
    void consumed() {  // Rvalue read of A
        UASSERT(!m_isNew, "Uninitialized new entry");
        ++s_lifeEntryWork;
        m_assignp = nullptr;
    }
    AstNodeStmt* assignp() const { return m_assignp; }
    uint64_t seq() const { return m_seq; }
    AstConst* constNodep() const { return m_constp; }
    bool isNew() const { return m_isNew; }
    bool setBeforeUse() const { return m_setBeforeUse; }
    bool everSet() const { return m_everSet; }
    uint64_t generation() const { return m_generation; }
};

//######################################################################
// Structure for all variables under a given meta-basic block

class LifeBlock final {
    // LIFE MAP
    // For each basic block, we'll make a new map of what variables that if/else is changing
    // Current active lifetime map for current scope
    std::unordered_map<AstVarScope*, LifeVarEntry> m_map;
    LifeBlock* const m_aboveLifep;  // Upper life, or nullptr
    LifeState* const m_statep;  // Current global state
    const uint64_t m_generation;  // Unique per block; entries of this generation are current here
    bool m_noopt = false;  // Opaque operation seen; invalidates the block above at exit
    bool m_aliasRead = false;  // Read through an argument passed by reference (see aliasRead)
    bool m_aliasWrite = false;  // Write through an argument passed by reference (see aliasWrite)
    uint64_t m_aliasReadSeq = 0;  // Sequence number of the last such read, see aliasRead
    uint64_t m_aliasWriteSeq = 0;  // Sequence number of the last such write, see aliasWrite
    bool m_replacedVref = false;  // Replaced a variable reference since last clearing
    VNDeleter m_deleter;  // Used to delay deletion of nodes

public:
    LifeBlock(LifeBlock* aboveLifep, LifeState* statep)
        : m_aboveLifep{aboveLifep}  // Null if top
        , m_statep{statep}
        , m_generation{++statep->m_lastGeneration} {}
    ~LifeBlock() = default;

    // STATIC METHODS
    static bool dontOptimize(const AstVar* varp) {
        // An argument passed by reference may alias another variable, read in its stead
        return varp->isSigPublic() || varp->sensIfacep() || varp->isRef();
    }

    // METHODS
    LifeVarEntry& entry(AstVarScope* const vscp) {
        LifeVarEntry& entr = m_map[vscp];
        entr.update(m_generation);
        return entr;
    }
    bool setBeforeUse(const LifeVarEntry& entr) const {
        return entr.generation() == m_generation && entr.setBeforeUse();
    }
    void checkRemoveAssign(const AstVarScope* vscp, LifeVarEntry& entr) {
        const AstVar* const varp = vscp->varp();
        if (dontOptimize(varp) || varp->isReadByDpi()) return;
        if (m_statep->m_memberSelVarps.count(varp)) return;
        // A read through an argument passed by reference since may have read it
        if (entr.seq() < m_aliasReadSeq && aliasable(vscp)) return;
        // Check the var entry, and remove if appropriate
        AstNodeStmt* const oldassp = entr.assignp();
        if (!oldassp) return;
        UINFO(7, "       PREV: " << oldassp);
        // Redundant assignment, in same level block
        // Don't delete it now as it will confuse iteration since it maybe WAY
        // above our current iteration point.
        UINFOTREE(7, oldassp, "", "REMOVE/SAMEBLK");
        entr.complexAssign();
        oldassp->unlinkFrBack();
        ++m_statep->m_statAssnDel;
        VL_DO_DANGLING(m_deleter.pushDeletep(oldassp), oldassp);
    }
    void simpleAssign(AstVarScope* nodep, AstNodeStmt* assp) {
        // Do we have a old assignment we can nuke?
        UINFO(4, "     ASSIGNof: " << nodep);
        UINFO(7, "       new: " << assp);
        LifeVarEntry& entr = entry(nodep);
        if (entr.isNew()) {
            entr.init(true);
        } else {
            checkRemoveAssign(nodep, entr);
        }
        entr.simpleAssign(assp, ++m_statep->m_lastSeq);
        // lifeDump();
    }
    void complexAssign(AstVarScope* nodep) {
        UINFO(4, "     clearof: " << nodep);
        LifeVarEntry& entr = entry(nodep);
        if (entr.isNew()) entr.init(false);
        entr.complexAssign();
    }
    AstConst* constNodep(AstVarScope* nodep) const {
        // Known constant value of the variable, or nullptr
        const auto it = m_map.find(nodep);
        return it == m_map.end() ? nullptr : it->second.constNodep();
    }
    void clearReplaced() { m_replacedVref = false; }
    bool replaced() const { return m_replacedVref; }
    void varUsageReplace(AstVarScope* nodep, AstVarRef* varrefp, bool sampled) {
        // Variable rvalue.  If it references a constant, we can replace it, unless the value read
        // is sampled, so from before the time slot (IEEE 1800-2023 16.5.1)
        LifeVarEntry& entr = entry(nodep);
        if (entr.isNew()) {
            entr.init(false);
        } else {
            AstConst* const constp = entr.constNodep();
            // A write through an argument passed by reference since may have changed it
            if (constp && !(entr.seq() < m_aliasWriteSeq && aliasable(nodep))) {
                if (!sampled && !dontOptimize(varrefp->varp())
                    && !varrefp->varp()->isWrittenByDpi() && !varrefp->varp()->isVirtIface()
                    && !m_statep->m_memberSelVarps.count(varrefp->varp())) {
                    // Aha, variable is constant; substitute in.
                    // We'll later constant propagate
                    UINFO(4, "     replaceconst: " << varrefp);
                    UINFO(9, "     replaceval: " << constp);
                    varrefp->replaceWith(constp->cloneTree(false));
                    m_replacedVref = true;
                    VL_DO_DANGLING(varrefp->deleteTree(), varrefp);
                    ++m_statep->m_statAssnCon;
                    return;  // **DONE, no longer a var reference**
                }
            }
            UINFO(4, "     usage: " << nodep);
        }
        entr.consumed();
    }
    void complexAssignFind(AstVarScope* nodep) {
        UINFO(4, "     casfind: " << nodep);
        LifeVarEntry& entr = entry(nodep);
        if (entr.isNew()) entr.init(false);
        entr.complexAssign();
    }
    // Whether an argument passed by reference may alias the variable: not one local to the
    // function, nor an argument passed by value, which none of its arguments refers to
    static bool aliasable(const AstVarScope* vscp) {
        const AstVar* const varp = vscp->varp();
        return !varp->isFuncLocal() || varp->isRef() || varp->isConstRef();
    }
    // A read through an argument passed by reference, const or not, which may alias any
    // variable of its type: each assignment before it to such a variable may be used (see
    // checkRemoveAssign). Of the block above too, after this block (see lifeToAbove).
    void aliasRead() {
        m_aliasRead = true;
        m_aliasReadSeq = ++m_statep->m_lastSeq;
    }
    // A write through an argument passed by reference, which may alias any variable of its
    // type: no value assigned before it to such a variable is known (see varUsageReplace)
    void aliasWrite() {
        m_aliasWrite = true;
        m_aliasWriteSeq = ++m_statep->m_lastSeq;
    }
    void consumedFind(AstVarScope* nodep) {
        LifeVarEntry& entr = entry(nodep);
        if (entr.isNew()) entr.init(false);
        entr.consumed();
    }
    void lifeToAbove() {
        // Any varrefs under a if/else branch affect statements outside and after the if/else
        UASSERT(m_aboveLifep, "Pushing life when already at the top level");
        if (m_noopt) m_aboveLifep->noopt();
        // Of variables only the block above has entries for
        if (m_aliasRead) {
            m_aboveLifep->m_aliasRead = true;
            m_aboveLifep->m_aliasReadSeq = std::max(m_aboveLifep->m_aliasReadSeq, m_aliasReadSeq);
        }
        if (m_aliasWrite) {
            m_aboveLifep->m_aliasWrite = true;
            m_aboveLifep->m_aliasWriteSeq
                = std::max(m_aboveLifep->m_aliasWriteSeq, m_aliasWriteSeq);
        }
        if (m_map.size() > m_aboveLifep->m_map.size()) {
            // Iterating the larger map would make nested blocks, like long if/else chains,
            // quadratic. Instead move it above, where its entries are of another generation,
            // which reads them as complex assignments, and merge the smaller map above into it.
            // Merging the smaller map into the larger one makes O(n log n) copies in total for n
            // entries made (a variable in both maps just drops an entry), see Hopcroft and
            // Ullman, "Set Merging Algorithms", SIAM J. Comput. 2(4), 1973.
            std::swap(m_map, m_aboveLifep->m_map);
            for (const auto& itr : m_map) {
                const auto pair = m_aboveLifep->m_map.emplace(itr.first, itr.second);
                if (pair.second) continue;  // Variable not used below
                pair.first->second = itr.second;
                m_aboveLifep->complexAssignFind(itr.first);
            }
            return;
        }
        for (auto& itr : m_map) {
            AstVarScope* const nodep = itr.first;
            m_aboveLifep->complexAssignFind(nodep);
            if (itr.second.everSet()) {
                // Record there may be an assignment, so we don't constant propagate across the if.
                complexAssignFind(nodep);
            } else {
                // Record consumption, so we don't eliminate earlier assignments
                consumedFind(nodep);
            }
        }
    }
    void dualBranch(LifeBlock* life1p, LifeBlock* life2p) {
        // Find any common sets on both branches of IF and propagate upwards
        // life1p->lifeDump();
        // life2p->lifeDump();
        // A branch with an opaque operation may have run anything, so nothing is known set; one
        // reading through an argument passed by reference may have read the value before
        if (life1p->m_noopt || life2p->m_noopt) return;
        if (life1p->m_aliasRead || life2p->m_aliasRead) return;
        // Look up the smaller map's entries in the larger one, see lifeToAbove
        if (life1p->m_map.size() > life2p->m_map.size()) std::swap(life1p, life2p);
        for (const auto& itr : life1p->m_map) {
            // When one branch sets a var before it's used, and the other branch does too
            AstVarScope* const nodep = itr.first;
            if (!life1p->setBeforeUse(itr.second)) continue;
            const auto it2 = life2p->m_map.find(nodep);
            if (it2 == life2p->m_map.end() || !life2p->setBeforeUse(it2->second)) continue;
            // Both branches set the var, we can remove the assignment before the IF.
            UINFO(4, "DUALBRANCH " << nodep);
            const auto itab = m_map.find(nodep);
            if (itab == m_map.end()) continue;
            itab->second.update(m_generation);
            checkRemoveAssign(nodep, itab->second);
        }
        // this->lifeDump();
    }
    void noopt() {
        // The block above is invalidated at exit, see lifeToAbove()
        m_map.clear();
        m_noopt = true;
    }
    // DEBUG
    void lifeDump() {
        UINFO(5, "  LifeMap:");
        for (const auto& itr : m_map) {
            UINFO(5,
                  "     Ent:  " << (itr.second.setBeforeUse() ? "[F]  " : "     ") << itr.first);
            if (itr.second.assignp()) {  //
                UINFO(5, "       Ass: " << itr.second.assignp());
            }
        }
    }
};

//######################################################################
// Life state, as a visitor of each AstNode

class LifeVisitor final : public VNVisitor {
    // STATE
    LifeState* const m_statep;  // Current state
    bool m_containsTiming = false;  // Statement contains timing control
    bool m_sideEffect = false;  // Side effects discovered in assign RHS
    bool m_keepAssign = false;  // Never delete the assignment, but maybe the one it overwrites
    const AstVarRef* m_tempRefp = nullptr;  // Temporary written by the current assignment
    bool m_noopt = false;  // Disable optimization of variables in this block
    bool m_tracingCall = false;  // Iterating into a CCall to a CFunc
    bool m_inSampled = false;  // Under AstSampled
    // Whether in a branch of '?:', evaluated only under its condition, whose assignments may not
    // take effect
    bool m_inCondOperand = false;
    LifeBlock* m_lifep = nullptr;  // Current active lifetime map for current scope
    // Purity of the 'with' clauses in the outermost one being visited, found before it is edited,
    // or nullptr outside clauses. It is local to the visit of the outermost clause, so its keys
    // are only live nodes of that clause tree, gone before any statement-level edit could free a
    // node or reuse its address
    std::unordered_map<const AstWith*, bool>* m_withPurep = nullptr;

    // METHODS
    bool withPure(AstWith* nodep) {
        // Find the purity of a clause and of the clauses in it together, before any edit in them,
        // as an edit clears every cached purity, so finding it after each edit is quadratic
        if (!m_withPurep->count(nodep)) {
            nodep->foreach(
                [this](AstWith* withp) { m_withPurep->emplace(withp, withp->isPure()); });
        }
        return m_withPurep->at(nodep);
    }
    void setNoopt(const char* reasonp) {
        (void)reasonp;
        // UINFO(9, "setNoopt " << reasonp);
        m_noopt = true;
        m_lifep->noopt();
    }

    // Whether nodep has a side effect itself. Those of the nodes under it, and the writes of
    // variables, are found at these. So don't ask isPure() of those that ask their operands.
    static bool hasOwnSideEffect(AstNode* nodep) {
        if (nodep->isOutputter()) return true;
        if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
            return !callp->method().isPure();
        }
        if (const AstCFuncHard* const callp = VN_CAST(nodep, CFuncHard)) {
            return !callp->function().isPure();
        }
        return (VN_IS(nodep, FEof) || VN_IS(nodep, FError) || VN_IS(nodep, FGetC)
                || VN_IS(nodep, FGetS) || VN_IS(nodep, FUngetC) || VN_IS(nodep, URandomRange)
                || VN_IS(nodep, NodeDistBiop) || VN_IS(nodep, NodeDistTriop)
                || VN_IS(nodep, CvtQueueToUnpack))
               && !nodep->isPure();
    }
    void processAssignment(AstNodeStmt* nodep, AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
        // Collect any used variables first, as lhs may also be on rhs
        // Similar code in V3Dead
        VL_RESTORER(m_sideEffect);
        m_sideEffect = false;
        const bool outerKeepAssign = m_keepAssign;
        m_keepAssign = false;
        m_lifep->clearReplaced();
        rhsp = VN_AS(iterateSubtreeReturnEdits(rhsp), NodeExpr);
        if (m_lifep->replaced()) {
            // We changed something, try to constant propagate, but don't delete the
            // assignment as we still need nodep to remain.
            V3Const::constifyEdit(rhsp);
            VL_DANGLING(rhsp);  // rhsp may change
        }
        // Has to be direct assignment without any EXTRACTing.
        if (VN_IS(lhsp, VarRef) && !m_sideEffect && !m_noopt && !m_inCondOperand) {
            AstVarScope* const vscp = VN_AS(lhsp, VarRef)->varScopep();
            UASSERT_OBJ(vscp, nodep, "Scope lost on variable");
            if (vscp->varp()->isRef()) m_lifep->aliasWrite();  // See visit(AstVarRef)
            m_lifep->simpleAssign(vscp, nodep);
            if (m_keepAssign) m_lifep->complexAssign(vscp);
            if (!vscp->varp()->isTemp()) m_keepAssign = true;
        } else {
            VL_RESTORER(m_tempRefp);
            const AstVarRef* const refp = VN_CAST(lhsp->baseFromp(true), VarRef);
            m_tempRefp = refp && refp->varp()->isTemp() ? refp : nullptr;
            // Otherwise it may be through a handle, which is only read
            if (!m_tempRefp) m_keepAssign = true;
            iterateAndNextNull(lhsp);
        }
        // Might be Assign(..., ExprStmt(Assign), ...). The outer one then has the side effects of
        // this one, except for the write of a temporary, which is only for that value.
        if (outerKeepAssign || m_sideEffect) m_keepAssign = true;
    }

    // VISITORS
    void visit(AstVarRef* nodep) override {
        // Consumption/generation of a variable,
        // it's used so can't elim assignment before this use.
        UASSERT_OBJ(nodep->varScopep(), nodep, "nullptr");
        //
        AstVarScope* const vscp = nodep->varScopep();
        UASSERT_OBJ(vscp, nodep, "Scope not assigned");
        // An argument passed by reference may alias other variables (IEEE 1800-2023 13.5.2)
        const bool aliasing = nodep->varp()->isRef() || nodep->varp()->isConstRef();
        if (nodep->access().isWriteOrRW()) {
            // $sscanf etc may have RHS vars that are lvalues
            if (nodep != m_tempRefp) m_sideEffect = true;
            // A read and write in one access, as of a seed or a popped queue, reads first
            if (aliasing && nodep->access().isRW()) m_lifep->aliasRead();
            if (aliasing) m_lifep->aliasWrite();
            m_lifep->complexAssign(vscp);
        } else {
            // The sampled value of an automatic or function-local variable is its current value
            // (IEEE 1800-2023 16.5.1). A function's variables are temporaries once inlined.
            const AstVar* const varp = nodep->varp();
            const bool sampled = m_inSampled && !varp->lifetime().isAutomatic()
                                 && !varp->isFuncLocal() && !varp->isTemp();
            if (aliasing) m_lifep->aliasRead();
            VL_DO_DANGLING(m_lifep->varUsageReplace(vscp, nodep, sampled), nodep);
        }
    }
    void visit(AstSampled* nodep) override {
        VL_RESTORER(m_inSampled);
        m_inSampled = true;
        iterateChildren(nodep);
    }
    void visit(AstNodeAssign* nodep) override {
        if (nodep->isTimingControl() || VN_IS(nodep, AssignForce) || VN_IS(nodep, AssignCont)) {
            // V3Life doesn't understand time sense nor force/procedural assigns - don't optimize
            setNoopt("timing|force");
            if (nodep->isTimingControl()) m_containsTiming = true;
            iterateChildren(nodep);
            return;
        }
        processAssignment(nodep, nodep->lhsp(), nodep->rhsp());
    }
    void visit(AstSFormat* nodep) override {
        // AstSFormat is just a special form of assignment
        processAssignment(nodep, nodep->lhsp(), nodep->fmtp());
    }
    void visit(AstStmtExpr* nodep) override {
        // Appending to a string of known constant value: assign the concatenation instead, which
        // is then constant propagated like any other assignment
        AstCFuncHard* const callp = VN_CAST(nodep->exprp(), CFuncHard);
        if (callp && callp->function() == VCFunction::STRING_APPEND) {
            AstVarRef* const refp = VN_CAST(callp->pinsp(), VarRef);
            if (refp && m_lifep->constNodep(refp->varScopep())) {
                FileLine* const flp = nodep->fileline();
                AstVarScope* const vscp = refp->varScopep();
                AstNodeExpr* const appendp = VN_AS(refp->nextp(), NodeExpr)->unlinkFrBack();
                AstConcatN* const catp
                    = new AstConcatN{flp, new AstVarRef{flp, vscp, VAccess::READ}, appendp};
                // Iterated next (AstNode::iterateAndNext)
                nodep->replaceWith(
                    new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE}, catp});
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                return;
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstAssignDly* nodep) override {
        // V3Life doesn't understand time sense
        if (nodep->isTimingControl()) {
            // Don't optimize
            setNoopt("assigndly");
            m_containsTiming = true;
        }
        // Don't treat as normal assign
        iterateChildren(nodep);
    }

    //---- Track control flow changes
    void visit(AstIf* nodep) override {
        UINFO(4, "   IF " << nodep);
        // Condition is part of PREVIOUS block
        iterateAndNextNull(nodep->condp());
        LifeBlock* const ifLifep = new LifeBlock{m_lifep, m_statep};
        LifeBlock* const elseLifep = new LifeBlock{m_lifep, m_statep};
        {
            VL_RESTORER(m_lifep);
            m_lifep = ifLifep;
            iterateAndNextNull(nodep->thensp());
        }
        {
            VL_RESTORER(m_lifep);
            m_lifep = elseLifep;
            iterateAndNextNull(nodep->elsesp());
        }
        UINFO(4, "   join " << nodep);
        // Find sets on both flows
        m_lifep->dualBranch(ifLifep, elseLifep);
        // For the next assignments, clear any variables that were read or written in the block
        ifLifep->lifeToAbove();
        elseLifep->lifeToAbove();
        VL_DO_DANGLING(delete ifLifep, ifLifep);
        VL_DO_DANGLING(delete elseLifep, elseLifep);
        UINFO(4, "   if-done " << nodep);
    }
    // An assignment in a branch of '?:' is not known to take effect
    void visit(AstCond* nodep) override {
        iterateAndNextNull(nodep->condp());
        VL_RESTORER(m_inCondOperand);
        m_inCondOperand = true;
        iterateAndNextNull(nodep->thenp());
        iterateAndNextNull(nodep->elsep());
    }
    void visit(AstLoop* nodep) override {
        // Similar problem to AstJumpBlock, don't optimize loop bodies - most are unrolled
        UASSERT_OBJ(!nodep->contsp(), nodep, "'contsp' only used before LinkJump");
        VL_RESTORER(m_containsTiming);
        {
            VL_RESTORER(m_noopt);
            VL_RESTORER(m_lifep);
            m_lifep = new LifeBlock{m_lifep, m_statep};
            // Disable optimization in the body, but don't flag the block:
            // a pure body must not invalidate tracking above
            m_noopt = true;
            iterateAndNextNull(nodep->stmtsp());
            UINFO(4, "   joinloop");
            // For the next assignments, clear any variables that were read or written in the block
            m_lifep->lifeToAbove();
            VL_DO_DANGLING(delete m_lifep, m_lifep);
        }
        if (m_containsTiming) setNoopt("timing");
    }
    void visit(AstWith* nodep) override {
        if (m_withPurep) {
            visitWith(nodep);
            return;
        }
        std::unordered_map<const AstWith*, bool> withPureMap;
        VL_RESTORER(m_withPurep);
        m_withPurep = &withPureMap;
        visitWith(nodep);
        m_statep->m_statWithBuckets += withPureMap.bucket_count();
    }
    void visitWith(AstWith* nodep) {
        // A lambda body without side effects is an expression like any other
        if (withPure(nodep)) {
            iterateChildren(nodep);
            return;
        }
        // The array method may run the lambda body many times, so treat it as AstLoop
        VL_RESTORER(m_containsTiming);
        {
            VL_RESTORER(m_noopt);
            VL_RESTORER(m_lifep);
            m_lifep = new LifeBlock{m_lifep, m_statep};
            // A write in one branch of the clause stops earlier values propagating into later
            // elements
            m_noopt = true;
            iterateChildren(nodep);
            m_lifep->lifeToAbove();
            VL_DO_DANGLING(delete m_lifep, m_lifep);
        }
        if (m_containsTiming) setNoopt("timing");
        // Effects of the lambda body are effects of the enclosing assignment
        m_sideEffect = true;
    }
    void visit(AstJumpBlock* nodep) override {
        // As with Loop's we can't predict if a JumpGo will kill us or not
        // It's worse though as an IF(..., JUMPGO) may change the control flow.
        // Just don't optimize blocks with labels; they're rare - so far.
        VL_RESTORER(m_containsTiming);
        {
            VL_RESTORER(m_noopt);
            VL_RESTORER(m_lifep);
            m_lifep = new LifeBlock{m_lifep, m_statep};
            // Structural only, as for AstLoop above
            m_noopt = true;
            iterateAndNextNull(nodep->stmtsp());
            UINFO(4, "   joinjump");
            // For the next assignments, clear any variables that were read or written in the block
            m_lifep->lifeToAbove();
            VL_DO_DANGLING(delete m_lifep, m_lifep);
        }
        if (m_containsTiming) setNoopt("timing");
    }
    void visit(AstNodeCCall* nodep) override {
        // UINFO(4, "  CCALL " << nodep);
        iterateChildren(nodep);
        // Enter the function and trace it
        // else is non-inline or public function we optimize separately
        if (nodep->funcp()->entryPoint()) {
            setNoopt("ccall");
        } else {
            m_tracingCall = true;
            iterate(nodep->funcp());
        }
    }
    void visit(AstCFunc* nodep) override {
        // UINFO(4, "  CFUNC " << nodep);
        if (!m_tracingCall && !nodep->entryPoint()) return;
        m_tracingCall = false;
        if (nodep->recursive()) setNoopt("recursive");
        if (nodep->noLife()) setNoopt("nolife");
        if (nodep->dpiImportPrototype() && !nodep->dpiPure()) {
            m_sideEffect = true;  // If appears on assign RHS, don't ever delete the assignment
        }
        iterateChildren(nodep);
    }
    void visit(AstCExprUser* nodep) override {
        m_sideEffect = true;  // If appears on assign RHS, don't ever delete the assignment
        iterateChildren(nodep);
    }
    void visit(AstCExpr* nodep) override {
        m_sideEffect = true;  // If appears on assign RHS, don't ever delete the assignment
        iterateChildren(nodep);
    }
    void visit(AstRand* nodep) override {
        m_sideEffect = true;  // Changes the random state
        iterateChildren(nodep);
    }
    void visit(AstRandRNG* nodep) override {
        m_sideEffect = true;  // Changes the random state
        iterateChildren(nodep);
    }

    void visit(AstFireEvent* nodep) override {
        iterateChildren(nodep);
        // A fire latches the 'iff' conditions of the triggers on its event, so reads their
        // variables
        if (const AstVarRef* const refp = VN_CAST(nodep->operandp(), VarRef)) {
            const auto it = m_statep->m_eventIffReads.find(refp->varScopep());
            if (it != m_statep->m_eventIffReads.end()) {
                for (AstVarScope* const vscp : it->second) m_lifep->consumedFind(vscp);
            }
        }
    }
    void visit(AstVar*) override {}  // Don't want varrefs under it
    void visit(AstNode* nodep) override {
        if (!m_keepAssign && hasOwnSideEffect(nodep)) m_keepAssign = true;
        if (nodep->isTimingControl()) {
            // V3Life doesn't understand time sense - don't optimize
            setNoopt("timing");
            m_containsTiming = true;
        }
        iterateChildren(nodep);
    }

public:
    // CONSTRUCTORS
    LifeVisitor(AstNode* nodep, LifeState* statep)
        : m_statep{statep} {
        UINFO(4, "  LifeVisitor on " << nodep);
        {
            m_lifep = new LifeBlock{nullptr, m_statep};
            iterate(nodep);
            if (m_lifep) VL_DO_CLEAR(delete m_lifep, m_lifep = nullptr);
        }
    }
    ~LifeVisitor() override {
        if (m_lifep) VL_DO_CLEAR(delete m_lifep, m_lifep = nullptr);
    }
    VL_UNCOPYABLE(LifeVisitor);
};

//######################################################################

class LifeTopVisitor final : public VNVisitor {
    // Visit all top nodes searching for functions that are entry points we want to start
    // finding code within.
private:
    // STATE
    LifeState* const m_statep;  // Current state

    // VISITORS
    void visit(AstCFunc* nodep) override {
        if (nodep->entryPoint()) {
            // Usage model 1: Simulate all C code, doing lifetime analysis
            LifeVisitor{nodep, m_statep};
        }
    }
    void visit(AstNodeProcedure* nodep) override {
        // Usage model 2: Cleanup basic blocks
        LifeVisitor{nodep, m_statep};
    }
    void visit(AstVar*) override {}  // Accelerate
    void visit(AstNodeStmt*) override {}  // Accelerate
    void visit(AstNodeExpr*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    LifeTopVisitor(AstNetlist* nodep, LifeState* statep)
        : m_statep{statep} {
        iterate(nodep);
    }
    ~LifeTopVisitor() override = default;
};

//######################################################################
// Life class functions

void V3Life::lifeAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    {
        LifeState state{nodep};
        const uint64_t withChecks = AstWith::s_purityChecks;
        LifeTopVisitor{nodep, &state};
        state.m_statWithChecks += AstWith::s_purityChecks - withChecks;
    }  // Destruct before checking
    VIsCached::clearCacheTree();  // Removing assignments may affect isPure
    V3Global::dumpCheckGlobalTree("life", 0, dumpTreeEitherLevel() >= 3);
}
