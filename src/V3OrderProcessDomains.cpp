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
// SPDX-FileCopyrightText: 2003-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
//
//  Initial graph dependency builder for ordering
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3OrderGraph.h"
#include "V3OrderInternal.h"
#include "V3Stats.h"

#include <algorithm>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// ProcessDomains class

class V3OrderProcessDomains final {
    // STATE
    OrderGraph& m_graph;  // The ordering graph
    const string m_tag;  // Substring to add to generated names
    // This is a function provided by the invoker of the ordering that can provide additional
    // trigger indices that when set indicate the passed AstVarScope might have changed external
    // to the code being ordered, hence dependent logic needs to be evaluated.
    const V3Order::ExternalTriggersProvider m_externalTriggers;
    std::vector<OrderLogicVertex*> m_untriggeredps;  // Logic never triggered and can be deleted
    VDouble0 m_statWordsCopied;  // Statistic tracking, trigger words written to compute domains
    VDouble0 m_statDomainTriggers;  // Statistic tracking, indices in the domains computed
    // The external triggers of each set, made once, only looked up
    std::unordered_map<const std::set<uint32_t>*, OrderTriggerSet> m_externalSets;

    // METHODS

    // The given external triggers as a set of trigger indices
    const OrderTriggerSet& externalSet(const std::set<uint32_t>* triggersp) {
        const auto pair = m_externalSets.emplace(triggersp, OrderTriggerSet{});
        if (pair.second) {
            for (const uint32_t index : *triggersp) {
                m_statWordsCopied += pair.first->second.insert(index);
            }
        }
        return pair.first->second;
    }
    // Add the given triggers to the given set
    void addTriggers(OrderTriggerSet& triggers, const OrderTriggerSet& otherTriggers) {
        m_statWordsCopied += triggers.insert(otherTriggers);
    }

    // Compute the OrderDomain for combinational and hybrid logic vertices.
    void processDomains() {
        // The triggers of the current vertex
        OrderTriggerSet triggers;
        const size_t nDomainTriggersBefore = m_graph.nDomainTriggers();
        // The external triggers of the variables of the incoming edges, if any
        std::vector<const std::set<uint32_t>*> externalps;
        // The domains of the drivers
        std::vector<const OrderDomain*> driverps;
        // The domain of each union of a hybrid domain, the domains of drivers, and external
        // triggers, made once, only looked up
        std::map<std::vector<const void*>, const OrderDomain*> unionps;
        std::vector<const void*> unionKey;
        // The domain of each domain with each set of external triggers, made once
        std::map<std::pair<const OrderDomain*, const std::set<uint32_t>*>, const OrderDomain*>
            withExternalps;

        // The graph is already in topological order, so can walk vertices once
        for (V3GraphVertex& it : m_graph.vertices()) {
            OrderEitherVertex* const vtxp = it.as<OrderEitherVertex>();
            // Sequential logic already has its domain set
            if (vtxp->domainp()) continue;

            OrderLogicVertex* const lvtxp = vtxp->cast<OrderLogicVertex>();

            // The explicit hybrid sensitivities of a logic vertex, if any
            const OrderDomain* const hybridp = lvtxp ? lvtxp->hybridp() : nullptr;
            // The domain of each driver while all are the same, and the external triggers of
            // each variable while all are the same, which give the domain of the vertex if
            // nothing else adds triggers. Vertices reached only from one large domain, as all
            // after the commit of the global NBA queue, or of variables with the same large
            // external triggers, as all written by suspendables, then share their domain,
            // without copying its triggers for each, which would be quadratic.
            const OrderDomain* samep = nullptr;
            const std::set<uint32_t>* sameExternalp = nullptr;
            bool same = !hybridp;
            externalps.clear();
            driverps.clear();
            // For each incoming edge, the source vertex's domain and the external triggers of
            // its variable
            for (V3GraphEdge& edge : vtxp->inEdges()) {
                OrderEitherVertex* const fromVtxp = edge.fromp()->as<OrderEitherVertex>();
                // Cut edge
                if (!edge.weight()) continue;
                // some edges can be ignored as they only encode ordering constraints
                if (!fromVtxp->domainMatters()) continue;
                const OrderDomain* const fromDomainp = fromVtxp->domainp();
                if (OrderVarVertex* const varVtxp = fromVtxp->cast<OrderVarVertex>()) {
                    const std::set<uint32_t>* const externalp
                        = m_externalTriggers(varVtxp->vscp());
                    if (externalp && !externalp->empty()) {
                        externalps.push_back(externalp);
                        if (!sameExternalp) sameExternalp = externalp;
                        if (externalp != sameExternalp) same = false;
                    }
                }
                if (!samep) samep = fromDomainp;
                if (fromDomainp != samep) same = false;
                driverps.push_back(fromDomainp);
            }

            const OrderDomain* domainp = nullptr;
            if (same && samep && !sameExternalp) {
                domainp = samep;
            } else if (same && samep) {
                const OrderDomain*& withExternalp = withExternalps[{samep, sameExternalp}];
                if (!withExternalp) {
                    triggers.clear();
                    addTriggers(triggers, samep->triggers());
                    addTriggers(triggers, externalSet(sameExternalp));
                    withExternalp = m_graph.domainp(triggers);
                }
                domainp = withExternalp;
            } else {
                // The union of the explicit hybrid sensitivities, the distinct domains of the
                // drivers, and the distinct external triggers of variables, made once for each,
                // as many vertices, as logic reading a variable written by suspendable code and
                // a clocked variable, may have the same
                std::sort(driverps.begin(), driverps.end());
                driverps.erase(std::unique(driverps.begin(), driverps.end()), driverps.end());
                std::sort(externalps.begin(), externalps.end());
                externalps.erase(std::unique(externalps.begin(), externalps.end()),
                                 externalps.end());
                unionKey.clear();
                unionKey.push_back(hybridp);
                unionKey.insert(unionKey.end(), driverps.begin(), driverps.end());
                unionKey.push_back(nullptr);  // Separates the drivers from the external triggers
                unionKey.insert(unionKey.end(), externalps.begin(), externalps.end());
                const OrderDomain*& unionp = unionps[unionKey];
                if (!unionp) {
                    triggers.clear();
                    if (hybridp) addTriggers(triggers, hybridp->triggers());
                    for (const OrderDomain* const driverp : driverps) {
                        addTriggers(triggers, driverp->triggers());
                    }
                    for (const std::set<uint32_t>* const externalp : externalps) {
                        addTriggers(triggers, externalSet(externalp));
                    }
                    unionp = m_graph.domainp(triggers);
                }
                domainp = unionp;
            }
            // Set the domain of the vertex
            vtxp->domainp(domainp);

            // If nothing triggers this vertex, we can delete the corresponding logic,
            // unless all logic runs unconditionally
            if (m_graph.isTriggered() && domainp->triggers().empty() && lvtxp) {
                m_untriggeredps.push_back(lvtxp);
            }
        }
        m_statDomainTriggers += m_graph.nDomainTriggers() - nDomainTriggersBefore;
    }

    // CONSTRUCTOR
    V3OrderProcessDomains(OrderGraph& graph, const string& tag,
                          const V3Order::ExternalTriggersProvider& externalTriggers)
        : m_graph{graph}
        , m_tag{tag}
        , m_externalTriggers{externalTriggers} {

        // Assign vertices to their sensitivity domains
        processDomains();
        if (dumpGraphLevel()) m_graph.dumpDotFilePrefixed(m_tag + "_orderg_domain");

        // Delete logic that is never triggered. Its ProcessList deletes the empty process.
        for (OrderLogicVertex* const lVtxp : m_untriggeredps) {
            UASSERT_OBJ(lVtxp->domainp()->triggers().empty(), lVtxp,
                        "Deleted logic should not be triggered");
            AstNodeStmt* const stmtsp = lVtxp->nodep()->stmtsp();
            UASSERT_OBJ(stmtsp, lVtxp->nodep(), "Empty process should have been deleted earlier");
            VL_DO_DANGLING(stmtsp->unlinkFrBackWithNext()->deleteTree(), stmtsp);
            lVtxp->unlinkDelete(&m_graph);
        }
    }

    ~V3OrderProcessDomains() {
        V3Stats::addStatSum("Order, domain trigger words copied", m_statWordsCopied);
        V3Stats::addStatSum("Order, domain triggers computed", m_statDomainTriggers);
    }

public:
    // Order the logic
    static void apply(OrderGraph& graph, const string& tag,
                      const V3Order::ExternalTriggersProvider& externalTriggers) {
        V3OrderProcessDomains{graph, tag, externalTriggers};
    }
};

void V3Order::processDomains(OrderGraph& graph,  //
                             const std::string& tag,  //
                             const ExternalTriggersProvider& externalTriggers) {
    V3OrderProcessDomains::apply(graph, tag, externalTriggers);
}
