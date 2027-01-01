// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Break always into sensitivity active domains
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
// V3Active's Transformations:
//
// Note this can be called multiple times.
//   Across all ACTIVES
//      SenTrees are now under each ACTIVE statement, we want them global:
//          Find SenTree in under global TopScope, or create it there
//          Move SenTree the global SenTree
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3ActiveTop.h"

#include "V3Const.h"
#include "V3Sched.h"
#include "V3SenTree.h"
#include "V3Stats.h"

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Active class functions

class ActiveTopVisitor final : public VNVisitor {
    // NODE STATE
    //  AstVarScope::user1()    -> bool. Written by some logic
    const VNUser1InUse m_user1InUse;

    // STATE
    SenTreeFinder m_finder;  // Find global sentree's / add them under the AstTopScope
    std::unordered_set<const AstVarScope*> m_neverWrittenps;  // Sensed, never written
    V3Sched::util::VirtIfaceSetVars m_virtIfaceSetVars;  // See V3Sched::util::assignedThrough

    // METHODS
    bool isInitial(AstNodeProcedure* nodep) const {
        // Return true if no variables that read, nor a value following the time (see V3Sampled)
        if (nodep->exists([](const AstSampled* sampledp) { return sampledp->timed(); })) {
            return false;
        }
        bool reads = false;
        // Bits of each variable written so far
        std::unordered_map<const AstVarScope*, V3Sched::util::BitRanges> written;
        V3Sched::util::foreachLogicRef(nodep, [&](const AstVarRef* refp, VAccess access) {
            bool exact = true;
            const V3Sched::util::BitRange bits = V3Sched::util::accessedBits(refp, &exact);
            V3Sched::util::BitRanges& writtenBits = written[refp->varScopep()];
            // Note: Use same heuristic as ordering does to ignore written variables, of the bits
            // written (see V3Sched::util::computeImplicitSensitivities)
            // TODO: Use live variable analysis.
            if (access.isWriteOnly()) {
                if (V3Sched::util::selectsVirtIface(refp)) return;
                if (V3Sched::util::writeCoversReads(refp, exact)) writtenBits.add(bits);
                return;
            }
            // Read or ReadWrite: OK if written before
            if (!writtenBits.covers(bits)) reads = true;
        });
        if (reads) return false;
        // Logic assigning members through virtual interfaces set later runs again then
        const std::vector<AstNodeExpr*> handleps
            = V3Sched::util::assignedThrough(nodep, m_virtIfaceSetVars);
        for (AstNodeExpr* const handlep : handleps) handlep->deleteTree();
        return handleps.empty();
    }

    // Whether senItemp is sensitive to a variable nothing ever writes, so can never occur, as a
    // timing check notifier the ignored specify block writes
    static bool neverChanges(const AstSenItem* senItemp) {
        const AstVarRef* const refp = VN_CAST(senItemp->sensp(), VarRef);
        if (!refp) return false;
        // The edge kept for --x-initial-edge would evaluate a qualifier with side effects before
        // testing that edge (see keepInitialEdgeOnly)
        if (senItemp->condp() && !senItemp->condp()->isPure()) return false;
        const AstVarScope* const vscp = refp->varScopep();
        const AstVar* const varp = vscp->varp();
        // Written by the logic, or with an initial value
        if (vscp->user1() || varp->valuep()) return false;
        // Writable from outside the logic: by the caller, VPI, DPI or force, or through a
        // virtual interface
        if (varp->isPrimaryIO() || varp->isSigPublic() || varp->isSigUserRWPublic()
            || varp->isForceable() || varp->isWrittenByDpi()
            || VN_IS(vscp->scopep()->modp(), Iface)) {
            return false;
        }
        // An event is triggered without a write
        return varp->dtypep()->skipRefp()->isIntegralOrPacked();
    }

    // Keep of senItemp, sensitive to a variable that never changes, the edge --x-initial-edge
    // makes of the transition from X at time 0: a change of a constant, which occurs at time 0
    // only, if the value at time 0 is the edge's (see SenExprBuilder::buildXInitialEdge)
    static void keepInitialEdgeOnly(AstSenItem* senItemp) {
        FileLine* const flp = senItemp->fileline();
        AstNodeExpr* const sensp = senItemp->sensp()->unlinkFrBack();
        AstNodeExpr* condp = nullptr;
        if (senItemp->edgeType() == VEdgeType::ET_POSEDGE) {
            condp = new AstSel{flp, sensp, 0, 1};
        } else if (senItemp->edgeType() == VEdgeType::ET_NEGEDGE) {
            condp = new AstNot{flp, new AstSel{flp, sensp, 0, 1}};
        } else {
            VL_DO_DANGLING(sensp->deleteTree(), sensp);
        }
        if (AstNodeExpr* const iffp = senItemp->condp()) {
            iffp->unlinkFrBack();
            condp = condp ? new AstLogAnd{flp, iffp, condp} : iffp;
        }
        senItemp->sensp(new AstConst{flp, AstConst::BitFalse{}});
        senItemp->condp(condp);
        senItemp->edgeType(VEdgeType::ET_CHANGED);
    }

    // VISITORS
    void visit(AstNodeModule* nodep) override {
        // Create required actives and add to module
        // We can start ordering at a module, or a scope
        UINFO(4, " MOD   " << nodep);
        iterateChildren(nodep);
    }
    void visit(AstActive* nodep) override {
        UINFO(4, "   ACTIVE " << nodep);
        // Remove duplicate clocks and such; sensesp() may change!
        V3Const::constifyExpensiveEdit(nodep);
        AstSenTree* sentreep = nodep->sentreep();
        UASSERT_OBJ(sentreep, nodep, "nullptr");

        // Remove posedge/negedge on constants, and edges of variables never written, that can
        // never occur
        for (AstSenItem* const senItemp : sentreep->sensespList()) {
            const VEdgeType edgeType = senItemp->edgeType();
            if ((edgeType.anEdge() || edgeType == VEdgeType::ET_CHANGED)
                && neverChanges(senItemp)) {
                m_neverWrittenps.emplace(VN_AS(senItemp->sensp(), VarRef)->varScopep());
                if (v3Global.opt.xInitialEdge()) {
                    keepInitialEdgeOnly(senItemp);
                } else {
                    VL_DO_DANGLING(pushDeletep(senItemp->unlinkFrBack()), senItemp);
                }
                continue;
            }
            const AstConst* const constp = VN_CAST(senItemp->sensp(), Const);
            if (!constp) continue;
            if ((edgeType == VEdgeType::ET_POSEDGE && constp->num().bitIs0(0))
                || (edgeType == VEdgeType::ET_NEGEDGE && constp->num().bitIs1(0))) {
                VL_DO_DANGLING(pushDeletep(senItemp->unlinkFrBack()), senItemp);
            }
        }
        // Delete actives that can never execute
        if (!sentreep->sensesp()) {
            // Their NBA commits are deleted too, so V3LifePost must not pair what they commit
            for (AstNode* const procp : nodep->procspList()) {
                if (!VN_IS(procp, AlwaysPost)) continue;
                procp->foreach([](AstVarRef* refp) {
                    if (refp->access().isWriteOrRW()) refp->varScopep()->optimizeLifePost(false);
                });
            }
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }

        // Delete empty procedures
        for (AstNode* const stmtp : nodep->procspList()) {
            if (AstNodeProcedure* const procp = VN_CAST(stmtp, NodeProcedure)) {
                if (!procp->stmtsp()) VL_DO_DANGLING(pushDeletep(procp->unlinkFrBack()), stmtp);
            }
        }

        // Delete empty actives
        if (!nodep->procsp()) {
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }

        // Move the SENTREE for each active up to the global level.
        // This way we'll easily see what clock domains are identical
        AstSenTree* const wantp = m_finder.getSenTree(sentreep);
        UINFO(4, "   lookdone");
        if (wantp != sentreep) {
            // Move the active's contents to the other active
            UINFO(4, "   merge active " << sentreep << " into " << wantp);
            if (nodep->senTreeStorep()) {
                UASSERT_OBJ(sentreep == nodep->senTreeStorep(), nodep,
                            "sensesStore should have been deleted earlier if different");
                sentreep->unlinkFrBack();
                // There may be other references to same sense tree,
                // we'll be removing all references when we get to them,
                // but don't dangle our pointer yet!
                VL_DO_DANGLING(pushDeletep(sentreep), sentreep);
            }
            nodep->sentreep(wantp);
        }

        // If this is combinational logic that does not read any variables, then it really is an
        // initial block in disguise, so move such logic under an Initial AstActive, V3Order would
        // prune these otherwise.
        // TODO: we should warn for these if they were 'always @*' as some (including strictly
        //       compliant) simulators will never execute these.
        if (nodep->sentreep()->hasCombo()) {
            FileLine* const flp = nodep->fileline();
            AstActive* initialp = nullptr;
            for (AstNodeProcedure* const logicp : nodep->procspList()) {
                if (!isInitial(logicp)) continue;
                if (!initialp) initialp = new AstActive{flp, "", m_finder.getInitial()};
                initialp->addProcsp(logicp->unlinkFrBack());
            }
            if (initialp) nodep->addHereThisAsNext(initialp);
        }
    }
    void visit(AstNodeProcedure* nodep) override {  // LCOV_EXCL_LINE
        nodep->v3fatalSrc("Node should have been under ACTIVE");
    }
    //--------------------
    void visit(AstNodeExpr*) override {}  // Accelerate
    void visit(AstVarScope*) override {}  // Accelerate
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit ActiveTopVisitor(AstNetlist* nodep) {
        const auto markWritten = [](const AstVarRef* refp) {
            if (refp->access().isWriteOrRW()) refp->varScopep()->user1(true);
        };
        if (v3Global.hasVirtIfaces()) {
            nodep->foreach([&](const AstNode* np) {
                if (const AstVarRef* const refp = VN_CAST(np, VarRef)) markWritten(refp);
                m_virtIfaceSetVars.add(np);
            });
            m_virtIfaceSetVars.finish();
        } else {
            nodep->foreach(markWritten);
        }
        iterate(nodep);
    }
    ~ActiveTopVisitor() override {
        V3Stats::addStat("Scheduling, sensed variables never written", m_neverWrittenps.size());
    }
};

//######################################################################
// Active class functions

void V3ActiveTop::activeTopAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { ActiveTopVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("activetop", 0, dumpTreeEitherLevel() >= 3);
}
