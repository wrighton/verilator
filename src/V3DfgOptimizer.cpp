// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Dataflow based optimization of combinational logic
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
// High level entry points from Ast world to the DFG optimizer.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3DfgOptimizer.h"

#include "V3Dfg.h"
#include "V3DfgPasses.h"
#include "V3Error.h"

#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Mark the variables that can be written while the simulation runs: by a process other than an
// 'initial' that cannot suspend, which runs before all others, or a 'final', or by a function
// such a process calls, or a DPI import calls through a DPI export. The scheduler does not run a
// process again when such a variable changes if the process reads it only in a function it calls
// or through a class object (although IEEE 1800-2023 9.2.2.2.1 puts what a function called by an
// always_comb reads in its sensitivity), see V3DfgRegularize.

class DataflowRunWritesVisitor final : public VNVisitorConst {
    // NODE STATE
    // AstCFunc::user2() -> bool: Called while the simulation runs
    const VNUser2InUse m_user2InUse;

    // What a process or a function does itself, apart from the functions it calls
    struct Code final {
        std::vector<AstCFunc*> m_calleeps;  // Functions called
        std::vector<AstVar*> m_writtenps;  // Variables written
        bool m_suspends = false;  // Can suspend, including through a function called, once known
    };

    // STATE
    V3DfgRegularizeContext& m_ctx;  // Holds all functions, and the virtual methods by name
    std::unordered_map<const AstNode*, Code> m_codes;  // The code of each process and function
    std::vector<AstNodeProcedure*> m_procps;  // Processes, but those running once at either end
    Code* m_codep = nullptr;  // The code being visited, if any

    // VISITORS
    void visit(AstActive* nodep) override {
        for (AstNodeProcedure* procp = nodep->procsp(); procp;
             procp = VN_AS(procp->nextp(), NodeProcedure)) {
            if (VN_IS(procp, Final) || VN_IS(procp, InitialAutomatic)
                || VN_IS(procp, InitialStatic)) {
                continue;
            }
            m_procps.push_back(procp);
            VL_RESTORER(m_codep);
            m_codep = &m_codes[procp];
            iterateChildrenConst(procp);
        }
    }
    void visit(AstCFunc* nodep) override {
        m_ctx.m_funcps.push_back(nodep);
        if (nodep->isVirtual()) m_ctx.m_virtualps[nodep->name()].push_back(nodep);
        VL_RESTORER(m_codep);
        m_codep = &m_codes[nodep];
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        m_codep->m_calleeps.push_back(nodep->funcp());
        // What a virtual method calls is not known here
        if (nodep->funcp()->isVirtual()) m_codep->m_suspends = true;
    }
    // Nodes outside processes and functions, e.g. in sensitivities, do nothing here
    void visit(AstNodeVarRef* nodep) override {
        if (m_codep && nodep->access().isWriteOrRW()) {
            m_codep->m_writtenps.push_back(nodep->varp());
        }
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        if (m_codep && nodep->access().isWriteOrRW()) {
            m_codep->m_writtenps.push_back(nodep->varp());
        }
    }
    void visit(AstNode* nodep) override {
        if (m_codep && nodep->isTimingControl()) m_codep->m_suspends = true;
        iterateChildrenConst(nodep);
    }

    // METHODS
    // Find the functions that can suspend: those with a timing control, and their callers
    void findSuspends() {
        std::unordered_map<const AstCFunc*, std::vector<AstCFunc*>> callerps;
        std::vector<AstCFunc*> queue;
        for (AstCFunc* const funcp : m_ctx.m_funcps) {
            const Code& code = m_codes[funcp];
            for (AstCFunc* const calleep : code.m_calleeps) callerps[calleep].push_back(funcp);
            if (code.m_suspends) queue.push_back(funcp);
        }
        while (!queue.empty()) {
            AstCFunc* const funcp = queue.back();
            queue.pop_back();
            for (AstCFunc* const callerp : callerps[funcp]) {
                Code& code = m_codes[callerp];
                if (code.m_suspends) continue;
                code.m_suspends = true;
                queue.push_back(callerp);
            }
        }
    }

    // Mark what is written while the simulation runs
    void markRunWrites() {
        std::vector<const Code*> queue;  // Code running while the simulation runs, to visit
        const auto call = [&](AstCFunc* funcp) {
            if (!funcp->user2SetOnce()) queue.push_back(&m_codes[funcp]);
        };
        std::unordered_set<std::string> virtualCalls;  // Names of the virtual methods called
        for (AstNodeProcedure* const procp : m_procps) {
            const Code& code = m_codes[procp];
            const bool suspends
                = code.m_suspends
                  || std::any_of(code.m_calleeps.begin(), code.m_calleeps.end(),
                                 [&](const AstCFunc* funcp) { return m_codes[funcp].m_suspends; });
            if (!VN_IS(procp, Initial) || suspends) queue.push_back(&code);
        }
        // A DPI import can call a DPI export
        for (AstCFunc* const funcp : m_ctx.m_funcps) {
            if (funcp->dpiExportImpl()) call(funcp);
        }
        while (!queue.empty()) {
            const Code* const codep = queue.back();
            queue.pop_back();
            for (AstVar* const varp : codep->m_writtenps) DfgVertexVar::setHasRunWrRefs(varp);
            for (AstCFunc* const calleep : codep->m_calleeps) {
                call(calleep);
                // It can call any virtual method of the same name
                if (!calleep->isVirtual() || !virtualCalls.emplace(calleep->name()).second) {
                    continue;
                }
                for (AstCFunc* const funcp : m_ctx.m_virtualps.at(calleep->name())) call(funcp);
            }
        }
    }

    // CONSTRUCTOR
    DataflowRunWritesVisitor(AstNetlist* netlistp, V3DfgRegularizeContext& ctx)
        : m_ctx{ctx} {
        iterateConst(netlistp);
        findSuspends();
        markRunWrites();
    }

public:
    static void apply(AstNetlist* netlistp, V3DfgRegularizeContext& ctx) {
        DataflowRunWritesVisitor{netlistp, ctx};
    }
};

class DataflowOptimize final {
    // NODE STATE
    // AstVar::user1 -> int, used as a bit-field
    // - bit0: Read via AstMemberRef (virtual interface)
    // - bit1: Written via AstMemberRef (virtual interface)
    // - bit2: Written while the simulation runs, see DataflowRunWritesVisitor
    // AstVarScope::user1 -> int, used as a bit-field
    // - bit0: Read via AstVarXRef (hierarchical reference)
    // - bit1: Written via AstVarXRef (hierarchical reference)
    // - bit2: Read by logic in same module/netlist not represented in DFG
    // - bit3: Written by logic in same module/netlist not represented in DFG
    // - bit4: Has READWRITE references
    // - bit5: Has DfgPrev instance
    // - bit6: Only read externally via the RTMD
    // - bit31-7: Reference count, how many DfgVertexVar represent this variable
    //
    // AstNode::user2/user3/user4 can be used by various DFG algorithms
    const VNUser1InUse m_user1InUse;

    // STATE
    V3DfgContext m_ctx;  // The context holding values that need to persist across multiple graphs

    void endOfStage(const std::string& name) {
        if (VL_UNLIKELY(v3Global.opt.stats())) V3Stats::statsStage("dfg-" + name);
    }

    void endOfStage(const std::string& name, const DfgGraph& dfg,
                    const std::vector<std::unique_ptr<DfgGraph>>& componentps) {
        // Dump the graphs for debugging
        if (VL_UNLIKELY(dumpDfgLevel() >= 5)) {
            if (dfg.size() > 0) dfg.dumpDotFilePrefixed(name);
            for (const std::unique_ptr<DfgGraph>& componentp : componentps) {
                if (componentp->size() > 0) componentp->dumpDotFilePrefixed(name);
            }
        }
        // Type check the graphs
        if (VL_UNLIKELY(v3Global.opt.debugCheck())) {
            V3DfgPasses::typeCheck(dfg);
            for (const std::unique_ptr<DfgGraph>& componentp : componentps) {
                V3DfgPasses::typeCheck(*componentp);
            }
        }
        // Dump stage stats
        endOfStage(name);
    }

    // Mark variables with external references
    void markExternallyReferencedVariables(AstNetlist* netlistp) {
        std::vector<AstVarScope*> ifaceVscps;  // Variables in interfaces
        std::vector<AstVarScope*> rtmdRefps;  // Variables referenced via RTMD
        netlistp->foreach([&](AstNode* nodep) {
            // Check variable flags
            if (AstVarScope* const vscp = VN_CAST(nodep, VarScope)) {
                const AstVar* const varp = vscp->varp();
                // Force has already been processed
                const bool hasExtRd =  //
                    varp->isPrimaryIO()  // Top level port - readable
                    || varp->isSigUserRdPublic()  // Readable by user
                    || varp->constPoolEntry()  // Held in V3ConstPool lookup cache, keep
                    ;
                const bool hasExtWr =  //
                    (varp->isPrimaryIO() && varp->isNonOutput())  // Top level port - writable
                    || varp->isSigUserRWPublic()  // Writable by user
                    || varp->keepPort()  // Kept port of a non-inlined module
                    ;
                if (hasExtRd) DfgVertexVar::setHasExtRdRefs(vscp);
                if (hasExtWr) DfgVertexVar::setHasExtWrRefs(vscp);
                if (VN_IS(vscp->scopep()->modp(), Iface)) ifaceVscps.push_back(vscp);
                return;
            }
            // Check member references. The referenced instance is not known statically.
            if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
                AstVar* const varp = refp->varp();
                if (refp->access().isReadOrRW()) varp->user1(varp->user1() | 0x01);
                if (refp->access().isWriteOrRW()) varp->user1(varp->user1() | 0x02);
                return;
            }
            if (const AstRtmdVar* const sigp = VN_CAST(nodep, RtmdVar)) {
                if (sigp->refp()) rtmdRefps.push_back(sigp->vscp());
                return;
            }
            // Check references
            if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                if (refp->access().isRW()) DfgVertexVar::setHasRWRefs(refp->varScopep());
                UASSERT_OBJ(!refp->classOrPackagep(), refp, "V3Scope should have removed");
                return;
            }
            UASSERT_OBJ(!VN_IS(nodep, VarXRef), nodep, "V3Scope should have removed");
            // Check cell ports
            if (const AstCell* const cellp = VN_CAST(nodep, Cell)) {
                // Why does this not hold?
                UASSERT_OBJ(true || !cellp->pinsp(), cellp, "Pins should have been lowered");
                return;
            }
        });
        // Mark all instances of variables read through a member reference.
        // Written vars are rejected by V3Dfg::isSupported.
        for (AstVarScope* const vscp : ifaceVscps) {
            if (vscp->varp()->user1() & 0x01) DfgVertexVar::setHasExtRdRefs(vscp);
        }
        // Variables read via RTMD descriptors. If this is the only reference, mark it as such.
        for (AstVarScope* const vscp : rtmdRefps) {
            if (DfgVertexVar::hasExtRdRefs(vscp)) continue;
            DfgVertexVar::setHasExtRdRefs(vscp);
            DfgVertexVar::setHasOnlyRtmdExtRdRefs(vscp);
        }
    }

    // Copy the logic computing variables only read externally via the RTMD. The copies are hidden,
    // so the original components are optimized as if the RTMD only logic didn't exist
    // (i.e. as in the build without --rtmd).
    std::vector<std::unique_ptr<DfgGraph>>
    makeRtmdOnlyCopies(const std::vector<std::unique_ptr<DfgGraph>>& comps) {
        std::vector<std::unique_ptr<DfgGraph>> rtmdComps;
        if (!v3Global.opt.fDfgRtmdSeparate()) return rtmdComps;
        for (const std::unique_ptr<DfgGraph>& cp : comps) {
            std::unique_ptr<DfgGraph> rtmdCp
                = V3DfgPasses::copyRtmdOnly(*cp, m_ctx.m_rtmdSeparateContext);
            if (!rtmdCp->size()) continue;
            // Hide variables that are not an input of the RTMD only logic
            // (i.e. those that can be recomputed)
            for (DfgVertexVar& vtx : rtmdCp->varVertices()) {
                if (vtx.srcp()) vtx.hideThisCopy(true);
            }
            rtmdComps.emplace_back(std::move(rtmdCp));
        }
        return rtmdComps;
    }

    // Reconstruct the RTMD only copies from values 'dfg' still computes after optimization
    void reconRtmdOnlyCopies(const DfgGraph& dfg,
                             const std::vector<std::unique_ptr<DfgGraph>>& rtmdComps) {
        // Unhide variable references in the RTMD only components
        for (const std::unique_ptr<DfgGraph>& cp : rtmdComps) {
            for (DfgVertexVar& vtx : cp->varVertices()) {
                if (vtx.srcp()) vtx.hideThisCopy(false);
            }
        }
        // Mark variables driven in 'dfg'
        const VNUser2InUse user2InUse;
        for (const DfgVertexVar& vtx : dfg.varVertices()) {
            if (vtx.srcp()) vtx.vscp()->user2(1);
        }
        // Disconnect drivers in the RTMD only components, they will read the computed values
        for (const std::unique_ptr<DfgGraph>& cp : rtmdComps) {
            for (DfgVertexVar& vtx : cp->varVertices()) {
                if (!vtx.srcp()) continue;
                if (!vtx.vscp()->user2()) continue;
                ++m_ctx.m_rtmdSeparateContext.m_varsReused;
                vtx.srcp(nullptr);
                vtx.defaultp(nullptr);
            }
            // Remove the logic that computed them
            V3DfgPasses::removeUnused(*cp);
        }
    }

    void optimizeCommon(const std::string& name, DfgGraph& dfg,
                        std::vector<std::unique_ptr<DfgGraph>>& comps) {
        for (const auto& cp : comps) V3DfgPasses::inlineVars(*cp);
        endOfStage(name + "-inlineVars", dfg, comps);
        for (auto& cp : comps) V3DfgPasses::cse(*cp, m_ctx.m_cseContext0);
        endOfStage(name + "-cse0", dfg, comps);
        for (auto& cp : comps) V3DfgPasses::binToOneHot(*cp, m_ctx.m_binToOneHotContext);
        endOfStage(name + "-binToOneHot", dfg, comps);
        for (auto& cp : comps) V3DfgPasses::peephole(*cp, m_ctx.m_peepholeContext);
        endOfStage(name + "-peephole", dfg, comps);

        // Accumulate patterns for reporting
        if (v3Global.opt.dumpDfgPatterns()) V3DfgPasses::dumpPatterns(comps, "-" + name);

        for (auto& cp : comps) V3DfgPasses::pushDownSels(*cp, m_ctx.m_pushDownSelsContext);
        endOfStage(name + "-pushDownSels", dfg, comps);
        for (auto& cp : comps) V3DfgPasses::cse(*cp, m_ctx.m_cseContext1);
        endOfStage(name + "-cse1", dfg, comps);

        // Merge everything back under the main graph
        dfg.mergeGraphs(std::move(comps));
        endOfStage(name + "-optimized", dfg, {});

        // Regularize the graph after merging it all back together so all
        // references are known and we only need to iterate the Ast once
        // to replace redundant variables.
        V3DfgPasses::regularize(dfg, m_ctx.m_regularizeContext);
        endOfStage(name + "-regularize", dfg, {});
    }

    void optimize(DfgGraph& dfg) {
        // Remove unobservable variabels and logic that drives only such variables
        V3DfgPasses::removeUnobservable(dfg, m_ctx);
        endOfStage("removeUnobservable", dfg, {});

        // Synthesize DfgLogic vertices
        V3DfgPasses::synthesize(dfg, m_ctx);
        endOfStage("synthesize", dfg, {});

        // Extract the cyclic sub-graphs, so breakCycles can operate on small graphs,
        // make all of them acyclic, then merge them back to the main graph
        {
            std::vector<std::unique_ptr<DfgGraph>> comps = dfg.extractCyclicComponents("cyclic");
            for (const auto& cp : comps) V3DfgPasses::breakCycles(*cp, m_ctx);
            dfg.mergeGraphs(std::move(comps));
            endOfStage("breakCycles", dfg, {});
        }

        // Split the now entirely acyclic DFG into [weakly] connected components
        std::vector<std::unique_ptr<DfgGraph>> comps = dfg.splitIntoComponents("acyclic");
        UASSERT(dfg.size() == 0, "DfgGraph should have become empty");
        endOfStage("splitAcyclic", dfg, comps);

        // Main pass pipeline - optimize each acyclic component
        for (auto& cp : comps) V3DfgPasses::removeSelects(*cp, m_ctx.m_removeSelectsContext);
        endOfStage("removeSelects", dfg, comps);

        // Extract logic computing variables only read externally via the RTMD
        std::vector<std::unique_ptr<DfgGraph>> rtmdps = makeRtmdOnlyCopies(comps);
        endOfStage("rtmd-copy", dfg, rtmdps);

        // Apply common optimizations to the main components
        optimizeCommon("main", dfg, comps);

        if (rtmdps.empty()) return;

        // Reconstruct the RTMD only copies from values 'dfg' still computes after optimization
        reconRtmdOnlyCopies(dfg, rtmdps);
        endOfStage("rtmd-recon", dfg, rtmdps);

        // Apply common optimizations to the RTMD only logic components
        std::unique_ptr<DfgGraph> rtmdp = std::make_unique<DfgGraph>(m_ctx, "rtmdOnly");
        optimizeCommon("rtmd", *rtmdp, rtmdps);

        // Merge the RTMD only logic into 'dfg'
        rtmdps.clear();
        rtmdps.emplace_back(std::move(rtmdp));
        dfg.mergeGraphs(std::move(rtmdps));
        endOfStage("rtmd-merge", dfg, {});
    }

    explicit DataflowOptimize(AstNetlist* netlistp) {
        // Mark variables with external references
        markExternallyReferencedVariables(netlistp);
        // Mark variables written while the simulation runs
        DataflowRunWritesVisitor::apply(netlistp, m_ctx.m_regularizeContext);
        // Dump stage stats
        endOfStage("init");
        // Post V3Scope application. Run on whole netlist.
        UINFO(4, "Applying DFG optimization to entire netlist");
        // Build the DFG of the entire netlist
        const std::unique_ptr<DfgGraph> dfgp = V3DfgPasses::astToDfg(*netlistp, m_ctx);
        endOfStage("astToDfg", *dfgp, {});
        // Actually process the graph
        optimize(*dfgp);
        // Convert back to Ast
        V3DfgPasses::dfgToAst(*dfgp, m_ctx);
        endOfStage("dfgToAst", *dfgp, {});
        // Reset interned types so the corresponding Ast types can be garbage collected
        DfgDataType::reset();
        // Dump stage stats
        endOfStage("fini");
    }

public:
    static void apply(AstNetlist* netlistp) { DataflowOptimize{netlistp}; }
};

void V3DfgOptimizer::optimize(AstNetlist* netlistp) {
    UINFO(2, __FUNCTION__ << ":");
    DataflowOptimize::apply(netlistp);
    V3Global::dumpCheckGlobalTree("dfg-optimize", 0, dumpTreeEitherLevel() >= 3);
}
