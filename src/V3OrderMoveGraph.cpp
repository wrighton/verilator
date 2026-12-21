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
//  OrderMoveGraph implementation and related
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3OrderMoveGraph.h"

#include "V3Graph.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//======================================================================
// OrderMoveDomScope implementation

OrderMoveDomScope::DomScopeMap OrderMoveDomScope::s_dsMap;

//======================================================================
// OrderMoveVertex implementation

OrderMoveVertex::OrderMoveVertex(OrderMoveGraph& graph, OrderLogicVertex* lVtxp,
                                 const OrderDomain* domainp) VL_MT_DISABLED
    : V3GraphVertex{&graph},
      m_logicp{lVtxp},
      m_domScope{OrderMoveDomScope::getOrCreate(domainp, lVtxp ? lVtxp->scopep() : nullptr)} {
    UASSERT_OBJ(!lVtxp || lVtxp->domainp() == domainp, lVtxp, "Wrong domain for Move vertex");
}

//======================================================================
// OrderMoveGraphBuilder - for OrderMoveGraph::build

class OrderMoveGraphBuilder final {
    // TYPES
    // Per OrderVarVertex state, held in OrderVarVertex::userp()
    struct VarState final {
        // Domain key -> OrderMoveVertex for the variable in that domain
        std::map<const OrderDomain*, OrderMoveVertex*> m_moveVtxps;
        // Distinct edges of the single variable triggers of the readers' domains, by variable,
        // filled on first use
        std::unordered_map<const AstVarScope*, std::vector<VEdgeType>> m_readerEdges;
        bool m_readerEdgesDone = false;  // m_readerEdges is filled
    };

    // MEMBERS
    OrderGraph& m_orderGraph;  // Input OrderGraph
    // Output OrderMoveGraph
    std::unique_ptr<OrderMoveGraph> m_moveGraphp{new OrderMoveGraph{m_orderGraph}};
    std::deque<VarState> m_varStates;  // Storage for VarState
    size_t m_barrierEdges = 0;  // Edges of the OrderMoveVertices of barrier vertices
    size_t m_edges = 0;  // Edges made
    // Share variable vertices between domains (see varKeyp). Not when partitioning for
    // parallel execution, where a shared vertex can become an MTask of its own
    const bool m_shareVarVertices;

    // CONSTRUCTORS
    OrderMoveGraphBuilder(OrderGraph& orderGraph, bool parallel)
        : m_orderGraph{orderGraph}
        , m_shareVarVertices{!parallel} {
        // How this works:
        //  - Create a OrderMoveVertex for each OrderLogicVertex.
        //  - Following each OrderLogicVertex, search forward in the context of its domain
        //    - If we encounter another OrderLogicVertex in non-exclusive domain, make the
        //      OrderMoveVertex->OrderMoveVertex edge.
        //    - If we encounter an OrderVarVertex, make a Vertex for the (OrderVarVertex, domain)
        //      pair and continue to search forward in the context of the same domain.  Unless we
        //      already created that pair, in which case, we've already done the forward search,
        //      so stop. When sharing, domains with the same readers are one domain here.

        // For each logic vertex, make a OrderMoveVertex, for each variable vertex, allocate
        // storage
        for (V3GraphVertex& vtx : m_orderGraph.vertices()) {
            if (OrderLogicVertex* const lvtxp = vtx.cast<OrderLogicVertex>()) {
                lvtxp->userp(new OrderMoveVertex{*m_moveGraphp, lvtxp, lvtxp->domainp()});
            } else {
                // This is an OrderVarVertex
                m_varStates.emplace_back();
                vtx.userp(&m_varStates.back());
            }
        }
        // Build edges between logic vertices
        for (V3GraphVertex& vtx : m_orderGraph.vertices()) {
            if (OrderLogicVertex* const lvtxp = vtx.cast<OrderLogicVertex>()) {
                iterateLogicVertex(lvtxp);
            }
        }
        m_moveGraphp->removeRedundantEdgesSum(&V3GraphEdge::followAlwaysTrue);
        m_moveGraphp->userClearVertices();
        V3Stats::addStatSum("Scheduling, virtual interface read barrier move edges",
                            m_barrierEdges);
        V3Stats::addStatSum("Scheduling, ordering move edges made", m_edges);
    }
    virtual ~OrderMoveGraphBuilder() = default;
    VL_UNCOPYABLE(OrderMoveGraphBuilder);
    VL_UNMOVABLE(OrderMoveGraphBuilder);

    // METHODS

    // The variable sensitivity of the domain's only trigger, or nullptr. A domain without one
    // is exclusive with no other domain.
    const AstSenItem* singleVarSenItemp(const OrderDomain* domainp) const {
        const OrderTriggerSet& triggers = domainp->triggers();
        if (!triggers.isSingle()) return nullptr;
        const AstSenItem* const senItemp = m_orderGraph.trigSenItemp(triggers.front());
        if (!senItemp || !senItemp->varrefp()) return nullptr;
        return senItemp;
    }

    bool domainsExclusive(const OrderDomain* fromp, const OrderDomain* top) const {
        // Return 'true' if we can prove that both 'from' and 'to' cannot both
        // be active on the same evaluation, or false if we can't prove this.
        //
        // This detects the case of 'always @(posedge clk)'
        // and 'always @(negedge clk)' being exclusive.
        //
        // Are there any other cases we need to handle? Maybe not,
        // because these are not exclusive:
        //   always @(posedge A or posedge B)
        //   always @(negedge A)
        //
        // ... unless you know more about A and B, which sounds hard.

        const AstSenItem* const fromSenItemp = singleVarSenItemp(fromp);
        if (!fromSenItemp) return false;
        const AstSenItem* const toSenItemp = singleVarSenItemp(top);
        if (!toSenItemp) return false;

        const AstNodeVarRef* const fromVarrefp = fromSenItemp->varrefp();
        const AstNodeVarRef* const toVarrefp = toSenItemp->varrefp();

        // We know nothing about the relationship between different clocks here,
        // so only proceed if strictly the same clock.
        if (fromVarrefp->varScopep() != toVarrefp->varScopep()) return false;

        return fromSenItemp->edgeType().exclusiveEdge(toSenItemp->edgeType());
    }

    // The key of the OrderMoveVertex of the variable written in this domain. The search forward
    // from the variable depends on the domain only through domainsExclusive with the readers'
    // domains, so all domains exclusive with none of the readers share the nullptr key, and its
    // OrderMoveVertex (in the first such domain). This keeps the edges linear in the readers
    // when many domains exclusive with none of them write a variable.
    const OrderDomain* varKeyp(const OrderVarVertex* vvtxp, VarState& state,
                               const OrderDomain* domainp) const {
        if (!m_shareVarVertices) return domainp;
        const AstSenItem* const senItemp = singleVarSenItemp(domainp);
        if (!senItemp) return nullptr;
        if (!state.m_readerEdgesDone) {
            state.m_readerEdgesDone = true;
            for (const V3GraphEdge& edge : vvtxp->outEdges()) {
                if (edge.weight() == 0) continue;  // Was cut
                const OrderDomain* const rDomainp = edge.top()->as<OrderLogicVertex>()->domainp();
                const AstSenItem* const rSenItemp = singleVarSenItemp(rDomainp);
                if (!rSenItemp) continue;
                std::vector<VEdgeType>& edgeTypes
                    = state.m_readerEdges[rSenItemp->varrefp()->varScopep()];
                if (std::find(edgeTypes.begin(), edgeTypes.end(), rSenItemp->edgeType())
                    == edgeTypes.end()) {
                    edgeTypes.push_back(rSenItemp->edgeType());
                }
            }
        }
        const auto it = state.m_readerEdges.find(senItemp->varrefp()->varScopep());
        if (it == state.m_readerEdges.end()) return nullptr;
        for (const VEdgeType& edgeType : it->second) {
            if (senItemp->edgeType().exclusiveEdge(edgeType)) return domainp;
        }
        return nullptr;
    }

    void addEdge(OrderMoveVertex* srcp, OrderMoveVertex* dstp) {
        new V3GraphEdge{m_moveGraphp.get(), srcp, dstp, 1};
        ++m_edges;
    }

    void iterateLogicVertex(const OrderLogicVertex* lvtxp) {
        const OrderDomain* const domainp = lvtxp->domainp();
        OrderMoveVertex* const lMoveVtxp = static_cast<OrderMoveVertex*>(lvtxp->userp());
        // Search forward from lvtxp, making new edges from lMoveVtxp forward
        for (const V3GraphEdge& edge : lvtxp->outEdges()) {
            if (edge.weight() == 0) continue;  // Was cut

            // OrderGraph is a bipartite graph, so we know it's an OrderVarVertex
            const OrderVarVertex* const vvtxp = static_cast<const OrderVarVertex*>(edge.top());

            // A barrier vertex is read in many domains, use a single OrderMoveVertex for it in
            // its own domain, the union of theirs, to keep its edges linear in the readers
            const OrderDomain* const vDomainp
                = vvtxp->is<OrderVarBarrierVertex>() ? vvtxp->domainp() : domainp;

            // Look up OrderMoveVertex for this domain on this variable
            VarState& state = *static_cast<VarState*>(vvtxp->userp());
            const auto pair = state.m_moveVtxps.emplace(varKeyp(vvtxp, state, vDomainp), nullptr);
            // Reference to the mapped OrderMoveVertex
            OrderMoveVertex*& vMoveVtxp = pair.first->second;

            // On first encounter, visit downstream logic dependent on this (var, domain)
            if (pair.second) {
                vMoveVtxp = iterateVarVertex(vvtxp, vDomainp);
                if (vMoveVtxp && vvtxp->is<OrderVarBarrierVertex>()) {
                    for (const V3GraphEdge& e VL_ATTR_UNUSED : vMoveVtxp->outEdges()) {
                        ++m_barrierEdges;
                    }
                }
            }

            // If no downstream dependents from this variable, then there is no need to add this
            // variable as a dependent.
            if (!vMoveVtxp) continue;

            // Add this (variable, domain) as dependent of the logic that writes it.
            addEdge(lMoveVtxp, vMoveVtxp);
            if (vvtxp->is<OrderVarBarrierVertex>()) ++m_barrierEdges;
        }
    }

    // Return the OrderMoveVertex for this (var, domain) pair, iff it has downstream dependencies,
    // otherwise return nullptr.
    OrderMoveVertex* iterateVarVertex(const OrderVarVertex* vvtxp, const OrderDomain* domainp) {
        OrderMoveVertex* vMoveVtxp = nullptr;
        // Search forward from vvtxp, making new edges from vMoveVtxp forward
        for (const V3GraphEdge& edge : vvtxp->outEdges()) {
            if (edge.weight() == 0) continue;  // Was cut

            // OrderGraph is a bipartite graph, so we know it's an OrderLogicVertex
            const OrderLogicVertex* const lVtxp = edge.top()->as<OrderLogicVertex>();

            // Do not construct dependencies across exclusive domains.
            if (domainsExclusive(domainp, lVtxp->domainp())) continue;

            // there is a path from this vvtx to a logic vertex. Add the new edge.
            if (!vMoveVtxp) vMoveVtxp = new OrderMoveVertex{*m_moveGraphp, nullptr, domainp};
            OrderMoveVertex* const lMoveVxp = static_cast<OrderMoveVertex*>(lVtxp->userp());
            addEdge(vMoveVtxp, lMoveVxp);
        }
        return vMoveVtxp;
    }

public:
    static std::unique_ptr<OrderMoveGraph> apply(OrderGraph& orderGraph, bool parallel) {
        return std::move(OrderMoveGraphBuilder{orderGraph, parallel}.m_moveGraphp);
    }
};

//======================================================================
// OrderMoveGraph implementation

std::unique_ptr<OrderMoveGraph> OrderMoveGraph::build(OrderGraph& orderGraph, bool parallel) {
    return OrderMoveGraphBuilder::apply(orderGraph, parallel);
}
