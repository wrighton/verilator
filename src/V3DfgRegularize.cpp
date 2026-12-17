// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Convert DfgGraph to AstModule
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
//
// - Ensures intermediate values (other than simple memory references or
//   constants) with multiple uses are assigned to variables
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Dfg.h"
#include "V3DfgPasses.h"
#include "V3StaticPrefix.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Order the reads and writes in a process

// The writes of a variable, or of an element of one. Statements get positions in two orders,
// both in execution order, one taking the branches of each 'if' in order and the other in
// reverse order. So a statement can run after another in the same run of the process, not
// counting a loop running it again, only if it is after it in both orders.
class DfgRegularizeWrites final {
public:
    // TYPES
    // Positions after writes in the first and the second order: only those not before another
    // in both orders, by decreasing first and so increasing second position, once minimized
    using Stairs = std::vector<std::pair<uint32_t, uint32_t>>;

private:
    // STATE
    Stairs m_stairs;  // The writes

public:
    // METHODS
    void add(uint32_t first, uint32_t second) { m_stairs.emplace_back(first, second); }
    void minimize() { minimize(m_stairs); }
    static void minimize(Stairs& stairs) {
        std::sort(stairs.begin(), stairs.end(), std::greater<std::pair<uint32_t, uint32_t>>{});
        uint32_t lastSecond = 0;
        const auto before = [&](const std::pair<uint32_t, uint32_t>& write) {
            if (write.second <= lastSecond) return true;
            lastSecond = write.second;
            return false;
        };
        stairs.erase(std::remove_if(stairs.begin(), stairs.end(), before), stairs.end());
    }
    const Stairs& stairs() const { return m_stairs; }
    // The greatest position of a write in the first order, and in the second, 0 if none
    uint32_t lastFirst() const { return m_stairs.empty() ? 0 : m_stairs.front().first; }
    uint32_t lastSecond() const { return m_stairs.empty() ? 0 : m_stairs.back().second; }
    // Whether one of the writes can be after a read at the given positions: the last of those
    // after it in the first order is the one latest in the second
    static bool after(const Stairs& stairs, uint32_t first, uint32_t second) {
        const auto it = std::partition_point(
            stairs.begin(), stairs.end(),
            [&](const std::pair<uint32_t, uint32_t>& write) { return write.first > first; });
        return it != stairs.begin() && std::prev(it)->second > second;
    }
    bool after(uint32_t first, uint32_t second) const { return after(m_stairs, first, second); }
};

class DfgRegularizeOrderVisitor final : public VNVisitorConst {
    // NODE STATE
    // AstVarRef::user3() -> uint32_t: position of the read in the first order
    // AstVarRef::user4() -> uint32_t: position of the read in the second order
    // Statements get increasing positions in execution order. A read is at the position of its
    // statement, or of its outermost enclosing loop, which can run it again after any statement
    // in the loop. A write is after the position of its statement and any statement before it.

    // TYPES
    using VarWrites = std::unordered_map<const AstVarScope*, DfgRegularizeWrites>;

    // STATE
    VarWrites m_writes;  // The writes of each variable
    VarWrites m_wholeWrites;  // The writes of each variable other than of an element
    // The writes of each element written at a constant index
    std::unordered_map<const AstVarScope*, std::unordered_map<uint32_t, DfgRegularizeWrites>>
        m_elemWrites;
    std::unordered_map<const AstNode*, uint32_t> m_firstPositions;  // Of each write, first order
    const DfgRegularizeWrites m_noWrites;  // No writes
    bool m_second = false;  // Giving positions in the second order
    uint32_t m_position = 0;  // The last position given
    uint32_t m_readPosition = 0;  // Position of reads here
    bool m_inLoop = false;  // Inside an AstLoop

    // METHODS
    // Note the write by the node of the variable, of the element at 'index' if 'elem'
    void write(const AstNode* nodep, const AstVarScope* vscp, bool elem, uint32_t index) {
        if (!m_second) {
            m_firstPositions[nodep] = m_position + 1;
            return;
        }
        const uint32_t first = m_firstPositions.at(nodep);
        m_writes[vscp].add(first, m_position + 1);
        DfgRegularizeWrites& writes = elem ? m_elemWrites[vscp][index] : m_wholeWrites[vscp];
        writes.add(first, m_position + 1);
    }
    const DfgRegularizeWrites& find(const VarWrites& map, const AstVarScope* vscp) const {
        const auto it = map.find(vscp);
        return it == map.end() ? m_noWrites : it->second;
    }

    // VISITORS
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_readPosition);
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
        iterateChildrenConst(nodep);
    }
    void visit(AstIf* nodep) override {
        VL_RESTORER(m_readPosition);
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
        iterateConst(nodep->condp());
        iterateAndNextConstNull(m_second ? nodep->elsesp() : nodep->thensp());
        iterateAndNextConstNull(m_second ? nodep->thensp() : nodep->elsesp());
    }
    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_readPosition);
        VL_RESTORER(m_inLoop);
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
        m_inLoop = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstArraySel* nodep) override {
        const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
        const AstConst* const indexp = VN_CAST(nodep->bitp(), Const);
        if (!refp || !indexp || !refp->access().isWriteOnly() || !indexp->num().fitsInUInt()) {
            iterateChildrenConst(nodep);
            return;
        }
        write(nodep, refp->varScopep(), true, indexp->toUInt());
    }
    void visit(AstVarRef* nodep) override {
        if (nodep->access().isWriteOrRW()) write(nodep, nodep->varScopep(), false, 0);
        if (!nodep->access().isReadOrRW()) return;
        if (m_second) {
            nodep->user4(m_readPosition);
        } else {
            nodep->user3(m_readPosition);
        }
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTOR
    explicit DfgRegularizeOrderVisitor(AstAlways* nodep) {
        iterateChildrenConst(nodep);
        m_second = true;
        m_position = 0;
        iterateChildrenConst(nodep);
        for (auto& pair : m_writes) pair.second.minimize();
        for (auto& pair : m_wholeWrites) pair.second.minimize();
        for (auto& pair : m_elemWrites) {
            for (auto& elemPair : pair.second) elemPair.second.minimize();
        }
    }

    // The writes of the variable
    const DfgRegularizeWrites& writes(const AstVarScope* vscp) const {
        return find(m_writes, vscp);
    }
    // The writes of the variable other than of an element
    const DfgRegularizeWrites& wholeWrites(const AstVarScope* vscp) const {
        return find(m_wholeWrites, vscp);
    }
    // The writes of the element of the variable at the index
    const DfgRegularizeWrites& elemWrites(const AstVarScope* vscp, uint32_t index) const {
        const auto it = m_elemWrites.find(vscp);
        if (it == m_elemWrites.end()) return m_noWrites;
        const auto eit = it->second.find(index);
        return eit == it->second.end() ? m_noWrites : eit->second;
    }
};

//######################################################################
// Find whether a process or a function can keep state from one run to the next other than in
// the variables the process writes, e.g. by a $random, a call of a DPI import that is not pure,
// or reading what a function reads outside it, or what is read through a class object, if that
// can be written while the simulation runs (see DataflowRunWritesVisitor), as the scheduler does
// not run the process again when it changes. The functions called are found, not visited.

class DfgRegularizeStateVisitor final : public VNVisitorConst {
    // STATE
    const bool m_inFunc;  // Visiting a function, not a process
    bool m_impure = false;  // Some node visited is impure
    bool m_keepsState = false;  // Some node visited keeps state
    std::vector<const AstCFunc*> m_calleeps;  // Functions called

    // METHODS
    // Visit the children of the node, return whether one of them is impure
    bool iterateChildrenImpure(AstNode* nodep) {
        VL_RESTORER(m_impure);
        m_impure = false;
        iterateChildrenConst(nodep);
        return m_impure;
    }

    // VISITORS
    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        // A pure DPI import keeps no state
        if (nodep->isPure()) return;
        m_impure = true;
        // A DPI import that is not pure is called by a wrapper whose C code keeps state
        m_calleeps.push_back(nodep->funcp());
    }
    // The variables the process references are in its sensitivity
    void visit(AstVarRef* nodep) override {
        if (m_inFunc && !nodep->varp()->isFuncLocal()
            && DfgVertexVar::hasRunWrRefs(nodep->varp())) {
            m_keepsState = true;
        }
    }
    void visit(AstMemberRef* nodep) override {
        if (DfgVertexVar::hasRunWrRefs(nodep->varp())) m_keepsState = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        // A method of a variable whose writes do not count, e.g. queueing a deferred report
        if (const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef)) {
            if (refp->varp()->ignoreSchedWrite()) {
                iterateChildrenConst(nodep);
                m_impure = true;
                return;
            }
        }
        visit(static_cast<AstNode*>(nodep));
    }
    void visit(AstNode* nodep) override {
        if (m_keepsState) return;
        const bool impureChild = iterateChildrenImpure(nodep);
        if (nodep->isPure()) return;
        m_impure = true;
        // Output, e.g. of an assertion, keeps no state
        if (VN_IS(nodep, Display) || VN_IS(nodep, SFormatF) || VN_IS(nodep, Stop)) return;
        // Nor does an operation impure only as an operand is. Those impure otherwise, e.g. as
        // they write a seed or create a container element, write a variable, seen as such.
        if (impureChild
            && (VN_IS(nodep, NodeUniop) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop)
                || VN_IS(nodep, JumpBlock) || VN_IS(nodep, StmtExpr))) {
            return;
        }
        m_keepsState = true;
    }

public:
    // CONSTRUCTOR
    DfgRegularizeStateVisitor(AstNode* stmtsp, bool inFunc)
        : m_inFunc{inFunc} {
        iterateAndNextConstNull(stmtsp);
    }
    bool keepsState() const { return m_keepsState; }
    const std::vector<const AstCFunc*>& calleeps() const { return m_calleeps; }
};

//######################################################################
// Find whether a process can read a variable that it writes, before writing it, and then write
// it again in the same run. Otherwise each such read sees in the next run what it saw in this
// one, so how many times the process runs does not change what it computes from the variables
// it writes. A read is after a write if a statement that every run of the process runs before
// it writes all of what it reads: one not in a branch, loop or block that can be left early.
// Statements get positions in two orders, as in DfgRegularizeOrderVisitor.

class DfgRegularizeReadFirstVisitor final : public VNVisitorConst {
    // TYPES
    using Grains = VIntervalSet<uint64_t>;
    // A read before a write, or a write, of a variable, in a statement
    struct Access final {
        const AstNode* m_stmtp;  // The statement
        Grains m_grains;  // The grains read or written
        uint32_t m_first;  // Position in the first order
        uint32_t m_second;  // Position in the second order, once known
    };
    struct Accesses final {
        std::vector<Access> m_reads;  // Reads before writes
        std::vector<Access> m_writes;  // Writes, by increasing first position
    };

    // STATE
    std::unordered_set<const AstVarScope*> m_writtenps;  // Variables written, writes counting
    std::unordered_map<const AstVarScope*, Grains> m_assigned;  // Grains written in every run
    // The variables in 'm_assigned' changed since a point, and what they were before
    std::vector<std::pair<const AstVarScope*, Grains>> m_undo;
    std::unordered_map<const AstVarScope*, Accesses> m_accesses;  // By variable
    // Position of each statement, and of the reads in it, in the second order
    std::unordered_map<const AstNode*, std::pair<uint32_t, uint32_t>> m_secondPositions;
    bool m_second = false;  // Giving positions in the second order
    uint32_t m_position = 0;  // The last position given
    uint32_t m_readPosition = 0;  // Position of reads here
    bool m_inLoop = false;  // Inside an AstLoop

    // METHODS
    // Note the statement's reads and writes of the variables written. Its own writes of the
    // given assignment target are after its reads.
    void statement(const AstNode* stmtp, AstNode* nodep, AstNode* lhsp) {
        if (m_second) {
            m_secondPositions.emplace(stmtp, std::make_pair(m_position, m_readPosition));
            return;
        }
        const V3StaticPrefix prefixes{nodep};
        for (const auto& pair : prefixes.varRefs()) {
            if (!m_writtenps.count(pair.first)) continue;
            Grains read = pair.second.m_mayRd;
            read.add(pair.second.m_mayRw);
            const auto it = m_assigned.find(pair.first);
            if (it != m_assigned.end()) read = read.minus(it->second);
            Accesses& accesses = m_accesses[pair.first];
            if (!read.empty()) accesses.m_reads.push_back({stmtp, read, m_readPosition, 0});
            Grains written = pair.second.m_mayWr;
            written.add(pair.second.m_mayRw);
            if (!written.empty()) accesses.m_writes.push_back({stmtp, written, m_position, 0});
        }
        if (!lhsp) return;
        const V3StaticPrefix lhsPrefixes{lhsp};
        for (const auto& pair : lhsPrefixes.varRefs()) {
            if (pair.second.m_defWr.empty() || !m_writtenps.count(pair.first)) continue;
            Grains& assigned = m_assigned[pair.first];
            Grains merged = assigned;
            merged.add(pair.second.m_defWr);
            if (merged == assigned) continue;
            m_undo.emplace_back(pair.first, assigned);
            assigned = std::move(merged);
        }
    }
    // Undo the changes of 'm_assigned' since the given point, return what they changed to
    std::unordered_map<const AstVarScope*, Grains> undo(size_t mark) {
        std::unordered_map<const AstVarScope*, Grains> changes;
        while (m_undo.size() > mark) {
            Grains& assigned = m_assigned[m_undo.back().first];
            changes.emplace(m_undo.back().first, assigned);
            assigned = std::move(m_undo.back().second);
            m_undo.pop_back();
        }
        return changes;
    }
    // Give the next position to a statement
    void position() {
        ++m_position;
        if (!m_inLoop) m_readPosition = m_position;
    }

    // VISITORS
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_readPosition);
        position();
        statement(nodep, nodep, nullptr);
    }
    void visit(AstAssign* nodep) override {
        VL_RESTORER(m_readPosition);
        position();
        statement(nodep, nodep, nodep->lhsp());
    }
    void visit(AstIf* nodep) override {
        VL_RESTORER(m_readPosition);
        position();
        statement(nodep, nodep->condp(), nullptr);
        // What both branches write is written after them
        const size_t mark = m_undo.size();
        iterateAndNextConstNull(m_second ? nodep->elsesp() : nodep->thensp());
        const std::unordered_map<const AstVarScope*, Grains> firstChanges = undo(mark);
        iterateAndNextConstNull(m_second ? nodep->thensp() : nodep->elsesp());
        for (const auto& pair : undo(mark)) {
            const auto it = firstChanges.find(pair.first);
            if (it == firstChanges.end()) continue;
            Grains& assigned = m_assigned[pair.first];
            const Grains both = it->second.minus(it->second.minus(pair.second));
            if (both == assigned) continue;
            m_undo.emplace_back(pair.first, assigned);
            assigned = both;
        }
    }
    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_readPosition);
        VL_RESTORER(m_inLoop);
        position();
        m_inLoop = true;
        const size_t mark = m_undo.size();
        iterateChildrenConst(nodep);
        undo(mark);
    }
    void visit(AstJumpBlock* nodep) override {
        VL_RESTORER(m_readPosition);
        position();
        const size_t mark = m_undo.size();
        iterateChildrenConst(nodep);
        undo(mark);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTOR
    explicit DfgRegularizeReadFirstVisitor(AstAlways* procp) {
        const V3StaticPrefix prefixes{procp};
        for (const auto& pair : prefixes.varRefs()) {
            // Writes of these do not count
            if (pair.first->varp()->ignoreSchedWrite()) continue;
            if (!pair.second.m_mayWr.empty() || !pair.second.m_mayRw.empty()) {
                m_writtenps.emplace(pair.first);
            }
        }
        iterateAndNextConstNull(procp->stmtsp());
        m_second = true;
        m_position = 0;
        iterateAndNextConstNull(procp->stmtsp());
    }

    // Whether the process can read a variable it writes before writing it, then write it
    bool readsFirst() {
        for (auto& pair : m_accesses) {
            Accesses& accesses = pair.second;
            for (Access& read : accesses.m_reads) {
                read.m_second = m_secondPositions.at(read.m_stmtp).second;
            }
            for (Access& write : accesses.m_writes) {
                write.m_second = m_secondPositions.at(write.m_stmtp).first;
            }
            // The greatest second position of each write and those after it in the first order
            std::vector<uint32_t> lastSeconds(accesses.m_writes.size());
            uint32_t lastSecond = 0;
            for (size_t i = accesses.m_writes.size(); i > 0; --i) {
                lastSecond = std::max(lastSecond, accesses.m_writes[i - 1].m_second);
                lastSeconds[i - 1] = lastSecond;
            }
            // Check the grains of the writes after each read in both orders, a bounded number
            for (const Access& read : accesses.m_reads) {
                size_t i = std::lower_bound(accesses.m_writes.begin(), accesses.m_writes.end(),
                                            read.m_first,
                                            [](const Access& write, uint32_t first) {
                                                return write.m_first < first;
                                            })
                           - accesses.m_writes.begin();
                size_t checks = 0;
                for (; i < accesses.m_writes.size() && lastSeconds[i] >= read.m_second; ++i) {
                    const Access& write = accesses.m_writes[i];
                    if (write.m_second < read.m_second) continue;
                    if (!(read.m_grains.minus(write.m_grains) == read.m_grains)) return true;
                    if (++checks == 64) return true;
                }
            }
        }
        return false;
    }
};

class DfgRegularize final {
    // STATE
    DfgGraph& m_dfg;  // The graph being processed
    V3DfgRegularizeContext& m_ctx;  // The optimization context for stats
    VNDeleter m_deleter;  // Deletes replacement nodes at the end
    // The functions, and the names of the virtual methods, that keep state, including by a
    // function they call, see DfgRegularizeStateVisitor; found at first use
    std::unordered_set<const AstCFunc*> m_statefulFuncps;  // The functions that keep state
    std::unordered_set<std::string> m_statefulVirtuals;  // Virtual methods that keep state
    bool m_statefulKnown = false;  // 'm_statefulFuncps' and 'm_statefulVirtuals' are found

    // METHODS

    // For all operation vetices, if they drive multiple variables, pick
    // a "canonical" one and uninline the logic through that variable.
    void uninlineVariables() {
        // Variable vertices, would have been inlined if equivalent,
        // so no need to process them here, they are where they must be.
        for (DfgVertex& vtx : m_dfg.opVertices()) {
            // Don't process LValue operations
            if (vtx.is<DfgVertexSplice>()) continue;
            if (vtx.is<DfgUnitArray>()) continue;

            // The prefered result variable is the canonical one if exists
            DfgVertexVar* const varp = vtx.getResultVar();
            if (!varp) continue;

            // Relink all other sinks reading this vertex to read 'varp'
            varp->srcp(nullptr);
            vtx.replaceWith(varp);
            varp->srcp(&vtx);
        }
    }

    static bool isUnused(const DfgVertex& vtx) {
        if (vtx.hasSinks()) return false;
        if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
            // There is only one Dfg when running this pass
            UASSERT_OBJ(!varp->hasDfgRefs(), varp, "Should not have refs in other DfgGraph");
            if (varp->hasModWrRefs()) return false;
            if (varp->hasExtRefs()) return false;
            if (varp->hasPrev()) return false;
        }
        return true;
    }

    // Whether 'vtx' is a branch of a condition, or a part or extension of it is, as unsafe()
    // follows them. Each of those has 'vtx' as its only non-constant operand, so this visits a
    // tree of vertices.
    static bool usedInBranch(const DfgVertex& vtx) {
        return vtx.foreachSink([&](const DfgVertex& sink) {
            if (const DfgCond* const condp = sink.cast<DfgCond>()) return condp->condp() != &vtx;
            if (sink.is<DfgSel>()) return usedInBranch(sink);
            if (const DfgConcat* const concatp = sink.cast<DfgConcat>()) {
                if (concatp->lhsp()->is<DfgConst>() || concatp->rhsp()->is<DfgConst>()) {
                    return usedInBranch(sink);
                }
            }
            return false;
        });
    }

    // Predicate to determine if a temporary should be inserted or if a variable
    // should be preserved. The given vertices are either the same, or aVtxp is
    // the sole driver of bVtx, or aVtxp is cheaper to recompute and might have
    // multiple sinks. In either case, bVtx can be used to check sinks, and aVtx
    // can be used to check the operation.
    bool needsTemporary(DfgVertex& aVtx, DfgVertex& bVtx) {
        UASSERT_OBJ(&aVtx == &bVtx || aVtx.isCheaperThanLoad() || aVtx.singleSink() == &bVtx,
                    &aVtx, "Mismatched vertices");
        UASSERT_OBJ(!aVtx.is<DfgVertexVar>(), &aVtx, "Should be an operation vertex");

        // Prev is just a variable reference
        if (aVtx.is<DfgPrev>()) return false;

        if (bVtx.hasMultipleSinks()) {
            // A temporary is computed unconditionally, so recompute a vertex unsafe to evaluate,
            // as a select at a position out of range, used in a branch of a condition
            if (aVtx.unsafe() && usedInBranch(aVtx)) return false;
            // Add a temporary if it's cheaper to store and load from memory than recompute
            if (!aVtx.isCheaperThanLoad()) return true;

            // Not adding temporary
            return false;
        }

        DfgVertex& sink = *bVtx.singleSink();

        // No need to add a temporary if the single sink is a variable already
        if (sink.is<DfgVertexVar>()) return false;

        // CReset always needs to be driving a variable
        if (aVtx.is<DfgCReset>()) return true;

        // Do not inline expressions into a loop body
        if (const DfgAstRd* const astRdp = sink.cast<DfgAstRd>()) { return astRdp->inLoop(); }

        // Make sure roots of wide concatenation trees are written to variables,
        // this enables V3FuncOpt to split them which can be a big speed gain
        // without expanding them.
        if (aVtx.is<DfgConcat>()) {
            if (sink.is<DfgConcat>()) return false;  // Not root of tree
            return VL_WORDS_I(static_cast<int>(aVtx.width())) > v3Global.opt.expandLimit();
        }

        // No need for a temporary otherwise
        return false;
    }

    void eliminateVars() {
        // Worklist based algoritm
        DfgWorklist workList{m_dfg};

        // Add all variables and all vertices with no sinks to the worklist
        m_dfg.forEachVertex([&](DfgVertex& vtx) {
            if (vtx.is<DfgVertexAst>()) return;
            if (vtx.is<DfgVertexVar>() || !vtx.hasSinks()) workList.push_front(vtx);
        });

        // Remove vertex, enqueue it's sources
        const auto removeVertex = [&](DfgVertex& vtx) {
            // Add sources of removed vertex to work list
            vtx.foreachSource([&](DfgVertex& src) {
                workList.push_front(src);
                return false;
            });
            // Delete corresponsing Ast variable at the end
            if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
                if (!varp->hasPrev()) m_ctx.m_deleteps.push_back(varp->vscp());
            }
            // Remove the unused vertex
            vtx.unlinkDelete(m_dfg);
        };

        // Process the work list
        workList.foreach([&](DfgVertex& vtx) {
            // Remove unused vertices
            if (isUnused(vtx)) {
                ++m_ctx.m_unusedRemoved;
                removeVertex(vtx);
                return;
            }

            // Consider eliminating variables
            DfgVertexVar* const varp = vtx.cast<DfgVertexVar>();
            if (!varp) return;

            // If it has no driver (in this Dfg), there is nothing further we can optimize
            DfgVertex* const srcp = varp->srcp();
            if (!srcp) return;

            // Can't eliminate if referenced external to the module - can't replace those refs
            if (varp->hasExtRefs()) return;
            // Can't eliminate if written in the module - the write needs to go somewhere, and
            // we need to observe the write in this graph if the variable has sinks
            if (varp->hasModWrRefs()) return;
            // There is only one Dfg when running this pass
            UASSERT_OBJ(!varp->hasDfgRefs(), varp, "Should not have refs in other DfgGraph");

            // Do not eliminate circular variables - need to preserve UNOPTFLAT traces
            if (varp->hasPrev()) return;

            // Do not inline if partially driven (the partial driver network can't be fed into
            // arbitrary logic. TODO: we should peeophole these away entirely)
            if (varp->defaultp()) return;
            if (srcp->is<DfgVertexSplice>()) return;
            if (srcp->is<DfgUnitArray>()) return;

            // Do not eliminate variables that are driven from a vertex that needs a temporary
            if (!srcp->is<DfgVertexVar>() && needsTemporary(*srcp, *varp)) return;

            // Inline this variable into its single sink
            ++m_ctx.m_usedVarsInlined;
            varp->replaceWith(varp->srcp());
            removeVertex(*varp);
            return;
        });
    }

    void insertTemporaries() {
        // Insert a temporary variable for all vertices that have multiple non-variable sinks

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        // Build map from fanout to list of vertices with that fanout
        std::vector<std::vector<DfgVertex*>> fanout2Vtxps;
        for (DfgVertex& vtx : m_dfg.opVertices()) {
            // LValue vertices feed into variables eventually and need no temporaries
            if (vtx.is<DfgVertexSplice>()) continue;
            if (vtx.is<DfgUnitArray>()) continue;
            // Add to map
            const uint32_t fanout = vtx.fanout();
            if (!fanout) continue;
            if (fanout >= fanout2Vtxps.size()) fanout2Vtxps.resize(2 * fanout);
            fanout2Vtxps[fanout].push_back(&vtx);
        }
        if (fanout2Vtxps.empty()) return;

        // Ensure intermediate values used multiple times are written to variables
        for (size_t fanout = fanout2Vtxps.size() - 1; fanout > 0; --fanout) {
            for (DfgVertex* const vtxp : fanout2Vtxps[fanout]) {
                if (!needsTemporary(*vtxp, *vtxp)) continue;
                // Need to create an intermediate variable
                ++m_ctx.m_temporariesIntroduced;
                FileLine* const flp = vtxp->fileline();
                AstScope* const scopep = vtxp->scopep(scopeCache);
                DfgVertexVar* const newp
                    = m_dfg.makeNewVar(flp, "Regularize", vtxp->dtype(), scopep);
                // Replace vertex with the variable, make it drive the variable
                vtxp->replaceWith(newp);
                newp->srcp(vtxp);
            }
        }
    }

    // Insert temporaries so no expression built from the graph is deeper than
    // 'MAX_DEPTH' operation vertices. Later passes recurse along expression
    // trees, so a long chain of single use operations, e.g. from
    // 'x[i] = (x[i - 1] & y[i]) | C' for tens of thousands of 'i', inlined into
    // one expression would overflow the stack.
    void limitDepth() {
        static constexpr uint32_t MAX_DEPTH = 1000;

        enum class Visit : uint8_t { NONE, STARTED, DONE };
        struct State final {
            uint32_t m_depth = 0;  // Depth of the expression computing it, in operation vertices
            bool m_afterPrev = false;  // Computed from a previous value of a variable
            Visit m_visit = Visit::NONE;  // Visiting state
        };
        DfgUserMap<State> states = m_dfg.makeUserMap<State>();

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        // Visit sources before sinks with an explicit stack, as the graph can be
        // deep. A vertex can be pushed more than once, only the first visit counts.
        // Variables are visited too, to follow previous values through them.
        std::vector<DfgVertex*> stack;
        for (DfgVertex& root : m_dfg.opVertices()) {
            stack.push_back(&root);
            while (!stack.empty()) {
                DfgVertex& vtx = *stack.back();
                State& state = states[vtx];
                if (state.m_visit == Visit::DONE) {
                    stack.pop_back();
                    continue;
                }
                if (state.m_visit == Visit::NONE) {
                    // Visit sources first
                    state.m_visit = Visit::STARTED;
                    bool pushed = false;
                    vtx.foreachSource([&](DfgVertex& src) {
                        if (src.is<DfgConst>()) return false;
                        if (states[src].m_visit != Visit::NONE) return false;
                        stack.push_back(&src);
                        pushed = true;
                        return false;
                    });
                    if (pushed) continue;
                }
                // All sources visited
                stack.pop_back();
                state.m_visit = Visit::DONE;
                uint32_t srcDepth = 0;
                state.m_afterPrev = vtx.is<DfgPrev>();
                vtx.foreachSource([&](const DfgVertex& src) {
                    if (src.is<DfgConst>()) return false;
                    const State& srcState = states[src];
                    if (srcState.m_visit != Visit::DONE) return false;
                    if (srcState.m_afterPrev) state.m_afterPrev = true;
                    // A variable starts a new expression
                    if (!src.is<DfgVertexVar>()) srcDepth = std::max(srcDepth, srcState.m_depth);
                    return false;
                });
                // Only operations add depth. LValue vertices feed into variables and
                // need no temporaries.
                if (vtx.is<DfgVertexVar>()) continue;
                if (vtx.is<DfgVertexSplice>() || vtx.is<DfgUnitArray>()) continue;
                state.m_depth = srcDepth + 1;
                if (state.m_depth < MAX_DEPTH) continue;
                // A temporary is computed unconditionally, so leave selects, which could
                // read out of range unless a condition guards them, and concatenations,
                // which could extend one, to their sinks
                if (vtx.is<DfgSel>() || vtx.is<DfgConcat>()) continue;
                if (vtx.is<DfgMux>() || vtx.is<DfgArraySel>()) continue;
                // A temporary computed from a previous value could be in a combinational
                // cycle, and then reported as circular, so leave it to its sink, as
                // circular variables are kept
                if (state.m_afterPrev) continue;
                // Only sinks that are not variables inline this vertex
                const bool inlined = vtx.foreachSink(
                    [](const DfgVertex& sink) { return !sink.is<DfgVertexVar>(); });
                if (!inlined) continue;
                // Write the vertex to a temporary, so its sinks start a new expression
                ++m_ctx.m_temporariesForDepth;
                FileLine* const flp = vtx.fileline();
                AstScope* const scopep = vtx.scopep(scopeCache);
                DfgVertexVar* const newp
                    = m_dfg.makeNewVar(flp, "Regularize", vtx.dtype(), scopep);
                vtx.replaceWith(newp);
                newp->srcp(&vtx);
            }
        }
    }

    // Whether the result of the process can depend on how many times it runs, as it reads a
    // variable it writes before writing it again, or it can keep state otherwise. If so, each
    // run counts.
    bool isRunDependent(AstAlways* procp) {
        if (DfgRegularizeReadFirstVisitor{procp}.readsFirst()) return true;
        const DfgRegularizeStateVisitor visitor{procp->stmtsp(), false};
        if (visitor.keepsState()) return true;
        const std::vector<const AstCFunc*>& calleeps = visitor.calleeps();
        if (calleeps.empty()) return false;
        if (!m_statefulKnown) findStatefulFuncs();
        return std::any_of(calleeps.begin(), calleeps.end(),
                           [this](const AstCFunc* funcp) { return callKeepsState(funcp); });
    }

    // Whether calling the function can keep state, any override of a virtual method included
    bool callKeepsState(const AstCFunc* funcp) const {
        return funcp->isVirtual() ? m_statefulVirtuals.count(funcp->name())
                                  : m_statefulFuncps.count(funcp);
    }

    // Find the functions that keep state: those that do by themselves, and their callers
    void findStatefulFuncs() {
        m_statefulKnown = true;
        // The callers of each function, and of a virtual method of each name
        std::unordered_map<const AstCFunc*, std::vector<const AstCFunc*>> funcCallerps;
        std::unordered_map<std::string, std::vector<const AstCFunc*>> virtualCallerps;
        std::vector<const AstCFunc*> queue;  // Functions found to keep state, to propagate
        for (const AstCFunc* const funcp : m_ctx.m_funcps) {
            const DfgRegularizeStateVisitor visitor{funcp->stmtsp(), true};
            if (visitor.keepsState()) {
                m_statefulFuncps.emplace(funcp);
                queue.push_back(funcp);
            }
            for (const AstCFunc* const calleep : visitor.calleeps()) {
                if (calleep->isVirtual()) {
                    virtualCallerps[calleep->name()].push_back(funcp);
                } else {
                    funcCallerps[calleep].push_back(funcp);
                }
            }
        }
        const auto markCallers = [&](const std::vector<const AstCFunc*>& callerps) {
            for (const AstCFunc* const callerp : callerps) {
                if (m_statefulFuncps.emplace(callerp).second) queue.push_back(callerp);
            }
        };
        while (!queue.empty()) {
            const AstCFunc* const funcp = queue.back();
            queue.pop_back();
            markCallers(funcCallerps[funcp]);
            // A call of a virtual method of its name can call it
            if (funcp->isVirtual() && m_statefulVirtuals.emplace(funcp->name()).second) {
                markCallers(virtualCallerps[funcp->name()]);
            }
        }
    }

    // A combinational process is not sensitive to the variables it writes (IEEE 1800-2023
    // 9.2.2.2.1). So it must not read an expression of such a variable in place of a variable
    // computed from it, as it could then miss a run that the change of that variable causes.
    // Read such expressions through a temporary computed outside the process.
    void insertSelfReadTemporaries() {
        // AstVarRef::user3() -> uint32_t: position of the read, see DfgRegularizeOrderVisitor
        // AstVarRef::user4() -> uint32_t: position of the read, see DfgRegularizeOrderVisitor
        const VNUser3InUse user3InUse;
        const VNUser4InUse user4InUse;

        // Group the references by the combinational process containing them
        std::vector<AstAlways*> procps;
        std::unordered_map<const AstAlways*, std::vector<DfgAstRd*>> procRdps;
        for (DfgVertexAst& vtx : m_dfg.astVertices()) {
            DfgAstRd* const rdp = vtx.cast<DfgAstRd>();
            if (!rdp || !rdp->combAlwaysp()) continue;
            std::vector<DfgAstRd*>& rdps = procRdps[rdp->combAlwaysp()];
            if (rdps.empty()) procps.push_back(rdp->combAlwaysp());
            rdps.push_back(rdp);
        }

        // Scope cache for below
        DfgVertex::ScopeCache scopeCache;

        // Most leaves, and most writes of more leaves, kept for an expression, see below
        constexpr size_t MAX_LEAVES = 16;
        constexpr size_t MAX_STAIRS = 256;
        struct State final {
            size_t m_procIndex = 0;  // Index of the process the leaves are found for
            // The leaves it reads, variables or elements of one at a constant index, that the
            // process writes, unless there are more than MAX_LEAVES
            std::vector<const DfgVertex*> m_leafps;
            bool m_manyLeaves = false;  // There are more than MAX_LEAVES leaves
            // With many leaves, their writes, unless there are more than MAX_STAIRS
            DfgRegularizeWrites::Stairs m_stairs;
            bool m_manyStairs = false;  // There are more than MAX_STAIRS writes
            uint32_t m_lastFirst = 0;  // Position after the last write of a leaf, first order
            uint32_t m_lastSecond = 0;  // Position after the last write of a leaf, second order
            DfgVertexVar* m_tmpp = nullptr;  // Temporary computing the expression, if any
        };
        DfgUserMap<State> states = m_dfg.makeUserMap<State>();

        // If the vertex is a variable, or an element of one at a constant index, the writes of
        // what it reads, the second only for an element
        using LeafWrites = std::pair<const DfgRegularizeWrites*, const DfgRegularizeWrites*>;
        const auto leafWrites
            = [](const DfgRegularizeOrderVisitor& order, const DfgVertex& vtx) -> LeafWrites {
            if (const DfgVertexVar* const varp = vtx.cast<DfgVertexVar>()) {
                return {&order.writes(varp->vscp()), nullptr};
            }
            const DfgArraySel* const aselp = vtx.cast<DfgArraySel>();
            if (!aselp) return {nullptr, nullptr};
            const DfgVertexVar* const varp = aselp->fromp()->cast<DfgVertexVar>();
            const DfgConst* const indexp = aselp->bitp()->cast<DfgConst>();
            if (!varp || !indexp || !indexp->num().fitsInUInt()) return {nullptr, nullptr};
            return {&order.wholeWrites(varp->vscp()),
                    &order.elemWrites(varp->vscp(), indexp->toU32())};
        };
        std::vector<DfgVertex*> stack;
        for (size_t procIndex = 1; procIndex <= procps.size(); ++procIndex) {
            AstAlways* const procp = procps[procIndex - 1];
            const DfgRegularizeOrderVisitor order{procp};
            bool runDependenceKnown = false;  // 'runDependent' is computed, once needed
            bool runDependent = false;  // The result of the process depends on its run count
            for (DfgAstRd* const rdp : procRdps[procp]) {
                DfgVertex* const srcp = rdp->srcp();
                const AstVarRef* const refp = VN_AS(rdp->exprp(), VarRef);
                // A reference to the variable itself is not replaced
                if (const DfgVertexVar* const varp = srcp->cast<DfgVertexVar>()) {
                    if (varp->vscp() == refp->varScopep()) continue;
                }
                // Find the writes of the variables read by the expression replacing the
                // reference. It stops at variables, as DfgToAst renders it. Visit sources
                // before sinks with an explicit stack, as expressions can be deep.
                stack.push_back(srcp);
                while (!stack.empty()) {
                    DfgVertex& vtx = *stack.back();
                    State& state = states[vtx];
                    if (state.m_procIndex == procIndex) {
                        stack.pop_back();
                        continue;
                    }
                    const LeafWrites writes = leafWrites(order, vtx);
                    if (writes.first) {
                        stack.pop_back();
                        state.m_procIndex = procIndex;
                        state.m_leafps.clear();
                        state.m_manyLeaves = false;
                        state.m_stairs.clear();
                        state.m_manyStairs = false;
                        state.m_lastFirst = writes.first->lastFirst();
                        state.m_lastSecond = writes.first->lastSecond();
                        if (writes.second) {
                            state.m_lastFirst
                                = std::max(state.m_lastFirst, writes.second->lastFirst());
                            state.m_lastSecond
                                = std::max(state.m_lastSecond, writes.second->lastSecond());
                        }
                        if (state.m_lastFirst) state.m_leafps.push_back(&vtx);
                        continue;
                    }
                    bool pushed = false;
                    vtx.foreachSource([&](DfgVertex& src) {
                        if (states[src].m_procIndex == procIndex) return false;
                        stack.push_back(&src);
                        pushed = true;
                        return false;
                    });
                    if (pushed) continue;
                    // All sources visited
                    stack.pop_back();
                    state.m_procIndex = procIndex;
                    state.m_leafps.clear();
                    state.m_manyLeaves = false;
                    state.m_stairs.clear();
                    state.m_manyStairs = false;
                    state.m_lastFirst = 0;
                    state.m_lastSecond = 0;
                    vtx.foreachSource([&](const DfgVertex& src) {
                        const State& srcState = states[src];
                        state.m_manyLeaves |= srcState.m_manyLeaves;
                        state.m_manyStairs |= srcState.m_manyStairs;
                        state.m_lastFirst = std::max(state.m_lastFirst, srcState.m_lastFirst);
                        state.m_lastSecond = std::max(state.m_lastSecond, srcState.m_lastSecond);
                        state.m_stairs.insert(state.m_stairs.end(), srcState.m_stairs.begin(),
                                              srcState.m_stairs.end());
                        for (const DfgVertex* const leafp : srcState.m_leafps) {
                            if (std::find(state.m_leafps.begin(), state.m_leafps.end(), leafp)
                                == state.m_leafps.end()) {
                                state.m_leafps.push_back(leafp);
                            }
                        }
                        return false;
                    });
                    // With many leaves, keep their writes instead
                    if (state.m_manyLeaves || state.m_leafps.size() > MAX_LEAVES) {
                        state.m_manyLeaves = true;
                        for (const DfgVertex* const leafp : state.m_leafps) {
                            const LeafWrites leaf = leafWrites(order, *leafp);
                            for (const DfgRegularizeWrites* const writesp :
                                 {leaf.first, leaf.second}) {
                                if (!writesp) continue;
                                const DfgRegularizeWrites::Stairs& stairs = writesp->stairs();
                                state.m_stairs.insert(state.m_stairs.end(), stairs.begin(),
                                                      stairs.end());
                            }
                        }
                        state.m_leafps.clear();
                        DfgRegularizeWrites::minimize(state.m_stairs);
                        if (state.m_manyStairs || state.m_stairs.size() > MAX_STAIRS) {
                            state.m_manyStairs = true;
                            state.m_stairs.clear();
                        }
                    }
                }
                // Unless the process can depend on how many times it runs, a read that no write
                // of what it reads can follow sees the value it would see in its last run
                State& srcState = states[*srcp];
                if (!srcState.m_lastFirst) continue;
                const uint32_t first = refp->user3();
                const uint32_t second = refp->user4();
                const auto leafAfter = [&](const DfgVertex* leafp) {
                    const LeafWrites writes = leafWrites(order, *leafp);
                    return writes.first->after(first, second)
                           || (writes.second && writes.second->after(first, second));
                };
                // With too many writes kept, take a write as after the read if the last write in
                // each order is
                const bool after
                    = srcState.m_manyStairs
                          ? srcState.m_lastFirst > first && srcState.m_lastSecond > second
                      : srcState.m_manyLeaves
                          ? DfgRegularizeWrites::after(srcState.m_stairs, first, second)
                          : std::any_of(srcState.m_leafps.begin(), srcState.m_leafps.end(),
                                        leafAfter);
                if (!after) {
                    if (!runDependenceKnown) {
                        runDependent = isRunDependent(procp);
                        runDependenceKnown = true;
                    }
                    if (!runDependent) continue;
                }
                // Compute the expression in a temporary, and read that in the process
                if (!srcState.m_tmpp) {
                    ++m_ctx.m_temporariesForSelfReads;
                    FileLine* const flp = srcp->fileline();
                    AstScope* const scopep = srcp->scopep(scopeCache);
                    srcState.m_tmpp = m_dfg.makeNewVar(flp, "Regularize", srcp->dtype(), scopep);
                    srcState.m_tmpp->srcp(srcp);
                }
                rdp->srcp(srcState.m_tmpp);
            }
        }
    }

    // Insert intermediate variables for vertices with multiple sinks (or use an existing one)
    DfgRegularize(DfgGraph& dfg, V3DfgRegularizeContext& ctx)
        : m_dfg{dfg}
        , m_ctx{ctx} {

        uninlineVariables();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-uninlined");

        eliminateVars();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-eliminate");

        insertTemporaries();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-inserttmp");

        limitDepth();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-limitdepth");

        insertSelfReadTemporaries();
        if (dumpDfgLevel() >= 9) dfg.dumpDotFilePrefixed("regularize-selfread");
    }

public:
    static void apply(DfgGraph& dfg, V3DfgRegularizeContext& ctx) { DfgRegularize{dfg, ctx}; }
};

void V3DfgPasses::regularize(DfgGraph& dfg, V3DfgRegularizeContext& ctx) {
    DfgRegularize::apply(dfg, ctx);
}
