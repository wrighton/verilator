// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Break always into separate statements
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
// V3Split transformation:
//
//  splitAll() splits large always blocks into smaller always blocks when
//  possible, without changing the order of dependent statements relative to
//  one another. Splitting is not limited to top-level statements, if-else
//  blocks can also be split, so that:
//
//    always @ (...) begin
//      if (reset) begin
//        a <= 0;
//        b <= 0;
//         // ... ten thousand more
//      end
//      else begin
//        a <= a_in;
//        b <= b_in;
//         // ... ten thousand more
//      end
//    end
//
// becomes a separate block for each of a, b, and so on.  Even though this
// requires duplicating the conditional many times, it's usually better as it
// reduces ordering constraints, and later optimizations can merge
// conditionals.
//
// To find what must stay together, a graph is built per always block, holding
// a vertex per 'leaf' and 'if' statement, and up to two vertices per variable.
// Statements in the same connected component must stay in one block, and each
// component then becomes a block of its own. The edges are:
//
//   - Blocking write: variable -> statement. Such a write is observable within
//     the block, so the readers of the variable stay with the writer.
//   - Non-blocking write: a separate 'post' vertex of the variable -> statement.
//     All writers of a variable stay together, but the readers, which see the
//     value from before the NBA commits, are not held together with them.
//   - Read: statement -> variable. For an 'if', only the reads in its own
//     condition count, not those in its branches.
//   - Impure statement: statement -> a vertex shared by all of them, so that
//     $display, DPI calls, etc stay in one block, in order. The enclosing
//     statements have such an edge too.
//   - Enclosing: a statement that writes, or encloses a write, -> its nearest
//     enclosing statement that is kept (see below), so that a kept 'if' holds
//     its whole body together.
//
// A variable with no blocking write is an input to the block, so its vertex is
// removed, and with it the dependencies on it, as two statements both reading
// an input need not stay together. An 'if' left with no dependencies of its
// own is removed likewise, so that the statements under it can separate, each
// taking a copy of the condition.
//
// The copies of the conditions can make the split blocks much larger than the
// original. In a long if/else chain with a different variable written under
// each 'if', as V3Case makes of a case statement decoding register writes,
// they grow with the square of the length of the chain. So a clocked block is
// not split if that would make more than SPLIT_MAX_IF_COPIES copies of 'if's
// per statement in the block.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Split.h"

#include "V3Graph.h"
#include "V3Sched.h"
#include "V3StaticPrefix.h"
#include "V3Stats.h"

#include <algorithm>
#include <limits>
#include <map>
#include <set>
#include <string>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Support classes

class SplitNodeVertex VL_NOT_FINAL : public V3GraphVertex {
    VL_RTTI_IMPL(SplitNodeVertex, V3GraphVertex)
    AstNode* const m_nodep;  // Node this vertex represents

protected:
    SplitNodeVertex(V3Graph* graphp, AstNode* nodep)
        : V3GraphVertex{graphp}
        , m_nodep{nodep} {}
    // ACCESSORS
    std::string name() const override {
        return cvtToHex(m_nodep) + ' ' + m_nodep->prettyTypeNameQ();
    }

public:
    AstNode* nodep() const { return m_nodep; }
};

class SplitImpureVertex final : public SplitNodeVertex {
    VL_RTTI_IMPL(SplitImpureVertex, SplitNodeVertex)

    std::string name() const override { return "*IMPURE*"; }
    std::string dotColor() const override { return "green"; }

public:
    explicit SplitImpureVertex(V3Graph* graphp, AstNode* nodep)
        : SplitNodeVertex{graphp, nodep} {}
};

class SplitSharedVertex final : public SplitNodeVertex {
    VL_RTTI_IMPL(SplitSharedVertex, SplitNodeVertex)

    std::string name() const override { return "*SHARED*"; }
    std::string dotColor() const override { return "orange"; }

public:
    explicit SplitSharedVertex(V3Graph* graphp, AstNode* nodep)
        : SplitNodeVertex{graphp, nodep} {}
};

class SplitStmtVertex final : public SplitNodeVertex {
    VL_RTTI_IMPL(SplitStmtVertex, SplitNodeVertex)
    SplitStmtVertex* const m_parentp;  // Vertex of the enclosing statement, or nullptr
    SplitStmtVertex* m_keptp = nullptr;  // This, or if removed, the nearest kept enclosing vertex
    bool m_writes = false;  // This statement, or one under it, writes a variable
    bool m_impure = false;  // Has an edge to the impure vertex
    bool m_shared = false;  // Has an edge to the vertex of shared variables

    std::string dotColor() const override { return "yellow"; }

public:
    SplitStmtVertex(V3Graph* graphp, AstNode* nodep, SplitStmtVertex* parentp)
        : SplitNodeVertex{graphp, nodep}
        , m_parentp{parentp} {}
    SplitStmtVertex* parentp() const { return m_parentp; }
    SplitStmtVertex* keptp() const { return m_keptp; }
    void keptp(SplitStmtVertex* vtxp) { m_keptp = vtxp; }
    bool writes() const { return m_writes; }
    void setWrites() { m_writes = true; }
    bool impure() const { return m_impure; }
    void setImpure() { m_impure = true; }
    bool shared() const { return m_shared; }
    void setShared() { m_shared = true; }
};

class SplitVarStdVertex final : public SplitNodeVertex {
    VL_RTTI_IMPL(SplitVarStdVertex, SplitNodeVertex)

    std::string dotColor() const override { return "skyblue"; }

public:
    SplitVarStdVertex(V3Graph* graphp, AstVarScope* vscp)
        : SplitNodeVertex{graphp, vscp} {}
};

class SplitVarPostVertex final : public SplitNodeVertex {
    VL_RTTI_IMPL(SplitVarPostVertex, SplitNodeVertex)

    std::string name() const override { return "POST "s + SplitNodeVertex::name(); }
    std::string dotColor() const override { return "CadetBlue"; }

public:
    SplitVarPostVertex(V3Graph* graphp, AstVarScope* vscp)
        : SplitNodeVertex{graphp, vscp} {}
};

// How clocked processes share a variable, a set of these in AstVarScope::user4
enum SplitShared : int {
    SPLIT_SHARED_WRITTEN = 1,  // One writes it with a blocking assignment, others access it
    SPLIT_SHARED_COMPUTED = 2,  // Combinational logic computes it from such variables
    SPLIT_SHARED_NONBLOCKING = 4  // Several write it with nonblocking assignments
};

// Finds the variables through which clocked processes may see each other run: those one writes
// with a blocking assignment, and another accesses, maybe through combinational logic, and what
// combinational logic computes from these. A process that reads or writes several of them must do
// so without another running in between, so must not be split there. If it only reads what
// combinational logic computes, it may be, as V3Order puts all clocked logic reading that before
// the combinational logic.
// Also finds those that several clocked processes write with nonblocking assignments, unless each
// writes other bits or elements. The last of the processes to run decides on the value.
//
// This looks at all references in the netlist, so numbers the variables and processes, and keeps
// what it finds in few large vectors.
class SplitSharedVisitor final : public VNVisitorConst {
    // NODE STATE
    // AstVarScope::user1  -> uint32_t: Index in m_vars, or 0 if none
    // AstVarScope::user4  -> int: Set of SplitShared, the result, used by SplitVisitor
    const VNUser1InUse m_inuser1;

    // TYPES
    static constexpr uint32_t NONE = std::numeric_limits<uint32_t>::max();
    struct VarInfo final {
        AstVarScope* m_vscp;  // The variable
        uint32_t m_accessor = NONE;  // First clocked process accessing the variable
        uint32_t m_lastCombRead = NONE;  // Last of m_combReads of the variable
        uint32_t m_lastCombWrite = NONE;  // Last of m_combWrites of the variable
        bool m_multiple = false;  // Other clocked processes access it too
        bool m_read = false;  // Clocked logic reads it
        bool m_readThrough = false;  // Clocked logic reads it through combinational logic
        bool m_blocking = false;  // Clocked logic writes it with a blocking assignment
        explicit VarInfo(AstVarScope* vscp)
            : m_vscp{vscp} {}
    };
    // Combinational logic referencing a variable
    struct CombRef final {
        uint32_t m_var;  // The variable, in m_vars
        uint32_t m_process;  // The process, in m_processes
        uint32_t m_prev;  // Previous reference of the same variable, or NONE
    };
    // The references of a process of combinational logic, which are consecutive
    struct Process final {
        uint32_t m_readsBegin;  // First in m_combReads
        uint32_t m_readsEnd;  // One past the last in m_combReads
        uint32_t m_writesBegin;  // First in m_combWrites
        uint32_t m_writesEnd;  // One past the last in m_combWrites
    };
    // The grains [m_lo, m_hi) (see AstNodeDType::grains()) a clocked process may write with a
    // nonblocking assignment
    struct Write final {
        uint32_t m_var;  // The variable, in m_vars
        uint32_t m_process;  // The process, in m_processes
        uint64_t m_lo;  // First grain
        uint64_t m_hi;  // One past the last grain
    };

    // STATE
    std::vector<VarInfo> m_vars;  // The variables referenced
    std::vector<Process> m_processes;  // The processes
    std::vector<CombRef> m_combReads;  // Variables read by combinational logic
    std::vector<CombRef> m_combWrites;  // Variables written by combinational logic
    std::vector<Write> m_writes;  // Nonblocking assignments by clocked processes
    bool m_inProcess = false;  // Under a process, or function, the last of m_processes
    bool m_comb = false;  // Under combinational logic
    bool m_inDly = false;  // Under the left hand side of an AstAssignDly
    bool m_anyWritten = false;  // Some variable is SPLIT_SHARED_WRITTEN

    // METHODS
    uint32_t varIndex(AstVarScope* vscp) {
        if (!vscp->user1()) {
            m_vars.emplace_back(vscp);
            vscp->user1(static_cast<int>(m_vars.size()));
        }
        return static_cast<uint32_t>(vscp->user1()) - 1;
    }
    uint32_t processIndex() const { return static_cast<uint32_t>(m_processes.size()) - 1; }
    void iterateProcess(AstNode* nodep) {
        if (m_inProcess) {
            iterateChildrenConst(nodep);
            return;
        }
        VL_RESTORER(m_inProcess);
        m_inProcess = true;
        const uint32_t reads = static_cast<uint32_t>(m_combReads.size());
        const uint32_t writes = static_cast<uint32_t>(m_combWrites.size());
        m_processes.push_back({reads, reads, writes, writes});
        iterateChildrenConst(nodep);
        m_processes.back().m_readsEnd = static_cast<uint32_t>(m_combReads.size());
        m_processes.back().m_writesEnd = static_cast<uint32_t>(m_combWrites.size());
    }
    // Add a reference of the current process, if it is its first of the variable
    void addCombRef(std::vector<CombRef>& refs, uint32_t var, uint32_t& lastr) const {
        if (lastr != NONE && refs[lastr].m_process == processIndex()) return;
        refs.push_back({var, processIndex(), lastr});
        lastr = static_cast<uint32_t>(refs.size()) - 1;
    }

    // Mark the variables that several processes assign some of the same grains of
    void markNonblocking() {
        std::sort(m_writes.begin(), m_writes.end(), [](const Write& a, const Write& b) {
            if (a.m_var != b.m_var) return a.m_var < b.m_var;
            return a.m_lo < b.m_lo;
        });
        // Of the current variable, the highest end so far, of what process, and the highest end
        // of all other processes
        uint32_t var = NONE;
        uint64_t hi = 0;
        uint32_t process = NONE;
        uint64_t otherHi = 0;
        for (const Write& write : m_writes) {
            if (write.m_var != var) {
                var = write.m_var;
                hi = 0;
                process = NONE;
                otherHi = 0;
            }
            if (write.m_lo < (write.m_process == process ? otherHi : hi)) {
                m_vars[var].m_vscp->user4Or(SPLIT_SHARED_NONBLOCKING);
            }
            if (write.m_process == process) {
                hi = std::max(hi, write.m_hi);
            } else if (write.m_hi > hi) {
                otherHi = hi;
                hi = write.m_hi;
                process = write.m_process;
            } else {
                otherHi = std::max(otherHi, write.m_hi);
            }
        }
    }
    // Mark the variables written with a blocking assignment, and those computed from them
    void markBlocking() {
        std::vector<uint32_t> queue;
        // Find what clocked logic reads through combinational logic
        for (uint32_t i = 0; i < m_vars.size(); ++i) {
            if (m_vars[i].m_read && m_vars[i].m_lastCombWrite != NONE) queue.push_back(i);
        }
        std::vector<bool> done(m_processes.size(), false);
        while (!queue.empty()) {
            const uint32_t var = queue.back();
            queue.pop_back();
            for (uint32_t i = m_vars[var].m_lastCombWrite; i != NONE; i = m_combWrites[i].m_prev) {
                const uint32_t process = m_combWrites[i].m_process;
                if (done[process]) continue;
                done[process] = true;
                const Process& info = m_processes[process];
                for (uint32_t n = info.m_readsBegin; n < info.m_readsEnd; ++n) {
                    VarInfo& read = m_vars[m_combReads[n].m_var];
                    if (read.m_readThrough) continue;
                    read.m_readThrough = true;
                    if (read.m_lastCombWrite != NONE) queue.push_back(m_combReads[n].m_var);
                }
            }
        }
        // Find what is written with blocking assignments, then what is computed from that
        for (uint32_t i = 0; i < m_vars.size(); ++i) {
            const VarInfo& info = m_vars[i];
            if (!info.m_blocking || (!info.m_multiple && !info.m_readThrough)) continue;
            info.m_vscp->user4Or(SPLIT_SHARED_WRITTEN);
            m_anyWritten = true;
            queue.push_back(i);
        }
        done.assign(m_processes.size(), false);
        while (!queue.empty()) {
            const uint32_t var = queue.back();
            queue.pop_back();
            for (uint32_t i = m_vars[var].m_lastCombRead; i != NONE; i = m_combReads[i].m_prev) {
                const uint32_t process = m_combReads[i].m_process;
                if (done[process]) continue;
                done[process] = true;
                const Process& info = m_processes[process];
                for (uint32_t n = info.m_writesBegin; n < info.m_writesEnd; ++n) {
                    AstVarScope* const vscp = m_vars[m_combWrites[n].m_var].m_vscp;
                    if (vscp->user4() & SPLIT_SHARED_COMPUTED) continue;
                    vscp->user4Or(SPLIT_SHARED_COMPUTED);
                    queue.push_back(m_combWrites[n].m_var);
                }
            }
        }
    }

    // VISITORS
    void visit(AstActive* nodep) override {
        VL_RESTORER(m_comb);
        m_comb = nodep->hasCombo();
        // Processes that wait do not run in between
        if (m_comb || nodep->hasClocked()) iterateChildrenConst(nodep);
    }
    void visit(AstNodeProcedure* nodep) override { iterateProcess(nodep); }
    void visit(AstAssignW* nodep) override { iterateProcess(nodep); }
    void visit(AstCFunc* nodep) override { iterateProcess(nodep); }
    void visit(AstAssignDly* nodep) override {
        iterateAndNextConstNull(nodep->rhsp());
        VL_RESTORER(m_inDly);
        m_inDly = true;
        iterateAndNextConstNull(nodep->lhsp());
        if (!m_inProcess || m_comb) return;
        const V3StaticPrefix prefixes{nodep->lhsp()};
        for (const auto& pair : prefixes.varRefs()) {
            // Two processes write the state of an assertion with a 'disable iff', but both only
            // clear it if disabled, so it does not matter which is last. Skips all other
            // temporary variables too, though that reason does not hold for these.
            if (pair.first->varp()->isTemp()) continue;
            const uint32_t var = varIndex(pair.first);
            pair.second.m_mayWr.foreach([&](uint64_t lo, uint64_t hi) {  //
                m_writes.push_back({var, processIndex(), lo, hi});
            });
        }
    }
    void visit(AstVarRef* nodep) override {
        if (!m_inProcess) return;
        if (nodep->varp()->isConst()) return;
        const uint32_t var = varIndex(nodep->varScopep());
        VarInfo& info = m_vars[var];
        if (m_comb) {
            if (nodep->access().isWriteOrRW()) addCombRef(m_combWrites, var, info.m_lastCombWrite);
            if (nodep->access().isReadOrRW()) addCombRef(m_combReads, var, info.m_lastCombRead);
            return;
        }
        if (info.m_accessor == NONE) info.m_accessor = processIndex();
        if (info.m_accessor != processIndex()) info.m_multiple = true;
        if (nodep->access().isWriteOrRW() && !m_inDly) info.m_blocking = true;
        if (nodep->access().isReadOrRW()) info.m_read = true;
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    explicit SplitSharedVisitor(AstNetlist* nodep) {
        iterateConst(nodep);
        markNonblocking();
        markBlocking();
    }

public:
    // Returns whether some variable is SPLIT_SHARED_WRITTEN
    static bool apply(AstNetlist* nodep) { return SplitSharedVisitor{nodep}.m_anyWritten; }
};

class SplitVisitor final : public VNVisitor {
    // Splitting a clocked block may add up to this many copies of 'if's per statement
    static constexpr size_t SPLIT_MAX_IF_COPIES = 4;

    // NODE STATE - Only under AstAlways
    // AstVarScope::user1p  -> SplitVarStdVertex*: Regular program-flow variable vertex
    // AstVarScope::user2p  -> SplitVarPostVertex*: NBA written delayed variable vertex
    // Ast{StmtIsh}::user1p -> SplitStmtVertex*

    // NODE STATE
    // AstAlways::user3     -> bool: Block created by splitting, needs no further splitting
    // AstVarScope::user4   -> int: Set of SplitShared, see SplitSharedVisitor
    const VNUser3InUse m_inuser3;
    const VNUser4InUse m_inuser4;

    // STATE
    V3Graph* m_graphp = nullptr;  // Dependency graph to analyze statement connectivity
    std::vector<SplitStmtVertex*> m_stmtStackps;  // Current statements being tracked
    std::vector<SplitStmtVertex*> m_nonIfStackps;  // m_stmtStackps without the 'if's
    SplitImpureVertex* m_impureVtxp = nullptr;  // Vertex connecting impure statements
    SplitSharedVertex* m_sharedVtxp = nullptr;  // Vertex connecting accesses of m_shared
    const char* m_noSplitWhy = nullptr;  // Reason current block cannot be split
    bool m_inDly = false;  // Inside AstAssignDly Lhs
    const AstIf* m_currIfp = nullptr;  // The AstIf whose condition is currently visited
    // The variables a fire of each event variable reads, see V3Sched::eventIffReads
    const std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>> m_eventIffReads;
    const bool m_anyShared;  // Some variable is SPLIT_SHARED_WRITTEN
    bool m_keepShared = false;  // Current block accesses one that is SPLIT_SHARED_WRITTEN
    bool m_clocked = false;  // Under a clocked AstActive
    uint32_t m_lastSplitId = 0;  // The last AstAlways::splitId() given
    // Nonblocking assignments in the block with an intra-assignment timing control
    std::vector<AstAssignDly*> m_delayedNbaps;
    VDouble0 m_statSplits;  // Statistic tracking
    VDouble0 m_statDeclined;  // Statistic tracking

    // METHODS
    void addEdge(V3GraphVertex* fromp, V3GraphVertex* top) {
        new V3GraphEdge{m_graphp, fromp, top, 1};
    }

    // Regular (non-blocking) read of 'vscp': Need to maintain program-flow order
    void addReadEdges(AstVarScope* vscp) {
        if (!vscp->user1p()) vscp->user1p(new SplitVarStdVertex{m_graphp, vscp});
        SplitVarStdVertex* const vstdp = vscp->user1u().to<SplitVarStdVertex*>();
        // An if statement only depends on refs in its own condition (not
        // those in its branches). Other statements depend on all refs under them.
        if (m_currIfp && m_currIfp->user1p()) {
            addEdge(m_currIfp->user1u().to<SplitStmtVertex*>(), vstdp);
        }
        for (SplitStmtVertex* const vtxp : m_nonIfStackps) addEdge(vtxp, vstdp);
    }

    // Iterate the given list of statements, building the dependency graph
    void scanBlock(AstNode* stmtsp) {
        if (m_noSplitWhy) return;
        for (AstNode* const stmtp : VNList<AstNode>{stmtsp}) {
            // Skip comments. They have no dependencies at all, so would always
            // form an independent component, and hence a split block, of their
            // own, which would be subsequently deleted as it does nothing.
            if (VN_IS(stmtp, Comment)) continue;
            UASSERT_OBJ(!stmtp->user1p(), stmtp, "user1p should not be set");
            SplitStmtVertex* const parentp
                = m_stmtStackps.empty() ? nullptr : m_stmtStackps.back();
            SplitStmtVertex* const vtxp = new SplitStmtVertex{m_graphp, stmtp, parentp};
            stmtp->user1p(vtxp);
            const bool isIf = VN_IS(stmtp, If);
            m_stmtStackps.push_back(vtxp);
            if (!isIf) m_nonIfStackps.push_back(vtxp);
            iterate(stmtp);
            if (!isIf) m_nonIfStackps.pop_back();
            m_stmtStackps.pop_back();
            if (vtxp->writes() && parentp) parentp->setWrites();
        }
    }

    // Remove unnecessary edges, then color to find weakly connected components
    uint32_t colorAlwaysGraph() {
        if (dumpGraphLevel() >= 9) m_graphp->dumpDotFilePrefixed("splitg_built", false);

        // Prune duplicate edges. Not necessary for correctness, but simplifies dumps.
        m_graphp->removeRedundantEdgesMax(&V3GraphEdge::followAlwaysTrue);
        if (dumpGraphLevel() >= 9) m_graphp->dumpDotFilePrefixed("splitg_nodup", false);

        // Remove variable vertices that are not written in the block.
        // These are input-only to the block, so carry no dependency.
        for (V3GraphVertex* const vtxp : m_graphp->vertices().unlinkable()) {
            SplitVarStdVertex* const vstdp = vtxp->cast<SplitVarStdVertex>();
            if (!vstdp || !vstdp->outEmpty()) continue;
            UINFOTREE(9, vstdp->nodep(), "", "Will remove deps on block input var:");
            vstdp->nodep()->user1p(nullptr);  // Don't leave a dangling pointer behind
            VL_DO_DANGLING(vstdp->unlinkDelete(m_graphp), vstdp);
        }
        if (dumpGraphLevel() >= 9) m_graphp->dumpDotFilePrefixed("splitg_noinputs", false);

        // An 'if' has out edges only for what its own condition reads. If
        // after the pruning of block inputs above, an 'if' has no remaining
        // out edges (dependencies of its condition), then it constrains
        // nothing. If so, then remove the 'if' statement vertex, so
        // its contents can split apart, each part taking a copy of the
        // condition.  This is what allows splitting within an if/else at all,
        // and is what breaks up the reset tree in the example at the top of
        // this file. Each statement that writes is then connected to its
        // nearest kept enclosing statement, so a kept 'if' holds its whole
        // body together. Vertices were created parents first, so the parent
        // of each vertex is already decided when it is reached.
        std::vector<SplitStmtVertex*> removedps;
        for (V3GraphVertex& vtx : m_graphp->vertices()) {
            SplitStmtVertex* const stmtVtxp = vtx.cast<SplitStmtVertex>();
            if (!stmtVtxp) continue;
            SplitStmtVertex* const parentp = stmtVtxp->parentp();
            SplitStmtVertex* const keptParentp = parentp ? parentp->keptp() : nullptr;
            // Can't remove if dependent on a variable written in the block
            if (VN_IS(stmtVtxp->nodep(), If) && stmtVtxp->outEmpty()) {
                // A condition writing a variable is impure, so has an edge to m_impureVtxp
                UASSERT_OBJ(stmtVtxp->inEmpty(), stmtVtxp->nodep(), "Pure condition writes");
                // Depends only on block inputs, so can be split. Remove the vertex.
                stmtVtxp->keptp(keptParentp);
                removedps.push_back(stmtVtxp);
                continue;
            }
            stmtVtxp->keptp(stmtVtxp);
            // An 'if' kept for the shared variables it reads might have nothing under it that
            // writes, and depend on nothing else in the block, so connect whatever is there
            if (keptParentp && (stmtVtxp->writes() || keptParentp->shared())) {
                addEdge(stmtVtxp, keptParentp);
            }
        }
        // This leaves m_parentp of their children dangling, it is not used after this
        for (SplitStmtVertex* const vtxp : removedps) {
            vtxp->nodep()->user1p(nullptr);
            vtxp->unlinkDelete(m_graphp);
        }
        if (dumpGraphLevel() >= 9) m_graphp->dumpDotFilePrefixed("splitg_nofreeifs", false);

        // Weak coloring to determine what must stay together in a single block
        const uint32_t numColors = m_graphp->weaklyConnected(&V3GraphEdge::followAlwaysTrue);
        if (dumpGraphLevel() >= 9) m_graphp->dumpDotFilePrefixed("splitg_colored", false);
        return numColors;
    }

    // Add the colors in 'otherColors' to 'colors', destroying 'otherColors'
    static void addColors(std::set<uint32_t>& colors, std::set<uint32_t>& otherColors) {
        // Inserting the smaller set into the larger, the total work is O(n * log(n)^2)
        if (colors.size() < otherColors.size()) std::swap(colors, otherColors);
        colors.insert(otherColors.begin(), otherColors.end());
    }

    // Return the colors the statements of the given list would be split into
    static std::set<uint32_t> splitColors(AstNode* stmtsp, size_t& stmts, size_t& ifCopies) {
        // Also counts the statements in 'stmts', and the copies of 'if's the
        // split would make in 'ifCopies'
        std::set<uint32_t> colors;
        for (AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
            if (VN_IS(stmtp, Comment)) continue;
            ++stmts;
            const SplitStmtVertex* const vtxp = stmtp->user1u().to<SplitStmtVertex*>();
            std::set<uint32_t> stmtColors;
            if (const AstIf* const ifp = VN_CAST(stmtp, If)) {
                stmtColors = splitColors(ifp->thensp(), stmts, ifCopies);
                std::set<uint32_t> elseColors = splitColors(ifp->elsesp(), stmts, ifCopies);
                addColors(stmtColors, elseColors);
                // The 'if' is copied for each color but one
                if (stmtColors.size() > 1) ifCopies += stmtColors.size() - 1;
                // An empty 'if' leaves its condition in the color of the 'if', see below
                if (stmtColors.empty() && vtxp) stmtColors.emplace(vtxp->color());
            } else {
                stmtColors.emplace(vtxp->color());
            }
            addColors(colors, stmtColors);
        }
        return colors;
    }

    // Take the statements of the given list, and return them distributed into one list per color.
    static std::map<uint32_t, AstNodeStmt*> splitStatements(AstNode* stmtsp) {
        std::map<uint32_t, AstNodeStmt*> result;
        for (AstNode* const stmtp : VNList<AstNode>{stmtsp}) {
            // Comments are dropped if the block is split
            if (VN_IS(stmtp, Comment)) continue;

            // Pick up the statement vertex, which might be nullptr after pruning during analysis
            const SplitStmtVertex* const vtxp = stmtp->user1u().to<SplitStmtVertex*>();

            // If statements are duplicated for each split branch
            if (AstIf* const ifp = VN_CAST(stmtp, If)) {
                // The then and else statements of each color
                std::map<uint32_t, std::pair<AstNodeStmt*, AstNodeStmt*>> branches;
                for (const auto& item : splitStatements(ifp->thensp())) {
                    branches[item.first].first = item.second;
                }
                for (const auto& item : splitStatements(ifp->elsesp())) {
                    branches[item.first].second = item.second;
                }
                FileLine* const flp = ifp->fileline();
                // Rebuild the 'if' for each color present in either branch
                for (const auto& item : branches) {
                    const uint32_t color = item.first;
                    // The condition is cloned for each color. An impure condition
                    // keeps the 'if' and all it holds in one component, so just once.
                    AstIf* const clonep = new AstIf{flp, ifp->condp()->cloneTree(true),
                                                    item.second.first, item.second.second};
                    // Preserve all attributes, e.g. the branch prediction (assertions
                    // mark their failure branch unlikely), and pragmas from unique if's
                    clonep->cloneAttr(ifp);
                    result[color] = AstNode::addNext(result[color], clonep);
                }
                // There is nothing under the 'if' to guard. If its vertex was
                // removed as having no dependencies at all, then its
                // condition reads only block inputs and is pure, so the whole
                // 'if' can go. Otherwise the condition might have a side
                // effect, so keep just the condition, evaluated as a
                // statement, under the color of the 'if' itself.
                if (branches.empty() && vtxp) {
                    const uint32_t color = vtxp->color();
                    AstNodeExpr* const condp = ifp->condp();
                    condp->unlinkFrBack();
                    result[color] = AstNode::addNext(result[color], new AstStmtExpr{flp, condp});
                }
                continue;
            }

            // Move the leaf into its color's list
            const uint32_t color = vtxp->color();
            result[color]
                = AstNode::addNext(result[color], VN_AS(stmtp, NodeStmt)->unlinkFrBack());
        }
        return result;
    }

    // Whether the block reads the state of an internal variable whose writes scheduling ignores
    // (see V3Sched::util::computeImplicitSensitivities)
    static bool readsInternalState(const AstAlways* nodep) {
        return nodep->exists([](const AstNodeVarRef* refp) {
            const AstVar* const varp = refp->varp();
            return refp->access().isReadOrRW() && varp->isInternal() && varp->ignoreSchedWrite()
                   && !VN_IS(varp->dtypep()->skipRefp(), CDType);
        });
    }

    // Whether the block reads or writes a variable that clocked logic writes with a blocking
    // assignment, and other processes access
    bool accessesShared(const AstAlways* nodep) const {
        if (!m_anyShared) return false;
        return nodep->exists([&](const AstVarRef* refp) {  //
            return refp->varScopep()->user4() & SPLIT_SHARED_WRITTEN;
        });
    }

    // VISITORS
    void visit(AstAlways* nodep) override {
        // Skip blocks created below
        if (nodep->user3()) return;
        // An always_comb reading such state runs on changes of the rest of what it reads (see
        // V3Sched), so a part without such reads must not be split off
        if (nodep->userComb() && readsInternalState(nodep)) return;

        UASSERT_OBJ(!m_graphp, nodep, "AstAlways should not nest");
        // Not nested, as asserted above, so nothing to restore
        m_delayedNbaps.clear();
        VL_RESTORER(m_graphp);
        VL_RESTORER(m_impureVtxp);
        VL_RESTORER(m_sharedVtxp);
        VL_RESTORER(m_noSplitWhy);
        VL_RESTORER(m_inDly);
        V3Graph graph;
        m_graphp = &graph;
        m_impureVtxp = nullptr;
        m_sharedVtxp = nullptr;
        m_keepShared = m_clocked && accessesShared(nodep);
        m_noSplitWhy = nullptr;
        m_inDly = false;
        UASSERT_OBJ(m_stmtStackps.empty(), nodep, "Statement stack not empty");

        // Build the graph
        const VNUser1InUse user1InUse;
        const VNUser2InUse user2InUse;
        scanBlock(nodep->stmtsp());

        // We might have to give up
        if (m_noSplitWhy) {
            UINFO(9, "  NoSplitBlock because " << m_noSplitWhy);
            return;
        }

        // Color the graph to identify separable statements
        const uint32_t numColors = colorAlwaysGraph();
        // If the whole block is one component (or empty), then nothing to split
        if (numColors <= 1) return;

        UINFO(6, "  splitting always " << nodep);

        // Copying the 'if's for each color can be quadratic, e.g. for a long
        // if/else chain with a different variable written under each 'if',
        // which is what V3Case makes of a register write decoder. Do not split
        // a clocked block if that makes too many copies. A combinational block
        // is always split, as that can be needed to avoid a combinational loop.
        if (m_clocked) {
            size_t stmts = 0;
            size_t ifCopies = 0;
            splitColors(nodep->stmtsp(), stmts, ifCopies);
            if (ifCopies > SPLIT_MAX_IF_COPIES * stmts) {
                UINFO(6, "  NoSplitBlock because too many copies " << nodep);
                ++m_statDeclined;
                return;
            }
        }

        // Count the number of new blocks inserted into the Ast: '1 -> n' split, so 'n - 1' extra
        m_statSplits += numColors - 1;

        // Unpick the statements out of the original block, into one list per color
        const std::map<uint32_t, AstNodeStmt*> lists = splitStatements(nodep->stmtsp());
        UASSERT_OBJ(lists.size() == numColors, nodep, "Inconsistent split");

        // Whatever 'splitStatements' did not take, (comments, empty ifs) is not needed any more
        if (AstNode* const restp = nodep->stmtsp()) {
            VL_DO_DANGLING(restp->unlinkFrBackWithNext()->deleteTree(), restp);
        }

        // The parts must run in one scheduling region, see V3SchedPartition. This includes those
        // an earlier run of this pass made of the same block.
        if (m_clocked && !nodep->splitId()) nodep->splitId(++m_lastSplitId);

        // Every color has a statement in it. Reuse the original block for the
        // first color, and add a new block after it for each of the rest.
        nodep->addStmtsp(lists.begin()->second);
        // Their processes split, their timing controls keep them suspendable (V3Timing), as
        // otherwise the parts would run in the order of their scheduling regions, rather than as
        // written, around what the assignments evaluate when they execute
        for (AstAssignDly* const dlyp : m_delayedNbaps) dlyp->keepsSuspendable(true);
        AstNode* lastp = nodep;
        FileLine* const flp = nodep->fileline();
        const VAlwaysKwd kwd = nodep->keyword();
        for (auto it = std::next(lists.begin()); it != lists.end(); ++it) {
            AstAlways* const newp = new AstAlways{flp, kwd, nullptr, it->second};
            newp->userComb(nodep->userComb());
            newp->splitId(nodep->splitId());
            newp->user3(1);  // Do not split again
            lastp->addNextHere(newp);
            lastp = newp;
        }
    }

    void visit(AstActive* nodep) override {
        VL_RESTORER(m_clocked);
        m_clocked = nodep->hasClocked();
        iterateChildren(nodep);
    }

    void visit(AstIf* nodep) override {
        if (!m_graphp || m_noSplitWhy) return;
        {
            VL_RESTORER(m_currIfp);
            m_currIfp = nodep;
            iterateAndNextNull(nodep->condp());
        }
        scanBlock(nodep->thensp());
        scanBlock(nodep->elsesp());
    }

    void visit(AstExprStmt* nodep) override {
        if (!m_graphp || m_noSplitWhy) return;
        VL_RESTORER(m_inDly);
        m_inDly = false;
        iterateChildren(nodep);
    }

    void visit(AstAssignDly* nodep) override {
        if (!m_graphp || m_noSplitWhy) return;
        if (nodep->timingControlp()) m_delayedNbaps.push_back(nodep);
        // An intra-assignment timing control does not block, but it reads variables when the NBA
        // executes, like the value
        if (AstNode* const controlp = nodep->timingControlp()) iterateChildren(controlp);
        iterate(nodep->rhsp());
        VL_RESTORER(m_inDly);
        m_inDly = true;
        iterate(nodep->lhsp());
    }

    void visit(AstMemberRef* nodep) override {
        // A variable selected through a handle can be the same as one accessed otherwise, which
        // is not known here, so the accesses must be kept in order
        if (m_graphp) m_noSplitWhy = "Handle";
        visit(static_cast<AstNode*>(nodep));
    }

    void visit(AstJumpGo*) override {
        if (!m_graphp || m_noSplitWhy) return;
        m_noSplitWhy = "JumpGo";
    }

    void visit(AstNodeCCall*) override {
        if (!m_graphp || m_noSplitWhy) return;
        m_noSplitWhy = "CCall";
    }

    void visit(AstFireEvent* nodep) override {
        if (!m_graphp || m_noSplitWhy) return;
        // A fire latches the 'iff' conditions of the triggers on its event, so reads their
        // variables
        if (const AstVarRef* const refp = VN_CAST(nodep->operandp(), VarRef)) {
            const auto it = m_eventIffReads.find(refp->varScopep());
            if (it != m_eventIffReads.end()) {
                for (AstVarScope* const vscp : it->second) addReadEdges(vscp);
            }
        }
        visit(static_cast<AstNode*>(nodep));
    }

    void visit(AstVarRef* nodep) override {
        if (!m_graphp || m_noSplitWhy) return;
        UASSERT_OBJ(!m_stmtStackps.empty(), nodep, "Not under a statement");

        // Constant lookups can be ignored
        if (nodep->varp()->isConst()) return;

        AstVarScope* const vscp = nodep->varScopep();

        // Keep the accesses of what other processes write or read immediately together, and the
        // nonblocking assignments of what others also assign so. If it is the condition of an
        // 'if' that reads it, that holds for all of the 'if'.
        const bool nonblocking = m_inDly && nodep->access().isWriteOnly();
        if (nonblocking ? (m_clocked && (vscp->user4() & SPLIT_SHARED_NONBLOCKING))
                        : (m_keepShared
                           && (vscp->user4() & (SPLIT_SHARED_WRITTEN | SPLIT_SHARED_COMPUTED)))) {
            if (!m_sharedVtxp) m_sharedVtxp = new SplitSharedVertex{m_graphp, nodep};
            SplitStmtVertex* const vtxp = m_currIfp && m_currIfp->user1p()
                                              ? m_currIfp->user1u().to<SplitStmtVertex*>()
                                              : m_stmtStackps.back();
            vtxp->setShared();
            addEdge(vtxp, m_sharedVtxp);
        }

        // SPEEDUP: We add duplicate edges, that should be fixed
        if (m_inDly && nodep->access().isWriteOrRW()) {
            // Delayed variable: is different from non-delayed variable, writes to it
            // are not observable while executing this block (NBA not yet committed),
            // so add only a write edge to a separate 'post' vertex.
            if (!vscp->user2p()) vscp->user2p(new SplitVarPostVertex{m_graphp, vscp});
            SplitVarPostVertex* const vpostp = vscp->user2u().to<SplitVarPostVertex*>();
            addEdge(vpostp, m_stmtStackps.back());
            m_stmtStackps.back()->setWrites();
        } else if (nodep->access().isWriteOrRW()) {
            // Regular (non-blocking) write: Need to maintain program-flow order
            if (!vscp->user1p()) vscp->user1p(new SplitVarStdVertex{m_graphp, vscp});
            SplitVarStdVertex* const vstdp = vscp->user1u().to<SplitVarStdVertex*>();
            addEdge(vstdp, m_stmtStackps.back());
            m_stmtStackps.back()->setWrites();
        } else {
            addReadEdges(vscp);
        }
    }

    void visit(AstNode* nodep) override {
        // Outside AstAlways, just descend
        if (!m_graphp) {
            iterateChildren(nodep);
            return;
        }
        // Early exit if decided not to split
        if (m_noSplitWhy) return;

        UASSERT_OBJ(!m_stmtStackps.empty(), nodep, "Not under a statement");

        // Timing control prevents splitting
        if (nodep->isTimingControl()) {
            m_noSplitWhy = "TimingControl";
            return;
        }

        // All impure statements must be grouped together.
        if (!nodep->isPure()) {
            if (!m_impureVtxp) m_impureVtxp = new SplitImpureVertex{m_graphp, nodep};
            // One edge is enough to find the weakly connected components, but
            // it must point at the impure vertex, so it is an out edge (input
            // dependency) of any enclosing 'if' to prevent pruning. A statement
            // that has one already is enclosed by statements that have one.
            for (SplitStmtVertex* vtxp = m_stmtStackps.back(); vtxp && !vtxp->impure();
                 vtxp = vtxp->parentp()) {
                vtxp->setImpure();
                addEdge(vtxp, m_impureVtxp);
            }
        }

        iterateChildren(nodep);
    }

    // CONSTRUCTORS
    explicit SplitVisitor(AstNetlist* nodep)
        : m_eventIffReads{V3Sched::eventIffReads(nodep)}
        , m_anyShared{SplitSharedVisitor::apply(nodep)} {
        // Do not give one that an earlier run of this pass gave
        nodep->foreach([this](const AstAlways* alwaysp) {
            m_lastSplitId = std::max(m_lastSplitId, alwaysp->splitId());
        });
        iterate(nodep);
    }
    ~SplitVisitor() override {
        V3Stats::addStat(
            V3Statistic{"*", "Optimizations, Split always", m_statSplits, 0, true, false});
        V3Stats::addStat("Optimizations, Split always declined as too large", m_statDeclined);
    }
    VL_UNCOPYABLE(SplitVisitor);

public:
    static void apply(AstNetlist* nodep) { SplitVisitor{nodep}; }
};

//######################################################################
// Split class functions

void V3Split::splitAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    SplitVisitor::apply(nodep);
    V3Global::dumpCheckGlobalTree("split", 0, dumpTreeEitherLevel() >= 3);
}
