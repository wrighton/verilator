// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Block code ordering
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
//  Initial graph dependency builder for ordering
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3CallTargets.h"
#include "V3Control.h"
#include "V3Graph.h"
#include "V3OrderGraph.h"
#include "V3OrderInternal.h"
#include "V3Sched.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Order information stored under each AstNode::user1p()...

class OrderUser final {
    // Stored in AstVarScope::user1p, a list of all the various vertices
    // that can exist for one given scoped variable
public:
    // TYPES
    enum class VarVertexType : uint8_t {  // Types of vertices we can create
        STD = 0,
        PRE = 1,
        PORD = 2,
        POST = 3
    };

private:
    // Vertex of each type (if non-nullptr)
    std::array<OrderVarVertex*, static_cast<size_t>(VarVertexType::POST) + 1> m_vertexps;

public:
    // METHODS
    OrderVarVertex* getVarVertex(OrderGraph* graphp, AstVarScope* varscp, VarVertexType type) {
        const unsigned idx = static_cast<unsigned>(type);
        OrderVarVertex* vertexp = m_vertexps[idx];
        if (!vertexp) {
            switch (type) {
            case VarVertexType::STD: vertexp = new OrderVarStdVertex{graphp, varscp}; break;
            case VarVertexType::PRE: vertexp = new OrderVarPreVertex{graphp, varscp}; break;
            case VarVertexType::PORD: vertexp = new OrderVarPordVertex{graphp, varscp}; break;
            case VarVertexType::POST: vertexp = new OrderVarPostVertex{graphp, varscp}; break;
            }
            m_vertexps[idx] = vertexp;
        }
        return vertexp;
    }
    // The vertex of the given type, nullptr if not created
    OrderVarVertex* findVarVertex(VarVertexType type) const {
        OrderVarVertex* const vertexp = m_vertexps[static_cast<unsigned>(type)];
        return vertexp;
    }

    // CONSTRUCTORS
    OrderUser() { m_vertexps.fill(nullptr); }
    ~OrderUser() = default;
};

//######################################################################
// OrderBuildVisitor builds the ordering graph of the entire netlist, and
// removes any nodes that are no longer required once the graph is built

class OrderGraphBuilder final : public VNVisitorConst {
    // TYPES
    enum VarUsage : uint8_t { VU_CON = 0x1, VU_GEN = 0x2 };
    enum VarAccess : uint8_t { VA_READ = 0x1, VA_WRITE = 0x2 };
    using VarVertexType = OrderUser::VarVertexType;

    // NODE STATE
    //  AstVarScope::user1    -> OrderUser instance for variable (via m_orderUser)
    //  AstVarScope::user2    -> VarUsage within logic blocks
    //  AstVarScope::user4    -> VarAccess within logic blocks
    const VNUser1InUse user1InUse;
    const VNUser2InUse user2InUse;
    const VNUser4InUse user4InUse;
    VNUser1Allocator<AstVarScope, OrderUser> m_orderUser;

    // STATE
    OrderGraph* const m_graphp;  // The ordering graph built by this visitor
    OrderLogicVertex* m_logicVxp = nullptr;  // Current logic block being analyzed
    std::vector<AstVarScope*> m_accessedVscps;  // Variables accessed by the current logic block

    // The process being analyzed
    const V3Sched::Process* m_processp = nullptr;
    // Sensitivity list for clocked logic, nullptr for combinational and hybrid logic
    const OrderDomain* m_domainp = nullptr;
    // Sensitivity list for hybrid logic, nullptr for everything else
    const OrderDomain* m_hybridp = nullptr;

    bool m_inClocked = false;  // Processing clocked logic
    bool m_logicAssertCtl = false;  // The current logic has an assertion control
    bool m_logicAssertNote = false;  // The current logic makes an assertion action pending
    std::vector<OrderLogicVertex*> m_assertCtlVxps;  // Logic with an assertion control
    std::vector<OrderLogicVertex*> m_assertNoteVxps;  // Logic making an action pending
    bool m_inPre = false;  // Underneath AlwaysPre
    bool m_inPost = false;  // Underneath AstAlwaysPost
    const bool m_parallel;  // Ordering for multi-threaded execution (record variable accesses)

    // What covergroup reference formal arguments are bound to at construction
    const V3Sched::CovergroupRefBindings& m_cgRefBindings;
    // Bindings reachable from the covergroup sample() being walked, nullptr when not in one
    const V3Sched::CovergroupRefBindings::Bindings* m_cgRefBoundps = nullptr;
    // What logic may read through virtual interfaces
    const V3Sched::VirtIfaceReads& m_vifReads;
    // The barrier vertex of each set of VarScopes reads through virtual interfaces may read
    std::unordered_map<size_t, OrderVarVertex*> m_vifBarrierps;
    // The same, in order of creation
    std::vector<std::pair<size_t, OrderVarVertex*>> m_vifBarriers;
    // Combinational logic reading through virtual interfaces, with each set it may read
    std::vector<std::pair<OrderLogicVertex*, size_t>> m_vifCombReads;
    // The sets of VarScopes already accounted as read by the current logic
    std::unordered_set<size_t> m_logicVifSets;

    // The barrier vertices of each set of variables that logic accesses indirectly (see
    // V3Sched::util::findCalleeAccesses), for clocked and for combinational logic
    struct IndirectBarrier final {
        std::shared_ptr<const V3Sched::VarScopes> m_vscpsp;  // The variables
        OrderVarVertex* m_vtxp;  // The barrier vertex
    };
    std::array<std::unordered_map<const V3Sched::VarScopes*, OrderVarVertex*>, 2>
        m_indirectBarrierps;
    std::array<std::vector<IndirectBarrier>, 2> m_indirectBarriers;  // In order of creation
    // Clocked logic and a variable it writes by blocking assignment
    std::vector<std::pair<OrderLogicVertex*, AstVarScope*>> m_clockedWrites;
    // Variable -> The commits of nonblocking assignments to it, see commitsOf()
    std::unordered_map<const AstVarScope*, std::vector<OrderLogicVertex*>> m_commitps;

    std::unique_ptr<V3CallTargets> m_callTargetsp;  // Functions each call may call
    std::unordered_map<const AstCFunc*, bool> m_usesC;  // Whether a function may run user C code

    // METHODS

    static bool inLibrary(const AstScope* scopep) {
        return scopep && scopep->modp()->verilatorLib();
    }
    // Whether 'nodep' may run user C code, not only evaluate a library
    bool usesC(const AstNode* nodep) {
        return nodep->exists([&](const AstNode* np) {
            if (VN_IS(np, CStmtUser) || VN_IS(np, CExprUser)) {
                // The methods of the std package only change their own state
                return np->fileline()->filename() != V3Options::getStdPackagePath();
            }
            const AstNodeCCall* const callp = VN_CAST(np, NodeCCall);
            if (!callp) return false;
            for (const AstCFunc* const funcp : m_callTargetsp->getTargets(callp)) {
                if (funcp->dpiImportWrapper()) {
                    if (!funcp->dpiPure() && !inLibrary(funcp->scopep())) return true;
                    continue;
                }
                // A recursive call adds nothing to what the function does itself
                const auto pair = m_usesC.emplace(funcp, false);
                if (pair.second && usesC(funcp)) m_usesC[funcp] = true;
                if (m_usesC[funcp]) return true;
            }
            return false;
        });
    }
    // The vertices of the variables written by the logic 'startsHere' holds for, and of the
    // combinational logic these trigger and the variables that writes, transitively
    template <typename T_Callable>
    std::unordered_set<const V3GraphVertex*> triggeredBy(T_Callable&& startsHere) {
        std::unordered_set<const V3GraphVertex*> triggered;
        std::vector<const V3GraphVertex*> stack;
        for (const V3GraphVertex& vtx : m_graphp->vertices()) {
            const OrderLogicVertex* const logicp = vtx.cast<OrderLogicVertex>();
            if (logicp && startsHere(logicp)) stack.push_back(logicp);
        }
        while (!stack.empty()) {
            const V3GraphVertex* const vtxp = stack.back();
            stack.pop_back();
            for (const V3GraphEdge& edge : vtxp->outEdges()) {
                const V3GraphVertex* const top = edge.top();
                const OrderLogicVertex* const logicp = top->cast<OrderLogicVertex>();
                if (logicp ? !logicp->comb() : !top->is<OrderVarStdVertex>()) continue;
                if (triggered.insert(top).second) stack.push_back(top);
            }
        }
        return triggered;
    }
    static bool isPost(const OrderLogicVertex* logicp) {
        return VN_IS(logicp->nodep(), AlwaysPost);
    }
    // Order 'fromps' before 'tops' through one vertex, so with edges linear in their number, and
    // without ordering either among themselves
    void connectBarrier(const std::vector<OrderLogicVertex*>& fromps,
                        const std::vector<OrderLogicVertex*>& tops, AstVarScope* vscp) {
        if (fromps.empty() || tops.empty()) return;
        OrderVarVertex* const barrierp = new OrderVarBarrierVertex{m_graphp, vscp};
        for (OrderLogicVertex* const logicp : fromps) {
            m_graphp->addSoftEdge(logicp, barrierp, WEIGHT_NORMAL);
        }
        for (OrderLogicVertex* const logicp : tops) {
            m_graphp->addSoftEdge(barrierp, logicp, WEIGHT_NORMAL);
        }
        V3Stats::addStatSum("Scheduling, library C state ordering edges",
                            fromps.size() + tops.size());
    }
    // A library (see V3ProtectLib), as a hierarchical block, and the design using it can access
    // the same C state, through DPI imports, $c, or public variables. IEEE 1800-2023 4.4.2 decides
    // some of these orders:
    // - Clocked logic runs in the Active region, before what the nonblocking assignments of the
    //   library, or to its inputs, trigger, so runs before the library. Against what the library
    //   does at the edge itself either order is allowed.
    // - Combinational logic only nonblocking assignments trigger runs after what the library does
    //   at the edge, so after its evaluation for the clocks. Against what the nonblocking
    //   assignments of the library trigger either order is allowed. Not if the library has later
    //   effects, or its effects are not known, as those could need the other order.
    // The effects recorded for a library tell neither what it does at the edge from what it does
    // later, so libraries are not ordered against each other, nor files from other output, which
    // is not ordered.
    void connectLibraryStateBarriers(AstVarScope* vscp) {
        std::vector<OrderLogicVertex*> libps;  // Evaluate a library that may access C state
        std::vector<OrderLogicVertex*> clockLibps;  // Those for its clocks, with nothing later
        std::vector<OrderLogicVertex*> logicps;  // Logic of the design
        for (V3GraphVertex& vtx : m_graphp->vertices()) {
            OrderLogicVertex* const logicp = vtx.cast<OrderLogicVertex>();
            if (!logicp) continue;
            if (!inLibrary(logicp->scopep())) {
                logicps.push_back(logicp);
                continue;
            }
            if (!logicp->nodep()->exists([](const AstNodeCCall* callp) {
                    return callp->funcp()->dpiImportWrapper();
                })) {
                continue;
            }
            const uint8_t effects = V3Control::getVerilatorLibEffects(logicp->scopep()->modp());
            const bool known = effects & V3Control::LIB_EFFECT_KNOWN;
            if (known
                && !(effects & (V3Control::LIB_EFFECT_FOREIGN | V3Control::LIB_EFFECT_PUBLIC))) {
                continue;
            }
            libps.push_back(logicp);
            if (logicp->domainp() && known && !(effects & V3Control::LIB_EFFECT_LATE)) {
                clockLibps.push_back(logicp);
            }
        }
        if (libps.empty()) return;
        m_callTargetsp = V3CallTargets::build();
        // Triggered by other than nonblocking assignments of the design
        const std::unordered_set<const V3GraphVertex*> otherTriggered
            = triggeredBy([](const OrderLogicVertex* logicp) {
                  return !isPost(logicp) && (!logicp->comb() || inLibrary(logicp->scopep()));
              });
        std::vector<OrderLogicVertex*> beforeps;
        std::vector<OrderLogicVertex*> afterps;
        for (OrderLogicVertex* const logicp : logicps) {
            if (logicp->hybridp() || !usesC(logicp->nodep())) continue;
            if (logicp->domainp()) {
                beforeps.push_back(logicp);
            } else if (!otherTriggered.count(logicp)) {
                afterps.push_back(logicp);
            }
        }
        connectBarrier(beforeps, libps, vscp);
        connectBarrier(clockLibps, afterps, vscp);
    }

    void iterateLogic(AstNodeProcedure* nodep) {
        UASSERT_OBJ(!m_logicVxp, nodep, "Should not nest");
        VL_RESTORER(m_logicAssertCtl);
        VL_RESTORER(m_logicAssertNote);
        m_logicAssertCtl = false;
        m_logicAssertNote = false;
        // Reset VarUsage and VarAccess
        AstNode::user2ClearTree();
        AstNode::user4ClearTree();
        m_logicVifSets.clear();
        // Create LogicVertex for this logic node
        m_logicVxp
            = new OrderLogicVertex{m_graphp, m_processp->m_scopep, m_domainp, m_hybridp, nodep};
        // Gather variable dependencies based on usage
        iterateChildrenConst(nodep);
        accountIndirectAccesses();
        if (m_parallel) {
            // Emit one access record for each variable this logic block accessed
            for (AstVarScope* const vscp : m_accessedVscps) {
                const int recorded = vscp->user4();
                const VAccess access = recorded == (VA_READ | VA_WRITE) ? VAccess::READWRITE
                                       : recorded == VA_WRITE           ? VAccess::WRITE
                                                                        : VAccess::READ;
                m_logicVxp->addVarAccess(vscp, access);
            }
            m_accessedVscps.clear();
        }
        if (m_logicAssertCtl) m_assertCtlVxps.push_back(m_logicVxp);
        if (m_logicAssertNote) m_assertNoteVxps.push_back(m_logicVxp);
        // Finished with this logic
        m_logicVxp = nullptr;
    }
    // The assertion controls, as $assertkill, run in the Active region, before the Observed
    // region evaluating the concurrent assertions of the same time step (IEEE 1800-2023 4.4.2,
    // 20.11), which here evaluate in their processes, so order those controlling assertions
    // before those making their actions pending, through one vertex
    void connectAssertCtlBarrier(AstVarScope* vscp) {
        if (m_assertCtlVxps.empty() || m_assertNoteVxps.empty()) return;
        OrderVarVertex* const barrierp = new OrderVarBarrierVertex{m_graphp, vscp};
        std::unordered_set<const OrderLogicVertex*> ctlps;
        for (OrderLogicVertex* const logicp : m_assertCtlVxps) {
            ctlps.emplace(logicp);
            m_graphp->addSoftEdge(logicp, barrierp, WEIGHT_NORMAL);
        }
        for (OrderLogicVertex* const logicp : m_assertNoteVxps) {
            if (!ctlps.count(logicp)) m_graphp->addSoftEdge(barrierp, logicp, WEIGHT_NORMAL);
        }
        V3Stats::addStatSum("Scheduling, assertion control ordering edges",
                            m_assertCtlVxps.size() + m_assertNoteVxps.size());
    }
    void visit(AstCStmt* nodep) override {
        if (nodep->stmtType() == VCStmtType::ASSERT_CTL) m_logicAssertCtl = true;
        if (nodep->stmtType() == VCStmtType::ASSERT_ACTION_NOTE) m_logicAssertNote = true;
        iterateChildrenConst(nodep);
    }

    OrderVarVertex* getVarVertex(AstVarScope* varscp, VarVertexType type) {
        return m_orderUser(varscp).getVarVertex(m_graphp, varscp, type);
    }

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        // As we explicitly not visit (see ignored nodes below) any subtree that is not relevant
        // for ordering, we should be able to assert this:
        UASSERT_OBJ(m_logicVxp, nodep, "AstVarRef not under logic");
        AstVarScope* const varscp = nodep->varScopep();
        UASSERT_OBJ(varscp, nodep, "Var didn't get varscoped in V3Scope.cpp");
        // Reading a covergroup 'ref' formal reads whatever it was bound to at construction.
        // The formal itself is a pointer member fixed at construction, so it is not itself
        // interesting to ordering.
        const AstVar* const varp = nodep->varp();
        if (m_cgRefBoundps && varp->covergroupRefMember()) {
            // Covergroup params are considered const-ref
            UASSERT_OBJ(nodep->access().isReadOnly(), nodep, "covergroup ref argument is written");
            for (AstVarScope* const boundp : *m_cgRefBoundps) {
                accountVarAccess(boundp, VAccess::READ, nodep);
            }
        } else {
            accountVarAccess(varscp, nodep->access(), nodep);
        }
    }

    // A read through a virtual interface in clocked logic may read the member in any instance.
    // Like a direct read, it is ordered before the commit of nonblocking assignments to them,
    // through the barrier vertex of each member. A call points to the barriers of the members its
    // callee may read, transitively, so to as many as its inlined body would read.
    // One in combinational logic is ordered after the commit, see connectVirtIfaceCombReads.
    void accountVirtIfaceReads(const V3Sched::VirtIfaceReads::Sets& sets) {
        if (m_inPre || m_inPost) return;
        for (const size_t index : sets) {
            if (!m_logicVifSets.insert(index).second) continue;
            if (!m_inClocked) {
                m_vifCombReads.emplace_back(m_logicVxp, index);
                continue;
            }
            OrderVarVertex*& barrierp = m_vifBarrierps[index];
            if (!barrierp) {
                barrierp = new OrderVarBarrierVertex{m_graphp, m_vifReads.set(index).front()};
                m_vifBarriers.emplace_back(index, barrierp);
            }
            m_graphp->addHardEdge(m_logicVxp, barrierp, WEIGHT_POST);
        }
    }
    // Return the logic committing nonblocking assignments to the VarScopes of a set
    std::vector<OrderLogicVertex*> virtIfaceCommits(size_t index) {
        std::vector<OrderLogicVertex*> commitps;
        std::unordered_set<const OrderLogicVertex*> seenps;
        for (AstVarScope* const vscp : m_vifReads.set(index)) {
            const OrderVarVertex* const vtxp = m_orderUser(vscp).findVarVertex(VarVertexType::STD);
            if (!vtxp) continue;
            for (const V3GraphEdge& edge : vtxp->inEdges()) {
                OrderLogicVertex* const logicp = edge.fromp()->as<OrderLogicVertex>();
                if (isPost(logicp) && seenps.insert(logicp).second) commitps.push_back(logicp);
            }
        }
        return commitps;
    }
    // Order combinational logic reading members through virtual interfaces after the commits of
    // nonblocking assignments to them, as a direct read is. A change of a member makes that logic
    // run again, but there is none if it ran after a blocking assignment to the member and the
    // commit then restores the value from before that. Sets with the same commits, as one queue
    // has for many members, share a barrier vertex. One for each set would make the scheduler
    // group the readers by the member they read, which can be slower.
    void connectVirtIfaceCombReads() {
        std::unordered_map<size_t, OrderVarVertex*> setBarrierps;  // Null for a set with no commit
        std::map<std::vector<OrderLogicVertex*>, OrderVarVertex*> barrierps;  // By the commits
        size_t nEdges = 0;
        for (const auto& read : m_vifCombReads) {
            const size_t index = read.second;
            const auto pair = setBarrierps.emplace(index, nullptr);
            if (pair.second) {
                const std::vector<OrderLogicVertex*> commitps = virtIfaceCommits(index);
                if (commitps.empty()) continue;
                OrderVarVertex*& barrierp = barrierps[commitps];
                if (!barrierp) {
                    barrierp = new OrderVarBarrierVertex{m_graphp, m_vifReads.set(index).front()};
                    for (OrderLogicVertex* const logicp : commitps) {
                        m_graphp->addHardEdge(logicp, barrierp, WEIGHT_POST);
                    }
                    nEdges += commitps.size();
                }
                pair.first->second = barrierp;
            }
            if (!pair.first->second) continue;
            m_graphp->addHardEdge(pair.first->second, read.first, WEIGHT_POST);
            ++nEdges;
        }
        V3Stats::addStatSum("Scheduling, virtual interface read barriers", barrierps.size());
        V3Stats::addStatSum("Scheduling, virtual interface read barrier edges", nEdges);
    }
    // Point each barrier vertex to the logic the PRE and POST vertices of its members point to
    void connectVirtIfaceBarriers() {
        size_t nEdges = 0;
        for (const auto& pair : m_vifBarriers) {
            OrderVarVertex* const barrierp = pair.second;
            for (AstVarScope* const vscp : m_vifReads.set(pair.first)) {
                for (const VarVertexType type : {VarVertexType::PRE, VarVertexType::POST}) {
                    const OrderVarVertex* const vtxp = m_orderUser(vscp).findVarVertex(type);
                    if (!vtxp) continue;
                    for (const V3GraphEdge& edge : vtxp->outEdges()) {
                        OrderLogicVertex* const logicp = edge.top()->as<OrderLogicVertex>();
                        if (edge.cutable()) {
                            m_graphp->addSoftEdge(barrierp, logicp, edge.weight());
                        } else {
                            m_graphp->addHardEdge(barrierp, logicp, edge.weight());
                        }
                        ++nEdges;
                    }
                }
            }
            for (const V3GraphEdge& edge VL_ATTR_UNUSED : barrierp->inEdges()) ++nEdges;
        }
        V3Stats::addStatSum("Scheduling, virtual interface read barriers", m_vifBarriers.size());
        V3Stats::addStatSum("Scheduling, virtual interface read barrier edges", nEdges);
    }
    // Clocked logic accessing a variable, in a function it calls or through a class handle, is
    // ordered before the commit of nonblocking assignments to it, as one accessing it directly is:
    // it reads the value from before, and the commit overwrites what it assigns (IEEE 1800-2023
    // 4.4.2, 4.9.4). Combinational logic is ordered after the commit, as for virtual interfaces.
    // One barrier vertex for each set of variables makes the edges linear in the accesses.
    void accountIndirectAccesses() {
        if (m_inPre || m_inPost) return;
        for (const std::shared_ptr<const V3Sched::VarScopes>& vscpsp :
             m_processp->m_indirectAccesses) {
            OrderVarVertex*& barrierp = m_indirectBarrierps[m_inClocked][vscpsp.get()];
            if (!barrierp) {
                barrierp = new OrderVarBarrierVertex{m_graphp, vscpsp->front()};
                m_indirectBarriers[m_inClocked].push_back({vscpsp, barrierp});
            }
            if (m_inClocked) {
                m_graphp->addHardEdge(m_logicVxp, barrierp, WEIGHT_POST);
            } else {
                m_graphp->addSoftEdge(barrierp, m_logicVxp, WEIGHT_POST);
            }
        }
    }
    // The commits of nonblocking assignments to the variable. Found once, as many processes may
    // write the same variable.
    const std::vector<OrderLogicVertex*>& commitsOf(AstVarScope* vscp) {
        const auto pair = m_commitps.emplace(vscp, std::vector<OrderLogicVertex*>{});
        std::vector<OrderLogicVertex*>& commitps = pair.first->second;
        if (!pair.second) return commitps;
        if (const OrderVarVertex* const vtxp
            = m_orderUser(vscp).findVarVertex(VarVertexType::STD)) {
            for (const V3GraphEdge& edge : vtxp->inEdges()) {
                OrderLogicVertex* const logicp = edge.fromp()->as<OrderLogicVertex>();
                if (VN_IS(logicp->nodep(), AlwaysPost)) commitps.push_back(logicp);
            }
        }
        return commitps;
    }
    void connectIndirectBarriers() {
        size_t nEdges = 0;
        for (const IndirectBarrier& barrier : m_indirectBarriers[false]) {
            std::unordered_set<const OrderLogicVertex*> seenps;
            for (AstVarScope* const vscp : *barrier.m_vscpsp) {
                for (OrderLogicVertex* const logicp : commitsOf(vscp)) {
                    if (!seenps.insert(logicp).second) continue;
                    m_graphp->addSoftEdge(logicp, barrier.m_vtxp, WEIGHT_POST);
                    ++nEdges;
                }
            }
            for (const V3GraphEdge& edge VL_ATTR_UNUSED : barrier.m_vtxp->outEdges()) ++nEdges;
        }
        for (const IndirectBarrier& barrier : m_indirectBarriers[true]) {
            for (AstVarScope* const vscp : *barrier.m_vscpsp) {
                for (const VarVertexType type : {VarVertexType::PRE, VarVertexType::POST}) {
                    const OrderVarVertex* const vtxp = m_orderUser(vscp).findVarVertex(type);
                    if (!vtxp) continue;
                    for (const V3GraphEdge& edge : vtxp->outEdges()) {
                        OrderLogicVertex* const logicp = edge.top()->as<OrderLogicVertex>();
                        if (edge.cutable()) {
                            m_graphp->addSoftEdge(barrier.m_vtxp, logicp, edge.weight());
                        } else {
                            m_graphp->addHardEdge(barrier.m_vtxp, logicp, edge.weight());
                        }
                        ++nEdges;
                    }
                }
            }
            for (const V3GraphEdge& edge VL_ATTR_UNUSED : barrier.m_vtxp->inEdges()) ++nEdges;
        }
        // Likewise blocking assignments clocked logic makes itself, which the commit overwrites
        for (const auto& pair : m_clockedWrites) {
            if (commitsOf(pair.second).empty()) continue;
            m_graphp->addHardEdge(pair.first, getVarVertex(pair.second, VarVertexType::POST),
                                  WEIGHT_POST);
            ++nEdges;
        }
        V3Stats::addStatSum("Scheduling, indirect access barriers",
                            m_indirectBarriers[false].size() + m_indirectBarriers[true].size());
        V3Stats::addStatSum("Scheduling, indirect access barrier edges", nEdges);
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        if (nodep->access().isReadOrRW()) accountVirtIfaceReads(m_vifReads.forMemberRef(nodep));
    }

    // Record the raw access for the multi-threaded data hazard fixer
    void recordRawAccess(AstVarScope* varscp, const VAccess& access, AstNode* nodep) {
        if (!m_parallel) return;
        uint8_t recorded = 0;
        if (access.isWriteOrRW()) recorded |= VA_WRITE;
        if (access.isReadOrRW()) recorded |= VA_READ;
        UASSERT_OBJ(recorded, nodep, "Unknown variable access type");
        // Accumulate access type, record the variable on first access only
        if (!varscp->user4Or(recorded)) m_accessedVscps.push_back(varscp);
    }

    // Add the graph edges, and record the raw access, for one access of one variable
    void accountVarAccess(AstVarScope* varscp, const VAccess& access, AstNode* nodep) {
        // Variable reference in logic. Add data dependency.
        recordRawAccess(varscp, access, nodep);

        // Check whether this variable was already generated/consumed in the same logic. We
        // don't want to add extra edges if the logic has many usages of the same variable,
        // so only proceed on first encounter.
        const bool prevGen = varscp->user2() & VU_GEN;
        const bool prevCon = varscp->user2() & VU_CON;

        // Compute whether the variable is produced (written) here
        const bool gen = !prevGen && access.isWriteOrRW() && !varscp->varp()->ignoreSchedWrite();

        // Only processes of regions ordered otherwise read such a variable, both clocked
        UASSERT_OBJ(!varscp->varp()->ignoreSchedRead() || m_inClocked, nodep,
                    "Combinational logic reading a variable whose reads are not ordered");
        // Compute whether the value is consumed (read) here
        bool con = false;
        if (!prevCon && access.isReadOrRW() && !varscp->varp()->ignoreSchedRead()) {
            con = true;
            if (!m_inClocked) {
                // Only its implicit sensitivities trigger combinational logic
                if (!m_processp->m_implicitSen.count(varscp)) con = false;
                // References from within covergroups do not add to the combinational
                // sensitivity of the block
                if (m_cgRefBoundps) con = false;
            }
        }

        // Note: See V3OrderGraph.h about the roles of the various vertex types

        // Variable is produced
        if (gen) {
            // Update VarUsage
            varscp->user2Or(VU_GEN);
            // Add edges for produced variables
            if (m_inPost) {
                if (!varscp->varp()->ignorePostWrite()) {
                    // Add edge from producing LogicVertex -> produced VarStdVertex
                    OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                    m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
                }
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                // Add edge from produced VarPostVertex -> to producing LogicVertex
                m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
            } else if (!m_inClocked) {  // Combinational logic
                // Add edge from producing LogicVertex -> produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
                // Add edge from produced VarPostVertex -> to producing LogicVertex
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
            } else if (m_inPre) {  // AstAlwaysPre
                // Add edge from producing LogicVertex -> produced VarPordVertex
                OrderVarVertex* const ordVxp = getVarVertex(varscp, VarVertexType::PORD);
                m_graphp->addHardEdge(m_logicVxp, ordVxp, WEIGHT_NORMAL);
                // Add edge from producing LogicVertex -> produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
            } else {
                // Sequential (clocked) logic
                OrderVarVertex* const ordVxp = getVarVertex(varscp, VarVertexType::PORD);
                const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef);
                if (refp && refp->deassignWrite()) {
                    // IEEE does not order a deassign, as of an asynchronous clear, and a write at
                    // the same clock edge. Deassign first, so the variable takes that write.
                    m_graphp->addSoftEdge(m_logicVxp, ordVxp, WEIGHT_NORMAL);
                } else {
                    // Add edge from produced VarPordVertex -> to producing LogicVertex
                    m_graphp->addHardEdge(ordVxp, m_logicVxp, WEIGHT_NORMAL);
                }
                // Add edge from producing LogicVertex-> to produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
                m_clockedWrites.emplace_back(m_logicVxp, varscp);
            }
        }

        // Variable is consumed
        if (con) {
            // Update VarUsage
            varscp->user2Or(VU_CON);
            // Add edges
            if (m_inPost) {
                // Combinational logic
                if (!varscp->varp()->ignorePostRead()) {
                    OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                    // Add edge from consumed VarStdVertex -> to consuming LogicVertex
                    m_graphp->addHardEdge(varVxp, m_logicVxp, WEIGHT_MEDIUM);
                }
            } else if (!m_inClocked) {  // Combinational logic
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                // Add edge from consumed VarStdVertex -> to consuming LogicVertex
                m_graphp->addHardEdge(varVxp, m_logicVxp, WEIGHT_MEDIUM);
            } else if (m_inPre) {
                // AstAlwaysPre logic
                // Add edge from consumed VarPreVertex -> to consuming LogicVertex
                // This one is cutable (vs the producer) as there's only one such consumer,
                // but may be many producers
                OrderVarVertex* const preVxp = getVarVertex(varscp, VarVertexType::PRE);
                m_graphp->addSoftEdge(preVxp, m_logicVxp, WEIGHT_PRE);
            } else {
                // Sequential (clocked) logic
                // Add edge from consuming LogicVertex -> to consumed VarPreVertex
                // Generation of 'pre' because we want to indicate it should be before
                // AstAlwaysPre
                OrderVarVertex* const preVxp = getVarVertex(varscp, VarVertexType::PRE);
                m_graphp->addHardEdge(m_logicVxp, preVxp, WEIGHT_NORMAL);
                // Add edge from consuming LogicVertex -> to consumed VarPostVertex
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                m_graphp->addHardEdge(m_logicVxp, postVxp, WEIGHT_POST);
                // The triggered state of an event is read after the event is triggered earlier
                // in the time step (IEEE 1800-2023 15.5.3), unless that forms a cycle
                if (varscp->varp()->isEvent()) {
                    OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                    m_graphp->addSoftEdge(varVxp, m_logicVxp, WEIGHT_MEDIUM);
                }
            }
        }
    }
    // A call enqueuing an NBA in the function called accesses the global queues of NBAs and
    // Re-NBAs (see V3Delayed), ordering it before their commits, and serializing it with the
    // others
    void accountEnqueuingCall(AstNodeCCall* nodep) {
        if (!nodep->mayEnqueueGlobalNBA()) return;
        accountVarAccess(v3Global.rootp()->nbaQueuep(), VAccess::READWRITE, nodep);
        if (AstVarScope* const queueVscp = v3Global.rootp()->reNbaQueuep()) {
            accountVarAccess(queueVscp, VAccess::READWRITE, nodep);
        }
    }

    // The DPI calls of a library's wrapper (see V3ProtectLib) evaluate the model of their
    // instance. V3OrderMTaskFixHazards exempts these calls, by their cost, from the order of DPI
    // hazards, to run instances in parallel. Count each call as writing the handle of the
    // instance, to order the calls of one instance.
    void accountLibraryCall(AstNodeCCall* nodep) {
        const AstCFunc* const funcp = nodep->funcp();
        if (!funcp->dpiImportWrapper() || !funcp->scopep()->modp()->verilatorLib()) return;
        // The first argument is the handle, or if that is forceable, an expression that reads the
        // same variables in each call
        AstVarScope* handlep = nullptr;
        if (const AstNodeExpr* const argp = nodep->argsp()) {
            argp->foreach([&](const AstVarRef* refp) {
                if (!handlep) handlep = refp->varScopep();
            });
        }
        if (!handlep) return;
        recordRawAccess(handlep, VAccess::READWRITE, nodep);
    }

    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
    }
    void visit(AstCCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        accountLibraryCall(nodep);
        // A logic callee accesses its non-local variables at the call
        V3Sched::util::foreachCallAccess(nodep, [&](AstVarScope* vscp, VAccess access) {
            accountVarAccess(vscp, access, nodep);
        });
        // A function called directly may read through virtual interfaces
        accountVirtIfaceReads(m_vifReads.forCall(nodep->funcp()));
    }
    // A covergroup sample() is not inlined and may read design signals through cross-scope
    // references held by the covergroup. This attributes those references to the calling block.
    void visit(AstCMethodCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        AstCFunc* const funcp = nodep->funcp();
        accountVirtIfaceReads(m_vifReads.forMethodCall(funcp));
        if (!funcp->isCovergroupSample()) return;
        // Since sample is a built-in, we never expect recursion.
        UASSERT_OBJ(!m_cgRefBoundps, nodep, "Covergroup sample() calls another sample()");
        VL_RESTORER(m_cgRefBoundps);
        // Reference formals are bound per covergroup object. If the call handle matches
        // one that we recorded, use that info. If the call handle isn't something we
        // recorded (eg array-element construction), use the union of references across
        // the covergroup type.
        const AstVarScope* instp = nullptr;
        if (const AstVarRef* const fromRefp = VN_CAST(nodep->fromp(), VarRef)) {
            instp = fromRefp->varScopep();
        }
        m_cgRefBoundps = &m_cgRefBindings.forSample(instp, VN_AS(funcp->scopep()->modp(), Class));
        iterateChildrenConst(funcp);
    }

    //--- Logic akin to SystemVerilog Processes (AstNodeProcedure)
    void visit(AstInitial* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstInitial should not need ordering");
    }  // LCOV_EXCL_STOP
    void visit(AstInitialStatic* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstInitialStatic should not need ordering");
    }  // LCOV_EXCL_STOP
    void visit(AstInitialAutomatic* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlways* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlwaysPre* nodep) override {
        UASSERT_OBJ(!m_inPre, nodep, "Should not nest");
        VL_RESTORER(m_inPre);
        m_inPre = true;
        iterateLogic(nodep);
    }
    void visit(AstAlwaysPost* nodep) override {
        UASSERT_OBJ(!m_inPost, nodep, "Should not nest");
        VL_RESTORER(m_inPost);
        m_inPost = true;
        iterateLogic(nodep);
    }
    void visit(AstAlwaysObserved* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlwaysReactive* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstFinal* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstFinal should not need ordering");
    }  // LCOV_EXCL_STOP

    //--- Verilator concoctions
    void visit(AstNbaCommit* nodep) override {
        UASSERT_OBJ(m_inPost, nodep, "AstNbaCommit should be in AstAlwaysPost");
        // Commit the NBAs enqueued by clocked logic in the same pass, with the other NBAs. Like
        // any clocked reader, that logic is ordered before the post vertex of the queue. The
        // writes of the queue are ignored so V3SchedPartition does not pull every referencing
        // block into the 'act' region, so add the edge writing it would have here.
        OrderVarVertex* const postVxp
            = getVarVertex(nodep->queuep()->varScopep(), VarVertexType::POST);
        m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
        // Record edges for the variables that the commit might update
        iterateAndNextConstNull(nodep->targetsp());
    }

    //--- Ignored nodes
    void visit(AstVar*) override {}
    void visit(AstVarScope* nodep) override {
        // Only those of local variables are under logic
        UASSERT_OBJ(nodep->varp()->isFuncLocal(), nodep, "Should not reach V3Order");
    }
    void visit(AstCell* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstTypeTable* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstClass* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstCFunc*) override {
        // Functions are visited from their calls. Calls to DPI exports handled with AstCCall.
        // /* verilator public */ functions are ignored for now (and hence potentially
        // mis-ordered), but could use the same or similar mechanism as DPI exports.
    }

    //---
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTOR
    OrderGraphBuilder(const std::vector<V3Sched::ProcessList*>& coll,
                      const V3Sched::TriggerKit* trigKitp, AstVarScope* trigVscp,
                      const V3Sched::CovergroupRefBindings& cgRefBindings,
                      const V3Sched::VirtIfaceReads& vifReads, bool parallel)
        : m_graphp{new OrderGraph{trigKitp, trigVscp}}
        , m_parallel{parallel}
        , m_cgRefBindings{cgRefBindings}
        , m_vifReads{vifReads} {
        // Build the graph
        for (const V3Sched::ProcessList* const procListp : coll) {
            for (const V3Sched::Process& process : *procListp) {
                VL_RESTORER(m_processp);
                VL_RESTORER(m_domainp);
                VL_RESTORER(m_hybridp);
                VL_RESTORER(m_inClocked);

                const AstSenTree* const senTreep = process.m_senTreep;

                m_processp = &process;
                m_inClocked = senTreep->hasClocked();

                // Combinational and hybrid logic will have it's domain assigned based on the
                // driver domains. For clocked logic, we already know its domain. Hybrid logic also
                // includes additional sensitivities.
                if (senTreep->hasHybrid()) {
                    m_hybridp = m_graphp->domainp(procListp->triggers(senTreep));
                } else if (!senTreep->hasCombo()) {
                    m_domainp = m_graphp->domainp(procListp->triggers(senTreep));
                }

                // Analyze the logic
                iterateConst(process.m_procp);
            }
        }
        connectIndirectBarriers();
        connectVirtIfaceBarriers();
        connectVirtIfaceCombReads();
        connectAssertCtlBarrier(trigVscp);
        if (m_parallel) connectLibraryStateBarriers(trigVscp);
    }
    ~OrderGraphBuilder() override = default;

public:
    // Process the netlist and return the constructed ordering graph. It's 'process' because
    // this visitor does change the tree (removes some nodes related to DPI export trigger).
    static std::unique_ptr<OrderGraph>
    apply(const std::vector<V3Sched::ProcessList*>& coll, const V3Sched::TriggerKit* trigKitp,
          AstVarScope* trigVscp, const V3Sched::CovergroupRefBindings& cgRefBindings,
          const V3Sched::VirtIfaceReads& vifReads, bool parallel) {
        return std::unique_ptr<OrderGraph>{
            OrderGraphBuilder{coll, trigKitp, trigVscp, cgRefBindings, vifReads, parallel}
                .m_graphp};
    }
};

std::unique_ptr<OrderGraph>
V3Order::buildOrderGraph(const V3Sched::TriggerKit* trigKitp,  //
                         AstVarScope* trigVscp,  //
                         const std::vector<V3Sched::ProcessList*>& coll,  //
                         const V3Sched::CovergroupRefBindings& cgRefBindings,  //
                         const V3Sched::VirtIfaceReads& vifReads,  //
                         bool parallel) {
    return OrderGraphBuilder::apply(coll, trigKitp, trigVscp, cgRefBindings, vifReads, parallel);
}
