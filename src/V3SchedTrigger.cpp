// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Create triggers for code scheduling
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
//
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3CallTargets.h"
#include "V3Const.h"
#include "V3EmitCBase.h"
#include "V3EmitV.h"
#include "V3Order.h"
#include "V3Sched.h"
#include "V3SenExprBuilder.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"

VL_DEFINE_DEBUG_FUNCTIONS;

namespace V3Sched {

namespace {

using util::newArgument;

// Inspect a trigger-computation statement for parallel-execution safety and read/write sets.
class ParTriggerStmtVisitor final : public VNVisitorConst {
    bool m_safe = true;  // Statement may run on a pool worker
    std::unordered_set<const AstVarScope*> m_reads;  // Variables read
    std::unordered_set<const AstVarScope*> m_writes;  // Variables written

    void visit(AstNodeVarRef* nodep) override {
        const AstVarScope* const vscp = nodep->varScopep();
        if (!vscp || nodep->isDouble() || nodep->isString()) {
            m_safe = false;
            return;
        }
        if (nodep->access().isReadOrRW()) m_reads.emplace(vscp);
        if (nodep->access().isWriteOrRW()) m_writes.emplace(vscp);
    }
    // These can pass the checks below, but are kept off pool workers
    void visit(AstCMethodHard*) override { m_safe = false; }
    void visit(AstMemberRef*) override { m_safe = false; }
    void visit(AstNode* nodep) override {
        if (!m_safe) return;
        // Calls, opaque C++ and random numbers are impure, outputters or unpredictable, and
        // formatting gives strings. Floating-point and string results can depend on the
        // floating-point environment or the locale of the evaluating thread
        if (nodep->isOutputter() || !nodep->isPure() || !nodep->isPredictOptimizable()
            || nodep->isDouble() || nodep->isString()) {
            m_safe = false;
            return;
        }
        iterateChildrenConst(nodep);
    }

public:
    explicit ParTriggerStmtVisitor(const AstNode* nodep) {
        iterateAndNextConstNull(const_cast<AstNode*>(nodep));
    }
    bool safe() const { return m_safe; }
    const std::unordered_set<const AstVarScope*>& reads() const { return m_reads; }
    const std::unordered_set<const AstVarScope*>& writes() const { return m_writes; }
};

// Verify that statements in a stage are side-effect-free and have pairwise disjoint writes
// with no cross-statement read/write hazard.
static bool canParallelizeUpdateStage(const std::vector<AstNodeStmt*>& stmts) {
    std::unordered_map<const AstVarScope*, size_t> writtenBy;
    std::vector<std::unordered_set<const AstVarScope*>> stmtReads;
    stmtReads.reserve(stmts.size());
    for (size_t i = 0; i < stmts.size(); ++i) {
        const ParTriggerStmtVisitor v{stmts[i]};
        if (!v.safe()) return false;
        for (const AstVarScope* const wp : v.writes()) {
            if (!writtenBy.emplace(wp, i).second) return false;
        }
        stmtReads.push_back(v.reads());
    }
    for (size_t i = 0; i < stmtReads.size(); ++i) {
        for (const AstVarScope* const rp : stmtReads[i]) {
            const auto it = writtenBy.find(rp);
            if (it != writtenBy.end() && it->second != i) return false;
        }
    }
    return true;
}

// Verify that each trigger-word assignment, one per word of the trigger vector, has a safe
// right-hand side
static bool canParallelizeTrigWords(const std::vector<AstNodeStmt*>& stmts) {
    for (const AstNodeStmt* const stmtp : stmts) {
        if (!ParTriggerStmtVisitor{VN_AS(stmtp, Assign)->rhsp()}.safe()) return false;
    }
    return true;
}

static constexpr size_t PARALLEL_MIN_WORDS_PER_CHUNK = 64;
static constexpr size_t PARALLEL_MAX_CHUNKS = 16;

// Emit a parallel runParallel() wave for one stage of independent trigger statements.
static void emitParallelTriggerStage(AstNetlist* netlistp, AstCFunc* fp, FileLine* flp,
                                     const std::string& name, const std::string& stageTag,
                                     const std::vector<AstNodeStmt*>& stmts, size_t nPar,
                                     bool slow) {
    if (stmts.empty()) return;
    std::vector<AstCFunc*> chunks;
    chunks.reserve(nPar);
    const size_t total = stmts.size();
    for (size_t k = 0; k < nPar; ++k) {
        const size_t lo = (total * k) / nPar;
        const size_t hi = (total * (k + 1)) / nPar;
        if (lo >= hi) continue;
        AstCFunc* const subp = util::makeSubFunction(
            netlistp, "_eval_triggers_vec__" + name + "_" + stageTag + "_p" + std::to_string(k),
            slow);
        subp->voidSelf(true);
        subp->entryPoint(true);
        subp->dontCombine(true);
        for (size_t idx = lo; idx < hi; ++idx) subp->addStmtsp(stmts[idx]);
        util::splitCheck(subp);
        chunks.push_back(subp);
    }
    AstCStmt* const csp = new AstCStmt{flp};
    csp->add("{\nstatic const VlExecFnp __VparFns[] = {");
    for (size_t k = 0; k < chunks.size(); ++k) {
        if (k) csp->add(", ");
        csp->add(new AstAddrOfCFunc{flp, chunks[k]});
    }
    csp->add("};\nvlSymsp->__Vm_threadPoolp->runParallel(" + std::to_string(chunks.size())
             + ", __VparFns, vlSelf);\n}");
    fp->addStmtsp(csp);
}

AstVarScope* newLocal(AstCFunc* funcp, AstNodeDType* dtypep, const std::string& name) {
    FileLine* const flp = funcp->fileline();
    AstScope* const scopep = funcp->scopep();
    AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP, name, dtypep};
    varp->funcLocal(true);
    varp->noReset(true);
    funcp->addVarsp(varp);
    AstVarScope* const vscp = new AstVarScope{flp, scopep, varp};
    scopep->addVarsp(vscp);
    return vscp;
}

}  // namespace

AstCFunc* TriggerKit::createDumpExtFunc() const {
    UASSERT(m_nPreWords, "Just call the regular dumping function if there are no pre triggers");

    AstNetlist* const netlistp = v3Global.rootp();
    FileLine* const flp = netlistp->topScopep()->fileline();
    AstNodeDType* const u32DTypep = netlistp->findUInt32DType();
    AstNodeDType* const strDtypep = netlistp->findStringDType();

    // Dumping function always slow
    const std::string name = "_dump_triggers__" + m_name + "_ext";
    AstCFunc* const funcp = util::makeSubFunction(netlistp, name, true);
    funcp->isStatic(true);
    funcp->ifdef("VL_DEBUG");

    // Add argument
    AstVarScope* const eVscp = newArgument(funcp, m_trigExtDTypep, "ext", VDirection::CONSTREF);
    AstVarScope* const tVscp = newArgument(funcp, strDtypep, "tag", VDirection::CONSTREF);

    // Creates read/write reference
    const auto rd = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };
    const auto wr = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::WRITE}; };

    // This is a slow function, only for dumping, so we can just copy to locals

    // Copy the vec part, dump it
    {
        AstVarScope* const vVscp = newLocal(funcp, m_trigVecDTypep, "vec");
        AstVarScope* const iVscp = newLocal(funcp, u32DTypep, "i");
        funcp->addStmtsp(util::setVar(iVscp, 0));
        // Add loop
        AstLoop* const loopp = new AstLoop{flp};
        funcp->addStmtsp(loopp);
        // Loop body
        AstNodeExpr* const lhsp = new AstArraySel{flp, wr(vVscp), rd(iVscp)};
        AstNodeExpr* const rhsp = new AstArraySel{flp, rd(eVscp), rd(iVscp)};
        AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, m_nVecWords};
        loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
        loopp->addStmtsp(util::incrementVar(iVscp));
        loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(iVscp), limp}});
        // Use the vec dumping function
        AstCCall* const callp = new AstCCall{flp, m_dumpp};
        callp->dtypeSetVoid();
        callp->addArgsp(rd(vVscp));
        callp->addArgsp(rd(tVscp));
        funcp->addStmtsp(callp->makeStmt());
    }

    // Copy the pre part, zero top bits, dump it
    {
        AstVarScope* const pVscp = newLocal(funcp, m_trigVecDTypep, "pre");
        AstVarScope* const jVscp = newLocal(funcp, u32DTypep, "j");
        funcp->addStmtsp(util::setVar(jVscp, 0));
        // Copy pre words
        {
            // Add loop
            AstLoop* const loopp = new AstLoop{flp};
            funcp->addStmtsp(loopp);
            // Loop body
            AstNodeExpr* const lhsp = new AstArraySel{flp, wr(pVscp), rd(jVscp)};
            AstNodeExpr* const rhsp = new AstArraySel{flp, rd(eVscp), rd(jVscp)};
            AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, m_nPreWords};
            loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
            loopp->addStmtsp(util::incrementVar(jVscp));
            loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(jVscp), limp}});
        }
        // Zero the rest
        {
            // Add loop - copy
            AstLoop* const loopp = new AstLoop{flp};
            funcp->addStmtsp(loopp);
            // Loop body
            AstNodeExpr* const lhsp = new AstArraySel{flp, wr(pVscp), rd(jVscp)};
            AstNodeExpr* const rhsp = new AstConst{flp, AstConst::DTyped{}, m_wordDTypep};
            AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, m_nVecWords};
            loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
            loopp->addStmtsp(util::incrementVar(jVscp));
            loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(jVscp), limp}});
        }
        // Use the vec dumping function
        AstCCall* const callp = new AstCCall{flp, m_dumpp};
        callp->dtypeSetVoid();
        callp->addArgsp(rd(pVscp));
        callp->addArgsp(
            new AstConcatN{flp, rd(tVscp), new AstConst{flp, AstConst::String{}, " pre"}});
        funcp->addStmtsp(callp->makeStmt());
    }

    return funcp;
}

AstCFunc* TriggerKit::createAnySetFunc(AstUnpackArrayDType* const dtypep) const {
    AstNetlist* const netlistp = v3Global.rootp();
    FileLine* const flp = netlistp->topScopep()->fileline();
    AstNodeDType* const u32DTypep = netlistp->findUInt32DType();

    // Create function
    std::string name = "_trigger_anySet__" + m_name;
    name += dtypep == m_trigVecDTypep ? "" : "_ext";
    AstCFunc* const funcp = util::makeSubFunction(netlistp, name, m_slow);
    funcp->isStatic(true);
    funcp->rtnType("bool");

    // Add argument
    AstVarScope* const iVscp = newArgument(funcp, dtypep, "in", VDirection::CONSTREF);

    // Add loop counter variable
    AstVarScope* const nVscp = newLocal(funcp, u32DTypep, "n");

    // Creates read reference
    const auto rd = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };

    // Function body
    AstLoop* const loopp = new AstLoop{flp};
    funcp->addStmtsp(util::setVar(nVscp, 0));
    funcp->addStmtsp(loopp);
    funcp->addStmtsp(new AstCReturn{flp, new AstConst{flp, AstConst::BitFalse{}}});

    // Loop body
    const uint32_t nWords = dtypep->elementsConst();
    AstNodeExpr* const condp = new AstArraySel{flp, rd(iVscp), rd(nVscp)};
    AstNodeStmt* const thenp = new AstCReturn{flp, new AstConst{flp, AstConst::BitTrue{}}};
    AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, nWords};
    loopp->addStmtsp(new AstIf{flp, condp, thenp});
    loopp->addStmtsp(util::incrementVar(nVscp));
    loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(nVscp), limp}});

    // Done
    return funcp;
}
AstCFunc* TriggerKit::createClearFunc() const {
    AstNetlist* const netlistp = v3Global.rootp();
    FileLine* const flp = netlistp->topScopep()->fileline();
    AstNodeDType* const u32DTypep = netlistp->findUInt32DType();

    // Create function
    AstCFunc* const funcp = util::makeSubFunction(netlistp, "_trigger_clear__" + m_name, m_slow);
    funcp->isStatic(true);

    // Add arguments
    AstVarScope* const oVscp = newArgument(funcp, m_trigVecDTypep, "out", VDirection::OUTPUT);

    // Add loop counter variable
    AstVarScope* const nVscp = newLocal(funcp, u32DTypep, "n");

    // Creates read/write reference
    const auto rd = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };
    const auto wr = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::WRITE}; };

    // Function body
    AstLoop* const loopp = new AstLoop{flp};
    funcp->addStmtsp(util::setVar(nVscp, 0));
    funcp->addStmtsp(loopp);

    // Loop body
    AstNodeExpr* const lhsp = new AstArraySel{flp, wr(oVscp), rd(nVscp)};
    AstNodeExpr* const rhsp = new AstConst{flp, AstConst::DTyped{}, m_wordDTypep};
    AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, m_nVecWords};
    loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
    loopp->addStmtsp(util::incrementVar(nVscp));
    loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(nVscp), limp}});

    // Done
    return funcp;
}
AstCFunc* TriggerKit::createOrIntoFunc(AstUnpackArrayDType* const oDtypep,
                                       AstUnpackArrayDType* const iDtypep) const {
    AstNetlist* const netlistp = v3Global.rootp();
    FileLine* const flp = netlistp->topScopep()->fileline();
    AstNodeDType* const u32DTypep = netlistp->findUInt32DType();

    // Create function
    std::string name = "_trigger_orInto__" + m_name;
    name += iDtypep == m_trigVecDTypep ? "_vec" : "_ext";
    name += oDtypep == m_trigVecDTypep ? "_vec" : "_ext";
    AstCFunc* const funcp = util::makeSubFunction(netlistp, name, m_slow);
    funcp->isStatic(true);

    // Add arguments
    AstVarScope* const oVscp = newArgument(funcp, oDtypep, "out", VDirection::INOUT);
    AstVarScope* const iVscp = newArgument(funcp, iDtypep, "in", VDirection::CONSTREF);

    // Add loop counter variable
    AstVarScope* const nVscp = newLocal(funcp, u32DTypep, "n");

    // Creates read/write reference
    const auto rd = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };
    const auto wr = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::WRITE}; };

    // Function body
    AstLoop* const loopp = new AstLoop{flp};
    funcp->addStmtsp(util::setVar(nVscp, 0));
    funcp->addStmtsp(loopp);

    // Loop body
    AstNodeExpr* const lhsp = new AstArraySel{flp, wr(oVscp), rd(nVscp)};
    AstNodeExpr* const oWordp = new AstArraySel{flp, rd(oVscp), rd(nVscp)};
    AstNodeExpr* const iWordp = new AstArraySel{flp, rd(iVscp), rd(nVscp)};
    AstNodeExpr* const rhsp = new AstOr{flp, oWordp, iWordp};
    AstConst* const outputRangeLeftp = VN_AS(oDtypep->rangep()->leftp(), Const);
    AstConst* const inputRangeLeftp = VN_AS(iDtypep->rangep()->leftp(), Const);
    AstNodeExpr* const limp = outputRangeLeftp->num().toSInt() < inputRangeLeftp->num().toSInt()
                                  ? outputRangeLeftp->cloneTreePure(false)
                                  : inputRangeLeftp->cloneTreePure(false);
    loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
    loopp->addStmtsp(util::incrementVar(nVscp));
    loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLte{flp, rd(nVscp), limp}});

    // Done
    return funcp;
}

AstNodeExpr* TriggerKit::newAnySetCall(AstVarScope* const vscp) const {
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    if (!m_nVecWords) return new AstConst{flp, AstConst::BitFalse{}};

    AstCFunc* funcp = nullptr;
    if (vscp->dtypep() == m_trigVecDTypep) {
        if (!m_anySetVecp) m_anySetVecp = createAnySetFunc(m_trigVecDTypep);
        funcp = m_anySetVecp;
    } else if (vscp->dtypep() == m_trigExtDTypep) {
        if (!m_anySetExtp) m_anySetExtp = createAnySetFunc(m_trigExtDTypep);
        funcp = m_anySetExtp;
    } else {
        vscp->v3fatalSrc("Bad trigger vector type");
    }
    AstCCall* const callp = new AstCCall{flp, funcp};
    callp->addArgsp(new AstVarRef{flp, vscp, VAccess::WRITE});
    callp->dtypeSetBit();
    return callp;
}
AstNodeStmt* TriggerKit::newClearCall(AstVarScope* const vscp) const {
    if (!m_nVecWords) return nullptr;
    UASSERT_OBJ(vscp->dtypep() == m_trigVecDTypep, vscp, "Bad trigger vector type");
    if (!m_clearp) m_clearp = createClearFunc();
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    AstCCall* const callp = new AstCCall{flp, m_clearp};
    callp->addArgsp(new AstVarRef{flp, vscp, VAccess::WRITE});
    callp->dtypeSetVoid();
    return callp->makeStmt();
}
AstNodeStmt* TriggerKit::newOrIntoCall(AstVarScope* const oVscp, AstVarScope* const iVscp) const {
    if (!m_nVecWords) return nullptr;
    UASSERT_OBJ(iVscp->dtypep() == m_trigVecDTypep || iVscp->dtypep() == m_trigExtDTypep, iVscp,
                "Bad input trigger vector type");
    UASSERT_OBJ(oVscp->dtypep() == m_trigVecDTypep || oVscp->dtypep() == m_trigExtDTypep, oVscp,
                "Bad output trigger vector type");
    const size_t mask
        = ((oVscp->dtypep() == m_trigExtDTypep) << 1) | (iVscp->dtypep() == m_trigExtDTypep);
    AstCFunc*& funcp = m_orIntoVecps[mask];
    if (!funcp) {
        funcp = createOrIntoFunc(VN_AS(oVscp->dtypep(), UnpackArrayDType),
                                 VN_AS(iVscp->dtypep(), UnpackArrayDType));
    }
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    AstCCall* const callp = new AstCCall{flp, funcp};
    callp->addArgsp(new AstVarRef{flp, oVscp, VAccess::WRITE});
    callp->addArgsp(new AstVarRef{flp, iVscp, VAccess::READ});
    callp->dtypeSetVoid();
    return callp->makeStmt();
}

AstNodeStmt* TriggerKit::newCompBaseCall() const {
    if (!m_nVecWords) return nullptr;
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    AstCCall* const callp = new AstCCall{flp, m_compVecp};
    callp->dtypeSetVoid();
    return callp->makeStmt();
}

AstNodeStmt* TriggerKit::newCompExtCall(AstVarScope* vscp) const {
    if (!m_nPreWords) return nullptr;
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    AstCCall* const callp = new AstCCall{flp, m_compExtp};
    callp->addArgsp(new AstVarRef{flp, vscp, VAccess::READ});
    callp->dtypeSetVoid();
    return callp->makeStmt();
}

AstNodeStmt* TriggerKit::newDumpCall(AstVarScope* const vscp, const std::string& tag,
                                     bool debugOnly) const {
    if (!m_nVecWords) return nullptr;
    AstCFunc* funcp = nullptr;
    if (vscp->dtypep() == m_trigVecDTypep) {
        funcp = m_dumpp;
    } else if (vscp->dtypep() == m_trigExtDTypep) {
        if (!m_dumpExtp) m_dumpExtp = createDumpExtFunc();
        funcp = m_dumpExtp;
    } else {
        vscp->v3fatalSrc("Bad trigger vector type");
    }
    FileLine* const flp = v3Global.rootp()->topScopep()->fileline();
    AstCCall* const callp = new AstCCall{flp, funcp};
    callp->addArgsp(new AstVarRef{flp, vscp, VAccess::READ});
    callp->addArgsp(new AstConst{flp, AstConst::String{}, tag});
    callp->dtypeSetVoid();
    AstCStmt* const cstmtp = new AstCStmt{flp};
    cstmtp->add("#ifdef VL_DEBUG\n");
    if (debugOnly) {
        cstmtp->add("if (VL_UNLIKELY(vlSymsp->_vm_contextp__->debug())) {\n");
        cstmtp->add(callp->makeStmt());
        cstmtp->add("}\n");
    } else {
        cstmtp->add(callp->makeStmt());
    }
    cstmtp->add("#endif");
    return cstmtp;
}

AstVarScope* TriggerKit::newTrigVec(const std::string& name) const {
    if (!m_nVecWords) return nullptr;
    return v3Global.rootp()->topScopep()->createTemp("__V" + name + "Triggered", m_trigVecDTypep);
}

uint32_t TriggerKit::extraTriggerIndex(uint32_t index) const {
    UASSERT(index <= m_nExtraWords * WORD_SIZE, "Invalid external trigger index");
    return index + nSenses();
}

std::set<uint32_t> TriggerKit::itemTriggerIndices(const AstSenTree* senTreep, bool pre) const {
    std::set<uint32_t> indices;
    for (const AstSenItem* const sip : senTreep->sensespList()) {
        uint32_t index = m_senItem2TrigIdx.at(*sip);
        if (pre) {
            UASSERT_OBJ(index < m_nPreWords * WORD_SIZE, sip, "Not a 'pre' trigger");
            index += m_nVecWords * WORD_SIZE;
        }
        indices.insert(index);
    }
    return indices;
}

std::set<uint32_t> TriggerKit::triggerIndices(const AstSenTree* senTreep, bool pre) const {
    if (pre) {
        const auto it = m_preTree2TrigIdx.find(senTreep);
        if (it != m_preTree2TrigIdx.end()) return {it->second};
    }
    return itemTriggerIndices(senTreep, pre);
}

void TriggerKit::lowerPreTreeTriggers(AstCFunc* funcp, AstVarScope* latchedp) const {
    FileLine* const flp = funcp->fileline();
    const uint32_t firstTreeIndex = (m_nVecWords + m_nPreWords) * WORD_SIZE;
    const auto wordp = [flp](AstVarScope* vscp, uint32_t word) {
        return new AstArraySel{flp, new AstVarRef{flp, vscp, VAccess::READ},
                               static_cast<int>(word)};
    };
    std::vector<AstIf*> ifps;
    funcp->foreach([&](AstTriggered* trigp) {
        if (trigp->indices().back() < firstTreeIndex) return;
        // None may remain, as there is no trigger at the index
        AstIf* const ifp = VN_CAST(trigp->backp(), If);
        UASSERT_OBJ(ifp && ifp->condp() == trigp, trigp, "Not the condition of 'pre' logic");
        ifps.push_back(ifp);
    });
    for (AstIf* const ifp : ifps) {
        AstTriggered* const trigp = VN_AS(ifp->condp(), Triggered);
        // Only nonblocking assignments use what 'pre' logic writes, so it triggers nothing else
        UASSERT_OBJ(trigp->indices().size() == 1, trigp, "'pre' logic with other triggers");
        const AstSenTree* const senTreep = m_preTreeps[trigp->indices().back() - firstTreeIndex];
        const std::set<uint32_t> indices = itemTriggerIndices(senTreep, true);
        // Run the logic if a 'pre' trigger of its SenItems is set, and none fired in an earlier
        // pass. The triggers of this pass are latched by now, but the 'pre' trigger of those that
        // fired in an earlier pass is not set, so the latched triggers of the earlier passes are
        // those that differ from the 'pre' triggers. The outer test is only of the trigger
        // vector, as the other tests of the ordered logic, so can be grouped with them.
        std::map<uint32_t, uint64_t> wordMasks;
        for (const uint32_t index : indices) {
            wordMasks[index / WORD_SIZE] |= 1ULL << (index % WORD_SIZE);
        }
        AstNodeExpr* condp = nullptr;
        for (const auto& pair : wordMasks) {
            AstNodeExpr* const earlierp = new AstXor{
                flp, wordp(latchedp, pair.first - m_nVecWords), wordp(m_vscp, pair.first)};
            AstConst* const maskp = new AstConst{flp, AstConst::Unsized64{}, pair.second};
            AstConst* const zerop = new AstConst{flp, AstConst::Unsized64{}, 0};
            AstEq* const nonep = new AstEq{flp, zerop, new AstAnd{flp, maskp, earlierp}};
            condp = condp ? static_cast<AstNodeExpr*>(new AstLogAnd{flp, condp, nonep}) : nonep;
        }
        AstNode* const stmtsp = ifp->thensp()->unlinkFrBackWithNext();
        ifp->addThensp(new AstIf{flp, condp, VN_AS(stmtsp, NodeStmt)});
        trigp->replaceWith(new AstTriggered{flp, m_vscp, {indices.begin(), indices.end()}});
        VL_DO_DANGLING(trigp->deleteTree(), trigp);
    }
}

AstNodeStmt* TriggerKit::newExtraTriggerAssignment(AstVarScope* vscp, uint32_t index) const {
    index = extraTriggerIndex(index);
    const uint32_t wordIndex = index / WORD_SIZE;
    const uint32_t bitIndex = index % WORD_SIZE;
    FileLine* const flp = vscp->fileline();
    AstVarRef* const refp = new AstVarRef{flp, m_vscp, VAccess::WRITE};
    AstNodeExpr* const wordp = new AstArraySel{flp, refp, static_cast<int>(wordIndex)};
    AstNodeExpr* const trigLhsp = new AstSel{flp, wordp, static_cast<int>(bitIndex), 1};
    AstNodeExpr* const trigRhsp = new AstVarRef{flp, vscp, VAccess::READ};
    return new AstAssign{flp, trigLhsp, trigRhsp};
}

void TriggerKit::addExtraTriggerAssignment(AstVarScope* vscp, uint32_t index) const {
    FileLine* const flp = vscp->fileline();
    // Set the trigger bit, then clear the input variable
    AstNodeStmt* const setp = newExtraTriggerAssignment(vscp, index);
    setp->addNext(new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE},
                                new AstConst{flp, AstConst::BitFalse{}}});
    m_compVecp->prependStmtsp(setp);
}

// The element type compared by (nested) dynamic containers of the given type, or the type itself
static const AstNodeDType* containerElementDType(const AstNodeDType* dtypep) {
    while (VN_IS(dtypep, QueueDType) || VN_IS(dtypep, DynArrayDType)
           || VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, WildcardArrayDType)) {
        dtypep = dtypep->subDTypep()->skipRefp();
    }
    return dtypep;
}

bool TriggerKit::supportsValueChange(const AstNodeDType* dtypep) {
    // A virtual interface compares as a handle, but an interface port or cell is not a variable
    if (const AstBasicDType* const bdtypep = VN_CAST(dtypep, BasicDType)) {
        return !bdtypep->isEvent();
    }
    const AstIfaceRefDType* const ifaceDtypep = VN_CAST(dtypep, IfaceRefDType);
    return containerElementDType(dtypep) != dtypep || VN_IS(dtypep, PackArrayDType)
           || VN_IS(dtypep, UnpackArrayDType) || VN_IS(dtypep, NodeUOrStructDType)
           || VN_IS(dtypep, ClassRefDType) || (ifaceDtypep && ifaceDtypep->isVirtual());
}

// Value-change detection for a single interface member VarScope written through a VIF.
// Creates: trigger[bit] = (vscp != prev); prev = vscp;
void TriggerKit::addValueChangeTriggerAssignment(AstNetlist* netlistp, AstCFunc* initFuncp,
                                                 AstVarScope* instVscp, uint32_t index) const {
    m_compVecp->prependStmtsp(
        newValueChangeTriggerAssignment(netlistp, initFuncp, instVscp, index));
}

AstNodeStmt* TriggerKit::newValueChangeTriggerAssignment(AstNetlist* netlistp, AstCFunc* initFuncp,
                                                         AstVarScope* instVscp,
                                                         uint32_t index) const {
    index += nSenses();
    const uint32_t wordIndex = index / WORD_SIZE;
    const uint32_t bitIndex = index % WORD_SIZE;

    AstTopScope* const topScopep = netlistp->topScopep();
    FileLine* const flp = netlistp->fileline();
    AstNodeDType* const dtypep = instVscp->dtypep()->skipRefp();

    // Writes and reads of members without value-change comparison, i.e. events, are not tracked
    UASSERT_OBJ(supportsValueChange(dtypep), instVscp,
                "Virtual interface trigger on a type without value-change comparison");
    // Events in a container are compared as handles, so must be assignable (shared) events
    if (containerElementDType(dtypep)->isEvent()) v3Global.setAssignsEvents();

    // The first evaluation of what reads an enable of a net may come before the enable's, so
    // evaluate it again after that: its previous value has a bit more, to start as no value of it
    const AstVar* const varp = instVscp->varp();
    const bool fires = varp->isIfaceTristate() && varp->isTemp();
    const auto rdInst = [flp, fires](AstVarScope* vp) -> AstNodeExpr* {
        AstVarRef* const refp = new AstVarRef{flp, vp, VAccess::READ};
        if (!fires) return refp;
        return new AstConcat{flp, new AstConst{flp, AstConst::BitFalse{}}, refp};
    };
    const auto wrPrev = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::WRITE}; };
    const auto rdPrev = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };

    // Create prev variable
    const std::string prevName = "__Vtrigprevvif_" + m_name + "_"
                                 + instVscp->scopep()->nameDotless() + "__"
                                 + instVscp->varp()->name();
    AstVarScope* const prevVscp = fires ? topScopep->createTemp(prevName, dtypep->width() + 1)
                                        : topScopep->createTemp(prevName, instVscp->dtypep());

    // Initialize prev = inst
    if (VN_IS(dtypep, UnpackArrayDType)) {
        AstCMethodHard* const cmhp = new AstCMethodHard{
            flp, wrPrev(prevVscp), VCMethod::UNPACKED_ASSIGN, rdInst(instVscp)};
        cmhp->dtypeSetVoid();
        initFuncp->addStmtsp(cmhp->makeStmt());
    } else {
        AstNodeExpr* initp = rdInst(instVscp);
        if (fires) initp = new AstNot{flp, initp};
        initFuncp->addStmtsp(new AstAssign{flp, wrPrev(prevVscp), initp});
    }

    // Build comparison: inst != prev
    AstNodeExpr* neqp;
    if (VN_IS(dtypep, UnpackArrayDType)) {
        AstCMethodHard* const cmhp
            = new AstCMethodHard{flp, rdPrev(prevVscp), VCMethod::UNPACKED_NEQ, rdInst(instVscp)};
        cmhp->dtypeSetBit();
        neqp = cmhp;
    } else {
        neqp = SenExprBuilder::newChangedp(flp, rdInst(instVscp), rdPrev(prevVscp));
    }

    // Build post-update: prev = inst
    AstNodeStmt* updp;
    if (VN_IS(dtypep, UnpackArrayDType)) {
        AstCMethodHard* const cmhp = new AstCMethodHard{
            flp, wrPrev(prevVscp), VCMethod::UNPACKED_ASSIGN, rdInst(instVscp)};
        cmhp->dtypeSetVoid();
        updp = cmhp->makeStmt();
    } else {
        updp = new AstAssign{flp, wrPrev(prevVscp), rdInst(instVscp)};
    }

    // Set trigger bit
    AstVarRef* const refp = new AstVarRef{flp, m_vscp, VAccess::WRITE};
    AstNodeExpr* const wordp = new AstArraySel{flp, refp, static_cast<int>(wordIndex)};
    AstNodeExpr* const trigLhsp = new AstSel{flp, wordp, static_cast<int>(bitIndex), 1};
    AstNodeStmt* const setp = new AstAssign{flp, trigLhsp, neqp};

    // Chain: set trigger bit -> update prev
    setp->addNext(updp);
    return setp;
}

TriggerKit::TriggerKit(const std::string& name, bool slow, uint32_t nSenseWords,
                       uint32_t nExtraWords, uint32_t nPreWords,
                       std::unordered_map<VNRef<const AstSenItem>, size_t> senItem2TrigIdx,
                       const std::vector<const AstSenItem*>& senItemps, bool useAcc)
    : m_name{name}
    , m_slow{slow}
    , m_nSenseWords{nSenseWords}
    , m_nExtraWords{nExtraWords}
    , m_nPreWords{nPreWords}
    , m_senItem2TrigIdx{std::move(senItem2TrigIdx)}
    , m_trigIdx2SenItem{senItemps} {
    // If no triggers, we don't need to generate anything
    if (!m_nVecWords) return;
    // Otherwise construct the parts of the kit
    // Map from bit index to SenItem, including the 'pre' copies in the extended vector
    m_trigIdx2SenItem.resize((m_nVecWords + m_nPreWords) * WORD_SIZE);
    std::copy(senItemps.begin(), senItemps.begin() + m_nPreWords * WORD_SIZE,
              m_trigIdx2SenItem.begin() + m_nVecWords * WORD_SIZE);
    AstNetlist* const netlistp = v3Global.rootp();
    AstScope* const scopep = netlistp->topScopep()->scopep();
    FileLine* const flp = scopep->fileline();
    // Data type of a single trigger word
    m_wordDTypep = netlistp->findBitDType(WORD_SIZE, WORD_SIZE, VSigning::UNSIGNED);
    // Data type of trigger vector
    AstRange* const rp = new AstRange{flp, static_cast<int>(m_nVecWords - 1), 0};
    m_trigVecDTypep = new AstUnpackArrayDType{flp, m_wordDTypep, rp};
    netlistp->typeTablep()->addTypesp(m_trigVecDTypep);
    // Data type of extended trigger vector, which only differs if there are pre triggers
    if (m_nPreWords) {
        AstRange* const ep = new AstRange{flp, static_cast<int>(m_nVecWords + m_nPreWords - 1), 0};
        m_trigExtDTypep = new AstUnpackArrayDType{flp, m_wordDTypep, ep};
        netlistp->typeTablep()->addTypesp(m_trigExtDTypep);
        m_compExtp = util::makeSubFunction(netlistp, "_eval_triggers_ext__" + m_name, m_slow);
    } else {
        m_trigExtDTypep = m_trigVecDTypep;
    }
    // The AstVarScope representing the extended trigger vector
    m_vscp = netlistp->topScopep()->createTemp("__V" + m_name + "Triggered", m_trigExtDTypep);
    m_vscp->varp()->isInternal(true);
    // The trigger computation function
    m_compVecp = util::makeSubFunction(netlistp, "_eval_triggers_vec__" + m_name, m_slow);
    // The debug dump function, always 'slow'
    m_dumpp = util::makeSubFunction(netlistp, "_dump_triggers__" + m_name, true);
    m_dumpp->isStatic(true);
    m_dumpp->ifdef("VL_DEBUG");
    if (useAcc) {
        m_vscAccp
            = netlistp->topScopep()->createTemp("__V" + m_name + "TriggeredAcc", m_trigVecDTypep);
        m_vscAccp->varp()->isInternal(true);
    }
}

AstAssign* TriggerKit::createSenTrigVecAssignment(AstVarScope* const targetp,
                                                  std::vector<AstNodeExpr*>& trigps,
                                                  const size_t firstWord) {
    FileLine* const flp = targetp->fileline();
    AstAssign* trigStmtsp = nullptr;
    // Assign sense triggers vector one word at a time
    for (size_t i = 0; i < trigps.size(); i += WORD_SIZE) {
        // Concatenate all bits in this trigger word using a balanced
        for (uint32_t level = 0; level < WORD_SIZE_LOG2; ++level) {
            const uint32_t stride = 1 << level;
            for (uint32_t j = 0; j < WORD_SIZE; j += 2 * stride) {
                trigps[i + j] = new AstConcat{trigps[i + j]->fileline(), trigps[i + j + stride],
                                              trigps[i + j]};
                trigps[i + j + stride] = nullptr;
            }
        }

        // Set the whole word in the trigger vector
        const int wordIndex = static_cast<int>(firstWord + i / WORD_SIZE);
        AstArraySel* const aselp
            = new AstArraySel{flp, new AstVarRef{flp, targetp, VAccess::WRITE}, wordIndex};
        trigStmtsp = AstNode::addNext(trigStmtsp, new AstAssign{flp, aselp, trigps[i]});
    }
    return trigStmtsp;
}

//######################################################################
// Trigger gating
//
// With trigger gating, the triggers of the 'act' region testing a change or an edge of an
// expression of plain operations (see isPlainOperation) on variables, and on members of
// interfaces, that only the statements of the netlist write are gated: they are computed in words
// of their own, after the others, each word only if one of its inputs was written since it was
// last computed, as they cannot be set otherwise. Gating is off when computing the triggers may
// call a DPI import with context, whose exports may write any input then. The writes of an input
// set the dirty flags of the words reading it, or the flag of its own of an input of more than
// SHARED_FLAG_WORDS words, which these words test. A function within which no trigger computation
// can run sets all the flags it may set on entry, other statements set them after themselves. The
// value-change triggers of the members of interfaces that virtual interfaces reach are likewise
// computed by member variable, once it was written in an instance.

// Whether the module is the std package, a class declared in it, or the package of such a
// class (as in V3Timing): V3Class moved the classes out of the packages declaring them, but the
// scope of a class, and of its package, stays under the scope of the package declaring it
static bool isStdModule(const AstNodeModule* const modp) {
    const AstPackage* const stdp = v3Global.rootp()->stdPackagep();
    if (!stdp || !v3Global.opt.stdPackage()) return false;
    if (modp == stdp) return true;
    const AstClass* const classp = VN_CAST(modp, Class);
    if (!classp && !VN_IS(modp, ClassPackage)) return false;
    const AstScope* scopep = nullptr;
    for (const AstNode* itemp = classp ? classp->membersp() : modp->stmtsp(); itemp && !scopep;
         itemp = itemp->nextp()) {
        scopep = VN_CAST(itemp, Scope);
    }
    return scopep && scopep->aboveScopep() && scopep->aboveScopep()->modp() == stdp;
}

// Collects the variables, and the variables and members, written under calls, which may keep a
// reference to write them later (the randomizer, DPI and container methods), so not all their
// writes are where the netlist shows, and whether user C code, which may write any variable, is
// outside the std package, whose C code writes only the members of its own classes
class TriggerGatingWritesVisitor final : public VNVisitorConst {
    // The loops entered, innermost last, each evaluating a dynamic trigger if it awaits that (see
    // VlDynamicTriggerScheduler), so running while the triggers are computed. The writes and
    // calls of a loop and of its inner loops evaluating none follow its start indices below.
    struct Loop final {
        size_t m_vscIndex;  // Of its first variable written
        size_t m_varIndex;  // Of its first member written
        size_t m_callIndex;  // Of its first call
        bool m_evaluates = false;  // Awaits trigger evaluation
    };
    std::vector<Loop> m_loops;
    std::vector<const AstVarScope*> m_loopVscps;  // Variables written in the loops entered
    std::vector<const AstVar*> m_loopVarps;  // Members written in the loops entered
    std::vector<std::pair<AstCFunc*, bool>> m_loopCalls;  // Calls in the loops entered
    std::unordered_set<const AstVarScope*>& m_vscps;  // Variables written through calls
    std::unordered_set<const AstVar*>& m_varps;  // Their variables, and members so written
    std::vector<std::pair<AstCFunc*, bool>>& m_evalCalls;  // Calls evaluating dynamic triggers
    bool m_userC = false;  // User C code outside the std package
    bool m_inStd = false;  // In the std package
    bool m_inCall = false;  // Under a call

    // Whether the await resumes within the evaluate() of the dynamic trigger scheduler, so while
    // the triggers are computed: any await of that scheduler but its resumption, and the waits
    // it only wakes, which resume as that does
    static bool evaluatesTrigger(const AstCAwait* awaitp) {
        const AstCMethodHard* const methodp = VN_CAST(awaitp->exprp(), CMethodHard);
        if (!methodp) return false;
        const AstBasicDType* const basicp = methodp->fromp()->dtypep()->basicp();
        if (!basicp || basicp->keyword() != VBasicDTypeKwd::DYNAMIC_TRIGGER_SCHEDULER) {
            return false;
        }
        const VCMethod method = methodp->method();
        return !(method == VCMethod::SCHED_RESUMPTION || method == VCMethod::SCHED_EVENT_TRIGGER
                 || method == VCMethod::SCHED_EVENT_TRIGGER_REACTIVE
                 || method == VCMethod::SCHED_QUEUE_WAIT);
    }

    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_inStd);
        m_inStd = isStdModule(nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstLoop* nodep) override {
        m_loops.push_back(Loop{m_loopVscps.size(), m_loopVarps.size(), m_loopCalls.size()});
        iterateChildrenConst(nodep);
        const Loop loop = m_loops.back();
        m_loops.pop_back();
        // The enclosing loop may evaluate a trigger
        if (!loop.m_evaluates && !m_loops.empty()) return;
        if (loop.m_evaluates) {
            for (size_t i = loop.m_vscIndex; i < m_loopVscps.size(); ++i) {
                m_vscps.emplace(m_loopVscps[i]);
                m_varps.emplace(m_loopVscps[i]->varp());
            }
            m_varps.insert(m_loopVarps.begin() + loop.m_varIndex, m_loopVarps.end());
            m_evalCalls.insert(m_evalCalls.end(), m_loopCalls.begin() + loop.m_callIndex,
                               m_loopCalls.end());
        }
        m_loopVscps.resize(loop.m_vscIndex);
        m_loopVarps.resize(loop.m_varIndex);
        m_loopCalls.resize(loop.m_callIndex);
    }
    void visit(AstCAwait* nodep) override {
        if (!m_loops.empty() && evaluatesTrigger(nodep)) m_loops.back().m_evaluates = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (!nodep->access().isWriteOrRW()) return;
        if (!m_loops.empty()) m_loopVscps.push_back(nodep->varScopep());
        if (!m_inCall) return;
        m_vscps.emplace(nodep->varScopep());
        m_varps.emplace(nodep->varScopep()->varp());
    }
    void visit(AstMemberRef* nodep) override {
        if (nodep->access().isWriteOrRW()) {
            if (!m_loops.empty()) m_loopVarps.push_back(nodep->varp());
            if (m_inCall) m_varps.emplace(nodep->varp());
        }
        iterateChildrenConst(nodep);
    }
    void visitCall(AstNode* nodep) {
        VL_RESTORER(m_inCall);
        m_inCall = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstCMethodHard* nodep) override { visitCall(nodep); }
    void visit(AstNodeCCall* nodep) override {
        if (!m_loops.empty()) m_loopCalls.emplace_back(nodep->funcp(), nodep->superReference());
        visitCall(nodep);
    }
    void visit(AstCExpr* nodep) override { visitCall(nodep); }
    void visit(AstCStmt* nodep) override { visitCall(nodep); }
    void visit(AstCExprUser* nodep) override {
        if (!m_inStd) m_userC = true;
        visitCall(nodep);
    }
    void visit(AstCStmtUser* nodep) override {
        if (!m_inStd) m_userC = true;
        visitCall(nodep);
    }
    void visit(AstSystemCSection* nodep) override {
        if (!m_inStd) m_userC = true;
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    TriggerGatingWritesVisitor(AstNetlist* netlistp, std::unordered_set<const AstVarScope*>& vscps,
                               std::unordered_set<const AstVar*>& varps,
                               std::vector<std::pair<AstCFunc*, bool>>& evalCalls)
        : m_vscps{vscps}
        , m_varps{varps}
        , m_evalCalls{evalCalls} {
        iterateConst(netlistp);
    }
    ~TriggerGatingWritesVisitor() override = default;
    bool userC() const { return m_userC; }
};

TriggerGatingWrites::TriggerGatingWrites(AstNetlist* netlistp) {
    if (!v3Global.opt.fTriggerGating() || v3Global.opt.mtasks()
        || !v3Global.opt.libCreate().empty() || v3Global.opt.hierChild()) {
        return;
    }
    const TriggerGatingWritesVisitor visitor{netlistp, m_vscps, m_varps, m_evalCalls};
    if (visitor.userC()) {
        V3Stats::addStat("Scheduling, trigger gating off, user C code", 1);
        return;
    }
    m_allowed = true;
}

// Adds the variables, and the variables and members, written while the triggers are computed:
// in the sense items, in the functions the calls evaluating dynamic triggers ('evalCalls') may
// call, and in the functions these may call, transitively, each call expanded once per function
// and dispatch kind. Returns the call targets found, and whether one is
// a DPI import with context, whose exports may write what the netlist does not show then.
static std::pair<size_t, bool> triggerComputationWrites(
    const std::vector<const AstSenItem*>& senItemps,
    const std::vector<std::pair<AstCFunc*, bool>>& evalCalls, const V3CallTargets& callTargets,
    std::unordered_set<const AstVarScope*>& vscps, std::unordered_set<const AstVar*>& varps) {
    std::unordered_set<const AstCFunc*> seen;
    std::vector<const AstCFunc*> todo;
    // The functions called dynamically dispatched, and statically, whose targets were added
    std::unordered_set<const AstCFunc*> dynCalled;
    std::unordered_set<const AstCFunc*> staticCalled;
    size_t nTargets = 0;
    bool unknown = false;
    const auto addCall = [&](AstCFunc* const calledp, bool superReference) {
        if (!(superReference ? staticCalled : dynCalled).emplace(calledp).second) return;
        for (const AstCFunc* const funcp : callTargets.getTargets(calledp, superReference)) {
            ++nTargets;
            if (funcp->dpiContext()
                && (funcp->dpiImportWrapper() || funcp->dpiImportPrototype())) {
                unknown = true;
            }
            if (seen.emplace(funcp).second) todo.push_back(funcp);
        }
    };
    const auto scan = [&](const AstNode* const nodep) {
        nodep->foreach([&](const AstNode* const np) {
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                if (!refp->access().isWriteOrRW()) return;
                vscps.emplace(refp->varScopep());
                varps.emplace(refp->varScopep()->varp());
            } else if (const AstMemberRef* const refp = VN_CAST(np, MemberRef)) {
                if (refp->access().isWriteOrRW()) varps.emplace(refp->varp());
            } else if (const AstNodeCCall* const callp = VN_CAST(np, NodeCCall)) {
                addCall(callp->funcp(), callp->superReference());
            }
        });
    };
    for (const AstSenItem* const itemp : senItemps) {
        if (itemp) scan(itemp);
    }
    for (const std::pair<AstCFunc*, bool>& call : evalCalls) addCall(call.first, call.second);
    while (!todo.empty()) {
        const AstCFunc* const funcp = todo.back();
        todo.pop_back();
        scan(funcp);
    }
    return {nTargets, unknown};
}

// Whether values of the type hold a real, a NaN of which differs from itself
static bool holdsReal(const AstNodeDType* const dtypep) {
    const AstNodeDType* const skippedp = dtypep->skipRefp();
    if (const AstNodeUOrStructDType* const structp = VN_CAST(skippedp, NodeUOrStructDType)) {
        for (const AstMemberDType* memberp = structp->membersp(); memberp;
             memberp = VN_AS(memberp->nextp(), MemberDType)) {
            if (holdsReal(memberp->subDTypep())) return true;
        }
        return false;
    }
    if (const AstNodeDType* const subp = skippedp->subDTypep()) return holdsReal(subp);
    return skippedp->isDouble();
}

// Whether the node is a constant, or an operation whose value depends only on its operands
static bool isPlainOperation(const AstNode* const nodep) {
    switch (nodep->type()) {
    case VNType::Add:
    case VNType::And:
    case VNType::ArraySel:
    case VNType::CCast:
    case VNType::Concat:
    case VNType::Cond:
    case VNType::Const:
    case VNType::Div:
    case VNType::DivS:
    case VNType::Eq:
    case VNType::EqCase:
    case VNType::EqWild:
    case VNType::Extend:
    case VNType::ExtendS:
    case VNType::Gt:
    case VNType::GtS:
    case VNType::Gte:
    case VNType::GteS:
    case VNType::LogAnd:
    case VNType::LogEq:
    case VNType::LogIf:
    case VNType::LogNot:
    case VNType::LogOr:
    case VNType::Lt:
    case VNType::LtS:
    case VNType::Lte:
    case VNType::LteS:
    case VNType::ModDiv:
    case VNType::ModDivS:
    case VNType::Mul:
    case VNType::MulS:
    case VNType::Negate:
    case VNType::Neq:
    case VNType::NeqCase:
    case VNType::NeqWild:
    case VNType::Not:
    case VNType::Or:
    case VNType::RedAnd:
    case VNType::RedOr:
    case VNType::RedXor:
    case VNType::Replicate:
    case VNType::Sel:
    case VNType::ShiftL:
    case VNType::ShiftLOvr:
    case VNType::ShiftR:
    case VNType::ShiftROvr:
    case VNType::ShiftRS:
    case VNType::ShiftRSOvr:
    case VNType::Signed:
    case VNType::StructSel:
    case VNType::Sub:
    case VNType::Unsigned:
    case VNType::WordSel:
    case VNType::Xor: return true;
    default: return false;
    }
}

// Why a node of the expression of a sense item may set its trigger without a write of its inputs
static std::string ungatedNodeReason(const AstNode* const nodep,
                                     const std::unordered_set<const AstVarScope*>& escapedVscps,
                                     const std::unordered_set<const AstVar*>& escapedVarps) {
    const bool isRef = VN_IS(nodep, MemberRef) || VN_IS(nodep, NodeVarRef);
    // Calls, system functions, and what reads simulation state
    if (!isRef && !isPlainOperation(nodep)) return std::string{"reads "} + nodep->typeName();
    // A real may be a NaN, which differs from itself when unchanged
    if (holdsReal(VN_AS(nodep, NodeExpr)->dtypep())) return "real";
    const AstVarScope* vscp = nullptr;
    const AstVar* varp = nullptr;
    if (const AstMemberRef* const memberp = VN_CAST(nodep, MemberRef)) {
        if (!VN_IS(memberp->fromp()->dtypep()->skipRefp(), IfaceRefDType)) {
            return "reads a class member";
        }
        // A sensitivity may hold the handle a cycle delay drives through
        if (!memberp->access().isReadOnly()) return "writes";
        varp = memberp->varp();
    } else if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
        if (!VN_IS(refp, VarRef) || !refp->access().isReadOnly()) return "writes";
        vscp = refp->varScopep();
        varp = vscp->varp();
    } else {
        return "";
    }
    if (varp->isSigPublic() || varp->isSigUserRWPublic()) return "public";
    if (vscp && escapedVscps.count(vscp)) return "escapes";
    // A member of an interface may be written through any virtual interface
    if ((!vscp || VN_IS(vscp->scopep()->modp(), Iface)) && escapedVarps.count(varp)) {
        return "escapes";
    }
    return "";
}

// Why the trigger of the SenItem is not gated, or empty if it is: a change or edge of an
// expression of plain operations on variables, and on members of interfaces, also read through
// virtual interfaces, that only the statements of the netlist write, not through calls or while
// the triggers are computed ('escapedVscps', 'escapedVarps')
static std::string ungatedReason(const AstSenItem* const itemp,
                                 const std::unordered_set<const AstVarScope*>& escapedVscps,
                                 const std::unordered_set<const AstVar*>& escapedVarps) {
    const VEdgeType edge = itemp->edgeType();
    if (edge != VEdgeType::ET_CHANGED && edge != VEdgeType::ET_BOTHEDGE
        && edge != VEdgeType::ET_POSEDGE && edge != VEdgeType::ET_NEGEDGE) {
        return "not a change or edge";
    }
    std::string reason;
    for (AstNodeExpr* const exprp : {itemp->sensp(), itemp->condp()}) {
        if (!exprp) continue;
        exprp->exists([&](const AstNode* const nodep) {
            reason = ungatedNodeReason(nodep, escapedVscps, escapedVarps);
            return !reason.empty();
        });
        if (!reason.empty()) return reason;
    }
    return "";
}

// Moves the gated triggers of 'senItemps', after the 'nPreTriggers' pre triggers, after the
// others, from a word boundary, and returns that word. The others keep their positions within
// their words, and their order, so are computed as without gating; the words left with no trigger
// are dropped.
static uint32_t gateSenItems(const std::string& name, std::vector<const AstSenItem*>& senItemps,
                             size_t nPreTriggers,
                             const std::unordered_set<const AstVarScope*>& escapedVscps,
                             const std::unordered_set<const AstVar*>& escapedVarps) {
    std::vector<const AstSenItem*> gatedps;
    std::vector<const AstSenItem*> ungatedps{senItemps.begin(), senItemps.begin() + nPreTriggers};
    std::map<std::string, size_t> reasonCounts;  // Ordered for stable statistics
    for (size_t word = nPreTriggers; word < senItemps.size(); word += TriggerKit::WORD_SIZE) {
        const size_t end = std::min(word + TriggerKit::WORD_SIZE, senItemps.size());
        std::vector<const AstSenItem*> wordps(TriggerKit::WORD_SIZE, nullptr);
        bool anyUngated = false;
        for (size_t i = word; i < end; ++i) {
            const std::string reason = ungatedReason(senItemps[i], escapedVscps, escapedVarps);
            if (reason.empty()) {
                gatedps.push_back(senItemps[i]);
            } else {
                ++reasonCounts[reason];
                wordps[i - word] = senItemps[i];
                anyUngated = true;
            }
        }
        if (anyUngated) ungatedps.insert(ungatedps.end(), wordps.begin(), wordps.end());
    }
    for (const auto& reasonCount : reasonCounts) {
        V3Stats::addStat("Scheduling, '" + name + "' ungated sense triggers, " + reasonCount.first,
                         reasonCount.second);
    }
    V3Stats::addStat("Scheduling, '" + name + "' gated sense triggers", gatedps.size());
    senItemps = ungatedps;
    const uint32_t firstGatedWord = senItemps.size() / TriggerKit::WORD_SIZE;
    senItemps.insert(senItemps.end(), gatedps.begin(), gatedps.end());
    return firstGatedWord;
}

// Gates the words of the trigger vector from the first gated word on (see 'Trigger gating')
class TriggerGating final {
    TriggerKit& m_kit;  // The kit of the trigger vector
    const uint32_t m_firstGatedWord;  // The first gated word of the trigger vector
    FileLine* const m_flp;  // Of the statements created
    // The gated words reading each variable, and each member of an interface or variable of
    // one, inputs in the order found, and the variables the other words read
    std::vector<const AstVarScope*> m_vscps;
    std::unordered_map<const AstVarScope*, std::vector<uint32_t>> m_vscWords;
    std::vector<const AstVar*> m_varps;
    std::unordered_map<const AstVar*, std::vector<uint32_t>> m_varWords;
    std::unordered_set<const AstVarScope*> m_ungatedReads;
    // The gated words reading each temporary of the trigger computation that only they read
    std::unordered_map<const AstVarScope*, std::vector<uint32_t>> m_tempWords;
    std::vector<std::vector<uint32_t>> m_sharedFlags;  // The shared flags each gated word tests

    template <typename T_Key>
    static void addWord(std::unordered_map<T_Key, std::vector<uint32_t>>& wordsMap,
                        std::vector<T_Key>& keys, T_Key keyp, uint32_t word) {
        std::vector<uint32_t>& words = wordsMap[keyp];
        if (words.empty()) keys.push_back(keyp);
        if (words.empty() || words.back() != word) words.push_back(word);
    }
    AstArraySel* newFlagp(AstVarScope* flagsVscp, uint32_t flag, VAccess access) const {
        return new AstArraySel{m_flp, new AstVarRef{m_flp, flagsVscp, access},
                               static_cast<int>(flag)};
    }
    AstAssign* newSetFlag(AstVarScope* flagsVscp, uint32_t flag, bool value) const {
        return new AstAssign{m_flp, newFlagp(flagsVscp, flag, VAccess::WRITE),
                             new AstConst{m_flp, AstConst::BitTrue{}, value}};
    }
    // The dirty flags of the inputs of 'words', to the end of 'flags'
    void assignFlags(const std::vector<uint32_t>& words, std::vector<uint32_t>& flags,
                     uint32_t& nFlags) {
        if (words.size() <= TriggerKit::SHARED_FLAG_WORDS) {
            for (const uint32_t word : words) flags.push_back(word - m_firstGatedWord);
            return;
        }
        for (const uint32_t word : words) m_sharedFlags[word - m_firstGatedWord].push_back(nFlags);
        flags.push_back(nFlags++);
    }
    AstUnpackArrayDType* newFlagsDType(AstNetlist* netlistp, uint32_t size) const {
        AstUnpackArrayDType* const dtypep = new AstUnpackArrayDType{
            m_flp, netlistp->findBitDType(), new AstRange{m_flp, static_cast<int>(size - 1), 0}};
        netlistp->typeTablep()->addTypesp(dtypep);
        return dtypep;
    }
    // A gated word computed only if a flag it tests is set, else cleared
    AstIf* newGatedWord(AstAssign* assignp, uint32_t word) const;

public:
    TriggerGating(TriggerKit& kit, uint32_t firstGatedWord, FileLine* flp)
        : m_kit{kit}
        , m_firstGatedWord{firstGatedWord}
        , m_flp{flp} {}
    // Adds the inputs a trigger of 'word' reads in 'nodep'
    void addReads(uint32_t word, const AstNode* nodep);
    // Gates the words of 'trigStmtsp', the trigger vector assignments
    AstNodeStmt* gateWords(AstNetlist* netlistp, AstCFunc* initFuncp, AstNodeStmt* trigStmtsp,
                           const SenExprBuilder::Results& senResults);
    // An update of a temporary of the trigger computation only gated words read, run only if one
    // of them may be computed ('before' computing them), or was computed (after computing them)
    AstNodeStmt* gateUpdate(AstNodeStmt* stmtp, bool before) const;
};

void TriggerGating::addReads(uint32_t word, const AstNode* nodep) {
    if (!nodep) return;
    nodep->foreach([&](const AstNode* const np) {
        if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
            const AstVarScope* const vscp = refp->varScopep();
            if (word < m_firstGatedWord) {
                m_ungatedReads.emplace(vscp);
                return;
            }
            addWord(m_vscWords, m_vscps, vscp, word);
            // Members of interfaces may also be written through virtual interfaces
            if (VN_IS(vscp->scopep()->modp(), Iface)) {
                addWord(m_varWords, m_varps, static_cast<const AstVar*>(refp->varp()), word);
            }
        } else if (const AstMemberRef* const memberp = VN_CAST(np, MemberRef)) {
            if (word >= m_firstGatedWord) {
                addWord(m_varWords, m_varps, static_cast<const AstVar*>(memberp->varp()), word);
            }
        }
    });
}

AstIf* TriggerGating::newGatedWord(AstAssign* assignp, uint32_t word) const {
    const uint32_t flag = word - m_firstGatedWord;
    AstNodeExpr* condp = newFlagp(m_kit.m_dirtyVscp, flag, VAccess::READ);
    for (const uint32_t shared : m_sharedFlags[flag]) {
        condp = new AstOr{m_flp, condp, newFlagp(m_kit.m_dirtyVscp, shared, VAccess::READ)};
    }
    AstIf* const ifp = new AstIf{m_flp, condp};
    ifp->addThensp(newSetFlag(m_kit.m_dirtyVscp, flag, false));
    ifp->addThensp(newSetFlag(m_kit.m_computedVscp, flag, true));
    AstNodeExpr* const checkp
        = v3Global.opt.debugCheck() ? assignp->rhsp()->cloneTree(false) : nullptr;
    ifp->addThensp(assignp);
    const int bits = static_cast<int>(TriggerKit::WORD_SIZE);
    ifp->addElsesp(
        new AstAssign{m_flp,
                      new AstArraySel{m_flp, new AstVarRef{m_flp, m_kit.m_vscp, VAccess::WRITE},
                                      static_cast<int>(word)},
                      new AstConst{m_flp, AstConst::WidthedValue{}, bits, 0}});
    if (checkp) {
        // With --debug-check, a word not computed must have no trigger set
        AstCStmt* const fatalp = new AstCStmt{m_flp};
        fatalp->add("VL_FATAL_MT(__FILE__, __LINE__, \"\", \"Internal: gated trigger word "
                    + std::to_string(word) + " not computed has a trigger set\");");
        ifp->addElsesp(new AstIf{
            m_flp,
            new AstNeq{m_flp, checkp, new AstConst{m_flp, AstConst::WidthedValue{}, bits, 0}},
            fatalp});
    }
    return ifp;
}

AstNodeStmt* TriggerGating::gateWords(AstNetlist* netlistp, AstCFunc* initFuncp,
                                      AstNodeStmt* trigStmtsp,
                                      const SenExprBuilder::Results& senResults) {
    TriggerKit& kit = m_kit;
    kit.m_nGatedWords = kit.m_nSenseWords - m_firstGatedWord;
    // The flags of the inputs: one per gated word, then one per input of many words
    const std::unordered_set<const AstVarScope*> tempps{senResults.m_vscps.begin(),
                                                        senResults.m_vscps.end()};
    m_sharedFlags.resize(kit.m_nGatedWords);
    uint32_t nFlags = kit.m_nGatedWords;
    for (const AstVarScope* const vscp : m_vscps) {
        if (!tempps.count(vscp)) {
            assignFlags(m_vscWords[vscp], kit.m_vscFlags[vscp], nFlags);
        } else if (!m_ungatedReads.count(vscp)) {
            m_tempWords.emplace(vscp, m_vscWords[vscp]);
        }
    }
    for (const AstVar* const varp : m_varps) {
        assignFlags(m_varWords[varp], kit.m_varFlags[varp], nFlags);
    }
    kit.m_dirtyVscp = netlistp->topScopep()->createTemp("__V" + kit.m_name + "TrigDirty",
                                                        newFlagsDType(netlistp, nFlags));
    kit.m_computedVscp = netlistp->topScopep()->createTemp(
        "__V" + kit.m_name + "TrigComputed", newFlagsDType(netlistp, kit.m_nGatedWords));
    V3Stats::addStat("Scheduling, '" + kit.m_name + "' gated trigger shared flags",
                     nFlags - kit.m_nGatedWords);
    // The temporaries hold no value before the first evaluation, which computes every word, as
    // what it computes at initialization, as --x-initial-edge triggers, reads them
    for (uint32_t flag = 0; flag < nFlags; ++flag) {
        initFuncp->addStmtsp(newSetFlag(kit.m_dirtyVscp, flag, true));
    }
    AstNodeStmt* gatedStmtsp = nullptr;
    for (AstNode* nodep = trigStmtsp; nodep;) {
        AstNode* const nextp = nodep->nextp();
        if (nextp) nextp->unlinkFrBackWithNext();
        AstAssign* const assignp = VN_AS(nodep, Assign);
        nodep = nextp;
        const uint32_t word = VN_AS(VN_AS(assignp->lhsp(), ArraySel)->bitp(), Const)->toUInt();
        AstNodeStmt* const stmtp = word < m_firstGatedWord
                                       ? assignp
                                       : static_cast<AstNodeStmt*>(newGatedWord(assignp, word));
        gatedStmtsp = AstNode::addNext(gatedStmtsp, stmtp);
    }
    // All the words testing a shared flag were computed now
    for (uint32_t flag = kit.m_nGatedWords; flag < nFlags; ++flag) {
        gatedStmtsp = AstNode::addNext(
            gatedStmtsp, static_cast<AstNodeStmt*>(newSetFlag(kit.m_dirtyVscp, flag, false)));
    }
    // With --debug-check, no flag may stay set, as nothing gated is written meanwhile
    for (uint32_t flag = 0; v3Global.opt.debugCheck() && flag < nFlags; ++flag) {
        AstCStmt* const fatalp = new AstCStmt{m_flp};
        fatalp->add("VL_FATAL_MT(__FILE__, __LINE__, \"\", \"Internal: trigger gating flag "
                    + std::to_string(flag) + " set after computing the triggers\");");
        gatedStmtsp = AstNode::addNext(
            gatedStmtsp, static_cast<AstNodeStmt*>(new AstIf{
                             m_flp, newFlagp(kit.m_dirtyVscp, flag, VAccess::READ), fatalp}));
    }
    return gatedStmtsp;
}

AstNodeStmt* TriggerGating::gateUpdate(AstNodeStmt* stmtp, bool before) const {
    const AstVarScope* writtenp = nullptr;
    bool other = false;
    stmtp->foreach([&](const AstVarRef* const refp) {
        if (!refp->access().isWriteOrRW()) return;
        if (writtenp && writtenp != refp->varScopep()) other = true;
        writtenp = refp->varScopep();
    });
    const auto it = writtenp && !other ? m_tempWords.find(writtenp) : m_tempWords.end();
    if (it == m_tempWords.end()) return stmtp;
    std::set<uint32_t> flags;  // Ordered for stable output
    for (const uint32_t word : it->second) {
        const uint32_t flag = word - m_firstGatedWord;
        flags.emplace(flag);
        if (before) flags.insert(m_sharedFlags[flag].begin(), m_sharedFlags[flag].end());
    }
    AstVarScope* const flagsVscp = before ? m_kit.m_dirtyVscp : m_kit.m_computedVscp;
    AstNodeExpr* condp = nullptr;
    for (const uint32_t flag : flags) {
        AstNodeExpr* const selp = newFlagp(flagsVscp, flag, VAccess::READ);
        condp = condp ? new AstOr{m_flp, condp, selp} : selp;
    }
    return new AstIf{m_flp, condp, stmtp};
}

TriggerKit TriggerKit::create(AstNetlist* netlistp,  //
                              AstCFunc* const initFuncp,  //
                              SenExprBuilder& senExprBuilder,  //
                              const std::vector<const AstSenTree*>& preTreeps,  //
                              const std::vector<const AstSenTree*>& senTreeps,  //
                              const string& name,  //
                              const ExtraTriggers& extraTriggers,  //
                              bool slow,  //
                              bool useAcc,  //
                              TriggerGatingWrites* gatingWritesp) {
    // Need to gather all the unique SenItems under the given SenTrees

    // List of unique SenItems used by all 'senTreeps'
    std::vector<const AstSenItem*> senItemps;
    // Map from SenItem to trigger bit standing for that SenItem. There might
    // be duplicate SenItems, we map all of them to the same index.
    std::unordered_map<VNRef<const AstSenItem>, size_t> senItem2TrigIdx;

    // Process the 'pre' trees first, so they are at the begining of the vector
    for (const AstSenTree* const senTreep : preTreeps) {
        for (const AstSenItem* const itemp : senTreep->sensespList()) {
            UASSERT_OBJ(itemp->isClocked() || itemp->isHybrid(), itemp,
                        "Cannot create trigger expression for non-clocked sensitivity");
            const auto pair = senItem2TrigIdx.emplace(*itemp, senItemps.size());
            if (pair.second) senItemps.push_back(itemp);
        }
    }
    const uint32_t nPreSenItems = senItemps.size();
    V3Stats::addStat("Scheduling, '" + name + "' pre triggers", nPreSenItems);
    // Number of pre triggers, rounded up to a full word.
    const uint32_t nPreTriggers = vlstd::roundUpToMultipleOf<WORD_SIZE>(senItemps.size());
    // Pad 'senItemps' to nSenseTriggers with nullptr
    senItemps.resize(nPreTriggers);
    // Number of words for pre triggers
    const uint32_t nPreWords = nPreTriggers / WORD_SIZE;

    // Process the rest of the trees
    for (const AstSenTree* const senTreep : senTreeps) {
        for (const AstSenItem* const itemp : senTreep->sensespList()) {
            UASSERT_OBJ(itemp->isClocked() || itemp->isHybrid(), itemp,
                        "Cannot create trigger expression for non-clocked sensitivity");
            const auto pair = senItem2TrigIdx.emplace(*itemp, senItemps.size());
            if (pair.second) senItemps.push_back(itemp);
        }
    }
    // With trigger gating, the gated triggers come last, from a word boundary
    bool gated = gatingWritesp && gatingWritesp->m_allowed;
    uint32_t firstGatedWord = 0;
    if (gated) {
        // Variables the trigger computation itself writes are read by triggers computed in their
        // original order, which may see their writes
        const std::pair<size_t, bool> calls = triggerComputationWrites(
            senItemps, gatingWritesp->m_evalCalls, *V3CallTargets::build(), gatingWritesp->m_vscps,
            gatingWritesp->m_varps);
        V3Stats::addStat("Scheduling, '" + name + "' gated trigger computation call targets",
                         calls.first);
        if (calls.second) {
            V3Stats::addStat("Scheduling, trigger gating off, DPI context import computing "
                             "triggers",
                             1);
            gated = false;
        }
    }
    if (gated) {
        firstGatedWord = gateSenItems(name, senItemps, nPreTriggers, gatingWritesp->m_vscps,
                                      gatingWritesp->m_varps);
        for (size_t i = nPreTriggers; i < senItemps.size(); ++i) {
            if (senItemps[i]) senItem2TrigIdx[*senItemps[i]] = i;
        }
    }
    // The gated triggers follow padding
    const uint32_t nSenItems
        = std::count_if(senItemps.begin() + nPreTriggers, senItemps.end(),
                        [](const AstSenItem* const itemp) { return itemp != nullptr; });
    V3Stats::addStat("Scheduling, '" + name + "' sense triggers", nSenItems + nPreSenItems);
    // Number of sense triggers, rounded up to a full word
    const uint32_t nSenseTriggers = vlstd::roundUpToMultipleOf<WORD_SIZE>(senItemps.size());
    // Pad 'senItemps' to nSenseTriggers with nullptr
    senItemps.resize(nSenseTriggers);
    // Number of words sense triggers (inclued pre)
    const uint32_t nSenseWords = nSenseTriggers / WORD_SIZE;

    // Allocate space for the extra triggers
    V3Stats::addStat("Scheduling, '" + name + "' extra triggers", extraTriggers.size());
    // Number of extra triggers, rounded up to a full word.
    const uint32_t nExtraTriggers = vlstd::roundUpToMultipleOf<WORD_SIZE>(extraTriggers.size());
    const uint32_t nExtraWords = nExtraTriggers / WORD_SIZE;

    // We can now construct the trigger kit - this constructs all items that will be kept
    TriggerKit kit{name,      slow,  nSenseWords, nExtraWords, nPreWords, senItem2TrigIdx,
                   senItemps, useAcc};
    // Static event triggers are set by the fires since the previous computation, so each
    // computation takes the wait sequence (see VlEvent::firedSince)
    AstVarScope* eventSeqPrevp = nullptr;
    if (std::any_of(senItemps.begin(), senItemps.end(), [&](const AstSenItem* const itemp) {
            return itemp && itemp->edgeType() == VEdgeType::ET_EVENT
                   && !senExprBuilder.isPlainEventTrigger(itemp);
        })) {
        kit.m_eventSeqp = netlistp->topScopep()->createTemp("__V" + name + "EventSeq", 64);
        eventSeqPrevp = netlistp->topScopep()->createTemp("__V" + name + "EventSeqPrev", 64);
    }
    senExprBuilder.eventSeqAfterp(eventSeqPrevp);
    kit.m_gating = gated;
    kit.m_gatingWritesp = gatingWritesp;
    // The 'pre' logic of a SenTree of several SenItems, as copying a variable written under
    // several clocks, runs once before the 'nba' region: when one of its SenItems fires and none
    // has fired since the 'nba' region
    for (const AstSenTree* const senTreep : preTreeps) {
        if (!senTreep->sensesp()->nextp() || senTreep->preEachItem()) continue;
        kit.m_preTree2TrigIdx.emplace(senTreep, kit.m_trigIdx2SenItem.size());
        kit.m_trigIdx2SenItem.push_back(nullptr);
        kit.m_preTreeps.push_back(senTreep);
    }
    V3Stats::addStat("Scheduling, '" + name + "' pre triggers of several items",
                     kit.m_preTreeps.size());

    // If there are no triggers we are done
    if (!kit.m_nVecWords) return kit;

    FileLine* const flp = netlistp->topScopep()->fileline();

    // Creates read/write reference
    const auto rd = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::READ}; };
    const auto wr = [flp](AstVarScope* vp) { return new AstVarRef{flp, vp, VAccess::WRITE}; };

    // Construct the comp and dump functions

    // Add arguments to the dump function. The trigger vector is passed into
    // the dumping function via reference so one dump function can dump all
    // different copies of the trigger vector. To do so, it also needs the tag
    // string at runtime, which is the second argument.
    AstVarScope* const dumpTrgp
        = newArgument(kit.m_dumpp, kit.m_trigVecDTypep, "triggers", VDirection::CONSTREF);
    AstVarScope* const dumpTagp
        = newArgument(kit.m_dumpp, netlistp->findStringDType(), "tag", VDirection::CONSTREF);

    // Add a print to the dumping function if there are no triggers pending
    {
        AstIf* const ifp = new AstIf{flp, new AstLogNot{flp, kit.newAnySetCall(dumpTrgp)}};
        kit.m_dumpp->addStmtsp(ifp);
        AstCStmt* const cstmtp = new AstCStmt{flp};
        ifp->addThensp(cstmtp);
        cstmtp->add("VL_DBG_MSGS(\"         No '\" + ");
        cstmtp->add(rd(dumpTagp));
        cstmtp->add(" + \"\' region triggers active\\n\");");
    }

    // Adds a debug dumping statement for this trigger
    const auto addDebug = [&](uint32_t index, const string& text) {
        const int wrdIndex = static_cast<int>(index / WORD_SIZE);
        const int bitIndex = static_cast<int>(index % WORD_SIZE);
        AstNodeExpr* const aselp = new AstArraySel{flp, rd(dumpTrgp), wrdIndex};
        AstNodeExpr* const condp = new AstSel{flp, aselp, bitIndex, 1};
        AstIf* const ifp = new AstIf{flp, condp};
        kit.m_dumpp->addStmtsp(ifp);
        AstCStmt* const cstmtp = new AstCStmt{flp};
        ifp->addThensp(cstmtp);
        cstmtp->add("VL_DBG_MSGS(\"         '\" + ");
        cstmtp->add(rd(dumpTagp));
        cstmtp->add(" + \"' region trigger index " + std::to_string(index)
                    + " is active: " + V3OutFormatter::quoteNameControls(text) + "\\n\");");
    };

    // Add sense trigger computation
    // List of trigger computation expressions
    std::vector<AstNodeExpr*> trigps;
    trigps.reserve(nSenseTriggers);
    TriggerGating gater{kit, firstGatedWord, flp};
    // Statements to exectue at initialization time to fire initial triggers
    AstNodeStmt* initialTrigsp = nullptr;
    // Whether the initialization time triggers were computed, if there are any
    AstVarScope* initVscp = nullptr;
    const auto getInitVscp = [&]() {
        if (!initVscp) {
            initVscp = netlistp->topScopep()->createTemp("__V" + name + "DidInit", 1);
        }
        return initVscp;
    };
    for (size_t i = 0; i < senItemps.size(); ++i) {
        const AstSenItem* const senItemp = senItemps[i];

        // If this is just paddign, use constant zero
        if (!senItemp) {
            trigps.emplace_back(new AstConst{flp, AstConst::BitFalse{}});
            continue;
        }

        // Create the trigger computation expression
        const auto& pair = senExprBuilder.build(senItemp);
        trigps.emplace_back(pair.first);
        if (gated) {
            const uint32_t word = i / WORD_SIZE;
            gater.addReads(word, pair.first);
            if (word >= firstGatedWord) {
                gater.addReads(word, senItemp->sensp());
                gater.addReads(word, senItemp->condp());
            }
        }

        // Add initialization time trigger
        AstNodeExpr* rhsp = nullptr;
        if (pair.second) {
            // An event qualified with 'iff' triggers only when the condition is true
            // (IEEE 1800-2023 9.4.2.3)
            rhsp = senItemp->condp() ? SenExprBuilder::newIffCondp(senItemp)
                                     : new AstConst{flp, AstConst::BitTrue{}};
        } else if (v3Global.opt.xInitialEdge()) {
            rhsp = senExprBuilder.buildXInitialEdge(senItemp);
            // At the first evaluation the edge emulated includes any edge detected, and a
            // condition only its event may evaluate is evaluated once (IEEE 1800-2023 9.4.2.3)
            if (rhsp && senItemp->condp()
                && !SenExprBuilder::isRepeatableCond(senItemp->condp())) {
                trigps.back() = new AstLogAnd{flp, rd(getInitVscp()), trigps.back()};
            }
        }
        if (rhsp) {
            const int wrdIndex = static_cast<int>(i / WORD_SIZE);
            const int bitIndex = static_cast<int>(i % WORD_SIZE);
            AstNodeExpr* const wordp = new AstArraySel{flp, wr(kit.m_vscp), wrdIndex};
            AstNodeExpr* const lhsp = new AstSel{flp, wordp, bitIndex, 1};
            // The --x-initial-edge value depends on what initial blocks assigned, so like the
            // other initialization time triggers it is computed with the first trigger
            // evaluation. It is never 0 when the edge was detected, so assigning it does not
            // lose a trigger.
            initialTrigsp = AstNode::addNext(initialTrigsp, new AstAssign{flp, lhsp, rhsp});
        }

        // Add a debug statement for this trigger
        std::stringstream ss;
        ss << "@(";
        V3EmitV::verilogForTree(senItemp, ss);
        ss << ")";
        // Names were hashed by V3Name, show the user the original text
        addDebug(i, VName::dehash(ss.str()));
    }
    UASSERT(trigps.size() == nSenseTriggers, "Inconsistent number of trigger expressions");

    AstNodeStmt* trigStmtsp = createSenTrigVecAssignment(kit.m_vscp, trigps);

    // Add a print for each of the extra triggers
    for (unsigned i = 0; i < extraTriggers.size(); ++i) {
        addDebug(nSenseTriggers + i,
                 "Internal '" + name + "' trigger - " + extraTriggers.m_descriptions.at(i));
    }

    // Get the SenExprBuilder results
    const SenExprBuilder::Results senResults = senExprBuilder.getResultsAndClearUpdates();

    // Add the SenExprBuilder init statements to the static initialization functino
    for (AstNodeStmt* const nodep : senResults.m_inits) initFuncp->addStmtsp(nodep);

    if (gated && firstGatedWord < nSenseWords) {
        trigStmtsp = gater.gateWords(netlistp, initFuncp, trigStmtsp, senResults);
    }

    // Assemble the base trigger computation function
    AstTopScope* const topScopep = netlistp->topScopep();
    {
        AstCFunc* const fp = kit.m_compVecp;
        if (kit.m_eventSeqp) {
            fp->addStmtsp(new AstAssign{flp, wr(eventSeqPrevp), rd(kit.m_eventSeqp)});
            fp->addStmtsp(new AstAssign{flp, wr(kit.m_eventSeqp),
                                        new AstCExpr{flp, "vlSymsp->__Vm_waitSeq++", 64}});
        }
        // Trigger computation
        if (kit.m_nGatedWords) {
            // With --debug-check, the temporaries are all updated, for checking the words not
            // computed
            for (AstNodeStmt* const nodep : senResults.m_preUpdates) {
                fp->addStmtsp(v3Global.opt.debugCheck() ? nodep : gater.gateUpdate(nodep, true));
            }
            fp->addStmtsp(trigStmtsp);
            for (AstNodeStmt* const nodep : senResults.m_postUpdates) {
                fp->addStmtsp(gater.gateUpdate(nodep, false));
            }
            for (uint32_t flag = 0; flag < kit.m_nGatedWords; ++flag) {
                fp->addStmtsp(new AstAssign{
                    flp, new AstArraySel{flp, wr(kit.m_computedVscp), static_cast<int>(flag)},
                    new AstConst{flp, AstConst::BitFalse{}}});
            }
        } else {
            std::vector<AstNodeStmt*> trigVec;
            for (AstNode* np = trigStmtsp; np; np = np->nextp()) {
                trigVec.push_back(VN_AS(np, NodeStmt));
            }
            const size_t maxChunks = std::min<size_t>(PARALLEL_MAX_CHUNKS,
                                                      static_cast<size_t>(v3Global.opt.threads()));
            const size_t nPar
                = std::min<size_t>(maxChunks, nSenseWords / PARALLEL_MIN_WORDS_PER_CHUNK);
            const bool parTrig = nPar >= 2 && !v3Global.opt.hierChild() && !v3Global.opt.profExec()
                                 && name == "act"
                                 && canParallelizeUpdateStage(senResults.m_preUpdates)
                                 && canParallelizeTrigWords(trigVec)
                                 && canParallelizeUpdateStage(senResults.m_postUpdates);
            if (parTrig) {
                for (size_t i = 1; i < trigVec.size(); ++i) trigVec[i]->unlinkFrBack();
                emitParallelTriggerStage(netlistp, fp, flp, name, "pre", senResults.m_preUpdates,
                                         nPar, slow);
                emitParallelTriggerStage(netlistp, fp, flp, name, "trg", trigVec, nPar, slow);
                emitParallelTriggerStage(netlistp, fp, flp, name, "pst", senResults.m_postUpdates,
                                         nPar, slow);
                fp->noLife(true);
                V3Stats::addStat("Scheduling, parallel 'act' trigger chunks", nPar);
            } else {
                for (AstNodeStmt* const nodep : senResults.m_preUpdates) fp->addStmtsp(nodep);
                fp->addStmtsp(trigStmtsp);
                for (AstNodeStmt* const nodep : senResults.m_postUpdates) fp->addStmtsp(nodep);
            }
        }
        // Add the initialization time triggers. There can be one for every sensitivity, so they
        // go in their own function to be split, which is cold as it runs only once.
        if (initialTrigsp) {
            AstCFunc* const initialFuncp
                = util::makeSubFunction(netlistp, "_eval_triggers_initial__" + name, true);
            initialFuncp->addStmtsp(initialTrigsp);
            util::splitCheck(initialFuncp);
            AstIf* const ifp = new AstIf{flp, new AstNot{flp, rd(getInitVscp())}};
            fp->addStmtsp(ifp);
            ifp->branchPred(VBranchPred::BP_UNLIKELY);
            ifp->addThensp(util::setVar(getInitVscp(), 1));
            ifp->addThensp(util::callVoidFunc(initialFuncp));
        }
    };
    // If there are 'pre' triggers, compute them
    if (kit.m_nPreWords) {
        AstCFunc* const fp = kit.m_compExtp;
        // Add an argument to the function that takes the latched values
        AstVarScope* const latchedp
            = newArgument(fp, kit.m_trigVecDTypep, "latched", VDirection::CONSTREF);
        // Add loop counter variable - this can't be local because we call util::splitCheck
        AstVarScope* const nVscp = topScopep->createTemp("__V" + name + "TrigPreLoopCounter", 32);
        nVscp->varp()->noReset(true);
        // Add a loop to compute the pre words
        AstLoop* const loopp = new AstLoop{flp};
        fp->addStmtsp(util::setVar(nVscp, 0));
        fp->addStmtsp(loopp);
        // Loop body
        AstNodeExpr* const offsetp = new AstConst{flp, kit.m_nVecWords};
        AstNodeExpr* const lIdxp = new AstAdd{flp, rd(nVscp), offsetp};
        AstNodeExpr* const lhsp = new AstArraySel{flp, wr(kit.m_vscp), lIdxp};
        AstNodeExpr* const aWordp = new AstArraySel{flp, rd(kit.m_vscp), rd(nVscp)};
        AstNodeExpr* const bWordp = new AstArraySel{flp, rd(latchedp), rd(nVscp)};
        AstNodeExpr* const rhsp = new AstAnd{flp, aWordp, new AstNot{flp, bWordp}};
        AstNodeExpr* const limp = new AstConst{flp, AstConst::WidthedValue{}, 32, nPreWords};
        loopp->addStmtsp(new AstAssign{flp, lhsp, rhsp});
        loopp->addStmtsp(util::incrementVar(nVscp));
        loopp->addStmtsp(new AstLoopTest{flp, loopp, new AstLt{flp, rd(nVscp), limp}});
        util::splitCheck(fp);
    }

    // The debug code might leak signal names, so simply delete it when using --protect-ids
    if (v3Global.opt.protectIds()) kit.m_dumpp->stmtsp()->unlinkFrBackWithNext()->deleteTree();
    // Done with the trigger dump function, split as might be large
    util::splitCheck(kit.m_dumpp);

    return kit;
}

//  Find all CAwaits, clear SenTrees inside them, generate before-trigger functions (functions that
//  shall be called before awaiting for a VCMethod::SCHED_TRIGGER) and add thier calls before
//  proper CAwaits
class AwaitBeforeTrigVisitor final : public VNVisitor {
    // TYPES
    struct BeforeTrig final {
        AstSenTree* m_senTreep;  // The awaited SenTree
        AstNodeExpr* m_schedp;  // Its trigger scheduler
        AstCFunc* m_funcp;  // Its before-trigger function
    };

    // NODE STATE
    /**
     * AstCAwait::user1()       ->  bool.           True if node has been visited
     * AstSenTree::user1p()     ->  AstCFunc*.      Function that has to be called before awaiting
     *                                              for CAwait pointing to this SenTree
     * AstCFunc::user1p()       ->  AstVarScope*    Function's local temporary extended trigger
     *                                              vector variable scope
     */
    const VNUser1InUse m_user1InUse;

    // STATE
    // Netlist - needed for using util::makeSubFunction()
    AstNetlist* const m_netlistp;
    // Trigger kit - for accessing trigger vectors and mapping senItems to thier indexes
    const TriggerKit& m_trigKit;
    // Timing kit - for the schedulers of the reactive region set
    const TimingKit& m_timingKit;
    // Expression builder - for building expressions from SenItems
    SenExprBuilder& m_senExprBuilder;
    // Generator of unique names for before-trigger function
    V3UniqueNames m_beforeTriggerFuncUniqueName;
    size_t m_nTerms = 0;  // Trigger terms the before-trigger functions evaluate

    // Every awaited SenTree
    std::vector<BeforeTrig> m_beforeTrigs;
    // Map from trigger index to schedulers of the awaited SenTrees sensitive to it
    std::unordered_map<size_t, std::vector<AstNodeExpr*>> m_trigIdxToScheds;
    // Map from trigger index to the function readying its schedulers, if it has several
    std::unordered_map<size_t, AstCFunc*> m_trigIdxToReadyFunc;
    // Other schedulers awaiting one of these, e.g. that of the reactive region set (see V3Timing)
    std::vector<BeforeTrig> m_otherSchedulers;
    // The schedulers awaiting each SenTree
    std::unordered_map<const AstSenTree*, std::unordered_set<const AstVarScope*>> m_schedulerps;
    // Map containing vectors of SenItems that share the same prevValue variable
    std::unordered_map<VNRef<AstNode>, std::vector<const AstSenItem*>> m_senExprToSenItem;

    // METHODS
    // Returns node which is used for grouping SenItems in `m_senExprToSenItem`
    static AstNode* getSenHashNode(const AstSenItem* const nodep) {
        if (AstVarRef* const varRefp = VN_CAST(nodep->sensp(), VarRef)) return varRefp;
        return nodep->sensp();
    }

    // Populates `m_senExprToSenItem` with every group of SenItems that share the same prevValue
    // variable, or the fired state of the same event (see SenExprBuilder::setPlainEvent). Groups
    // that contain only one type of an edge are omitted, except those on an event.
    void fillSenExprToSenItem() {
        for (uint32_t i = 0; i < m_trigKit.nSenses(); ++i) {
            const AstSenItem* const senItemp = m_trigKit.trigIdx2SenItem()[i];
            if (!senItemp) continue;  // Word-alignment padding.
            const VEdgeType edge = senItemp->edgeType();
            if (edge.anEdge() || edge == VEdgeType::ET_CHANGED || edge == VEdgeType::ET_HYBRID
                || m_senExprBuilder.isPlainEventTrigger(senItemp)) {
                m_senExprToSenItem[*getSenHashNode(senItemp)].push_back(senItemp);
            }
        }

        std::vector<VNRef<AstNode>> toRemove;
        for (const auto& senExprToSenTree : m_senExprToSenItem) {
            const std::vector<const AstSenItem*>& senItemps = senExprToSenTree.second;
            // Waits on an event read by one trigger term are woken by its fired state, which
            // evaluating the term clears, so they are evaluated with it
            if (senItemps.front()->edgeType() == VEdgeType::ET_EVENT) continue;
            toRemove.push_back(senExprToSenTree.first);
            for (size_t i = 1; i < senItemps.size(); ++i) {
                if (senItemps[i]->edgeType() != senItemps[i - 1]->edgeType()) {
                    toRemove.pop_back();
                    break;
                }
            }
        }
        for (const VNRef<AstNode> it : toRemove) m_senExprToSenItem.erase(it);
    }

    // For set of bits indexes (of sensitivity vector) return those that schedulers are sensitive
    // to, by word index
    std::map<size_t, std::vector<size_t>>
    getUsedTriggersByWord(const std::set<size_t>& usedTriggers) const {
        std::map<size_t, std::vector<size_t>> usedTrigsByWord;
        for (const size_t idx : usedTriggers) {
            if (m_trigIdxToScheds.count(idx)) {
                usedTrigsByWord[idx / TriggerKit::WORD_SIZE].push_back(idx);
            }
        }
        return usedTrigsByWord;
    }

    // Returns statements calling ready() on each of 'schedps', with event description 'descVscp'
    AstNodeStmt* newReadyCalls(FileLine* const flp, const std::vector<AstNodeExpr*>& schedps,
                               AstVarScope* const descVscp) const {
        AstNodeStmt* stmtsp = nullptr;
        for (AstNodeExpr* const schedp : schedps) {
            AstCMethodHard* const callp
                = new AstCMethodHard{flp, schedp->cloneTree(false), VCMethod::SCHED_READY};
            callp->dtypeSetVoid();
            callp->addPinsp(new AstVarRef{flp, descVscp, VAccess::READ});
            stmtsp = AstNode::addNext(stmtsp, callp->makeStmt());
            // The reactive region set resumes these schedulers (see V3Sched).
            const AstVarScope* const vscp = VN_AS(schedp, VarRef)->varScopep();
            if (m_timingKit.m_reactSchedps.count(vscp)) {
                AstCMethodHard* const emptyp
                    = new AstCMethodHard{flp, schedp->cloneTree(false), VCMethod::SCHED_EMPTY};
                emptyp->dtypeSetBit();
                stmtsp = AstNode::addNext(stmtsp,
                                          new AstIf{flp, new AstLogNot{flp, emptyp},
                                                    util::setVar(m_timingKit.m_reactReadyp, 1)});
            }
        }
        return stmtsp;
    }

    // Returns statements readying the schedulers sensitive to trigger 'idx'. Several schedulers
    // are readied by a function shared by all before-trigger functions reading the trigger, so
    // the code does not grow with the product of their numbers.
    AstNodeStmt* makeReadyStmts(FileLine* const flp, const size_t idx,
                                AstVarScope* const descVscp) {
        const std::vector<AstNodeExpr*>& schedps = m_trigIdxToScheds.at(idx);
        if (schedps.size() == 1) return newReadyCalls(flp, schedps, descVscp);
        AstCFunc*& readyFuncp = m_trigIdxToReadyFunc[idx];
        if (!readyFuncp) {
            readyFuncp = util::makeSubFunction(m_netlistp, "__VreadyTrig_" + cvtToStr(idx), false);
            // Analyzed on its own, not again at each of its many call sites
            readyFuncp->entryPoint(true);
            AstVarScope* const argVscp = util::newArgument(
                readyFuncp, descVscp->dtypep(), "__VeventDescription", VDirection::INPUT);
            readyFuncp->addStmtsp(newReadyCalls(readyFuncp->fileline(), schedps, argVscp));
        }
        AstCCall* const callp = new AstCCall{flp, readyFuncp};
        callp->dtypeSetVoid();
        callp->addArgsp(new AstVarRef{flp, descVscp, VAccess::READ});
        return callp->makeStmt();
    }

    // Returns a CCall to a before-trigger function for a given SenTree, awaited via scheduler
    // 'schedp'. Constructs such a function if it doesn't exist yet
    AstCCall* getBeforeTriggerStmt(AstSenTree* const senTreep, AstNodeExpr* const schedp) {
        FileLine* const flp = senTreep->fileline();
        const bool newSched
            = m_schedulerps[senTreep].insert(VN_AS(schedp, VarRef)->varScopep()).second;
        if (newSched && senTreep->user1p()) {
            m_otherSchedulers.push_back({senTreep, schedp, nullptr});
        } else if (!senTreep->user1p()) {
            AstCFunc* const funcp = util::makeSubFunction(
                m_netlistp, m_beforeTriggerFuncUniqueName.get(senTreep), false);
            senTreep->user1p(funcp);

            // Create a local temporary extended vector
            AstVarScope* const tmpp = newLocal(funcp, m_trigKit.vscAccp()->dtypep(), "__VTmp");
            funcp->user1p(tmpp);
            // This function can be called multiple times, and accesses model state, which
            // violates the assumption made in V3Life that there is no such function.
            funcp->noLife(true);

            AstVar* const argp = new AstVar{flp, VVarType::BLOCKTEMP, "__VeventDescription",
                                            senTreep->findBasicDType(VBasicDTypeKwd::CHARPTR)};
            argp->funcLocal(true);
            argp->direction(VDirection::INPUT);
            funcp->addArgsp(argp);
            // Scope is created in the constructor after iterate finishes

            m_beforeTrigs.push_back({senTreep, schedp, funcp});
        }
        AstCCall* const callp = new AstCCall{flp, VN_AS(senTreep->user1p(), CFunc)};
        callp->dtypeSetVoid();
        return callp;
    }

    // VISITORS
    void visit(AstCAwait* const nodep) override {
        if (nodep->user1SetOnce()) return;

        // Check whether it is a CAwait for a VCMethod::SCHED_TRIGGER, waiting for its trigger
        if (const AstCMethodHard* const cMethodHardp = VN_CAST(nodep->exprp(), CMethodHard)) {
            if (cMethodHardp->method() == VCMethod::SCHED_TRIGGER && nodep->sentreep()) {
                AstCCall* const beforeTrigp
                    = getBeforeTriggerStmt(nodep->sentreep(), cMethodHardp->fromp());

                // Add eventDescription argument value to a CCall - it is used for --runtime-debug
                AstNode* const pinp = cMethodHardp->pinsp()->nextp()->nextp();
                UASSERT_OBJ(pinp, cMethodHardp, "No event description");
                beforeTrigp->addArgsp(VN_AS(pinp, NodeExpr)->cloneTree(false));

                // Call the before-trigger function before the CAwait
                nodep->addHereThisAsNext(beforeTrigp->makeStmt());
            }
        }
        nodep->clearSentreep();  // Clear as these sentrees will get deleted later
        iterate(nodep);
    }

    void visit(AstNode* const nodep) override { iterateChildren(nodep); }

public:
    AwaitBeforeTrigVisitor(AstNetlist* netlistp, SenExprBuilder& senExprBuilder,
                           const TriggerKit& trigKit, const TimingKit& timingKit)
        : m_netlistp{netlistp}
        , m_trigKit{trigKit}
        , m_timingKit{timingKit}
        , m_senExprBuilder{senExprBuilder}
        , m_beforeTriggerFuncUniqueName{"__VbeforeTrig"} {
        iterate(netlistp);

        fillSenExprToSenItem();
        // The last computation of the triggers delivered the fires before it
        m_senExprBuilder.eventSeqAfterp(m_trigKit.eventSeqp());
        // Index normal and reactive schedulers by trigger without generating another
        // before-trigger function for the same SenTree.
        const auto indexScheduler = [this](const BeforeTrig& beforeTrig) {
            for (const AstSenItem* const senItemp : beforeTrig.m_senTreep->sensespList()) {
                std::vector<AstNodeExpr*>& schedps
                    = m_trigIdxToScheds[m_trigKit.senItem2TrigIdx(senItemp)];
                UASSERT_OBJ(schedps.empty() || schedps.back() != beforeTrig.m_schedp, senItemp,
                            "There is a SenTree with two SenItems indicating to the same bit");
                schedps.push_back(beforeTrig.m_schedp);
            }
        };
        for (const BeforeTrig& beforeTrig : m_beforeTrigs) indexScheduler(beforeTrig);
        for (const BeforeTrig& beforeTrig : m_otherSchedulers) indexScheduler(beforeTrig);

        // Trigger expressions of each word a function computes, ordered by word index. Only words
        // that hold a used trigger are computed, so the cost does not grow with trigger indices.
        std::map<size_t, std::vector<AstNodeExpr*>> wordTrigps;
        std::set<size_t> usedTriggers;
        // In each of before-trigger functions check if anything was triggered and mark as ready
        // triggered schedulers
        for (const BeforeTrig& beforeTrig : m_beforeTrigs) {
            AstCFunc* const funcp = beforeTrig.m_funcp;
            AstVarScope* const vscp = VN_AS(funcp->user1p(), VarScope);
            FileLine* const flp = funcp->fileline();

            // Generate trigger evaluation
            {
                AstSenTree* const senTreep = beforeTrig.m_senTreep;
                // Puts `exprp` at `pos` in the word containing it
                const auto emplaceAt = [flp, &wordTrigps, &usedTriggers](AstNodeExpr* const exprp,
                                                                         const size_t pos) {
                    std::vector<AstNodeExpr*>& trigps = wordTrigps[pos / TriggerKit::WORD_SIZE];
                    if (trigps.empty()) {
                        trigps.reserve(TriggerKit::WORD_SIZE);
                        for (uint32_t i = 0; i < TriggerKit::WORD_SIZE; ++i) {
                            trigps.push_back(new AstConst{flp, AstConst::BitFalse{}});
                        }
                    }
                    AstNodeExpr*& trigp = trigps[pos % TriggerKit::WORD_SIZE];
                    trigp->deleteTree();
                    trigp = exprp;
                    usedTriggers.insert(pos);
                };

                // Find all trigger indexes of SenItems inside `senTreep`
                // and add them to `wordTrigps` and `usedTriggers`
                for (const AstSenItem* const itemp : senTreep->sensespList()) {
                    const size_t idx = m_trigKit.senItem2TrigIdx(itemp);
                    emplaceAt(m_senExprBuilder.build(itemp).first, idx);
                    ++m_nTerms;
                    auto iter = m_senExprToSenItem.find(*getSenHashNode(itemp));
                    if (iter != m_senExprToSenItem.end()) {
                        for (const AstSenItem* const additionalItemp : iter->second) {
                            const size_t idx = m_trigKit.senItem2TrigIdx(additionalItemp);
                            // An event trigger awaited here is evaluated already
                            if (additionalItemp->edgeType() == VEdgeType::ET_EVENT
                                && usedTriggers.count(idx)) {
                                continue;
                            }
                            emplaceAt(m_senExprBuilder.build(additionalItemp).first, idx);
                            ++m_nTerms;
                        }
                    }
                }

                // The new wait does not wake on the fires so far, but the other triggers on its
                // events still see them. Built before taking the updates, which they may add to.
                std::vector<AstNodeStmt*> startStmtps;
                for (const AstSenItem* const itemp : senTreep->sensespList()) {
                    if (itemp->edgeType() == VEdgeType::ET_EVENT
                        && !m_senExprBuilder.isPlainEventTrigger(itemp)) {
                        if (AstNodeStmt* const clearp = m_senExprBuilder.newClearStmtp(itemp)) {
                            startStmtps.push_back(clearp);
                        }
                        startStmtps.push_back(m_senExprBuilder.newConsumeStmtp(itemp));
                    }
                }

                // Fill the function with neccessary statements
                const SenExprBuilder::Results results
                    = m_senExprBuilder.getResultsAndClearUpdates();
                for (AstNodeStmt* const stmtsp : results.m_inits) funcp->addStmtsp(stmtsp);
                for (AstNodeStmt* const stmtsp : results.m_preUpdates) funcp->addStmtsp(stmtsp);
                for (auto& wordAndTrigps : wordTrigps) {
                    funcp->addStmtsp(TriggerKit::createSenTrigVecAssignment(
                        vscp, wordAndTrigps.second, wordAndTrigps.first));
                }
                wordTrigps.clear();
                for (AstNodeStmt* const stmtsp : results.m_postUpdates) funcp->addStmtsp(stmtsp);
                for (AstNodeStmt* const stmtp : startStmtps) funcp->addStmtsp(stmtp);
            }

            const std::map<size_t, std::vector<size_t>> usedTrigsByWord
                = getUsedTriggersByWord(usedTriggers);
            // The triggers sharing a previous value updated here in each word with no awaited
            // trigger, but not those with an 'iff' condition, as it may have changed since the
            // edge
            std::map<size_t, uint64_t> otherWordBits;
            for (const size_t idx : usedTriggers) {
                const size_t word = idx / TriggerKit::WORD_SIZE;
                if (usedTrigsByWord.count(word)) continue;
                if (m_trigKit.trigIdx2SenItem()[idx]->condp()) continue;
                otherWordBits[word] |= uint64_t{1} << (idx % TriggerKit::WORD_SIZE);
            }
            usedTriggers.clear();

            // Helper returning expression getting array index `idx` from `scocep` with access
            // `access`
            const auto getIdx = [flp](AstVarScope* const scocep, VAccess access, size_t idx) {
                return new AstArraySel{flp, new AstVarRef{flp, scocep, access},
                                       new AstConst{flp, AstConst::Unsized64{}, idx}};
            };

            // Get eventDescription argument
            AstVarScope* const argpVscp = new AstVarScope{flp, funcp->scopep(), funcp->argsp()};
            funcp->scopep()->addVarsp(argpVscp);

            // Mark as ready triggered schedulers
            for (const auto& wordAndTrigs : usedTrigsByWord) {
                const size_t word = wordAndTrigs.first;

                for (const size_t idx : wordAndTrigs.second) {
                    // Check if given bit is fired - single bits are checked since
                    // usually there is only a few of them (only one most of the times as we await
                    // only for one event)
                    AstConst* const maskConstp = new AstConst{
                        flp, AstConst::Unsized64{}, size_t{1} << (idx % TriggerKit::WORD_SIZE)};
                    AstAnd* const condp
                        = new AstAnd{flp, getIdx(vscp, VAccess::READ, word), maskConstp};
                    AstIf* const ifp = new AstIf{flp, condp};
                    ifp->addThensp(makeReadyStmts(flp, idx, argpVscp));
                    funcp->addStmtsp(ifp);
                }
            }

            AstVarScope* const vscAccp = m_trigKit.vscAccp();
            // Add touched values to accumulator
            for (const auto& wordAndTrigs : usedTrigsByWord) {
                const size_t word = wordAndTrigs.first;
                funcp->addStmtsp(new AstAssign{flp, getIdx(vscAccp, VAccess::WRITE, word),
                                               new AstOr{flp, getIdx(vscAccp, VAccess::READ, word),
                                                         getIdx(vscp, VAccess::READ, word)}});
            }
            for (const auto& wordAndBits : otherWordBits) {
                const size_t word = wordAndBits.first;
                AstConst* const maskp
                    = new AstConst{flp, AstConst::Unsized64{}, wordAndBits.second};
                funcp->addStmtsp(new AstAssign{
                    flp, getIdx(vscAccp, VAccess::WRITE, word),
                    new AstOr{flp, getIdx(vscAccp, VAccess::READ, word),
                              new AstAnd{flp, getIdx(vscp, VAccess::READ, word), maskp}}});
            }
        }
        V3Stats::addStat("Scheduling, before-trigger terms", m_nTerms);
    }
    ~AwaitBeforeTrigVisitor() override = default;
};

void TriggerKit::addGatedValueChangeTriggerAssignments(AstNetlist* netlistp, AstCFunc* initFuncp,
                                                       const std::vector<AstVarScope*>& vscps,
                                                       uint32_t firstIndex) const {
    FileLine* const flp = netlistp->fileline();
    // The triggers of each member variable, in order found, but those of members that may be
    // written other than as the netlist shows, which are always compared
    std::vector<const AstVar*> varps;
    std::unordered_map<const AstVar*, std::vector<std::pair<AstVarScope*, uint32_t>>> groups;
    uint32_t index = firstIndex;
    for (AstVarScope* const memberVscp : vscps) {
        const AstVar* const varp = memberVscp->varp();
        if (varp->isSigPublic() || varp->isForceable() || m_gatingWritesp->m_varps.count(varp)
            || holdsReal(varp->dtypep())) {
            addValueChangeTriggerAssignment(netlistp, initFuncp, memberVscp, index);
        } else {
            const auto pair
                = groups.emplace(varp, std::vector<std::pair<AstVarScope*, uint32_t>>{});
            if (pair.second) varps.push_back(varp);
            pair.first->second.emplace_back(memberVscp, index);
        }
        ++index;
    }
    if (varps.empty()) return;
    AstUnpackArrayDType* const flagsDTypep = new AstUnpackArrayDType{
        flp, netlistp->findBitDType(), new AstRange{flp, static_cast<int>(varps.size() - 1), 0}};
    netlistp->typeTablep()->addTypesp(flagsDTypep);
    m_vifDirtyVscp
        = netlistp->topScopep()->createTemp("__V" + m_name + "VifTrigDirty", flagsDTypep);
    AstNodeStmt* stmtsp = nullptr;
    for (const AstVar* const varp : varps) {
        const int group = static_cast<int>(m_vifGroups.size());
        m_vifGroups.emplace(varp, group);
        AstIf* const ifp = new AstIf{
            flp, new AstArraySel{flp, new AstVarRef{flp, m_vifDirtyVscp, VAccess::READ}, group}};
        ifp->addThensp(new AstAssign{
            flp, new AstArraySel{flp, new AstVarRef{flp, m_vifDirtyVscp, VAccess::WRITE}, group},
            new AstConst{flp, AstConst::BitFalse{}}});
        // The bits of a group not computed are cleared, by word
        std::map<uint32_t, uint64_t> wordMasks;
        for (const auto& vscIndex : groups.at(varp)) {
            AstNodeStmt* const setp = newValueChangeTriggerAssignment(
                netlistp, initFuncp, vscIndex.first, vscIndex.second);
            const uint32_t bit = vscIndex.second + nSenses();
            wordMasks[bit / WORD_SIZE] |= static_cast<uint64_t>(1) << (bit % WORD_SIZE);
            if (v3Global.opt.debugCheck()) {
                // With --debug-check, a group not computed must have no trigger set
                AstCStmt* const fatalp = new AstCStmt{flp};
                fatalp->add("VL_FATAL_MT(__FILE__, __LINE__, \"\", \"Internal: gated virtual "
                            "interface trigger "
                            + std::to_string(bit) + " not computed is set\");");
                ifp->addElsesp(
                    new AstIf{flp, VN_AS(setp, Assign)->rhsp()->cloneTree(false), fatalp});
            }
            ifp->addThensp(setp);
        }
        for (const auto& wordMask : wordMasks) {
            const int word = static_cast<int>(wordMask.first);
            V3Number mask{flp, static_cast<int>(WORD_SIZE), 0};
            mask.setQuad(~wordMask.second);
            ifp->addElsesp(new AstAssign{
                flp, new AstArraySel{flp, new AstVarRef{flp, m_vscp, VAccess::WRITE}, word},
                new AstAnd{flp,
                           new AstArraySel{flp, new AstVarRef{flp, m_vscp, VAccess::READ}, word},
                           new AstConst{flp, mask}}});
        }
        stmtsp = AstNode::addNext(stmtsp, static_cast<AstNodeStmt*>(ifp));
    }
    m_compVecp->prependStmtsp(stmtsp);
    V3Stats::addStat("Scheduling, '" + m_name + "' gated virtual interface trigger groups",
                     varps.size());
}

// Sets the dirty flags of the inputs of gated words each statement writes, and those of the
// virtual interface trigger groups of the members it writes (see 'Trigger gating'). A function
// within which no trigger computation can run, as it does not await and calls the trigger
// computation through none of the functions it calls, sets all the flags it may set on entry;
// other statements set them after themselves. A function suspends only where it awaits, which
// also every call of a function that may suspend does.
class TriggerGatingMarksVisitor final : public VNVisitor {
    using Flags = std::pair<std::set<uint32_t>, std::set<uint32_t>>;  // Dirty flags, groups
    struct Mark final {
        AstNodeStmt* m_stmtp;  // The statement writing
        AstCFunc* m_funcp;  // Its function
        Flags m_flags;  // What it sets
    };
    const TriggerKit& m_kit;  // The kit gating the triggers
    AstVarScope* const m_computingVscp;  // With --debug-check, set while computing triggers
    AstCFunc* m_funcp = nullptr;  // The current function
    AstNodeStmt* m_stmtp = nullptr;  // The innermost statement
    std::vector<Mark> m_marks;  // The marks of the statements, in the order found
    std::unordered_map<const AstNodeStmt*, size_t> m_markIndex;  // Index of each in m_marks
    // The functions that may run a trigger computation within, and the callers of each
    std::unordered_set<const AstCFunc*> m_reaching;
    std::unordered_map<const AstCFunc*, std::vector<const AstCFunc*>> m_callers;
    size_t m_nMarks = 0;  // Flags set
    size_t m_nCallerVisits = 0;  // Callers visited spreading reaching

    Flags* flagsp(const AstNode* nodep) {
        UASSERT_OBJ(m_stmtp, nodep, "Write outside a statement");
        const auto pair = m_markIndex.emplace(m_stmtp, m_marks.size());
        if (pair.second) m_marks.push_back(Mark{m_stmtp, m_funcp, Flags{}});
        return &m_marks[pair.first->second].m_flags;
    }
    void markVar(const AstNode* nodep, const AstVar* varp) {
        const auto fit = m_kit.m_varFlags.find(varp);
        const auto git = m_kit.m_vifGroups.find(varp);
        if (fit == m_kit.m_varFlags.end() && git == m_kit.m_vifGroups.end()) return;
        Flags* const fp = flagsp(nodep);
        if (fit != m_kit.m_varFlags.end()) {
            fp->first.insert(fit->second.begin(), fit->second.end());
        }
        if (git != m_kit.m_vifGroups.end()) fp->second.emplace(git->second);
    }

    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_funcp);
        m_funcp = nodep;
        if (nodep == m_kit.m_compVecp) m_reaching.emplace(nodep);
        iterateChildren(nodep);
    }
    void visit(AstCAwait* nodep) override {
        if (m_funcp) m_reaching.emplace(m_funcp);
        visit(static_cast<AstNodeStmt*>(nodep));
    }
    void visit(AstNodeCCall* nodep) override {
        if (m_funcp) {
            std::vector<const AstCFunc*>& callers = m_callers[nodep->funcp()];
            if (callers.empty() || callers.back() != m_funcp) callers.push_back(m_funcp);
        }
        iterateChildren(nodep);
    }
    void visit(AstNodeStmt* nodep) override {
        VL_RESTORER(m_stmtp);
        m_stmtp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstMemberRef* nodep) override {
        if (nodep->access().isWriteOrRW()) markVar(nodep, nodep->varp());
        iterateChildren(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        if (!nodep->access().isWriteOrRW()) return;
        markVar(nodep, nodep->varScopep()->varp());
        const auto it = m_kit.m_vscFlags.find(nodep->varScopep());
        if (it == m_kit.m_vscFlags.end()) return;
        flagsp(nodep)->first.insert(it->second.begin(), it->second.end());
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // Spread reaching from the functions found reaching to their callers
    void spreadReaching() {
        std::vector<const AstCFunc*> todo{m_reaching.begin(), m_reaching.end()};
        while (!todo.empty()) {
            const AstCFunc* const funcp = todo.back();
            todo.pop_back();
            for (const AstCFunc* const callerp : m_callers[funcp]) {
                ++m_nCallerVisits;
                if (m_reaching.emplace(callerp).second) todo.push_back(callerp);
            }
        }
    }
    AstNodeStmt* newMarks(FileLine* flp, const Flags& flags) {
        AstNodeStmt* stmtsp = nullptr;
        const auto add = [&](AstVarScope* flagsVscp, uint32_t flag) {
            ++m_nMarks;
            stmtsp = AstNode::addNext(
                stmtsp, static_cast<AstNodeStmt*>(new AstAssign{
                            flp,
                            new AstArraySel{flp, new AstVarRef{flp, flagsVscp, VAccess::WRITE},
                                            static_cast<int>(flag)},
                            new AstConst{flp, AstConst::BitTrue{}}}));
        };
        for (const uint32_t flag : flags.first) add(m_kit.m_dirtyVscp, flag);
        for (const uint32_t group : flags.second) add(m_kit.m_vifDirtyVscp, group);
        if (m_computingVscp && stmtsp) {
            // With --debug-check, no input may be written while the triggers are computed, as
            // the trigger computation would miss the write
            AstCStmt* const fatalp = new AstCStmt{flp};
            fatalp->add("VL_FATAL_MT(__FILE__, __LINE__, \"\", \"Internal: trigger gating input "
                        "written while computing the triggers\");");
            stmtsp = AstNode::addNext(
                static_cast<AstNodeStmt*>(
                    new AstIf{flp, new AstVarRef{flp, m_computingVscp, VAccess::READ}, fatalp}),
                stmtsp);
        }
        return stmtsp;
    }

public:
    TriggerGatingMarksVisitor(AstNetlist* netlistp, const TriggerKit& kit,
                              AstVarScope* computingVscp)
        : m_kit{kit}
        , m_computingVscp{computingVscp} {
        iterate(netlistp);
        spreadReaching();
        // The functions marking on entry, in the order found, and what they set
        std::vector<AstCFunc*> funcps;
        std::unordered_map<const AstCFunc*, Flags> funcFlags;
        for (const Mark& mark : m_marks) {
            if (mark.m_funcp && !m_reaching.count(mark.m_funcp)) {
                const auto pair = funcFlags.emplace(mark.m_funcp, Flags{});
                if (pair.second) funcps.push_back(mark.m_funcp);
                Flags& flags = pair.first->second;
                flags.first.insert(mark.m_flags.first.begin(), mark.m_flags.first.end());
                flags.second.insert(mark.m_flags.second.begin(), mark.m_flags.second.end());
                continue;
            }
            // After the statement, or before it if it leaves, as a trigger computation may
            // follow a suspension in it
            AstNodeStmt* const marksp = newMarks(mark.m_stmtp->fileline(), mark.m_flags);
            AstNodeStmt* const stmtp = mark.m_stmtp;
            if (VN_IS(stmtp, CReturn) || VN_IS(stmtp, JumpGo) || VN_IS(stmtp, LoopTest)) {
                stmtp->addHereThisAsNext(marksp);
            } else {
                stmtp->addNextHere(marksp);
            }
        }
        for (AstCFunc* const funcp : funcps) {
            AstNodeStmt* const marksp = newMarks(funcp->fileline(), funcFlags[funcp]);
            // The function has the statements writing
            funcp->stmtsp()->addHereThisAsNext(marksp);
        }
        V3Stats::addStat("Scheduling, '" + kit.m_name + "' gated trigger marks", m_nMarks);
        V3Stats::addStat("Scheduling, '" + kit.m_name + "' gated trigger mark functions",
                         funcps.size());
        V3Stats::addStat("Scheduling, '" + kit.m_name + "' gated trigger caller visits",
                         m_nCallerVisits);
    }
    ~TriggerGatingMarksVisitor() override = default;
};

void TriggerKit::addGatingMarks(AstNetlist* netlistp) const {
    if (!m_nGatedWords && m_vifGroups.empty()) return;
    AstVarScope* computingVscp = nullptr;
    if (v3Global.opt.debugCheck()) {
        FileLine* const flp = m_compVecp->fileline();
        computingVscp = netlistp->topScopep()->createTemp("__V" + m_name + "TrigComputing", 1);
        // The code it calls, not the function itself, reads the flag
        m_compVecp->noLife(true);
        m_compVecp->prependStmtsp(new AstAssign{flp,
                                                new AstVarRef{flp, computingVscp, VAccess::WRITE},
                                                new AstConst{flp, AstConst::BitTrue{}}});
        m_compVecp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, computingVscp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitFalse{}}});
    }
    TriggerGatingMarksVisitor{netlistp, *this, computingVscp};
}

//######################################################################
// Latch the 'iff' conditions of static event triggers at the fires of their events

class EventIffLatchVisitor final : public VNVisitor {
    // STATE
    // The static 'iff' event triggers on each event variable
    std::unordered_map<const AstVarScope*, std::vector<const AstSenItem*>> m_varToItemps;
    // The blocking fires of the event variables of static 'iff' event triggers
    std::vector<AstFireEvent*> m_fires;
    // Event variables referenced otherwise than as the event a blocking fire triggers, a trigger
    // reads, or a method tests, so their events may be fired otherwise
    std::unordered_set<const AstVarScope*> m_escapedps;

    // VISITORS
    void visit(AstFireEvent* nodep) override {
        // A '->>' is enqueued by V3Delayed by now, as a closure capturing the event, which so
        // escapes
        UASSERT_OBJ(!nodep->isDelayed(), nodep, "Delayed fire not enqueued");
        if (const AstVarRef* const refp = VN_CAST(nodep->operandp(), VarRef)) {
            if (m_varToItemps.count(refp->varScopep())) m_fires.push_back(nodep);
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstSenItem* nodep) override {
        // A trigger reads its event
        if (VN_IS(nodep->sensp(), VarRef)) {
            iterateAndNextNull(nodep->condp());
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstCMethodHard* nodep) override {
        // A method of an event, as testing whether it is triggered, does not fire it
        if (VN_IS(nodep->fromp(), VarRef) && nodep->fromp()->dtypep()->skipRefp()->isEvent()) {
            iterateAndNextNull(nodep->pinsp());
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstVarRef* nodep) override {
        if (nodep->varp()->dtypep()->skipRefp()->isEvent()) m_escapedps.insert(nodep->varScopep());
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    EventIffLatchVisitor(AstNetlist* netlistp, SenExprBuilder& senExprBuilder) {
        std::unordered_set<VNRef<const AstSenItem>> seen;
        // The event variables of static triggers without a condition
        std::unordered_set<const AstVarScope*> plainps;
        std::vector<const AstSenItem*> eventItemps;  // The static event triggers
        for (const AstSenTree* treep = netlistp->topScopep()->senTreesp(); treep;
             treep = VN_AS(treep->nextp(), SenTree)) {
            for (const AstSenItem* const itemp : treep->sensespList()) {
                if (itemp->edgeType() != VEdgeType::ET_EVENT) continue;
                eventItemps.push_back(itemp);
                const AstVarRef* const refp = VN_CAST(itemp->sensp(), VarRef);
                if (refp && !itemp->condp()) plainps.insert(refp->varScopep());
                if (!itemp->condp() || !seen.emplace(*itemp).second) continue;
                if (refp) {
                    m_varToItemps[refp->varScopep()].push_back(itemp);
                } else {
                    senExprBuilder.setSamplesIff();
                }
            }
        }
        if (eventItemps.empty()) return;
        iterate(netlistp);
        // An event variable assigned, passed elsewhere or read in the expression of another
        // trigger may share its event with another, and an interface event may also be waited on
        // through virtual interfaces
        for (const AstVarScope* const vscp : plainps) {
            if (!m_escapedps.count(vscp) && !VN_IS(vscp->scopep()->modp(), Iface)) {
                senExprBuilder.setPlainEvent(vscp);
            }
        }
        for (const AstSenItem* const itemp : eventItemps) {
            if (!senExprBuilder.isPlainEventTrigger(itemp)) v3Global.setTriggersEventSeqs();
        }
        if (m_varToItemps.empty()) return;
        // A trigger on an event variable that only blocking fires of the variable itself trigger
        // has the condition of every occurrence latched. Interface members are also fired
        // through virtual interfaces.
        size_t latched = 0;
        for (auto it = m_varToItemps.begin(); it != m_varToItemps.end();) {
            const AstVarScope* const vscp = it->first;
            if (m_escapedps.count(vscp) || VN_IS(vscp->scopep()->modp(), Iface)) {
                senExprBuilder.setSamplesIff();
                it = m_varToItemps.erase(it);
                continue;
            }
            for (const AstSenItem* const itemp : it->second) {
                senExprBuilder.setIffLatched(itemp);
                ++latched;
            }
            ++it;
        }
        V3Stats::addStat("Scheduling, event 'iff' triggers latched at every fire", latched);
        for (AstFireEvent* const firep : m_fires) {
            const auto it = m_varToItemps.find(VN_AS(firep->operandp(), VarRef)->varScopep());
            if (it == m_varToItemps.end()) continue;
            for (const AstSenItem* const itemp : it->second) {
                firep->addNextHere(senExprBuilder.newIffLatchStmtsp(itemp));
            }
        }
    }
    ~EventIffLatchVisitor() override = default;
};

void latchEventIffs(AstNetlist* netlistp, SenExprBuilder& senExprBuilder) {
    EventIffLatchVisitor{netlistp, senExprBuilder};
}

std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>>
eventIffReads(AstNetlist* netlistp) {
    std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>> reads;
    if (!v3Global.hasEvents()) return reads;
    std::set<std::pair<const AstVarScope*, const AstVarScope*>> seen;
    netlistp->foreach([&](const AstSenItem* itemp) {
        if (itemp->edgeType() != VEdgeType::ET_EVENT || !itemp->condp()) return;
        const AstVarRef* const eventRefp = VN_CAST(itemp->sensp(), VarRef);
        if (!eventRefp) return;
        const AstVarScope* const eventp = eventRefp->varScopep();
        itemp->condp()->foreach([&](const AstVarRef* refp) {
            if (seen.emplace(eventp, refp->varScopep()).second) {
                reads[eventp].push_back(refp->varScopep());
            }
        });
    });
    return reads;
}

void beforeTrigVisitor(AstNetlist* netlistp, SenExprBuilder& senExprBuilder,
                       const TriggerKit& trigKit, const TimingKit& timingKit) {
    AwaitBeforeTrigVisitor{netlistp, senExprBuilder, trigKit, timingKit};
}

}  // namespace V3Sched
