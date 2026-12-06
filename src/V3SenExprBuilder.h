// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Builder for sensitivity checking expressions.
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

#ifndef VERILATOR_V3SENEXPRBUILDER_H_
#define VERILATOR_V3SENEXPRBUILDER_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"
#include "V3Const.h"
#include "V3UniqueNames.h"

//######################################################################
// SenExprBuilder constructs the expressions used to compute if an
// AstSenTree have triggered

class SenExprBuilder final {
public:
    // TYPES
    struct Results final {
        std::vector<AstNodeStmt*> m_inits;  // Initialization statements for previous values
        std::vector<AstNodeStmt*> m_preUpdates;  // Pre update assignments
        std::vector<AstNodeStmt*> m_postUpdates;  // Post update assignments
        // Aliases of destructive post updates (for example event clearFired) that may need
        // to run once before entering a fresh dynamic wait loop.
        std::vector<AstNodeStmt*> m_destructivePostUpdates;
        std::vector<AstVar*> m_vars;  // Created temporary variables
    };

private:
    // STATE
    AstScope* const m_scopep;  // The scope

    Results m_results;  // The builder result

    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_prev;  // The 'previous value' signals
    // The arguments of a function and the variables it writes (see funcVars)
    struct FuncVars final {
        std::unordered_set<const AstVar*> m_args;
        std::unordered_set<const AstVar*> m_written;
    };
    std::unordered_map<const AstCFunc*, FuncVars> m_funcVars;
    const AstCFunc* m_waitFuncp = nullptr;  // The function holding the wait being built, if any
    std::unordered_map<VNRef<AstNode>, AstVarScope*> m_curr;  // The 'current value' signals
    std::unordered_set<VNRef<AstNode>> m_hasPreUpdate;  // Whether the given sen expression already
                                                        // has an update statement in m_preUpdates
    std::unordered_set<VNRef<AstNode>> m_hasPostUpdate;  // Likewise for m_postUpdates

    V3UniqueNames m_prevNames;  // For generating unique temporary names

    // The drivers of kept ports (see V3Inst) and of variables computed from them, which a
    // 'previous value' starts from
    const std::unordered_map<const AstVarScope*, AstNodeExpr*>* const m_keptPortDriversp;
    size_t m_keptPortInits = 0;  // Number of 'previous value' initializers using them
    size_t m_inPlaceEvents = 0;  // Number of events not simple read in place (see getEvent)
    size_t m_funcScans = 0;  // Number of functions scanned by funcVars
    // Largest initializer read through to the connections, against reconverging paths
    static constexpr int MAX_CONNECTION_NODES = 1000;

public:
    // Whether changes of a value of the given type can be detected
    static bool isSupportedDType(AstNodeDType* dtypep) {
        dtypep = dtypep->skipRefp();
        if (VN_IS(dtypep, BasicDType)) return true;
        if (VN_IS(dtypep, PackArrayDType)) return true;
        if (VN_IS(dtypep, UnpackArrayDType)) return isSupportedDType(dtypep->subDTypep());
        if (VN_IS(dtypep, NodeUOrStructDType)) return true;  // All are packed at the moment
        // Reference changes compare handle identity, not the referred-to contents.
        if (VN_IS(dtypep, ClassRefDType)) return true;
        const AstIfaceRefDType* const ifacep = VN_CAST(dtypep, IfaceRefDType);
        return ifacep && ifacep->isVirtual();
    }

private:
    static bool isSimpleExpr(const AstNode* const exprp) {
        return exprp->forall([](const AstNode* const nodep) {
            return VN_IS(nodep, Const) || VN_IS(nodep, NodeVarRef) || VN_IS(nodep, Sel)
                   || VN_IS(nodep, NodeSel) || VN_IS(nodep, MemberRef)
                   || VN_IS(nodep, CMethodHard);
        });
    }

    // Whether a reference may be null: a class reference or a virtual interface
    static bool isNullableRef(const AstNodeExpr* const refp) {
        if (!refp->dtypep()) return false;
        const AstNodeDType* const dtypep = refp->dtypep()->skipRefp();
        const AstIfaceRefDType* const ifaceDtypep = VN_CAST(dtypep, IfaceRefDType);
        return VN_IS(dtypep, ClassRefDType) || (ifaceDtypep && ifaceDtypep->isVirtual());
    }

    // Builds the condition under which evaluating an expression reads through no null class or
    // virtual interface reference. Checks come innermost first, so that the short-circuit
    // evaluation of their conjunction also guards the outer references themselves.
    class NullGuardVisitor final : public VNVisitorConst {
        AstNodeExpr* m_guardp = nullptr;  // Conjunction of the checks so far, nullptr if none
        // Variables a statement within the expression writes, e.g. the result of a lowered call.
        // A guard is evaluated before the expression, so it cannot read them.
        std::unordered_set<const AstVar*> m_stmtWrittenps;
        bool readsStmtWritten(const AstNodeExpr* nodep) const {
            return !m_stmtWrittenps.empty() && nodep->exists([&](const AstVarRef* refp) {
                return m_stmtWrittenps.count(refp->varp()) != 0;
            });
        }
        // Add a check to the conjunction
        void addCheck(AstNodeExpr* const condp) {
            if (!condp) return;
            m_guardp = m_guardp ? new AstLogAnd{condp->fileline(), m_guardp, condp} : condp;
        }
        // Returns the checks of a subexpression, or nullptr if there are none
        AstNodeExpr* newSubGuard(AstNode* const nodep) {
            AstNodeExpr* const outerp = m_guardp;
            m_guardp = nullptr;
            iterateConst(nodep);
            AstNodeExpr* const guardp = m_guardp;
            m_guardp = outerp;
            return guardp;
        }
        // The operands of a chain of the operator of 'rootp', as 'a && b && c', left to right
        static std::vector<AstNodeExpr*> chainOperands(AstNodeBiop* const rootp) {
            std::vector<AstNodeExpr*> operandps;
            std::vector<AstNodeExpr*> pendingps{rootp};
            while (!pendingps.empty()) {
                AstNodeExpr* const nodep = pendingps.back();
                pendingps.pop_back();
                if (nodep->type() == rootp->type()) {
                    AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
                    pendingps.push_back(biopp->rhsp());
                    pendingps.push_back(biopp->lhsp());
                } else {
                    operandps.push_back(nodep);
                }
            }
            return operandps;
        }
        // An operand of a chain of '&&' is evaluated only if those before it are true, and of
        // '||' only if they are false, and the branches of '?:' only if selected
        // (IEEE 1800-2023 11.4.7, 11.4.11), so their checks apply only then. A check on an
        // operand not evaluated would suppress the events of the others. The checks of the chain
        // 'a1 && ... && an' are 'G(a1) && (!a1 || G(a2) && (!a2 || ... G(an)))', cloning each
        // operand at most once. A chain of alternating '&&' and '||' still clones the operands
        // before each, as each is the first operand of the next.
        void visitChain(AstNodeBiop* const nodep) {
            const bool isAnd = VN_IS(nodep, LogAnd);
            const std::vector<AstNodeExpr*> operandps = chainOperands(nodep);
            // The first operand is evaluated wherever the chain is
            iterateConst(operandps[0]);
            AstNodeExpr* const outerp = m_guardp;
            // The checks of each later operand
            std::vector<AstNodeExpr*> guardps(operandps.size(), nullptr);
            for (size_t i = 1; i < operandps.size(); ++i) {
                m_guardp = nullptr;
                iterateConst(operandps[i]);
                guardps[i] = m_guardp;
            }
            m_guardp = outerp;
            FileLine* const flp = nodep->fileline();
            // Whether the operand ends the evaluation of the chain
            const auto newEndsp = [&](AstNodeExpr* const operandp) -> AstNodeExpr* {
                AstNodeExpr* const clonep = operandp->cloneTree(false);
                return isAnd ? static_cast<AstNodeExpr*>(new AstLogNot{flp, clonep}) : clonep;
            };
            // From the last operand back, the checks of the operands after one, if they are
            // evaluated
            AstNodeExpr* restp = nullptr;
            for (size_t i = operandps.size() - 1; i > 0; --i) {
                AstNodeExpr* guardp = guardps[i];
                if (restp) {
                    AstNodeExpr* const laterp = new AstLogOr{flp, newEndsp(operandps[i]), restp};
                    guardp = guardp ? new AstLogAnd{flp, guardp, laterp} : laterp;
                }
                restp = guardp;
            }
            if (restp) addCheck(new AstLogOr{flp, newEndsp(operandps[0]), restp});
        }
        void visit(AstLogAnd* nodep) override { visitChain(nodep); }
        void visit(AstLogOr* nodep) override { visitChain(nodep); }
        void visit(AstCond* nodep) override {
            addCheck(newSubGuard(nodep->condp()));
            AstNodeExpr* const thenGuardp = newSubGuard(nodep->thenp());
            AstNodeExpr* const elseGuardp = newSubGuard(nodep->elsep());
            if (!thenGuardp && !elseGuardp) return;
            FileLine* const flp = nodep->fileline();
            AstNodeExpr* const condp
                = new AstCond{flp, nodep->condp()->cloneTree(false),
                              thenGuardp ? thenGuardp : new AstConst{flp, AstConst::BitTrue{}},
                              elseGuardp ? elseGuardp : new AstConst{flp, AstConst::BitTrue{}}};
            condp->dtypeSetBit();
            addCheck(condp);
        }
        void visit(AstMemberRef* nodep) override {
            iterateChildrenConst(nodep);
            AstNodeExpr* const fromp = nodep->fromp();
            if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
            FileLine* const flp = fromp->fileline();
            addCheck(
                new AstNeq{flp, fromp->cloneTree(false), new AstConst{flp, AstConst::Null{}}});
        }
        void visit(AstCMethodCall* nodep) override {
            // A method call also reads through its receiver (as upstream #9318)
            iterateChildrenConst(nodep);
            AstNodeExpr* const fromp = nodep->fromp();
            if (!isNullableRef(fromp) || readsStmtWritten(fromp)) return;
            FileLine* const flp = fromp->fileline();
            addCheck(
                new AstNeq{flp, fromp->cloneTree(false), new AstConst{flp, AstConst::Null{}}});
        }
        void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    public:
        // Returns the checks of 'exprp', or nullptr if there are none
        static AstNodeExpr* newGuard(AstNodeExpr* const exprp) {
            NullGuardVisitor visitor;
            exprp->foreach([&](const AstExprStmt* stmtp) {
                stmtp->stmtsp()->foreachAndNext([&](const AstVarRef* refp) {
                    if (refp->access().isWriteOrRW()) visitor.m_stmtWrittenps.insert(refp->varp());
                });
            });
            visitor.iterateConst(exprp);
            return visitor.m_guardp;
        }
    };

    // METHODS
    AstVarScope* crateTemp(AstNodeExpr* exprp) {
        // For readability, use the scoped signal name if the trigger is a simple AstVarRef
        string name;
        if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            AstVarScope* const vscp = refp->varScopep();
            name = "__" + vscp->scopep()->nameDotless() + "__" + vscp->varp()->name();
            name = m_prevNames.get(name);
        } else {
            name = m_prevNames.get(exprp);
        }
        // Not shared between instances, as the users might move the variables into processes
        FileLine* const flp = m_scopep->fileline();
        AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP, name, exprp->dtypep()};
        varp->isInternal(true);
        m_scopep->modp()->addStmtsp(varp);
        AstVarScope* const vscp = new AstVarScope{flp, m_scopep, varp};
        m_scopep->addVarsp(vscp);
        m_results.m_vars.push_back(varp);
        return vscp;
    }

    // Helper to guard a statement evaluating 'exprp' with a null check: if (guard) stmt
    static AstNodeStmt* wrapStmtWithNullCheck(FileLine* flp, AstNodeStmt* stmtp,
                                              AstNodeExpr* exprp) {
        AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp);
        if (!checkp) return stmtp;
        return new AstIf{flp, checkp, stmtp};
    }

    // Helper to guard a trigger expression evaluating 'exprp' with a null check:
    // guard ? trigger : 0
    static AstNodeExpr* wrapExprWithNullCheck(FileLine* flp, AstNodeExpr* triggerp,
                                              AstNodeExpr* exprp) {
        AstNodeExpr* const checkp = NullGuardVisitor::newGuard(exprp);
        if (!checkp) return triggerp;
        AstNodeExpr* const falsep = new AstConst{flp, AstConst::BitFalse{}};
        AstNodeExpr* const condp = new AstCond{flp, checkp, triggerp, falsep};
        condp->dtypeSetBit();
        return condp;
    }

    AstNodeExpr* getCurr(AstNodeExpr* exprp) {
        // For simple expressions like varrefs or selects, just use them directly
        if (isSimpleExpr(exprp)) return exprp->cloneTree(false);

        // Create the 'current value' variable
        FileLine* const flp = exprp->fileline();
        auto result = m_curr.emplace(*exprp, nullptr);
        if (result.second) result.first->second = crateTemp(exprp);
        AstVarScope* const currp = result.first->second;

        // Add pre update if it does not exist yet in this round
        if (m_hasPreUpdate.emplace(*currp).second) {
            m_results.m_preUpdates.push_back(
                wrapStmtWithNullCheck(flp,
                                      new AstAssign{flp, new AstVarRef{flp, currp, VAccess::WRITE},
                                                    exprp->cloneTree(false)},
                                      exprp));
        }
        return new AstVarRef{flp, currp, VAccess::READ};
    }

    // A kept port is a copy of its connection, and so are the variables computed from it only
    // once the logic is first evaluated. A 'previous value' is initialized before that, so read
    // through to the connections, as the instance would without the copy. Returns the given
    // expression when this does not end in a small expression reading a variable.
    AstNodeExpr* keptPortConnection(AstNodeExpr* exprp) {
        if (!m_keptPortDriversp) return exprp;
        const auto isDriven = [this](AstVarRef* refp) {
            return m_keptPortDriversp->count(refp->varScopep()) != 0;
        };
        if (!exprp->exists(isDriven)) return exprp;
        AstNodeExpr* connp = exprp->cloneTree(false);
        // Each round reads through one variable or port of the paths to the connections
        for (size_t round = 0; round <= m_keptPortDriversp->size(); ++round) {
            std::vector<AstVarRef*> refps;
            connp->foreach([&](AstVarRef* refp) {
                if (isDriven(refp)) refps.push_back(refp);
            });
            if (refps.empty()) {
                // A constant is an edge from the initial value, as for an unconnected
                // variable that would be set to it
                const auto anyVarRef = [](const AstNodeVarRef*) { return true; };
                if (!connp->exists(anyVarRef)) break;
                ++m_keptPortInits;
                VL_DO_DANGLING(exprp->deleteTree(), exprp);
                return connp;
            }
            for (AstVarRef* const refp : refps) {
                AstNodeExpr* const driverp
                    = m_keptPortDriversp->at(refp->varScopep())->cloneTree(false);
                if (refp == connp) {
                    connp = driverp;
                } else {
                    refp->replaceWith(driverp);
                }
                VL_DO_DANGLING(refp->deleteTree(), refp);
            }
            if (connp->nodeCount() > MAX_CONNECTION_NODES) break;
        }
        VL_DO_DANGLING(connp->deleteTree(), connp);
        return exprp;
    }

    // Whether 'exprp' compares simple operands, as V3Unknown's check of an index against the
    // bound of an array
    static bool isSimpleCompare(const AstNodeExpr* const exprp) {
        const AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop);
        return biopp
               && (VN_IS(exprp, Gte) || VN_IS(exprp, GteS) || VN_IS(exprp, Lte)
                   || VN_IS(exprp, LteS) || VN_IS(exprp, Gt) || VN_IS(exprp, GtS)
                   || VN_IS(exprp, Lt) || VN_IS(exprp, LtS))
               && isSimpleExpr(biopp->lhsp()) && isSimpleExpr(biopp->rhsp());
    }
    // The arguments of the function, and the variables it writes directly, scanned once
    const FuncVars& funcVars(const AstCFunc* const funcp) {
        const auto pair = m_funcVars.emplace(funcp, FuncVars{});
        FuncVars& vars = pair.first->second;
        if (pair.second) {
            ++m_funcScans;
            for (const AstNode* argp = funcp->argsp(); argp; argp = argp->nextp()) {
                if (const AstVar* const varp = VN_CAST(argp, Var)) vars.m_args.emplace(varp);
            }
            funcp->foreach([&vars](const AstNodeVarRef* const refp) {
                if (refp->access().isWriteOrRW()) vars.m_written.emplace(refp->varp());
            });
        }
        return vars;
    }
    // Whether the expression keeps its value while the wait lasts, as it only reads constants
    // and input arguments of the function holding the wait that the function never writes
    // directly
    static bool isUnchanging(const AstNodeExpr* const exprp, const FuncVars& vars) {
        return !exprp->exists([](const AstMemberRef*) {
            return true;
        }) && exprp->forall([&vars](const AstNodeVarRef* const refp) {
            const AstVar* const varp = refp->varp();
            return varp->isInput() && vars.m_args.count(varp) && !vars.m_written.count(varp);
        });
    }
    // Whether the event is a member, as a clocking block event, of an element of a fixed array of
    // virtual interface or class handles, which V3Unknown reads as '(bound >= i) ? a[i] : null'
    // to keep the index in range, the only thing making it not simple, selected by an index that
    // keeps its value while the wait lasts from an array the function holding the wait never
    // writes directly. Such an event is read as a simple one would be. Were the index to change
    // while waiting, the event it selects next could have fired before.
    bool isInRangeMember(const AstNodeExpr* const senp) {
        if (!m_waitFuncp) return false;
        const AstMemberRef* const memberp = VN_CAST(senp, MemberRef);
        const AstCond* const condp = memberp ? VN_CAST(memberp->fromp(), Cond) : nullptr;
        if (!condp || !isSimpleCompare(condp->condp()) || !VN_IS(condp->elsep(), Const)
            || !VN_AS(condp->elsep(), Const)->num().isNull()) {
            return false;
        }
        const AstArraySel* const selp = VN_CAST(condp->thenp(), ArraySel);
        if (!selp || !isSimpleExpr(selp)) return false;
        const AstNodeVarRef* const arrayRefp = VN_CAST(selp->fromp(), NodeVarRef);
        if (!arrayRefp) return false;
        const FuncVars& vars = funcVars(m_waitFuncp);
        return !vars.m_written.count(arrayRefp->varp()) && isUnchanging(condp->condp(), vars)
               && isUnchanging(selp->bitp(), vars);
    }
    // The event an event control waits on, as an expression reading the event itself, not a copy
    // of it: clearing its fired state must clear the event's, and a copy of an event, unless the
    // design assigns events, so they share their state, has its own (see VlEvent). This holds for
    // simple expressions, and for a member of an element of a fixed array of handles selected by
    // a simple index kept in range (see isInRangeMember). Other events are still read through a
    // copy.
    AstNodeExpr* getEvent(AstNodeExpr* senp) {
        if (!isSimpleExpr(senp) && !v3Global.assignsEvents() && isInRangeMember(senp)) {
            ++m_inPlaceEvents;
            return senp->cloneTree(false);
        }
        return getCurr(senp);
    }
    // Mark the variables an event read through 'exprp' is selected from as written, as clearing
    // its fired state modifies it, also through either branch of a '?:'
    static void markEventWritten(AstNodeExpr* const exprp, const AstNodeExpr* const eventp) {
        if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            markEventWritten(condp->thenp(), eventp);
            markEventWritten(condp->elsep(), eventp);
            return;
        }
        AstNodeExpr* const targetp = exprp->getVAccessTargetRecurse();
        if (AstNodeVarRef* const refp = VN_CAST(targetp, NodeVarRef)) {
            refp->access(VAccess::WRITE);
        } else if (AstMemberRef* const refp = VN_CAST(targetp, MemberRef)) {
            // An event member itself is not written, only the container selected from
            if (refp != eventp) refp->access(VAccess::WRITE);
        }
    }

    AstVarScope* getPrev(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        const auto rdCurr = [this, exprp]() { return getCurr(exprp); };

        AstNode* scopeExprp = exprp;
        if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) scopeExprp = refp->varScopep();
        // Create the 'previous value' variable
        const auto pair = m_prev.emplace(*scopeExprp, nullptr);
        if (pair.second) {
            AstVarScope* const prevp = crateTemp(exprp);
            pair.first->second = prevp;
            // Add the initializer init (guarded if through a nullable reference)
            AstAssign* const initp = new AstAssign{flp, new AstVarRef{flp, prevp, VAccess::WRITE},
                                                   keptPortConnection(exprp->cloneTree(false))};
            m_results.m_inits.push_back(wrapStmtWithNullCheck(flp, initp, exprp));
        }

        AstVarScope* const prevp = pair.first->second;

        const auto wrPrev = [=]() { return new AstVarRef{flp, prevp, VAccess::WRITE}; };

        // Add post update if it does not exist yet
        if (m_hasPostUpdate.emplace(*exprp).second) {
            AstNodeDType* const exprDtp = exprp->dtypep()->skipRefp();
            if (!isSupportedDType(exprDtp)) {
                exprp->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: Cannot detect changes on expression of complex type "
                        << exprDtp->prettyDTypeNameQ() << "\n"
                        << exprp->warnMore()
                        << "... May be caused by combinational cycles reported with UNOPTFLAT");
                return prevp;
            }
            if (VN_IS(exprDtp, UnpackArrayDType)) {
                AstCMethodHard* const cmhp
                    = new AstCMethodHard{flp, wrPrev(), VCMethod::UNPACKED_ASSIGN, rdCurr()};
                cmhp->dtypeSetVoid();
                m_results.m_postUpdates.push_back(
                    wrapStmtWithNullCheck(flp, cmhp->makeStmt(), exprp));
            } else {
                m_results.m_postUpdates.push_back(
                    wrapStmtWithNullCheck(flp, new AstAssign{flp, wrPrev(), rdCurr()}, exprp));
            }
        }

        return prevp;
    }

    std::pair<AstNodeExpr*, bool> createTerm(const AstSenItem* senItemp) {
        FileLine* const flp = senItemp->fileline();
        AstNodeExpr* const senp = senItemp->sensp();

        const auto currp = [this, senp]() { return getCurr(senp); };
        const auto prevp
            = [this, flp, senp]() { return new AstVarRef{flp, getPrev(senp), VAccess::READ}; };
        const auto lsb = [=](AstNodeExpr* opp) { return new AstSel{flp, opp, 0, 1}; };

        // All event signals should be 1-bit at this point
        switch (senItemp->edgeType()) {
        case VEdgeType::ET_CHANGED:
        case VEdgeType::ET_HYBRID: {
            // If a change sense folded to a constant, run it once at time 0 only
            if (VN_IS(senp, Const)) return {new AstConst{flp, AstConst::BitFalse{}}, true};
            // Hybrid needs to run on startup
            const bool fireAtInit = senItemp->edgeType() == VEdgeType::ET_HYBRID;
            if (VN_IS(senp->dtypep()->skipRefp(), UnpackArrayDType)) {
                // operand order reversed to avoid calling neq() method on non-VlUnpacked type, see
                // issue #5125
                AstCMethodHard* const resultp
                    = new AstCMethodHard{flp, prevp(), VCMethod::UNPACKED_NEQ, currp()};
                resultp->dtypeSetBit();
                return {wrapExprWithNullCheck(flp, resultp, senp), fireAtInit};
            }
            return {wrapExprWithNullCheck(flp, newChangedp(flp, currp(), prevp()), senp),
                    fireAtInit};
        }
        case VEdgeType::ET_BOTHEDGE:  //
            return {wrapExprWithNullCheck(flp, lsb(new AstXor{flp, currp(), prevp()}), senp),
                    false};
        case VEdgeType::ET_POSEDGE:  //
            return {wrapExprWithNullCheck(
                        flp, lsb(new AstAnd{flp, currp(), new AstNot{flp, prevp()}}), senp),
                    false};
        case VEdgeType::ET_NEGEDGE:  //
            return {wrapExprWithNullCheck(
                        flp, lsb(new AstAnd{flp, new AstNot{flp, currp()}, prevp()}), senp),
                    false};
        case VEdgeType::ET_EVENT: {
            UASSERT_OBJ(v3Global.hasEvents(), senItemp, "Inconsistent");

            // Clear 'fired' state when done (guarded if through a nullable reference)
            // The event is modified, so the select (e.g. assoc array) must be an lvalue
            AstNodeExpr* const clearFromp = getEvent(senp);
            AstNodeExpr* const firedFromp = clearFromp->cloneTree(false);
            markEventWritten(clearFromp, clearFromp);
            AstCMethodHard* const clearp
                = new AstCMethodHard{flp, clearFromp, VCMethod::EVENT_CLEAR_FIRED};
            clearp->dtypeSetVoid();
            AstNodeStmt* const clearStmtp = wrapStmtWithNullCheck(flp, clearp->makeStmt(), senp);
            m_results.m_postUpdates.push_back(clearStmtp);
            m_results.m_destructivePostUpdates.push_back(clearStmtp);

            // Get 'fired' state
            AstCMethodHard* const callp
                = new AstCMethodHard{flp, firedFromp, VCMethod::EVENT_IS_FIRED};
            callp->dtypeSetBit();
            AstNodeExpr* const firedp = wrapExprWithNullCheck(flp, callp, senp);
            // Do not trigger user named-event processes after $finish.
            AstNodeExpr* const notFinishp
                = new AstCExpr{flp,
                               "VL_LIKELY(!vlSymsp->_vm_contextp__->gotFinish() && "
                               "!vlSymsp->_vm_contextp__->finishPending())",
                               1};
            return {new AstLogAnd{flp, notFinishp, firedp}, false};
        }
        case VEdgeType::ET_TRUE:  //
            return {currp(), false};
        default:  // LCOV_EXCL_START
            senItemp->v3fatalSrc("Unknown edge type");
            return {nullptr, false};
        }  // LCOV_EXCL_STOP
    }

public:
    // Returns whether a value differs from its previous value. A real compares by its bits, as
    // -0.0 == 0.0 though they differ, and so that an unchanged NaN is no change.
    static AstNodeExpr* newChangedp(FileLine* flp, AstNodeExpr* currp, AstNodeExpr* prevp) {
        if (!currp->dtypep()->skipRefp()->isDouble()) return AstNeq::newTyped(flp, currp, prevp);
        return new AstNeq{flp, new AstRealToBits{flp, currp}, new AstRealToBits{flp, prevp}};
    }

    // Returns the condition under which evaluating 'exprp' reads through no null class or
    // virtual interface reference, or nullptr if it reads through none
    static AstNodeExpr* newNullGuard(AstNodeExpr* const exprp) {
        return NullGuardVisitor::newGuard(exprp);
    }

    // Returns the expression computing the trigger, and a bool indicating that
    // this trigger should be fired on the first evaluation (at initialization)
    std::pair<AstNodeExpr*, bool> build(const AstSenItem* senItemp) {
        auto term = createTerm(senItemp);
        if (senItemp->condp()) {
            term.first = new AstAnd{senItemp->fileline(), newIffCondp(senItemp), term.first};
        }
        return term;
    }

    // Returns the 'iff' condition of an event, false while it would read through a null
    // reference
    static AstNodeExpr* newIffCondp(const AstSenItem* senItemp) {
        AstNodeExpr* const condp = senItemp->condp();
        // Evaluated instead of the condition, so its random draws are not drawn twice
        return wrapExprWithNullCheck(senItemp->fileline(), V3Const::cloneTreePureButDraws(condp),
                                     condp);
    }

    // Returns the trigger value at initialization with --x-initial-edge, or nullptr if none
    AstNodeExpr* buildXInitialEdge(const AstSenItem* senItemp) {
        // Emulate a transition from X to the value the expression has at the first trigger
        // evaluation: a posedge if it is 1, a negedge if it is 0 (IEEE 1800-2023 9.4.2),
        // qualified by 'iff' (9.4.2.3). Named events and level triggers have no X state.
        FileLine* const flp = senItemp->fileline();
        AstNodeExpr* const senp = senItemp->sensp();
        AstNodeExpr* termp = nullptr;
        switch (senItemp->edgeType()) {
        case VEdgeType::ET_CHANGED:
        case VEdgeType::ET_BOTHEDGE: termp = new AstConst{flp, AstConst::BitTrue{}}; break;
        case VEdgeType::ET_POSEDGE: termp = new AstSel{flp, getCurr(senp), 0, 1}; break;
        case VEdgeType::ET_NEGEDGE:
            termp = new AstNot{flp, new AstSel{flp, getCurr(senp), 0, 1}};
            break;
        default: return nullptr;
        }
        termp = wrapExprWithNullCheck(flp, termp, senp);
        if (AstNodeExpr* const condp = senItemp->condp()) {
            termp = new AstAnd{flp, wrapExprWithNullCheck(flp, condp->cloneTreePure(false), condp),
                               termp};
        }
        return termp;
    }

    // Like above, but for a whole SenTree
    std::pair<AstNodeExpr*, bool> build(const AstSenTree* senTreep) {
        FileLine* const flp = senTreep->fileline();
        AstNodeExpr* resultp = nullptr;
        bool firedAtInitialization = false;
        for (AstSenItem* const senItemp : senTreep->sensespList()) {
            const auto& pair = build(senItemp);
            if (AstNodeExpr* termp = pair.first) {
                resultp = resultp ? new AstOr{flp, resultp, termp} : termp;
                firedAtInitialization |= pair.second;
            }
        }
        return {resultp, firedAtInitialization};
    }

    // Guard an expression against nullable bases, for consumers that evaluate it
    // outside the trigger update statements.
    AstNodeExpr* guardExpr(AstNodeExpr* exprp) {
        return wrapExprWithNullCheck(exprp->fileline(), exprp, exprp);
    }

    Results getResultsAndClearUpdates() {
        m_hasPreUpdate.clear();
        m_hasPostUpdate.clear();
        Results ans = std::move(m_results);
        m_results = {};
        return ans;
    }

    Results getAndClearResults() {
        m_curr.clear();
        m_prev.clear();
        m_hasPreUpdate.clear();
        m_hasPostUpdate.clear();
        return std::move(m_results);
    }

    size_t keptPortInits() const { return m_keptPortInits; }
    size_t inPlaceEvents() const { return m_inPlaceEvents; }
    size_t funcScans() const { return m_funcScans; }
    // Set the function holding the waits built next, so their events may be read in place
    void waitFunc(const AstCFunc* funcp) { m_waitFuncp = funcp; }

    // CONSTRUCTOR
    // The prefix must differ between builders that add temporaries to the same module
    SenExprBuilder(AstScope* scopep, const std::string& prevNamePrefix,
                   const std::unordered_map<const AstVarScope*, AstNodeExpr*>* keptPortDriversp
                   = nullptr)
        : m_scopep{scopep}
        , m_prevNames{prevNamePrefix}
        , m_keptPortDriversp{keptPortDriversp} {}
};

#endif  // Guard
