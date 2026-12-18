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
    bool m_logicHandleAccess = false;  // Current logic ordered before the global NBA commit
    const bool m_parallel;  // Ordering for multi-threaded execution (record variable accesses)

    // What covergroup reference formal arguments are bound to at construction
    const V3Sched::CovergroupRefBindings& m_cgRefBindings;
    // Bindings reachable from the covergroup sample() being walked, nullptr when not in one
    const V3Sched::CovergroupRefBindings::Bindings* m_cgRefBoundps = nullptr;
    // What clocked logic may read through virtual interfaces
    const V3Sched::VirtIfaceClockedReads& m_vifReads;
    // The barrier vertex of each set of VarScopes reads through virtual interfaces may read
    std::unordered_map<size_t, OrderVarVertex*> m_vifBarrierps;
    // The same, in order of creation
    std::vector<std::pair<size_t, OrderVarVertex*>> m_vifBarriers;
    // Barrier vertices the current logic already points to
    std::unordered_set<const OrderVarVertex*> m_logicVifBarrierps;

    // METHODS

    void iterateLogic(AstNodeProcedure* nodep) {
        UASSERT_OBJ(!m_logicVxp, nodep, "Should not nest");
        VL_RESTORER(m_logicAssertCtl);
        VL_RESTORER(m_logicAssertNote);
        m_logicAssertCtl = false;
        m_logicAssertNote = false;
        m_logicHandleAccess = false;
        // Reset VarUsage and VarAccess
        AstNode::user2ClearTree();
        AstNode::user4ClearTree();
        m_logicVifBarrierps.clear();
        // Create LogicVertex for this logic node
        m_logicVxp
            = new OrderLogicVertex{m_graphp, m_processp->m_scopep, m_domainp, m_hybridp, nodep};
        // Gather variable dependencies based on usage
        iterateChildrenConst(nodep);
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
    void accountVirtIfaceReads(const V3Sched::VirtIfaceClockedReads::Sets& sets) {
        if (!m_inClocked || m_inPre || m_inPost) return;
        for (const size_t index : sets) {
            OrderVarVertex*& barrierp = m_vifBarrierps[index];
            if (!barrierp) {
                barrierp = new OrderVarBarrierVertex{m_graphp, m_vifReads.set(index).front()};
                m_vifBarriers.emplace_back(index, barrierp);
            }
            if (!m_logicVifBarrierps.insert(barrierp).second) continue;
            m_graphp->addHardEdge(m_logicVxp, barrierp, WEIGHT_POST);
        }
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
    // Clocked logic accessing a class member through a handle, directly or in a method, may
    // access a member that a nonblocking assignment updates through the global queue of NBAs (see
    // V3Delayed). Like a direct access, it runs before the commit of the queue, which updates in
    // the NBA region after the Active region (IEEE 1800-2023 4.4.2.2, 4.4.2.3, 10.4.2).
    void accountHandleAccess() {
        if (!m_inClocked || m_inPre || m_inPost || m_logicHandleAccess) return;
        AstVarScope* const queueVscp = v3Global.rootp()->nbaQueuep();
        if (!queueVscp) return;
        m_logicHandleAccess = true;
        OrderVarVertex* const postVxp = getVarVertex(queueVscp, VarVertexType::POST);
        m_graphp->addHardEdge(m_logicVxp, postVxp, WEIGHT_POST);
    }
    void accountClassCall(const AstNodeCCall* nodep) {
        const AstNodeModule* const modp = nodep->funcp()->scopep()->modp();
        if (VN_IS(modp, Class) || VN_IS(modp, ClassPackage)) accountHandleAccess();
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        if (nodep->access().isReadOrRW()) accountVirtIfaceReads(m_vifReads.forMemberRef(nodep));
        if (VN_IS(nodep->fromp()->dtypep()->skipRefp(), ClassRefDType)) accountHandleAccess();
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
                // Add edge from produced VarPordVertex -> to producing LogicVertex
                OrderVarVertex* const ordVxp = getVarVertex(varscp, VarVertexType::PORD);
                m_graphp->addHardEdge(ordVxp, m_logicVxp, WEIGHT_NORMAL);
                // Add edge from producing LogicVertex-> to produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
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

    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        accountClassCall(nodep);
    }
    void visit(AstCCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        accountClassCall(nodep);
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
        accountHandleAccess();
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
    void visit(AstVarScope* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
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
                      const V3Sched::TriggerKit& trigKit, AstVarScope* trigVscp,
                      const V3Sched::CovergroupRefBindings& cgRefBindings,
                      const V3Sched::VirtIfaceClockedReads& vifReads, bool parallel)
        : m_graphp{new OrderGraph{trigKit, trigVscp}}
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
        connectVirtIfaceBarriers();
        connectAssertCtlBarrier(trigVscp);
    }
    ~OrderGraphBuilder() override = default;

public:
    // Process the netlist and return the constructed ordering graph. It's 'process' because
    // this visitor does change the tree (removes some nodes related to DPI export trigger).
    static std::unique_ptr<OrderGraph>
    apply(const std::vector<V3Sched::ProcessList*>& coll, const V3Sched::TriggerKit& trigKit,
          AstVarScope* trigVscp, const V3Sched::CovergroupRefBindings& cgRefBindings,
          const V3Sched::VirtIfaceClockedReads& vifReads, bool parallel) {
        return std::unique_ptr<OrderGraph>{
            OrderGraphBuilder{coll, trigKit, trigVscp, cgRefBindings, vifReads, parallel}
                .m_graphp};
    }
};

std::unique_ptr<OrderGraph>
V3Order::buildOrderGraph(const V3Sched::TriggerKit& trigKit,  //
                         AstVarScope* trigVscp,  //
                         const std::vector<V3Sched::ProcessList*>& coll,  //
                         const V3Sched::CovergroupRefBindings& cgRefBindings,  //
                         const V3Sched::VirtIfaceClockedReads& vifReads,  //
                         bool parallel) {
    return OrderGraphBuilder::apply(coll, trigKit, trigVscp, cgRefBindings, vifReads, parallel);
}
