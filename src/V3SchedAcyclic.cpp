// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Scheduling - break combinational cycles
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
// Combinational loops are broken by the introduction of instances of the
// 'hybrid' logic. Hybrid logic is like combinational logic, but also has
// explicit sensitivities. Any explicit sensitivity of hybrid logic suppresses
// the implicit sensitivity of the logic on the same variable. This enables us
// to cut combinational logic loops and perform ordering as if the logic is
// acyclic.  See the internals documentation for more details.
//
// To achieve this we build a dependency graph of all combinational logic in
// the design, and then breaks all combinational cycles by converting all
// combinational logic that consumes a variable driven via a 'back-edge' into
// hybrid logic. Here back-edge' just means a graph edge that points from a
// higher rank vertex to a lower rank vertex in some consistent ranking of
// the directed graph. Variables driven via a back-edge in the dependency
// graph are marked, and all combinational logic that depends on such
// variables is converted into hybrid logic, with the back-edge driven
// variables listed as explicit 'changed' sensitivities.
//
// Hybrid logic that is still implicitly sensitive to some variables, as logic
// run by changes of bits of variables it writes is (see V3Sched), is part of
// the graph too through those, as it is ordered as combinational logic on them.
// A cut adds the variable to its explicit sensitivities.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3CallTargets.h"
#include "V3EmitV.h"
#include "V3File.h"
#include "V3Graph.h"
#include "V3Sched.h"
#include "V3SenExprBuilder.h"
#include "V3SenTree.h"
#include "V3Stats.h"

#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

namespace V3Sched {

namespace {

// ##############################################################################
//  Data structures (graph types)

class SchedAcyclicLogicVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(SchedAcyclicLogicVertex, V3GraphVertex)
    const Process& m_process;  // The process this vertex represents

public:
    SchedAcyclicLogicVertex(V3Graph* graphp, const Process& process)
        : V3GraphVertex{graphp}
        , m_process{process} {}
    V3GraphVertex* clone(V3Graph* graphp) const override {
        return new SchedAcyclicLogicVertex{graphp, m_process};
    }

    const Process& process() const { return m_process; }
    AstNodeProcedure* procp() const { return m_process.m_procp; }

    // LCOV_EXCL_START // Debug code
    string name() const override VL_MT_STABLE { return procp()->fileline()->ascii(); };
    string dotShape() const override { return "rectangle2"; }
    // LCOV_EXCL_STOP
};

class SchedAcyclicVarVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(SchedAcyclicVarVertex, V3GraphVertex)
    AstVarScope* const m_vscp;  // The AstVarScope this vertex represents

public:
    SchedAcyclicVarVertex(V3Graph* graphp, AstVarScope* vscp)
        : V3GraphVertex{graphp}
        , m_vscp{vscp} {}
    AstVarScope* vscp() const { return m_vscp; }
    AstVar* varp() const { return m_vscp->varp(); }
    V3GraphVertex* clone(V3Graph* graphp) const override {
        return new SchedAcyclicVarVertex{graphp, vscp()};
    }

    // LCOV_EXCL_START // Debug code
    string name() const override VL_MT_STABLE { return m_vscp->name(); }
    string dotShape() const override { return "ellipse"; }
    string dotColor() const override { return "blue"; }
    // LCOV_EXCL_STOP
};

class Graph final : public V3Graph {
    string loopsVertexCb(V3GraphVertex* vtxp) override {
        if (SchedAcyclicLogicVertex* const lvtxp = vtxp->cast<SchedAcyclicLogicVertex>()) {
            AstNode* const procp = lvtxp->procp();
            std::string logicName = procp->prettyTypeNameQ();
            if (const AstAlways* const alwaysp = VN_CAST(procp, Always)) {
                if (alwaysp->keyword() == VAlwaysKwd::CONT_ASSIGN) {
                    logicName = "ASSIGNW";  // Keep using historiacl name until we have better
                }
            }
            return procp->fileline()->warnOther() + "     Example path: " + logicName + "\n";
        } else {
            SchedAcyclicVarVertex* const vvtxp = vtxp->as<SchedAcyclicVarVertex>();
            AstVarScope* const vscp = vvtxp->vscp();
            return vscp->fileline()->warnOther() + "     Example path: " + vscp->prettyName()
                   + "\n";
        }
    }
};

//##############################################################################
// Algorithm implementation

std::unique_ptr<Graph> buildGraph(const ProcessList& combLogic, const ProcessList& hybridLogic) {
    std::unique_ptr<Graph> graphp{new Graph};

    // AstVarScope::user1() -> VarVertx
    const VNUser1InUse user1InUse;
    const auto getVarVertex = [&](AstVarScope* vscp) {
        if (!vscp->user1p()) vscp->user1p(new SchedAcyclicVarVertex{graphp.get(), vscp});
        return vscp->user1u().to<SchedAcyclicVarVertex*>();
    };

    const auto addEdge = [&](V3GraphVertex* fromp, V3GraphVertex* top, int weight, bool cuttable) {
        new V3GraphEdge{graphp.get(), fromp, top, weight, cuttable};
    };

    const auto addProcess = [&](const Process& process) {
        AstNodeProcedure* const nodep = process.m_procp;
        // Can safely ignore Postponed as we generate them all
        if (VN_IS(nodep, AlwaysPostponed)) return;

        SchedAcyclicLogicVertex* const lvtxp = new SchedAcyclicLogicVertex{graphp.get(), process};
        const VNUser2InUse user2InUse;
        const VNUser3InUse user3InUse;

        util::foreachLogicAccess(nodep, [&](AstVarScope* vscp, VAccess access) {
            SchedAcyclicVarVertex* const vvtxp = getVarVertex(vscp);
            // We want to cut the narrowest signals. Breaking a cycle on a variable whose
            // changes cannot be detected is unsupported, so cut one only as a last resort.
            // Rather than any other, cut an inout of the top: it is written from outside the
            // model as well, which must run the logic that drives it.
            const int weight = !SenExprBuilder::isSupportedDType(vscp->dtypep())
                                   ? V3GraphEdge::WEIGHT_LAST_RESORT
                               : vscp->varp()->isPrimaryInish() && !vscp->varp()->isSc()
                                   ? 1
                                   : (vscp->width() / 8 + 1) * 1024;
            // If written, add logic -> var edge
            if (access.isWriteOrRW() && !vscp->varp()->ignoreSchedWrite() && !vscp->user2SetOnce())
                addEdge(lvtxp, vvtxp, weight, true);
            // If read, add var -> logic edge
            if (access.isReadOrRW() && !vscp->user3SetOnce() && process.m_implicitSen.count(vscp))
                addEdge(vvtxp, lvtxp, weight, true);
        });
    };
    for (const Process& process : combLogic) {
        UASSERT_OBJ(process.m_senTreep->hasCombo(), process.m_procp, "Not combinational logic");
        addProcess(process);
    }
    for (const Process& process : hybridLogic) {
        // Hybrid logic ordered as combinational logic on some variables
        if (process.m_implicitSen.empty()) continue;
        for (const AstSenItem* itemp = process.m_senTreep->sensesp(); itemp;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            UASSERT_OBJ(itemp->edgeType() == VEdgeType::ET_HYBRID, process.m_procp,
                        "Hybrid logic with implicit sensitivities and other triggers");
        }
        addProcess(process);
    }

    return graphp;
}

void removeNonCyclic(Graph* graphp) {
    // Work queue
    std::vector<V3GraphVertex*> queue;

    const auto enqueue = [&](V3GraphVertex* vtxp) {
        if (vtxp->user()) return;  // Already in queue
        vtxp->user(1);
        queue.push_back(vtxp);
    };

    // Start with vertices with no inputs or outputs
    for (V3GraphVertex& vtx : graphp->vertices()) {
        if (vtx.inEmpty() || vtx.outEmpty()) enqueue(&vtx);
    }

    // Iterate while we still have candidates
    while (!queue.empty()) {
        // Pop next candidate
        V3GraphVertex* const vtxp = queue.back();
        queue.pop_back();
        vtxp->user(0);  // No longer in queue

        if (vtxp->inEmpty()) {
            // Enqueue children for consideration, remove out edges, and delete this vertex
            for (V3GraphEdge* const edgep : vtxp->outEdges().unlinkable()) {
                enqueue(edgep->top());
                VL_DO_DANGLING(edgep->unlinkDelete(), edgep);
            }
            VL_DO_DANGLING(vtxp->unlinkDelete(graphp), vtxp);
        } else if (vtxp->outEmpty()) {
            // Enqueue parents for consideration, remove in edges, and delete this vertex
            for (V3GraphEdge* const edgep : vtxp->inEdges().unlinkable()) {
                enqueue(edgep->fromp());
                VL_DO_DANGLING(edgep->unlinkDelete(), edgep);
            }
            VL_DO_DANGLING(vtxp->unlinkDelete(graphp), vtxp);
        }
    }
}

// Has this VarVertex been cut? (any edges in or out has been cut)
bool isCut(const SchedAcyclicVarVertex* vtxp) {
    for (const V3GraphEdge& edge : vtxp->inEdges()) {
        if (edge.weight() == 0) return true;
    }
    for (const V3GraphEdge& edge : vtxp->outEdges()) {
        if (edge.weight() == 0) return true;
    }
    return false;
}

std::vector<SchedAcyclicVarVertex*> findCutVertices(Graph* graphp) {
    // List of cut vertices being computed here
    std::vector<SchedAcyclicVarVertex*> result;
    const VNUser1InUse user1InUse;  // bool: already added to result

    // Statistics
    size_t nCyclicVtxs = 0;  // Number of vertices that are part of an SCC (cycle)
    size_t nCyclicVars = 0;  // Number of variables that are part of an SCC (cycle)
    std::unordered_set<uint32_t> sccs;  // Unique SCC colors

    for (V3GraphVertex& vtx : graphp->vertices()) {
        if (!vtx.color()) continue;  // Not part of an SCC (cycle), can ignore
        ++nCyclicVtxs;
        if (SchedAcyclicVarVertex* const vvtxp = vtx.cast<SchedAcyclicVarVertex>()) {
            ++nCyclicVars;
            if (!vvtxp->vscp()->user1SetOnce() && isCut(vvtxp)) result.push_back(vvtxp);
        }
        // Don't bother counting if not dumping statistics
        if (v3Global.opt.stats()) sccs.insert(vtx.color());
    }

    V3Stats::addStat("Scheduling, Cycles, cyclic variables", nCyclicVars);
    V3Stats::addStat("Scheduling, Cycles, cyclic logic blocks", nCyclicVtxs - nCyclicVars);
    V3Stats::addStat("Scheduling, Cycles, unique SCCs", sccs.size());
    V3Stats::addStat("Scheduling, Cycles, cut variables", result.size());

    return result;
}

void resetEdgeWeights(const std::vector<SchedAcyclicVarVertex*>& cutVertices) {
    for (SchedAcyclicVarVertex* const vvtxp : cutVertices) {
        for (V3GraphEdge& e : vvtxp->inEdges()) e.weight(1);
        for (V3GraphEdge& e : vvtxp->outEdges()) e.weight(1);
    }
}

// A VarVertex together with its fanout
using Candidate = std::pair<SchedAcyclicVarVertex*, unsigned>;

// Gather all splitting candidates that are in the same SCC as the given vertex
void gatherSCCCandidates(V3GraphVertex* vtxp, std::vector<Candidate>& candidates) {
    if (vtxp->user()) return;  // Already done
    vtxp->user(true);

    if (SchedAcyclicVarVertex* const vvtxp = vtxp->cast<SchedAcyclicVarVertex>()) {
        AstVar* const varp = vvtxp->varp();
        const string name = varp->prettyName();
        if (!varp->user3SetOnce()  // Only consider each AstVar once
            && varp->width() != 1  // Ignore 1-bit signals (they cannot be split further)
            && name.find("__Vdly") == string::npos  // Ignore internal signals
            && name.find("__Vcell") == string::npos) {
            // Also compute the fanout of this vertex
            const unsigned fanout = vtxp->outEdges().size();
            candidates.emplace_back(vvtxp, fanout);
        }
    }

    // Iterate through all the vertices within the same strongly connected component (same color)
    for (V3GraphEdge& edge : vtxp->outEdges()) {
        V3GraphVertex* const top = edge.top();
        if (top->color() == vtxp->color()) gatherSCCCandidates(top, candidates);
    }
    for (V3GraphEdge& edge : vtxp->inEdges()) {
        V3GraphVertex* const fromp = edge.fromp();
        if (fromp->color() == vtxp->color()) gatherSCCCandidates(fromp, candidates);
    }
}

// Find all variables in a loop (SCC) that are candidates for splitting to break loops.
std::string reportLoopVars(FileLine* /*warnFl*/, Graph* graphp, SchedAcyclicVarVertex* vvtxp) {
    std::ostringstream ss;
    // Vector of variables in UNOPTFLAT loop that are candidates for splitting.
    std::vector<Candidate> candidates;
    {
        // AstNode::user3 is used to mark if we have done a particular variable.
        // V3GraphVertex::user is used to mark if we have seen this vertex before.
        const VNUser3InUse user3InUse;
        graphp->userClearVertices();
        gatherSCCCandidates(vvtxp, candidates);
        graphp->userClearVertices();
    }

    // Possible we only have candidates the user cannot do anything about, so don't bother them.
    if (candidates.empty()) return "";

    // There may be a very large number of candidates, so only report up to 10 of the "most
    // important" signals.
    unsigned splittable = 0;
    const auto reportFirst10
        = [&](std::function<bool(const Candidate&, const Candidate&)> less) -> string {
        std::stable_sort(candidates.begin(), candidates.end(), less);
        std::ostringstream ss2;
        for (size_t i = 0; i < 10; i++) {
            if (i == candidates.size()) break;
            const Candidate& candidate = candidates[i];
            AstVar* const varp = candidate.first->varp();

            ss2 << V3Error::warnMore() << "    " << varp->fileline() << ' ' << varp->prettyName()
                << ", width " << std::dec << varp->width() << ", circular fanout "
                << candidate.second;
            if (!varp->cannotSplitKindReason()) {
                ss2 << ", can split_var";
                ++splittable;
            }
            ss2 << '\n';
        }
        return ss2.str();
    };

    // Widest variables
    ss << V3Error::warnMore() << "... Widest variables candidate to splitting:\n"
       << reportFirst10([](const Candidate& a, const Candidate& b) {
              return a.first->varp()->width() > b.first->varp()->width();
          });

    // Highest fanout
    ss << V3Error::warnMore() << "... Candidates with the highest fanout:\n"
       << reportFirst10([](const Candidate& a, const Candidate& b) {  //
              return a.second > b.second;
          });

    if (splittable) {
        ss << V3Error::warnMore()
           << "... Suggest add /*verilator split_var*/ to appropriate variables above.\n";
    }
    V3Stats::addStat("Scheduling, split_var, candidates", splittable);
    return ss.str();
}

// Finds the interface members that logic accesses through virtual interfaces. An assignment to
// 'vif.a' counts as a write of 'vif', so logic also reading 'vif.b' is a cycle at 'vif', though
// 'vif' does not change by it. Cut there, it is not sensitive to 'vif' anymore, so must be to the
// members read.
class VirtIfaceAccesses final {
    // What the methods a call may run access of interfaces, with the functions they call
    struct MethodAccess final {
        std::vector<const AstVar*> m_ownReadps;  // Members read of the instance called
        std::unordered_set<const AstVar*> m_writeps;  // Members written, of any instance
        bool m_readsOthers = false;  // Whether it reads members of other instances
    };

    const VirtIfaceTriggers& m_triggers;
    std::unique_ptr<V3CallTargets> m_callTargetsp;  // Once needed
    std::unordered_map<const AstCFunc*, MethodAccess> m_accesses;  // By function called

    const MethodAccess& accessOf(const AstNodeCCall* callp) {
        const auto pair = m_accesses.emplace(callp->funcp(), MethodAccess{});
        MethodAccess& result = pair.first->second;
        if (!pair.second) return result;
        if (!m_callTargetsp) m_callTargetsp = V3CallTargets::build();
        std::unordered_set<const AstVar*> readps;
        for (const AstCFunc* const targetp : m_callTargetsp->getTargets(callp)) {
            const AstScope* instancep = nullptr;  // The first one accessed is the one called
            std::unordered_set<const AstCFunc*> seenps{targetp};
            std::vector<const AstCFunc*> stack{targetp};
            while (!stack.empty()) {
                const AstCFunc* const funcp = stack.back();
                stack.pop_back();
                funcp->foreach([&](const AstNodeExpr* nodep) {
                    if (const AstNodeCCall* const subp = VN_CAST(nodep, NodeCCall)) {
                        for (const AstCFunc* const subTargetp : m_callTargetsp->getTargets(subp)) {
                            if (seenps.insert(subTargetp).second) stack.push_back(subTargetp);
                        }
                    } else if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                        if (refp->access().isWriteOrRW()) result.m_writeps.insert(refp->varp());
                        if (VirtIfaceReads::isVirtIfaceRead(refp)) result.m_readsOthers = true;
                    } else if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                        const AstScope* const scopep = refp->varScopep()->scopep();
                        if (refp->varp()->isFuncLocal() || !VN_IS(scopep->modp(), Iface)) return;
                        if (!instancep) instancep = scopep;
                        if (refp->access().isWriteOrRW()) result.m_writeps.insert(refp->varp());
                        if (scopep != instancep) {
                            result.m_readsOthers = true;
                        } else if (refp->access().isReadOrRW()
                                   && readps.insert(refp->varp()).second) {
                            result.m_ownReadps.push_back(refp->varp());
                        }
                    }
                });
            }
        }
        return result;
    }

    // The virtual interface a method is called through, if any. The call is of a method of a
    // member of it (see V3Task).
    static AstNodeExpr* calledThrough(const AstNodeCCall* callp) {
        const AstCMethodCall* const methodp = VN_CAST(callp, CMethodCall);
        const AstMemberRef* const refp = methodp ? VN_CAST(methodp->fromp(), MemberRef) : nullptr;
        return refp && VirtIfaceReads::isVirtIfaceRead(refp) ? refp->fromp() : nullptr;
    }
    // The select of an element or bits at a constant position from the node, if any
    static const AstNodeExpr* constSelect(const AstNode* nodep) {
        if (const AstArraySel* const selp = VN_CAST(nodep->backp(), ArraySel)) {
            return selp->fromp() == nodep && VN_IS(selp->bitp(), Const) ? selp : nullptr;
        }
        const AstSel* const selp = VN_CAST(nodep->backp(), Sel);
        return selp && selp->fromp() == nodep && VN_IS(selp->lsbp(), Const) ? selp : nullptr;
    }
    // Whether two expressions select the same virtual interface, be it to read or to write
    static bool sameSelect(const AstNode* ap, const AstNode* bp) {
        while (true) {
            const AstMemberRef* const aMemberp = VN_CAST(ap, MemberRef);
            const AstMemberRef* const bMemberp = VN_CAST(bp, MemberRef);
            const AstArraySel* const aSelp = VN_CAST(ap, ArraySel);
            const AstArraySel* const bSelp = VN_CAST(bp, ArraySel);
            if (aMemberp && bMemberp) {
                if (aMemberp->varp() != bMemberp->varp()) return false;
                ap = aMemberp->fromp();
                bp = bMemberp->fromp();
            } else if (aSelp && bSelp) {
                if (!aSelp->bitp()->sameTree(bSelp->bitp())) return false;
                ap = aSelp->fromp();
                bp = bSelp->fromp();
            } else if (VN_IS(ap, StructSel) && VN_IS(bp, StructSel)) {
                if (ap->name() != bp->name()) return false;
                ap = VN_AS(ap, StructSel)->fromp();
                bp = VN_AS(bp, StructSel)->fromp();
            } else {
                const AstVarRef* const aRefp = VN_CAST(ap, VarRef);
                const AstVarRef* const bRefp = VN_CAST(bp, VarRef);
                return aRefp && bRefp && aRefp->varScopep() == bRefp->varScopep();
            }
        }
    }
    // Whether the parts of the same member that two references select may overlap
    static bool mayOverlap(const AstNodeExpr* ap, const AstNodeExpr* bp) {
        while (true) {
            ap = constSelect(ap);
            bp = constSelect(bp);
            if (!ap || !bp) return true;
            if (const AstSel* const aSelp = VN_CAST(ap, Sel)) {
                const AstSel* const bSelp = VN_CAST(bp, Sel);
                return !bSelp
                       || (aSelp->lsbConst() < bSelp->lsbConst() + bSelp->widthConst()
                           && bSelp->lsbConst() < aSelp->lsbConst() + aSelp->widthConst());
            }
            if (!VN_IS(bp, ArraySel)) return true;
            if (!VN_AS(ap, ArraySel)->bitp()->sameTree(VN_AS(bp, ArraySel)->bitp())) return false;
        }
    }

    // Call 'f' on the variables that select a virtual interface
    template <typename T_Func>
    static void foreachRoot(const AstNodeExpr* handlep, const T_Func& f) {
        handlep->foreach([&](const AstVarRef* refp) { f(refp->varScopep()); });
    }

public:
    explicit VirtIfaceAccesses(const VirtIfaceTriggers& triggers)
        : m_triggers{triggers} {}

    // Variable selecting virtual interfaces -> members of them accessed
    using MemberMap = std::unordered_map<const AstVarScope*, std::unordered_set<const AstVar*>>;
    struct Members final {
        MemberMap m_reads;  // Members read
        MemberMap m_writes;  // Members written
        bool m_unknown = false;  // Accesses may be of others
    };
    // The members that logic accesses, leaving out the reads of what it writes itself
    Members membersOf(const AstNodeProcedure* procp) {
        Members result;
        procp->foreach([&](const AstNodeExpr* nodep) {
            if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                if (!VirtIfaceReads::isVirtIfaceRead(refp)) return;
                foreachRoot(refp->fromp(), [&](const AstVarScope* vscp) {
                    if (refp->access().isReadOrRW()) result.m_reads[vscp].insert(refp->varp());
                    if (refp->access().isWriteOrRW()) result.m_writes[vscp].insert(refp->varp());
                });
            } else if (const AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall)) {
                const AstNodeExpr* const handlep = calledThrough(callp);
                const MethodAccess& access = accessOf(callp);
                if (!handlep || access.m_readsOthers) {
                    // Of no interest if it accesses no interface
                    if (access.m_readsOthers || !access.m_ownReadps.empty()
                        || !access.m_writeps.empty()) {
                        result.m_unknown = true;
                    }
                    return;
                }
                foreachRoot(handlep, [&](const AstVarScope* vscp) {
                    result.m_reads[vscp].insert(access.m_ownReadps.begin(),
                                                access.m_ownReadps.end());
                    result.m_writes[vscp].insert(access.m_writeps.begin(), access.m_writeps.end());
                });
            }
        });
        for (const auto& pair : result.m_writes) {
            const auto it = result.m_reads.find(pair.first);
            if (it == result.m_reads.end()) continue;
            for (const AstVar* const varp : pair.second) it->second.erase(varp);
        }
        return result;
    }

    // Call 'f' on a new expression for each read of the logic, given the variables cut. What the
    // logic writes itself does not run it (IEEE 1800-2023 9.2.2.2.1), and might do so forever.
    void foreachRead(AstNodeProcedure* procp, const std::vector<AstVarScope*>& cutps,
                     const std::function<void(AstNodeExpr*)>& f) {
        const std::unordered_set<const AstVarScope*> cuts{cutps.begin(), cutps.end()};
        const auto isCut = [&](const AstNodeExpr* handlep) {
            return handlep->exists(
                [&](const AstVarRef* refp) { return cuts.count(refp->varScopep()); });
        };
        // Whether logic uses a virtual interface that is, or is held in, a variable cut
        if (!procp->exists([&](const AstNodeExpr* nodep) {
                const AstNodeDType* const dtypep = nodep->dtypep();
                const AstIfaceRefDType* const ifacep
                    = dtypep ? VN_CAST(dtypep->skipRefp(), IfaceRefDType) : nullptr;
                return ifacep && ifacep->isVirtual() && isCut(nodep);
            })) {
            return;
        }
        // An 'always @*' does not run on what is only read in functions (IEEE 1800-2023 9.4.2.2)
        const AstAlways* const alwaysp = VN_CAST(procp, Always);
        const bool star = alwaysp && alwaysp->comboStar();
        std::vector<AstMemberRef*> readps;
        std::unordered_map<const AstVar*, std::vector<const AstMemberRef*>> writeps;
        std::vector<AstNodeCCall*> callps;
        std::unordered_set<const AstVarScope*> assigned;  // Variables, not members of one
        std::unordered_set<const AstVar*> callWriteps;  // Members written by functions called
        std::set<size_t> sets;  // Members read of any instance (see VirtIfaceReads)
        procp->foreach([&](AstNodeExpr* nodep) {
            if (AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                if (!VirtIfaceReads::isVirtIfaceRead(refp)) return;
                if (refp->access().isReadOrRW() && !(star && refp->inFTask())) {
                    readps.push_back(refp);
                }
                if (refp->access().isWriteOrRW()) writeps[refp->varp()].push_back(refp);
            } else if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                if (refp->access().isWriteOrRW() && !util::selectsVirtIface(refp)) {
                    assigned.insert(refp->varScopep());
                }
            } else if (AstNodeCCall* const callp = VN_CAST(nodep, NodeCCall)) {
                if (!star) callps.push_back(callp);
                const MethodAccess& access = accessOf(callp);
                callWriteps.insert(access.m_writeps.begin(), access.m_writeps.end());
            }
        });
        const auto addSets = [&](const VirtIfaceReads::Sets& indices) {
            sets.insert(indices.begin(), indices.end());
        };
        // Whether the virtual interface selected is known where triggers are computed
        const auto isKnown = [&](const AstNodeExpr* handlep) {
            return handlep->forall([&](const AstNode* nodep) {
                if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                    return !refp->varp()->isFuncLocal() && !assigned.count(refp->varScopep());
                }
                return VN_IS(nodep, MemberRef) || VN_IS(nodep, ArraySel) || VN_IS(nodep, StructSel)
                       || VN_IS(nodep, Const);
            });
        };
        const auto isOwn = [&](const AstVar* varp, const AstNodeExpr* handlep,
                               const AstMemberRef* refp) {
            const auto it = writeps.find(varp);
            if (it == writeps.end()) return false;
            return std::any_of(
                it->second.begin(), it->second.end(), [&](const AstMemberRef* ownp) {
                    return sameSelect(ownp->fromp(), handlep) && (!refp || mayOverlap(ownp, refp));
                });
        };
        for (const AstMemberRef* const refp : readps) {
            if (!isKnown(refp->fromp())) {
                addSets(m_triggers.m_reads.forMemberRef(refp));
            } else if (isCut(refp->fromp()) && SenExprBuilder::isSupportedDType(refp->dtypep())
                       && !isOwn(refp->varp(), refp->fromp(), refp)) {
                const AstNodeExpr* readp = refp;
                while (const AstNodeExpr* const selp = constSelect(readp)) readp = selp;
                AstNodeExpr* const newp = const_cast<AstNodeExpr*>(readp)->cloneTree(false);
                newp->foreach([](AstMemberRef* np) {
                    np->access(VAccess::READ);
                    np->inFTask(false);
                });
                newp->foreach([](AstVarRef* np) { np->access(VAccess::READ); });
                f(newp);
            }
        }
        for (const AstNodeCCall* const callp : callps) {
            const AstNodeExpr* const handlep = calledThrough(callp);
            const MethodAccess& access = accessOf(callp);
            if (!handlep || access.m_readsOthers || !isKnown(handlep)) {
                addSets(VN_IS(callp, CMethodCall)
                            ? m_triggers.m_reads.forMethodCall(callp->funcp())
                            : m_triggers.m_reads.forCall(callp->funcp()));
                continue;
            }
            if (!isCut(handlep)) continue;
            for (const AstVar* const varp : access.m_ownReadps) {
                if (callWriteps.count(varp) || isOwn(varp, handlep, nullptr)) continue;
                if (!SenExprBuilder::isSupportedDType(varp->dtypep())) continue;
                AstNodeExpr* const fromp = const_cast<AstNodeExpr*>(handlep)->cloneTree(false);
                fromp->foreach([](AstMemberRef* np) {
                    np->access(VAccess::READ);
                    np->inFTask(false);
                });
                fromp->foreach([](AstVarRef* np) { np->access(VAccess::READ); });
                AstMemberRef* const newp
                    = new AstMemberRef{callp->fileline(), fromp, const_cast<AstVar*>(varp)};
                newp->access(VAccess::READ);
                f(newp);
            }
        }
        for (const size_t index : sets) {
            for (AstVarScope* const vscp : m_triggers.m_reads.set(index)) {
                if (callWriteps.count(vscp->varp()) || writeps.count(vscp->varp())) break;
                if (!SenExprBuilder::isSupportedDType(vscp->dtypep())) break;
                f(new AstVarRef{procp->fileline(), vscp, VAccess::READ});
            }
        }
    }
};

// Return the variables cycles are at only as virtual interfaces, not by the members of them read
// and written, given the vertices left are those of cycles
std::unordered_set<const AstVarScope*> onlyVirtIfaceCycles(Graph* graphp,
                                                           VirtIfaceAccesses& virtIfaceAccesses) {
    // The same graph, with a vertex for each member instead of one for the virtual interface
    std::unordered_set<const AstVarScope*> result;
    V3Graph memberGraph;
    std::unordered_map<const V3GraphVertex*, V3GraphVertex*> vtxps;
    std::map<std::pair<const V3GraphVertex*, const AstVar*>, V3GraphVertex*> memberps;
    const auto copyOf = [&](const V3GraphVertex* vtxp) {
        V3GraphVertex*& copyp = vtxps[vtxp];
        if (!copyp) copyp = new V3GraphVertex{&memberGraph};
        return copyp;
    };
    const auto memberOf = [&](const V3GraphVertex* vtxp, const AstVar* varp) {
        V3GraphVertex*& memberp = memberps[{vtxp, varp}];
        if (!memberp) memberp = new V3GraphVertex{&memberGraph};
        return memberp;
    };
    std::unordered_map<const AstVarScope*, const V3GraphVertex*> varVtxps;
    for (const V3GraphVertex& vtx : graphp->vertices()) {
        const SchedAcyclicVarVertex* const vvtxp = vtx.cast<SchedAcyclicVarVertex>();
        if (vvtxp) varVtxps.emplace(vvtxp->vscp(), &vtx);
    }
    for (V3GraphVertex& vtx : graphp->vertices()) {
        SchedAcyclicLogicVertex* const lvtxp = vtx.cast<SchedAcyclicLogicVertex>();
        if (!lvtxp) continue;
        V3GraphVertex* const logicp = copyOf(&vtx);
        const auto addEdge = [&](V3GraphVertex* varVtxp, bool read) {
            new V3GraphEdge{&memberGraph, read ? varVtxp : logicp, read ? logicp : varVtxp, 1};
        };
        VirtIfaceAccesses::Members members = virtIfaceAccesses.membersOf(lvtxp->procp());
        if (members.m_unknown) members = {};
        const auto addMembers = [&](const VirtIfaceAccesses::MemberMap& map, bool read) {
            for (const auto& pair : map) {
                const auto it = varVtxps.find(pair.first);
                if (it == varVtxps.end()) continue;
                result.insert(pair.first);
                for (const AstVar* const varp : pair.second) {
                    addEdge(memberOf(it->second, varp), read);
                }
            }
        };
        addMembers(members.m_reads, true);
        addMembers(members.m_writes, false);
        for (V3GraphEdge& edge : vtx.inEdges()) {
            const SchedAcyclicVarVertex* const vvtxp = edge.fromp()->as<SchedAcyclicVarVertex>();
            if (!members.m_reads.count(vvtxp->vscp())) addEdge(copyOf(vvtxp), true);
        }
        for (V3GraphEdge& edge : vtx.outEdges()) {
            const SchedAcyclicVarVertex* const vvtxp = edge.top()->as<SchedAcyclicVarVertex>();
            if (!members.m_writes.count(vvtxp->vscp())) addEdge(copyOf(vvtxp), false);
        }
    }
    // One also accessed itself is each of its members
    for (const auto& pair : memberps) {
        const auto it = vtxps.find(pair.first.first);
        if (it == vtxps.end()) continue;
        new V3GraphEdge{&memberGraph, it->second, pair.second, 1};
        new V3GraphEdge{&memberGraph, pair.second, it->second, 1};
    }
    memberGraph.stronglyConnected(&V3GraphEdge::followAlwaysTrue);
    const auto erase = [&](const V3GraphVertex* vtxp, const V3GraphVertex* copyp) {
        const SchedAcyclicVarVertex* const vvtxp = vtxp->cast<SchedAcyclicVarVertex>();
        if (vvtxp && copyp->color()) result.erase(vvtxp->vscp());
    };
    for (const auto& pair : vtxps) erase(pair.first, pair.second);
    for (const auto& pair : memberps) erase(pair.first.first, pair.second);
    return result;
}

void reportCycles(Graph* graphp, const std::vector<SchedAcyclicVarVertex*>& cutVertices,
                  VirtIfaceAccesses& virtIfaceAccesses) {
    std::unordered_set<const AstVarScope*> onlyVirtIfaces;
    if (v3Global.hasVirtIfaces()) onlyVirtIfaces = onlyVirtIfaceCycles(graphp, virtIfaceAccesses);

    for (SchedAcyclicVarVertex* vvtxp : cutVertices) {
        AstVarScope* const vscp = vvtxp->vscp();
        if (onlyVirtIfaces.count(vscp)) continue;
        FileLine* const flp = vscp->fileline();

        // First v3warn not inside warnIsOff so we can see the suppressions with --debug
        if (flp->warnIsOff(V3ErrorCode::UNOPTFLAT)) {
            // First v3warn not inside warnIsOff so we can see the suppressions with --debug
            vscp->v3warn(UNOPTFLAT, "Signal unoptimizable: Circular combinational logic: "
                                        << vscp->prettyNameQ());
        } else {
            vscp->v3warn(UNOPTFLAT,
                         "Signal unoptimizable: Circular combinational logic: "
                             << vscp->prettyNameQ() << '\n'
                             << vscp->warnContextPrimary()
                             << V3Error::warnAdditionalInfo()
                             // Calls Graph::loopsVertexCb
                             << graphp->reportLoops(&V3GraphEdge::followAlwaysTrue, vvtxp)
                             // Report candidate variables for splitting
                             << (v3Global.opt.reportUnoptflat()
                                     ? reportLoopVars(vscp->fileline(), graphp, vvtxp)
                                     : ""));
            // Complain just once
            flp->modifyWarnOff(V3ErrorCode::UNOPTFLAT, true);
            // Create a subgraph for the UNOPTFLAT loop
            if (v3Global.opt.reportUnoptflat()) {
                V3Graph loopGraph;
                graphp->subtreeLoops(&V3GraphEdge::followAlwaysTrue, vvtxp, &loopGraph);
                loopGraph.dumpDotFilePrefixedAlways("unoptflat");
            }
        }
    }
}

void dumpSccs(V3Graph* graphp) {
    // Map from SCC color to vertices in that SCC
    std::map<uint32_t, std::vector<V3GraphVertex*>> scc2Vtxps;

    // Gather all vertices in each SCC
    for (V3GraphVertex& vtx : graphp->vertices()) {
        if (!vtx.color()) continue;
        scc2Vtxps[vtx.color()].push_back(&vtx);
    }

    // Dump Verilog for each SCC into separate files
    for (const auto& pair : scc2Vtxps) {
        const uint32_t color = pair.first;
        const std::vector<V3GraphVertex*>& vtxps = pair.second;

        // Open dump file
        const std::string fname
            = v3Global.debugFilename("sched_scc_" + std::to_string(color) + ".v");
        const std::unique_ptr<std::ofstream> ofp{V3File::new_ofstream(fname)};
        if (ofp->fail()) v3fatal("Can't write file: " << fname);

        // Write header
        *ofp << "// SCC " << color << ", size: " << vtxps.size() << "\n\n";

        // Dump variables
        *ofp << "//////////////////////////////////////////////////////////////////////\n";
        *ofp << "// Variables\n";
        *ofp << "//////////////////////////////////////////////////////////////////////\n";
        *ofp << "\n";
        for (V3GraphVertex* vtxp : vtxps) {
            const SchedAcyclicVarVertex* const vvtxp = vtxp->cast<SchedAcyclicVarVertex>();
            if (!vvtxp) continue;
            AstVarScope* const vscp = vvtxp->vscp();
            *ofp << "// " << vscp->fileline()->ascii() << "\n";
            *ofp << "// " << vscp->prettyName() << "\n";
            V3EmitV::debugVerilogForTree(vscp->varp(), *ofp);
            *ofp << "\n";
        }

        // Dump logic
        *ofp << "\n";
        *ofp << "//////////////////////////////////////////////////////////////////////\n";
        *ofp << "// Logic\n";
        *ofp << "//////////////////////////////////////////////////////////////////////\n";
        *ofp << "\n";
        for (V3GraphVertex* vtxp : vtxps) {
            const SchedAcyclicLogicVertex* const lvtxp = vtxp->cast<SchedAcyclicLogicVertex>();
            if (!lvtxp) continue;
            *ofp << "// " << lvtxp->procp()->fileline()->ascii() << "\n";
            V3EmitV::debugVerilogForTree(lvtxp->procp(), *ofp);
            *ofp << "\n";
        }
    }
}

ProcessList fixCuts(AstNetlist* netlistp, ProcessList& combinationalLogic,
                    ProcessList& hybridLogic,
                    const std::vector<SchedAcyclicVarVertex*>& cutVertices,
                    VirtIfaceAccesses& virtIfaceAccesses) {
    const VNUser1InUse user1InUse;  // AstNodeProcedure::user1() -> bool: already in 'lvtxps'

    // For all logic that reads a cut vertex, build a map from logic -> list of cut AstVarScope
    // they read. Also build a vector of the involved logic for deterministic results.
    std::unordered_map<SchedAcyclicLogicVertex*, std::vector<AstVarScope*>> lvtx2Cuts;
    std::vector<SchedAcyclicLogicVertex*> lvtxps;
    for (SchedAcyclicVarVertex* const vvtxp : cutVertices) {
        for (V3GraphEdge& edge : vvtxp->outEdges()) {
            SchedAcyclicLogicVertex* const lvtxp
                = static_cast<SchedAcyclicLogicVertex*>(edge.top());
            if (!lvtxp->procp()->user1SetOnce()) lvtxps.push_back(lvtxp);
            lvtx2Cuts[lvtxp].push_back(vvtxp->vscp());
        }
    }

    // Make the logic reading cut vertices use a hybrid sensitivity (combinational, but with some
    // explicit additional triggers on the cut variables). Hybrid logic keeps its explicit
    // sensitivities and gets the cut variables in addition.
    struct Fix final {
        // cppcheck-suppress unusedStructMember  // Read through 'fixes'
        AstSenTree* senTreep;  // The new sensitivities
        // cppcheck-suppress unusedStructMember  // Read through 'fixes'
        const std::vector<AstVarScope*>* cutsp;  // The cut variables it reads
    };
    std::unordered_map<const AstNodeProcedure*, Fix> fixes;
    SenTreeFinder finder{netlistp};
    for (SchedAcyclicLogicVertex* const lvtxp : lvtxps) {
        const Process& process = lvtxp->process();
        FileLine* const flp = process.m_procp->fileline();
        AstSenItem* senItemsp = nullptr;
        if (!process.m_senTreep->hasCombo()) {
            senItemsp = process.m_senTreep->sensesp()->cloneTree(true);
        }
        for (AstVarScope* const vscp : lvtx2Cuts[lvtxp]) {
            AstVarRef* const refp = new AstVarRef{flp, vscp, VAccess::READ};
            AstSenItem* const nextp = new AstSenItem{flp, VEdgeType::ET_HYBRID, refp};
            senItemsp = AstNode::addNext(senItemsp, nextp);
        }
        virtIfaceAccesses.foreachRead(process.m_procp, lvtx2Cuts[lvtxp], [&](AstNodeExpr* exprp) {
            AstNode::addNext(senItemsp, new AstSenItem{flp, VEdgeType::ET_HYBRID, exprp});
        });
        AstSenTree* const senTreep = new AstSenTree{flp, senItemsp};
        fixes.emplace(process.m_procp, Fix{finder.getSenTree(senTreep), &lvtx2Cuts[lvtxp]});
        // SenTreeFinder::getSenTree clones, so clean up
        VL_DO_DANGLING(senTreep->deleteTree(), senTreep);
    }
    // Whether 'process' reads a cut vertex, then giving it its new sensitivities, of which the
    // explicit ones are no longer implicit
    const auto fix = [&](Process& process) {
        const auto it = fixes.find(process.m_procp);
        if (it == fixes.end()) return false;
        process.m_senTreep = it->second.senTreep;
        for (const AstVarScope* const vscp : *it->second.cutsp) process.m_implicitSen.erase(vscp);
        return true;
    };
    // The combinational logic reading cut vertices becomes hybrid logic, the rest is kept
    ProcessList result;
    ProcessList remaining;
    for (Process& process : combinationalLogic) {
        if (fix(process)) {
            result.add(std::move(process));
        } else {
            remaining.add(std::move(process));
        }
    }
    combinationalLogic = std::move(remaining);
    for (Process& process : hybridLogic) fix(process);
    return result;
}

}  // namespace

void breakCycles(AstNetlist* netlistp, LogicClasses& logicClasses,
                 const VirtIfaceTriggers& virtIfaceTriggers) {
    // Build the dataflow (dependency) graph
    const std::unique_ptr<Graph> graphp = buildGraph(logicClasses.m_comb, logicClasses.m_hybrid);

    // Remove nodes that don't form part of a cycle
    removeNonCyclic(graphp.get());

    // Nothing to do if no cycles, yay!
    if (graphp->empty()) return;

    // Dump for debug
    if (dumpGraphLevel() >= 6) graphp->dumpDotFilePrefixed("sched-comb-cycles");

    // Make graph acyclic by cutting some edges. Note: This also colors strongly connected
    // components which reportCycles uses to print each SCCs separately.
    // TODO: A more optimal algorithm that cuts by removing/marking VarVertex vertices is possible
    //       Search for "Feedback vertex set" (current algorithm is "Feedback arc set")
    graphp->acyclic(&V3GraphEdge::followAlwaysTrue);

    // Find all cut vertices
    const std::vector<SchedAcyclicVarVertex*> cutVertices = findCutVertices(graphp.get());

    // Reset edge weights for reporting
    resetEdgeWeights(cutVertices);

    // Report warnings/diagnostics
    VirtIfaceAccesses virtIfaceAccesses{virtIfaceTriggers};
    reportCycles(graphp.get(), cutVertices, virtIfaceAccesses);

    // Debug dump
    if (dumpLevel() >= 6) dumpSccs(graphp.get());

    // Fix cuts by converting dependent logic to use hybrid sensitivities
    for (Process& process : fixCuts(netlistp, logicClasses.m_comb, logicClasses.m_hybrid,
                                    cutVertices, virtIfaceAccesses)) {
        logicClasses.m_hybrid.add(std::move(process));
    }
}

}  // namespace V3Sched
