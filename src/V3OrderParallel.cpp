// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Multi-threaded code partitioning and ordering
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
//  Parallel code ordering
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Ast.h"
#include "V3Control.h"
#include "V3Error.h"
#include "V3ExecGraph.h"
#include "V3Graph.h"
#include "V3GraphStream.h"
#include "V3OrderCFuncEmitter.h"
#include "V3OrderInternal.h"
#include "V3OrderMTaskGraph.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

#include <algorithm>
#include <map>
#include <memory>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Data hazard checker

// Reports read-write and write-write pairs on the same variable that
// are not ordered in the MTask graph.
static void checkDataHazards(OrderMTaskGraph& mTaskGraph) {
    // Expensive, so only with '--debug-partition'
    if (!mTaskGraph.slowAsserts()) return;

    // Order MTasks by their stable ids, so the report is deterministic
    struct MTaskIdLessThan final {
        bool operator()(const LogicMTask* ap, const LogicMTask* bp) const { return *ap < *bp; }
    };
    struct VarInfo final {
        bool m_seen = false;  // Variable already appended to 'vscps'
        // How each MTask accesses the variable, merged over the logic within that MTask
        std::map<LogicMTask*, VAccess, MTaskIdLessThan> m_byMTask;
    };

    // AstVarScope::user1 -> VarInfo instance for the variable (via 'varInfos')
    const VNUser1InUse user1InUse;
    VNUser1Allocator<AstVarScope, VarInfo> varInfos;

    // The variables accessed (in enumerated order, for stability).
    std::vector<AstVarScope*> vscps;

    // Gather how each MTask accesses each variable
    for (V3GraphVertex& vtx : mTaskGraph.vertices()) {
        LogicMTask& mtask = static_cast<LogicMTask&>(vtx);
        for (const OrderMoveVertex& mVtx : mtask.vertexList()) {
            const OrderLogicVertex* const lVtxp = mVtx.logicp();
            if (!lVtxp) continue;  // A variable vertex, which performs no access itself
            for (const OrderLogicVertex::VarAccess& acc : lVtxp->varAccesses()) {
                AstVarScope* const vscp = acc.m_vscp;
                VarInfo& varInfo = varInfos(vscp);
                if (!varInfo.m_seen) {
                    varInfo.m_seen = true;
                    vscps.push_back(vscp);
                }
                const auto pair = varInfo.m_byMTask.emplace(&mtask, acc.m_access);
                // Merge the access kinds if this MTask already accessed this variable
                if (!pair.second && pair.first->second != acc.m_access) {
                    pair.first->second = VAccess::READWRITE;
                }
            }
        }
    }

    // Report every unordered pair of accessors where at least one side writes
    AstVarScope* firstHazardp = nullptr;  // First variable with a hazard, for the error below
    for (AstVarScope* const vscp : vscps) {
        const auto& byMTask = varInfos(vscp).m_byMTask;
        for (auto aIt = byMTask.begin(); aIt != byMTask.end(); ++aIt) {
            for (auto bIt = std::next(aIt); bIt != byMTask.end(); ++bIt) {
                // Concurrent reads are not a hazard
                if (aIt->second.isReadOnly() && bIt->second.isReadOnly()) continue;
                LogicMTask* const ap = aIt->first;
                LogicMTask* const bp = bIt->first;
                if (mTaskGraph.pathExists(ap, bp, nullptr)) continue;
                if (mTaskGraph.pathExists(bp, ap, nullptr)) continue;
                // LCOV_EXCL_START
                if (!firstHazardp) firstHazardp = vscp;
                UINFO(0, "Data hazard: " << vscp->name() << " " << aIt->second.ascii() << " by mt"
                                         << ap->id() << ", " << bIt->second.ascii() << " by mt"
                                         << bp->id() << " (unordered)");
                // LCOV_EXCL_STOP
            }
        }
    }
    // Fail if any hazards were found
    if (firstHazardp) firstHazardp->v3fatalSrc("Data hazards found");  // LCOV_EXCL_BR_LINE
}

//######################################################################
// With -fhier-reuse, check that the updates of each instance of a library are ordered, as an
// instance is not to be evaluated by two threads at once. Without the option such an instance is
// no error, but may give values that differ from run to run.

// Find the instances of libraries logic updates, by the wrappers of their DPI imports it calls
class LibUpdateVisitor final : public VNVisitorConst {
    std::vector<AstScope*>& m_scopeps;  // The scopes of the wrappers of the libraries
    std::unordered_set<const AstCFunc*> m_visitedps;  // Functions already visited

    // METHODS
    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        AstCFunc* const funcp = nodep->funcp();
        // Visit once, as functions can be recursive
        if (!m_visitedps.emplace(funcp).second) return;
        AstScope* const scopep = funcp->scopep();
        if (funcp->dpiImportWrapper() && scopep && scopep->modp()->verilatorLib()
            && std::find(m_scopeps.begin(), m_scopeps.end(), scopep) == m_scopeps.end()) {
            m_scopeps.push_back(scopep);
        }
        iterateChildrenConst(funcp);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    LibUpdateVisitor(AstNode* nodep, std::vector<AstScope*>& scopeps)
        : m_scopeps{scopeps} {
        iterateConst(nodep);
    }
};

static void checkLibUpdates(OrderMTaskGraph& mTaskGraph) {
    // The MTasks updating each instance (in enumerated order, for stability)
    std::vector<std::pair<AstScope*, std::vector<LogicMTask*>>> instances;
    std::unordered_map<const AstScope*, size_t> indices;
    for (V3GraphVertex& vtx : mTaskGraph.vertices()) {
        LogicMTask& mtask = static_cast<LogicMTask&>(vtx);
        std::vector<AstScope*> scopeps;
        for (const OrderMoveVertex& mVtx : mtask.vertexList()) {
            if (const OrderLogicVertex* const lVtxp = mVtx.logicp()) {
                LibUpdateVisitor{lVtxp->nodep(), scopeps};
            }
        }
        for (AstScope* const scopep : scopeps) {
            const auto pair = indices.emplace(scopep, instances.size());
            if (pair.second) instances.push_back({scopep, {}});
            instances[pair.first->second].second.push_back(&mtask);
        }
    }
    for (const auto& instance : instances) {
        const std::vector<LogicMTask*>& mtaskps = instance.second;
        const auto unordered = [&](LogicMTask* ap, LogicMTask* bp) {
            return !mTaskGraph.pathExists(ap, bp, nullptr)
                   && !mTaskGraph.pathExists(bp, ap, nullptr);
        };
        // Few MTasks update one instance, those of its few updates, so just try each pair
        bool found = false;
        for (size_t a = 0; a < mtaskps.size() && !found; ++a) {
            for (size_t b = a + 1; b < mtaskps.size() && !found; ++b) {
                found = unordered(mtaskps[a], mtaskps[b]);
            }
        }
        if (!found) continue;
        const AstCell* const cellp = instance.first->aboveCellp();
        const AstNode* const nodep = cellp ? static_cast<const AstNode*>(cellp) : instance.first;
        nodep->v3error(
            "Hierarchical block or library instance "
            << instance.first->prettyNameQ()
            << " could be evaluated by two threads at once, as nothing orders the"
               " update of its clocks and that of its other inputs;"
               " unsupported by -fhier-reuse\n"
            << nodep->warnMore()
            << "... Suggest writing what drives each of its inputs by nonblocking assignments"
               " ('<='), at any edge or time, also in a testbench or a DPI export,"
               " or using --threads 1\n"
            << nodep->warnMore()
            << "... Removing -fhier-reuse removes this error, but not the race: the"
               " results may then differ from run to run");
    }
    V3Stats::addStatSum("MTask graph, library instances checked for unordered updates",
                        instances.size());
}

//######################################################################
// Partitioner implementation

// Partitioner takes the fine-grained OrderMoveGraph from V3Order and collapses
// it into a coarse-grained graph of LogicMTask's, each of which contains of set
// of the logic nodes from the fine-grained graph.

static std::unique_ptr<OrderMTaskGraph> partition(OrderMoveGraph& moveGraph) {
    // Build the initial MTask graph. Initially, each MTask just wraps one OrderMoveVertex, or a
    // part of a group of them. We will merge MTasks together and eventually each MTask will
    // wrap a large number of OrderMoveVertex (and the logic nodes therein).
    std::unique_ptr<OrderMTaskGraph> mTaskGraphp = OrderMTaskGraph::build(moveGraph);
    mTaskGraphp->hashGraphDebug("initial MTask graph");

    // Add edges to eliminate data hazards
    OrderMTaskGraph::fixDataHazards(*mTaskGraphp);
    mTaskGraphp->hashGraphDebug("MTask graph after fixDataHazards()");

    // Merge MTask nodes together, repeatedly, until the critical path budget is reached. Coarsens
    // the graph, usually by several orders of magnitude. Some tests disable this for stability,
    // it should always be enabled in production.
    if (v3Global.opt.threadsCoarsen()) {
        const int nThreads = v3Global.opt.threads();
        UASSERT(nThreads >= 2, "Should not reach Partitioner when --threads <= 1");

        // Set critical path limit to roughly totalGraphCost / nThreads. Actually set it slighly
        // lower, by a hardcoded fudge factor. This results in a smaller graph, which helps reduce
        // fragmentation when scheduling them. TODO: What does this sentence mean?
        const uint64_t fudgeNum = 3;
        const uint64_t fudgeDen = 5;
        const uint64_t limit = (mTaskGraphp->totalCost() * fudgeNum) / (nThreads * fudgeDen);
        UINFO(4, "Partitioner set critical path limit = " << limit);

        OrderMTaskGraph::contract(*mTaskGraphp, limit);
        mTaskGraphp->hashGraphDebug("MTask graph after contract()");
    }

    // Remove MTasks that have no logic in them, rerouting the edges
    mTaskGraphp->removeEmptyMTasks();
    mTaskGraphp->hashGraphDebug("MTask graph after removeEmptyMTasks()");

    // Note this is OrderMTaskGraph::removeTransitiveEdges, which maintains graph consistency
    mTaskGraphp->removeTransitiveEdges();
    mTaskGraphp->hashGraphDebug("MTask graph after removeTransitiveEdges()");

    // Check for data hazards the partitioning left unordered
    checkDataHazards(*mTaskGraphp);

    // Check for updates of libraries the partitioning left unordered
    if (v3Global.opt.fHierReuse()) checkLibUpdates(*mTaskGraphp);

    // Set OrderMoveVertex::userp to indicate the mtask it is part of.
    moveGraph.userClearVertices();
    for (V3GraphVertex* const vtxp : mTaskGraphp->vertices().unlinkable()) {
        LogicMTask* const mtaskp = vtxp->as<LogicMTask>();
        OrderMoveVertex::List& vertexList = mtaskp->vertexList();
        while (OrderMoveVertex* const mVtxp = vertexList.unlinkFront()) mVtxp->userp(mtaskp);
    }

    // Return the resulting MTask graph
    return mTaskGraphp;
}

//######################################################################
// DpiThreadsVisitor - Finds number of threads used by an ExecMTask

class DpiThreadsVisitor final : public VNVisitorConst {
    int m_threads = 1;  // Max number of threads used by this mtask
    std::unordered_set<const AstCFunc*> m_visitedps;  // Functions already visited

    // METHODS
    void visit(AstCFunc* nodep) override {
        // Visit once, as functions can be recursive
        if (!m_visitedps.emplace(nodep).second) return;
        m_threads = std::max(m_threads, V3Control::getHierWorkers(nodep->cname()));
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* nodep) override { iterateConst(nodep->funcp()); }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    explicit DpiThreadsVisitor(AstCFunc* nodep) { iterateConst(nodep); }
    ~DpiThreadsVisitor() override = default;
    VL_UNCOPYABLE(DpiThreadsVisitor);

public:
    // Number of threads occupied by the given MTask
    static int apply(const ExecMTask* mTaskp) {
        return DpiThreadsVisitor{mTaskp->funcp()}.m_threads;
    }
};

//######################################################################
// Reroute the edges of a variable OrderMoveVertex not assigned to an MTask. Only the edges within
// an MTask are kept after, so where connecting all predecessors to all successors would need more
// edges than the vertex has, as for a barrier between many readers and writers, connect only those
// in the same MTask, through a new variable vertex in that MTask holding both.

struct RerouteStats final {
    size_t m_vertices = 0;  // Vertices rerouted per MTask
    size_t m_edgesSaved = 0;  // Edges not created, against connecting all of their ends
};

static void rerouteUnassigned(OrderMoveGraph& moveGraph, OrderMoveVertex* mVtxp,
                              RerouteStats& stats) {
    size_t nIn = 0;
    for (const V3GraphEdge& edge VL_ATTR_UNUSED : mVtxp->inEdges()) ++nIn;
    size_t nOut = 0;
    for (const V3GraphEdge& edge VL_ATTR_UNUSED : mVtxp->outEdges()) ++nOut;
    if (nIn * nOut <= nIn + nOut) {
        mVtxp->rerouteEdges(&moveGraph);
        return;
    }
    // Predecessors and successors in each MTask, in order of first encounter
    struct Ends final {
        std::vector<V3GraphVertex*> m_fromps;  // Predecessors
        std::vector<V3GraphVertex*> m_tops;  // Successors
    };
    std::vector<std::pair<void*, Ends>> mtaskEnds;
    std::unordered_map<const void*, size_t> mtaskIndex;
    const auto endsFor = [&](const V3GraphVertex* vtxp) -> Ends& {
        void* const mtaskp = vtxp->userp();
        const auto pair = mtaskIndex.emplace(mtaskp, mtaskEnds.size());
        if (pair.second) mtaskEnds.emplace_back(mtaskp, Ends{});
        return mtaskEnds[pair.first->second].second;
    };
    for (const V3GraphEdge& edge : mVtxp->inEdges()) {
        endsFor(edge.fromp()).m_fromps.push_back(edge.fromp());
    }
    for (const V3GraphEdge& edge : mVtxp->outEdges()) {
        endsFor(edge.top()).m_tops.push_back(edge.top());
    }
    size_t nEdges = 0;
    for (const auto& pair : mtaskEnds) {
        const std::vector<V3GraphVertex*>& fromps = pair.second.m_fromps;
        const std::vector<V3GraphVertex*>& tops = pair.second.m_tops;
        if (fromps.empty() || tops.empty()) continue;
        OrderMoveVertex* const newp
            = new OrderMoveVertex{moveGraph, nullptr, mVtxp->domScope().domainp()};
        newp->userp(pair.first);
        for (V3GraphVertex* const fromp : fromps) new V3GraphEdge{&moveGraph, fromp, newp, 1};
        for (V3GraphVertex* const top : tops) new V3GraphEdge{&moveGraph, newp, top, 1};
        nEdges += fromps.size() + tops.size();
    }
    mVtxp->unlinkEdges(&moveGraph);
    ++stats.m_vertices;
    stats.m_edgesSaved += nIn * nOut - nEdges;
}

//######################################################################
// Entry point

AstNodeStmt* V3Order::createParallel(OrderMoveGraph& moveGraph, const std::string& tag,
                                     bool slow) {
    UINFO(2, "  Constructing parallel code for '" + tag + "'");

    // For nondeterminism debugging
    moveGraph.hashGraphDebug("V3Order::createParallel input OrderMoveGraph");
    moveGraph.orderGraph().hashGraphDebug("V3Order::createParallel input OrderGraph");

    // Partition moveGraph into LogicMTask's. The partitioner will set userp() on each logic
    // vertex in the moveGraph to the MTask it belongs to.
    const std::unique_ptr<OrderMTaskGraph> mTaskGraphp = partition(moveGraph);
    if (dumpGraphLevel() >= 9) moveGraph.dumpDotFilePrefixed(tag + "_ordermv_mtasks");

    // Some variable OrderMoveVertices are not assigned to an MTask. Reroute and delete these.
    RerouteStats rerouteStats;
    for (V3GraphVertex* const vtxp : moveGraph.vertices().unlinkable()) {
        OrderMoveVertex* const mVtxp = vtxp->as<OrderMoveVertex>();
        if (!mVtxp->userp()) {
            UASSERT_OBJ(!mVtxp->logicp(), mVtxp, "Logic OrderMoveVertex not assigned to mtask");
            rerouteUnassigned(moveGraph, mVtxp, rerouteStats);
            VL_DO_DANGLING(mVtxp->unlinkDelete(&moveGraph), mVtxp);
        }
    }
    V3Stats::addStatSum("MTask graph, variables rerouted per MTask", rerouteStats.m_vertices);
    V3Stats::addStatSum("MTask graph, edges saved rerouting variables per MTask",
                        rerouteStats.m_edgesSaved);

    // Remove all edges from the move graph that cross between MTasks. Add logic to MTask lists.
    for (V3GraphVertex& vtx : moveGraph.vertices()) {
        OrderMoveVertex* const mVtxp = vtx.as<OrderMoveVertex>();
        LogicMTask* const mtaskp = static_cast<LogicMTask*>(mVtxp->userp());
        // Add to list in MTask, in MoveGraph order. This should not be necessary, but see #4993.
        mtaskp->vertexList().linkBack(mVtxp);
        // Remove edges crossing between MTasks
        for (V3GraphEdge* const edgep : mVtxp->outEdges().unlinkable()) {
            const OrderMoveVertex* const toMVtxp = edgep->top()->as<OrderMoveVertex>();
            if (mtaskp != toMVtxp->userp()) VL_DO_DANGLING(edgep->unlinkDelete(), edgep);
        }
    }
    if (dumpGraphLevel() >= 9) moveGraph.dumpDotFilePrefixed(tag + "_ordermv_pruned");

    // Create the AstExecGraph node which represents the execution of the MTask graph.
    FileLine* const flp = v3Global.rootp()->fileline();
    AstScope* const scopep = v3Global.rootp()->topScopep()->scopep();
    AstExecGraph* const execGraphp = new AstExecGraph{flp, tag, moveGraph.orderGraph().trigVscp()};
    V3Graph* const depGraphp = execGraphp->depGraphp();

    // Translate the LogicMTask graph into the corresponding ExecMTask graph,
    // which will outlive ordering.
    std::unordered_map<const LogicMTask*, ExecMTask*> logicMTaskToExecMTask;
    OrderMoveGraphSerializer serializer{moveGraph};
    V3OrderCFuncEmitter emitter{moveGraph.orderGraph().trigVscp(), tag, slow};
    // Sort LogicMTask vertices by their serial IDs.
    struct MTaskVxIdLessThan final {
        bool operator()(const V3GraphVertex* lhsp, const V3GraphVertex* rhsp) const {
            return lhsp->as<LogicMTask>()->id() < rhsp->as<LogicMTask>()->id();
        }
    };
    GraphStream<MTaskVxIdLessThan> mtaskStream{mTaskGraphp.get()};
    while (const V3GraphVertex* const vtxp = mtaskStream.nextp()) {
        const LogicMTask* const cMTaskp = vtxp->as<LogicMTask>();
        LogicMTask* const mTaskp = const_cast<LogicMTask*>(cMTaskp);

        // The entry and exit vertices only anchor the graph, they hold no logic and
        // must not become ExecMTasks.
        if (mTaskp == mTaskGraphp->entryp() || mTaskp == mTaskGraphp->exitp()) {
            UASSERT_OBJ(mTaskp->vertexList().empty(), mTaskp,
                        "Entry and exit vertices should have no logic");
            continue;
        }

        // Add initially ready vertices within this MTask to the serializer as seeds,
        // and unlink them from the vertex list in the MTask as we go. (The vertices are
        // deleted as they are emitted below, so must unlink them here.)
        while (OrderMoveVertex* const mVtxp = mTaskp->vertexList().unlinkFront()) {
            if (mVtxp->inEmpty()) serializer.addSeed(mVtxp);
        }

        // Emit all logic within the MTask as they become ready
        OrderMoveDomScope* prevDomScopep = nullptr;
        while (OrderMoveVertex* const mVtxp = serializer.getNext()) {
            // We only really care about logic vertices
            if (OrderLogicVertex* const logicp = mVtxp->logicp()) {
                // Force a new function if the domain or scope changed, for better combining.
                OrderMoveDomScope* const domScopep = &mVtxp->domScope();
                if (domScopep != prevDomScopep) emitter.forceNewFunction();
                prevDomScopep = domScopep;
                // Emit the logic under this vertex
                emitter.emitLogic(logicp);
            }
            // Can delete the vertex now
            VL_DO_DANGLING(mVtxp->unlinkDelete(&moveGraph), mVtxp);
        }

        // Create the ExecMTask
        ExecMTask* const execMTaskp = new ExecMTask{execGraphp, scopep, emitter.getStmts()};
        if (!v3Global.opt.hierBlocks().empty()) {
            execMTaskp->threads(DpiThreadsVisitor::apply(execMTaskp));
        }
        // A multi-thread hierarchical block task is placed automatically
        if (execMTaskp->threads() == 1) execMTaskp->fixedThread(mTaskp->fixedThread());
        const bool newEntry = logicMTaskToExecMTask.emplace(mTaskp, execMTaskp).second;
        UASSERT_OBJ(newEntry, mTaskp, "LogicMTasks should be processed in dependencyorder");
        UINFO(3, "Final '" << tag << "' LogicMTask " << mTaskp->id() << " maps to ExecMTask"
                           << execMTaskp->id());

        // For code analysis purposes, we can pretend the AstExecGraph runs the
        // MTasks sequentially, in some topological order that respects edges.
        // The order they are created here happens to be just such an order.
        AstCCall* const callp = new AstCCall{flp, execMTaskp->funcp()};
        callp->dtypeSetVoid();
        execGraphp->addCallsp(callp);

        // Add the dependency edges between ExecMTasks
        for (const V3GraphEdge& edge : mTaskp->inEdges()) {
            const V3GraphVertex* fromVxp = edge.fromp();
            const LogicMTask* const fromp = fromVxp->as<const LogicMTask>();
            // Skip the entry vertex, which has no ExecMTask
            if (fromp == mTaskGraphp->entryp()) continue;
            new V3GraphEdge{depGraphp, logicMTaskToExecMTask.at(fromp), execMTaskp, 1};
        }
    }

    // Delete the remaining variable vertices
    for (V3GraphVertex* const vtxp : moveGraph.vertices().unlinkable()) {
        if (!vtxp->as<OrderMoveVertex>()->logicp()) {
            VL_DO_DANGLING(vtxp->unlinkDelete(&moveGraph), vtxp);
        }
    }

    return execGraphp;
}
