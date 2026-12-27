// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Parse module/signal name references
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
// LinkParse TRANSFORMATIONS:
//      Top-down traversal
//          Move some attributes around
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3LinkParse.h"

#include "V3Control.h"
#include "V3Stats.h"

#include <set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

// True if nodep is a sampled value function, which samples the values it reads at clock ticks
// (IEEE 1800-2023 16.9.3, 16.9.4)
static bool isSampledValueFn(const AstNode* nodep) {
    return VN_IS(nodep, Past) || VN_IS(nodep, Rose) || VN_IS(nodep, Fell) || VN_IS(nodep, Stable)
           || VN_IS(nodep, Sampled) || VN_IS(nodep, Future) || VN_IS(nodep, Rising)
           || VN_IS(nodep, Falling) || VN_IS(nodep, Steady);
}

//######################################################################
// Link state, as a visitor of each AstNode

class LinkParseVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on netlist
    //  AstNode::user1()        -> bool.  True if processed
    //  AstNode::user2()        -> bool.  True if fileline recomputed
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;

    // TYPES
    using ImplTypedefMap = std::map<std::string, AstTypedef*>;

    // STATE - across all visitors
    std::unordered_set<FileLine*> m_filelines;  // Filelines that have been seen

    // STATE - for current visit position (use VL_RESTORER)
    // If set, move AstVar->valuep() initial values to this module
    ImplTypedefMap m_implTypedef;  // Created typedefs for each <container,name>
    AstNode* m_implAbovep = nullptr;  // Innermost node to put created typedefs in or after
    AstVar* m_varp = nullptr;  // Variable we're under
    AstNodeModule* m_valueModp = nullptr;  // Module to move initial values into
    AstNodeModule* m_modp = nullptr;  // Current module
    bool m_inInterface = false;  // True when inside interface declaration
    bool m_inWaitCond = false;  // True when inside wait condition
    AstNodeProcedure* m_procedurep = nullptr;  // Current procedure
    AstNodeFTask* m_ftaskp = nullptr;  // Current task
    AstRSProd* m_rsProdp = nullptr;  // Current randsequence production
    AstNodeSchema* m_schemap = nullptr;  // Current let, sequence or property
    AstNodeBlock* m_blockp = nullptr;  // Current AstNodeBlock
    AstNodeStmt* m_blockAddAutomaticStmtp = nullptr;  // Initial statements to add to block
    AstNodeStmt* m_blockAddStaticStmtp = nullptr;  // Initial statements to add to block
    AstNodeDType* m_dtypep = nullptr;  // Current data type
    AstNodeExpr* m_defaultInSkewp = nullptr;  // Current default input skew
    AstNodeExpr* m_defaultOutSkewp = nullptr;  // Current default output skew
    AstCoverpoint* m_coverpointp = nullptr;  // Current coverpoint
    AstCoverCross* m_crossp = nullptr;  // Current cross
    std::map<string, const AstCoverpoint*> m_coverpoints;  // Current covergroup's, by name
    int m_anonUdpId = 0;  // Counter for anonymous UDP instances
    int m_coverpointNum = 0;  // Counter for unnamed coverpoints within current covergroup
    int m_genblkAbove = 0;  // Begin block number of if/case/for above
    int m_genblkNum = 0;  // Begin block number, 0=none seen
    int m_beginDepth = 0;  // How many begin blocks above current node within current AstNodeModule
    int m_randSequenceNum = 0;  // RandSequence uniqify number
    VLifetime m_lifetime = VLifetime::STATIC_IMPLICIT;  // Propagating lifetime
    std::string m_programName;  // Name of the program around the current node, empty if none
    std::vector<AstModule*> m_nestedProgramps;  // Programs nested in the current module
    std::vector<AstCell*> m_missingCellps;  // Instances of no module in the current module
    bool m_lifetimeAllowed = false;  // True to allow lifetime settings
    bool m_outlivesCall = false;  // If values of the current task can be used after it returns
    bool m_refsOutliveCall = false;  // If the current task's reference arguments might be too
    bool m_readsResult = false;  // If the current function may read its result variable
    // Output arguments of the current task or function that it may read
    std::unordered_set<std::string> m_readsOutputs;
    bool m_moduleWithGenericIface = false;  // If current module contains generic interface
    std::set<AstVar*> m_portDups;  // Non-ANSI port datatype duplicating input/output decls
    std::set<std::string> m_genblkDeclNames;  // Names declared in current generate scope

    // STATE - Statistic tracking
    VDouble0 m_statModules;  // Number of modules seen

    // METHODS
    void cleanFileline(AstNode* nodep) {
        if (nodep->user2SetOnce()) return;  // Process once
        // We make all filelines unique per AstNode.  This allows us to
        // later turn off messages on a fileline when an issue is found
        // so that messages on replicated blocks occur only once,
        // without suppressing other token's messages as a side effect.
        // We could have verilog.l create a new one on every token,
        // but that's a lot more structures than only doing AST nodes.
        // TODO: Many places copy the filename when suppressing warnings,
        // perhaps audit to make consistent and this is no longer needed
        if (m_filelines.find(nodep->fileline()) != m_filelines.end()) {
            nodep->fileline(new FileLine{nodep->fileline()});
        }
        m_filelines.insert(nodep->fileline());
        if (VN_IS(nodep, NodeStmt)) checkEndRunOn(nodep);
    }

    void checkEndRunOn(AstNode* nodep) {
        // Statement run on after an 'end' that starts its line, with the
        // following line indented deeper, as if the statement were
        // e.g. the body of an 'else' that is missing
        FileLine* const flp = nodep->fileline();
        const std::string prefix = flp->sourcePrefix(flp->firstColumn());
        const std::string::size_type prefixPos = prefix.find_first_not_of(" \t");
        // Intionally doesn't match end with tab, as unsure what is intent
        if (prefixPos == std::string::npos
            || prefix.compare(prefixPos, std::strlen("end "), "end ") != 0)
            return;
        // Statement starts after "end[ \t]+"
        if (prefix.find_first_not_of(" \t", prefixPos + std::strlen("end")) != std::string::npos)
            return;
        const std::string prefixIndent = prefix.substr(0, prefixPos);
        const std::string nextSource = flp->sourceNextLine();
        const std::string::size_type nextPos = nextSource.find_first_not_of(" \t\n");
        if (nextPos == std::string::npos) return;  // Blank line
        const std::string nextIndent = nextSource.substr(0, nextPos);
        if (nextIndent.size() <= prefixIndent.size()
            || nextIndent.compare(0, prefixPos, prefixIndent) != 0)
            return;
        nodep->v3warn(MISINDENT, "Misleading indentation, was 'end' intended to be 'end else'?\n"
                                     << nodep->warnContextPrimary());
    }

    string nameFromTypedef(AstNode* nodep) {
        // Try to find a name for a typedef'ed enum/struct
        if (const AstTypedef* const typedefp = VN_CAST(nodep->backp(), Typedef)) {
            // Create a name for the enum, to aid debug and tracing
            // This name is not guaranteed to be globally unique (due to later parameterization)
            string above;
            if (m_modp && VN_IS(m_modp, Package)) {
                above = m_modp->name() + "::";
            } else if (m_modp) {
                above = m_modp->name() + ".";
            }
            return above + typedefp->name();
        }
        return "";
    }

    void visitIterateNodeDType(AstNodeDType* nodep) {
        if (nodep->user1SetOnce()) return;  // Process only once.
        cleanFileline(nodep);
        VL_RESTORER(m_dtypep);
        m_dtypep = nodep;
        iterateChildren(nodep);
    }
    // Warn if a packed dimension is a C-style '[size]', which the grammar accepts
    static void warnPackedSize(const AstRange* rangep) {
        if (rangep && rangep->fromBracket()) {
            rangep->v3warn(
                NONSTD, "Non-standard C-style packed dimension '[size]' (IEEE 1800-2023 7.4.1)\n"
                            << rangep->warnMore() << "... Suggest use equivalent '[0:size-1]'");
        }
    }

    bool nestedIfBegin(AstGenBlock* nodep) {  // Point at begin inside the GenIf/GenCaseItem
        // IEEE says directly nested item is not a new block
        // The genblk name will get attached to the if true/false LOWER begin block(s)
        //    1: GENIF
        // -> 1:3: GENBLOCK [IMPLIED]  // nodep passed to this function
        //    1:3:1: GENIF
        //    1:3:1:2: GENBLOCK genblk1 [IMPLIED]
        // Likewise for a generate case item holding only a generate if
        //    1: GENCASEITEM
        // -> 1:2: GENBLOCK [IMPLIED]  // nodep passed to this function
        //    1:2:1: GENIF
        const AstNode* const backp = nodep->backp();
        return (nodep->implied()  // User didn't provide begin/end
                && ((VN_IS(backp, GenIf) && VN_CAST(backp, GenIf)->elsesp() == nodep)
                    || VN_IS(backp, GenCaseItem))
                && !nodep->nextp()  // No other statements under upper genif else/case item
                && (VN_IS(nodep->itemsp(), GenIf))  // Begin has if underneath
                && !nodep->itemsp()->nextp());  // Has only one item
    }
    bool implicitlyNamed(AstGenBlock* nodep) {  // Unnamed block that gets a 'genblk<n>' name
        const AstNode* const backp = nodep->backp();
        return nodep->genforp()
               || ((VN_IS(backp, GenCaseItem) || VN_IS(backp, GenIf)) && !nestedIfBegin(nodep));
    }
    void collectGenblkDeclNames(AstNode* nodep) {
        // Collect names declared in the current generate scope, which an implicit
        // generate block name must not conflict with (IEEE 1800-2023 27.6)
        for (; nodep; nodep = nodep->nextp()) {
            if (AstGenBlock* const blockp = VN_CAST(nodep, GenBlock)) {
                if (!blockp->unnamed()) {
                    m_genblkDeclNames.emplace(blockp->name());
                } else if (!implicitlyNamed(blockp)) {  // Not a new scope
                    collectGenblkDeclNames(blockp->itemsp());
                }
            } else if (const AstGenIf* const ifp = VN_CAST(nodep, GenIf)) {
                collectGenblkDeclNames(ifp->thensp());
                collectGenblkDeclNames(ifp->elsesp());
            } else if (const AstGenCase* const casep = VN_CAST(nodep, GenCase)) {
                for (AstNode* itemp = casep->itemsp(); itemp; itemp = itemp->nextp()) {
                    collectGenblkDeclNames(VN_AS(itemp, GenCaseItem)->itemsp());
                }
            } else if (const AstNodeProcedure* const procp = VN_CAST(nodep, NodeProcedure)) {
                collectGenblkDeclNames(procp->stmtsp());  // Named blocks
            } else if (VN_IS(nodep, Var) || VN_IS(nodep, Typedef)) {
                m_genblkDeclNames.emplace(nodep->name());
                // Enum items of its type are declared in the same scope
                nodep->foreach(
                    [&](const AstEnumItem* itemp) { m_genblkDeclNames.emplace(itemp->name()); });
            } else if (VN_IS(nodep, Cell) || VN_IS(nodep, NodeBlock) || VN_IS(nodep, NodeFTask)
                       || VN_IS(nodep, TypedefFwd) || VN_IS(nodep, Class) || VN_IS(nodep, Module)
                       || VN_IS(nodep, Covergroup) || VN_IS(nodep, Clocking)
                       || VN_IS(nodep, Modport)) {
                m_genblkDeclNames.emplace(nodep->name());
            }
        }
    }

    void checkIndent(AstNode* nodep, AstNode* childp) {
        // Try very hard to avoid false positives
        AstNode* nextp = nodep->nextp();
        if (!childp) return;
        if (!nextp && VN_IS(nodep, Loop)) {
            // Compare with what follows the begin ending with the loop, or with the next fork item
            AstNode* abovep = nodep->backp();
            if (VN_IS(abovep, Begin)) {
                nextp = abovep->nextp();
                abovep = abovep->backp();
            }
            if (!nextp && VN_IS(abovep, ForkItem)) nextp = abovep->nextp();
        }
        if (!nextp) return;
        if (VN_IS(childp, Begin) || VN_IS(childp, GenBlock)) return;
        FileLine* const nodeFlp = nodep->fileline();
        FileLine* const childFlp = childp->fileline();
        FileLine* const nextFlp = nextp->fileline();
        // UINFO(0, "checkInd " << nodeFlp->firstColumn() << " " << nodep);
        // UINFO(0, "  child  " << childFlp->firstColumn() << " " << childp);
        // UINFO(0, " next    " << nextFlp->firstColumn() << " " << nextp);
        // Same filename, later line numbers (no macro magic going on)
        if (nodeFlp->filenameno() != childFlp->filenameno()) return;
        if (nodeFlp->filenameno() != nextFlp->filenameno()) return;
        if (nodeFlp->lastLineno() >= childFlp->firstLineno()) return;
        if (childFlp->lastLineno() >= nextFlp->firstLineno()) return;
        // This block has indent 'a'
        // Child block has indent 'b' where indent('b') > indent('a')
        // Next block has indent 'b'
        // (note similar code below)
        if (!(nodeFlp->firstColumn() < childFlp->firstColumn()
              && nextFlp->firstColumn() >= childFlp->firstColumn()))
            return;
        // Might be a tab difference in spaces up to the node prefix, if so
        // just ignore this warning
        // Note it's correct we look at nodep's column in all of these
        const std::string nodePrefix = nodeFlp->sourcePrefix(nodeFlp->firstColumn());
        const std::string childPrefix = childFlp->sourcePrefix(nodeFlp->firstColumn());
        const std::string nextPrefix = nextFlp->sourcePrefix(nodeFlp->firstColumn());
        if (childPrefix != nodePrefix) return;
        if (nextPrefix != childPrefix) return;
        // Some file lines start after the indentation, so make another check
        // using actual file contents
        const std::string nodeSource = nodeFlp->source();
        const std::string childSource = childFlp->source();
        const std::string nextSource = nextFlp->source();
        if (!(VString::leadingWhitespaceCount(nodeSource)
                  < VString::leadingWhitespaceCount(childSource)
              && VString::leadingWhitespaceCount(nextSource)
                     >= VString::leadingWhitespaceCount(childSource)))
            return;
        nextp->v3warn(MISINDENT,
                      "Misleading indentation\n"
                          << nextp->warnContextPrimary() << '\n'
                          << nodep->warnOther()
                          << "... Expected indentation matching this earlier statement's line:\n"
                          << nodep->warnContextSecondary());
    }

    void collectPorts(AstNode* nodeListp) {
        // V3LinkDot hasn't run yet, so have VAR for pre-IEEE 'input' and
        // separate var for pre-IEEE 'integer'.
        std::unordered_map<std::string, AstVar*> portNames;
        for (AstNode* const nodep : VNList<AstNode>{nodeListp}) {
            if (AstVar* const varp = VN_CAST(nodep, Var)) {
                if (varp->isIO() && !varp->isFuncReturn()) portNames.emplace(varp->name(), varp);
            }
        }
        for (AstNode* const nodep : VNList<AstNode>{nodeListp}) {
            if (AstVar* const varp = VN_CAST(nodep, Var)) {
                if (varp->isIO()) continue;
                const auto it = portNames.find(varp->name());
                if (it == portNames.end()) continue;
                AstVar* const iop = it->second;
                UINFO(9, "Non-ANSI port dtype declaration " << varp);
                if (!iop->valuep() && varp->valuep())
                    iop->valuep(varp->valuep()->unlinkFrBackWithNext());
                m_portDups.emplace(varp);
            }
        }
    }

    AstNodeStmt* getBlockAdds() {
        AstNodeStmt* addsp = nullptr;
        // Add a single AstInitial...Stmt as the statements within may
        // depend on each other, e.g. "var a=1; var b=a;" (but must be a constant expression)
        if (m_blockAddStaticStmtp)
            addsp = AstNode::addNext(addsp,
                                     new AstInitialStaticStmt{m_blockAddStaticStmtp->fileline(),
                                                              m_blockAddStaticStmtp});
        if (m_blockAddAutomaticStmtp)
            addsp = AstNode::addNext(
                addsp, new AstInitialAutomaticStmt{m_blockAddAutomaticStmtp->fileline(),
                                                   m_blockAddAutomaticStmtp});
        m_blockAddStaticStmtp = nullptr;
        m_blockAddAutomaticStmtp = nullptr;
        return addsp;
    }

    // Whether a function may read its result variable's value from a previous call: it may
    // write it, and may read it, or return, before a plain assignment of it, or 'return' of a
    // value, not reading it, at the start of its body, outside conditions, loops and forks
    static bool readsResult(const AstNodeFTask* nodep) {
        return VN_IS(nodep, Func) && readsPrevious(nodep, nodep->name(), true);
    }
    // Whether a task or function may read the value of its variable 'name' from a previous call,
    // as readsResult does; 'result' if it is the function's result, which 'return' assigns
    static bool readsPrevious(const AstNodeFTask* nodep, const std::string& name, bool result) {
        const auto isRef = [&](const AstNode* np) {
            return np->exists([&](const AstParseRef* refp) { return refp->name() == name; });
        };
        // Possibly written: other than read by an expression of only operators and selects, in an
        // assignment's value, a condition, a display, or a 'return', e.g. as an assignment's
        // target, by an increment, or as an argument or object of a call, function or method,
        // which may set it. If never written, its value is always its initial value, the same
        // automatic or static.
        const auto mayWrite = [](const AstNode* refp) {
            for (const AstNode* np = refp;;) {
                const AstNode* const abovep = np->aboveLoopp();
                if (const AstNodeAssign* const assignp = VN_CAST(abovep, NodeAssign)) {
                    return assignp->lhsp() == np;
                }
                if (VN_IS(abovep, If) || VN_IS(abovep, Case) || VN_IS(abovep, CaseItem)
                    || VN_IS(abovep, LoopTest) || VN_IS(abovep, Repeat) || VN_IS(abovep, Display)
                    || VN_IS(abovep, Return)) {
                    return false;
                }
                const bool readp = (VN_IS(abovep, NodeBiop) || VN_IS(abovep, NodeTriop)
                                    || VN_IS(abovep, NodeUniop) || VN_IS(abovep, NodePreSel)
                                    || VN_IS(abovep, SFormatF) || VN_IS(abovep, SFormatArg))
                                   && !VN_IS(abovep, PreInc) && !VN_IS(abovep, PreDec)
                                   && !VN_IS(abovep, PostInc) && !VN_IS(abovep, PostDec)
                                   && !VN_IS(abovep, FGetS) && !VN_IS(abovep, CastDynamic)
                                   && !VN_IS(abovep, NodeDistBiop)
                                   && !VN_IS(abovep, NodeDistTriop);
                if (!readp) return true;
                np = abovep;
            }
        };
        // A variable of the same name in a block, which a name may be of instead, so references
        // by name are not known to be to it
        if (nodep->exists([&](const AstVar* varp) {
                return varp->name() == name && !varp->isIO() && !varp->isFuncReturn();
            })) {
            return true;
        }
        if (!nodep->exists(
                [&](const AstParseRef* refp) { return refp->name() == name && mayWrite(refp); })) {
            return false;
        }
        // Statements, in order, before one that writes it without reading it
        enum class Scan : uint8_t { WRITTEN, READ, NEITHER };
        const std::function<Scan(const AstNode*)> scan = [&](const AstNode* stmtsp) {
            for (const AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
                if (const AstNodeAssign* const assignp = VN_CAST(stmtp, NodeAssign)) {
                    const AstParseRef* const refp = VN_CAST(assignp->lhsp(), ParseRef);
                    if (!VN_IS(assignp, AssignCompound) && refp && refp->name() == name
                        && !isRef(assignp->rhsp())) {
                        return Scan::WRITTEN;
                    }
                } else if (const AstReturn* const returnp = VN_CAST(stmtp, Return)) {
                    if (result && returnp->lhsp() && !isRef(returnp->lhsp())) {
                        return Scan::WRITTEN;
                    }
                } else if (const AstBegin* const beginp = VN_CAST(stmtp, Begin)) {
                    const Scan result = scan(beginp->stmtsp());
                    if (result != Scan::NEITHER) return result;
                    continue;
                }
                if (isRef(stmtp) || stmtp->exists([](const AstNode* np) {
                        return VN_IS(np, Disable) || VN_IS(np, Fork) || VN_IS(np, Return);
                    })) {
                    return Scan::READ;
                }
            }
            return Scan::NEITHER;
        };
        return scan(nodep->stmtsp()) != Scan::WRITTEN;
    }

    // VISITORS
    void visit(AstNodeFTask* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process only once.
        // Mark class methods
        if (VN_IS(m_modp, Class)) nodep->classMethod(true);

        V3Control::applyFTask(m_modp, nodep);
        cleanFileline(nodep);
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        VL_RESTORER(m_blockAddAutomaticStmtp);
        m_blockAddAutomaticStmtp = nullptr;
        VL_RESTORER(m_blockAddStaticStmtp);
        m_blockAddStaticStmtp = nullptr;
        VL_RESTORER(m_lifetime);
        VL_RESTORER(m_lifetimeAllowed);
        m_lifetimeAllowed = true;
        VL_RESTORER(m_outlivesCall);
        VL_RESTORER(m_refsOutliveCall);
        VL_RESTORER(m_readsResult);
        m_readsResult = readsResult(nodep);
        VL_RESTORER_CLEAR(m_readsOutputs);
        // The output arguments, which, unlike the others, the call does not set
        nodep->foreach([&](const AstVar* varp) {
            if (varp->direction() == VDirection::OUTPUT && !varp->isFuncReturn()
                && readsPrevious(nodep, varp->name(), false)) {
                m_readsOutputs.emplace(varp->name());
            }
        });
        // Timing control lets a value be used after the task has ended, with fork..join_none,
        // a force keeps evaluating its value after the force statement, and a sampled value
        // function samples it at later clock ticks
        m_outlivesCall = nodep->exists([](const AstNode* const nodep) {
            return nodep->isTimingControl() || VN_IS(nodep, AssignForce)
                   || isSampledValueFn(nodep);
        });
        m_refsOutliveCall = nodep->exists([](const AstNode* const nodep) {
            return nodep->isTimingControl() || VN_IS(nodep, Fork) || isSampledValueFn(nodep);
        });
        if (!nodep->lifetime().isNone()) {
            m_lifetime = nodep->lifetime().makeImplicit();
        } else {
            if (nodep->classMethod()) {
                // Class methods are automatic by default
                m_lifetime = VLifetime::AUTOMATIC_IMPLICIT;
            } else if (nodep->dpiImport()) {
                // DPI-imported functions don't have lifetime specifiers
                m_lifetime = VLifetime::NONE;
            }
            nodep->lifetime(m_lifetime);
        }
        if (nodep->classMethod() && nodep->lifetime().isStatic()) {
            nodep->v3error("Class function/task cannot be static lifetime ('"
                           << nodep->verilogKwd() << " static') (IEEE 1800-2023 6.21)\n"
                           << nodep->warnMore() << "... May have intended 'static "
                           << nodep->verilogKwd() << "'");
        }

        VL_RESTORER_COPY(m_portDups);
        collectPorts(nodep->declsp());

        iterateChildren(nodep);

        // Variable initializations precede the statements
        nodep->prependStmtsp(getBlockAdds());
    }
    void visit(AstNodeSchema* nodep) override {
        cleanFileline(nodep);
        VL_RESTORER(m_schemap);
        m_schemap = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeDType* nodep) override { visitIterateNodeDType(nodep); }
    void visit(AstParamTypeDType* nodep) override {
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        visitIterateNodeDType(nodep);
    }
    void visit(AstTypedef* nodep) override {
        cleanFileline(nodep);
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstPackArrayDType* nodep) override {
        warnPackedSize(nodep->rangep());
        visitIterateNodeDType(nodep);
    }
    void visit(AstConstraint* nodep) override {
        v3Global.useRandomizeMethods(true);
        iterateChildren(nodep);
    }
    void visit(AstConstraintForeach* nodep) override {
        if (nodep->isSoft()) {
            nodep->v3warn(NONSTD, "Non-standard soft foreach");
            nodep->foreach([](AstConstraintExpr* exprp) { exprp->isSoft(true); });
        }
    }
    void visit(AstEnumDType* nodep) override {
        if (nodep->name() == "") {
            nodep->name(nameFromTypedef(nodep));  // Might still remain ""
        }
        visitIterateNodeDType(nodep);
    }
    void visit(AstNodeUOrStructDType* nodep) override {
        if (nodep->name() == "") {
            nodep->name(nameFromTypedef(nodep));  // Might still remain ""
        }
        visitIterateNodeDType(nodep);
    }
    void visit(AstEnumItem* nodep) override {
        // Expand ranges
        cleanFileline(nodep);
        iterateChildren(nodep);
        if (nodep->rangep()) {
            if (VL_UNCOVERABLE(!VN_IS(nodep->rangep()->leftp(), Const)  // LCOV_EXCL_START
                               || !VN_IS(nodep->rangep()->rightp(), Const))) {
                // We check this rule in the parser, so shouldn't fire
                nodep->v3error("Enum ranges must be integral, per spec");
            }  // LCOV_EXCL_STOP
            uint32_t offset_from_init = 0;
            AstEnumItem* addp = nullptr;
            FileLine* const flp = nodep->fileline();
            for (const int i : nodep->rangep()->seqLeftToRight()) {
                const string name = nodep->name() + cvtToStr(i);
                AstNodeExpr* valuep = nullptr;
                if (nodep->valuep()) {
                    // V3Width looks for Adds with same fileline as the EnumItem
                    valuep
                        = new AstAdd{flp, nodep->valuep()->cloneTree(true),
                                     new AstConst{flp, AstConst::Unsized32{}, offset_from_init}};
                }
                addp = AstNode::addNext(addp, new AstEnumItem{flp, name, nullptr, valuep});
                ++offset_from_init;
            }
            nodep->replaceWith(addp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
        }
    }

    void visit(AstVar* nodep) override {
        cleanFileline(nodep);
        UINFO(9, "VAR " << nodep);
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        const AstClass* const classp = VN_CAST(m_modp, Class);
        if (classp && classp->isCovergroup() && nodep->isClassMember() && !nodep->isFuncLocal()
            && (nodep->declDirection().isRef() || nodep->declDirection().isConstRef())) {
            nodep->covergroupRefMember(true);
        }
        if (nodep->embeddedCovergroup()) {
            AstRefDType* const refp = VN_AS(nodep->childDTypep(), RefDType);
            refp->name(AstClass::embeddedCovergroupTypeName(refp->name()));
        }
        if (nodep->valuep() && nodep->direction().isOutput() && nodep->isNet()) {
            nodep->valuep()->v3warn(NONSTD, "Initializer on output port "
                                                << nodep->prettyNameQ()
                                                << " that is a net (IEEE 1800-2023 23.2.2.2)\n"
                                                << nodep->valuep()->warnMore()
                                                << "... Suggest use a continuous assignment, or"
                                                   " declare the port as a variable");
        }
        if (nodep->valuep()) nodep->hasUserInit(true);
        // Lifetime is of variables (IEEE 1800-2023 6.21). Parameters and genvars are constants,
        // so static, also in classes and automatic functions.
        if (nodep->isParam() || nodep->isGenVar()) nodep->lifetime(VLifetime::STATIC_IMPLICIT);
        if (m_ftaskp && m_ftaskp->dpiImport() && (nodep->isRef() || nodep->isConstRef())) {
            nodep->v3warn(NONSTD, "DPI import argument cannot be 'ref' (IEEE 1800-2023 35.5.4): "
                                      << nodep->prettyNameQ());
        }
        if (classp && !m_ftaskp && nodep->isConst() && nodep->lifetime().isStaticExplicit()
            && !nodep->valuep()) {
            nodep->v3error("Static constant class property requires an initial value"
                           " (IEEE 1800-2023 8.19): "
                           << nodep->prettyNameQ() << '\n'
                           << nodep->warnMore()
                           << "... Instance constants, without initial value, cannot be static");
        }
        // IEEE 1800-2023 6.21: for loop variables are automatic. verilog.y is
        // responsible for marking those.
        if (nodep->valuep() && nodep->lifetime().isNone() && m_lifetime.isStatic()
            && !nodep->isIO()
            // In task, or a procedure but not Initial/Final as executed only once
            && ((m_ftaskp && !m_ftaskp->lifetime().isStaticExplicit()) || m_procedurep)) {
            if (VN_IS(m_modp, Module) && m_ftaskp) {
                m_ftaskp->v3warn(
                    IMPLICITSTATIC,
                    "Function/task's lifetime implicitly set to static;"
                    " variables made static (IEEE 1800-2023 6.21)\n"
                        << m_ftaskp->warnMore() << "... Suggest use '" << m_ftaskp->verilogKwd()
                        << " automatic' or '" << m_ftaskp->verilogKwd() << " static'\n"
                        << m_ftaskp->warnContextPrimary() << '\n'
                        << nodep->warnOther() << "... Location of implicit static variable\n"
                        << nodep->warnMore() << "... The initializer value will only be set once\n"
                        << nodep->warnContextSecondary());
            } else {
                nodep->v3warn(
                    IMPLICITSTATIC,
                    "Variable's lifetime implicitly set to static (IEEE 1800-2023 6.21)\n"
                        << nodep->warnMore() << "... The initializer value will only be set once\n"
                        << nodep->warnMore()
                        << "... Suggest use 'static' before variable declaration'");
            }
        }
        if (!m_lifetimeAllowed && nodep->lifetime().isAutomatic()) {
            nodep->v3error(
                "Module variables cannot have automatic lifetime (IEEE 1800-2023 6.21): "
                << nodep->prettyNameQ());
            nodep->lifetime(VLifetime::STATIC_IMPLICIT);
        }
        if (!nodep->direction().isAny()) {  // Not a port
            if (nodep->lifetime().isNone()) {
                if (m_lifetimeAllowed) {
                    nodep->lifetime(m_lifetime);
                } else {  // Module's always static per IEEE 1800-2023 6.21
                    nodep->lifetime(VLifetime::STATIC_IMPLICIT);
                }
            }
        } else if (m_ftaskp) {
            if (nodep->isAnyRef() && m_ftaskp->lifetime().isStatic()) {
                if (m_refsOutliveCall) {
                    // The reference, if static, would be to the variable of the latest call
                    nodep->v3error(
                        "It is illegal to use argument passing by reference for subroutines with "
                        "a lifetime of static (IEEE 1800-2023 13.5.2)");
                } else {
                    nodep->v3warn(
                        STATICREF,
                        "Argument passed by reference to a subroutine with a lifetime of static"
                        " (IEEE 1800-2023 13.5.2): "
                            << nodep->prettyNameQ() << '\n'
                            << nodep->warnMore() << "... Suggest use '"
                            << (m_ftaskp->verilogFunction() ? "function" : "task")
                            << " automatic'");
                }
            }
            // Variables of a static task whose values can be used after it returns need to be
            // static, as IEEE 1800-2023 6.21 makes them, also a function's result variable
            // (IEEE 1800-2023 13.4.1), and so a result variable, or output argument, whose value
            // of the previous call may be read (IEEE 1800-2023 13.3.2)
            if (m_ftaskp->lifetime().isStatic() && !nodep->isAnyRef()
                && (m_outlivesCall || (nodep->isFuncReturn() && m_readsResult)
                    || m_readsOutputs.count(nodep->name()))) {
                nodep->lifetime(VLifetime::STATIC_IMPLICIT);
            } else if (!nodep->isFuncReturn()) {  // Return variables are created automatic
                nodep->lifetime(VLifetime::AUTOMATIC_IMPLICIT);
            }
        } else if (nodep->lifetime().isNone()) {
            // lifetime shouldn't be unknown, set static if none
            nodep->lifetime(VLifetime::STATIC_IMPLICIT);
        }

        if (nodep->isGParam() && !nodep->isAnsi()) {  // shadow some parameters into localparams
            if (m_beginDepth > 0
                || (m_beginDepth == 0
                    && (m_modp->hasParameterList() || VN_IS(m_modp, Class)
                        || VN_IS(m_modp, Package)))) {
                nodep->varType(VVarType::LPARAM);
            }
        }
        if (nodep->isGParam() && m_modp) m_modp->hasGParam(true);
        // An untyped parameter is of the type of its value (IEEE 1800-2023 6.20.2), which may
        // differ between specializations; recorded before V3Param gives it that type
        const AstBasicDType* const basicp = VN_CAST(nodep->childDTypep(), BasicDType);
        if (nodep->isGParam() && basicp && basicp->implicit()) nodep->untypedParam(true);

        if (nodep->isParam() && !nodep->valuep()
            && nodep->fileline()->language() < V3LangCode::L1800_2009) {
            nodep->v3warn(NEWERSTD,
                          "Parameter requires default value, or use IEEE 1800-2009 or later.");
        }

        // Mark parameters declared inside interfaces
        if (nodep->isParam() && m_inInterface) nodep->isIfaceParam(true);
        if (AstParseTypeDType* const ptypep = VN_CAST(nodep->subDTypep(), ParseTypeDType)) {
            // It's a parameter type. Use a different node type for this.
            AstNode* dtypep = nodep->valuep();
            if (dtypep) {
                dtypep->unlinkFrBack();
                // Transform right-associative Dot tree to left-associative
                // This handles typedef with arrayed interface on first component:
                //   typedef if0[0].x_if0.rq_t my_t;
                // Grammar produces: DOT(SELBIT, DOT(x_if0, rq_t))
                // We need:          DOT(DOT(SELBIT, x_if0), rq_t)
                if (AstNodeExpr* exprp = VN_CAST(dtypep, NodeExpr)) {
                    AstDot* dotp = VN_CAST(exprp, Dot);
                    while (dotp) {
                        AstDot* rhsDotp = VN_CAST(dotp->rhsp(), Dot);
                        if (!rhsDotp) break;
                        FileLine* const fl = dotp->fileline();
                        const bool colon = dotp->colon();
                        AstNodeExpr* const lhsp = VN_AS(dotp->lhsp()->unlinkFrBack(), NodeExpr);
                        AstNodeExpr* const rhsLhsp
                            = VN_AS(rhsDotp->lhsp()->unlinkFrBack(), NodeExpr);
                        AstNodeExpr* const rhsRhsp
                            = VN_AS(rhsDotp->rhsp()->unlinkFrBack(), NodeExpr);
                        FileLine* const rhsFl = rhsDotp->fileline();
                        const bool rhsColon = rhsDotp->colon();
                        AstDot* const newLhsp = new AstDot{fl, colon, lhsp, rhsLhsp};
                        exprp = new AstDot{rhsFl, rhsColon, newLhsp, rhsRhsp};
                        VL_DO_DANGLING(dotp->deleteTree(), dotp);
                        dotp = VN_CAST(exprp, Dot);
                    }
                    dtypep = exprp;
                }
            } else {
                dtypep = new AstVoidDType{nodep->fileline()};
            }

            AstNode* const newp = new AstParamTypeDType{
                nodep->fileline(), nodep->varType(),
                ptypep->fwdType(), nodep->name(),
                VFlagChildDType{}, new AstRequireDType{nodep->fileline(), dtypep}};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        const AstNodeDType* const dtypep = nodep->childDTypep();
        m_moduleWithGenericIface |= dtypep && VN_IS(dtypep->elemDTypep(false), IfaceGenericDType);

        // Maybe this variable has a signal attribute
        V3Control::applyVarAttr(m_modp, m_ftaskp, nodep);

        // The function return variable and internal variables are not user visible
        if (v3Global.opt.anyPublicFlat() && nodep->varType().isVPIAccessible()
            && !nodep->isFuncReturn() && !nodep->isInternal()) {
            if (v3Global.opt.publicFlatRW()) {
                nodep->sigUserRWPublic(true);
                nodep->sigFlatRWPublic(true);
            } else if (v3Global.opt.publicParams() && nodep->isParam()) {
                nodep->sigUserRWPublic(true);
            } else if (m_modp && v3Global.opt.publicDepth()) {
                if ((m_modp->depth() - 1) <= v3Global.opt.publicDepth()) {
                    nodep->sigUserRWPublic(true);
                } else if (VN_IS(m_modp, Package) && nodep->isParam()) {
                    nodep->sigUserRWPublic(true);
                }
            }
        }

        // We used modTrace before leveling, and we may now
        // want to turn it off now that we know the levelizations
        if (v3Global.opt.traceDepth() && m_modp
            && (m_modp->depth() - 1) > v3Global.opt.traceDepth()) {
            m_modp->modTrace(false);
            nodep->trace(false);
        }
        m_varp = nodep;

        iterateChildren(nodep);
        m_varp = nullptr;
        // temporaries under an always aren't expected to be blocking
        if (m_procedurep && VN_IS(m_procedurep, Always))
            nodep->fileline()->modifyWarnOff(V3ErrorCode::BLKSEQ, true);
        // Compute initial value. An automatic event is reset too, to be a new event on each
        // entry of its scope (IEEE 1800-2023 6.21).
        const bool automaticEvent = nodep->lifetime().isAutomatic() && !nodep->isIO()
                                    && nodep->basicp() && nodep->basicp()->isEvent();
        if (nodep->valuep() || nodep->needsCReset() || automaticEvent) {
            FileLine* const fl = nodep->valuep() ? nodep->valuep()->fileline() : nodep->fileline();
            // The default of an output argument is the actual of a call omitting it (IEEE
            // 1800-2023 13.5.3), not its initial value. A constructor keeps it as its initial
            // value, as a call of new cannot yet take defaults of output or inout arguments.
            const bool outputDefault
                = m_ftaskp && !m_ftaskp->isConstructor() && nodep->direction().isOutput();
            auto createValuep = [&]() -> AstNodeExpr* {
                if (nodep->valuep() && !outputDefault) {
                    return VN_AS(nodep->valuep()->unlinkFrBack(), NodeExpr);
                } else {
                    return new AstCReset{fl, nodep, false};
                }
            };
            // A variable can be in these positions related to having an initial value (or not):
            if (m_portDups.find(nodep) != m_portDups.end()) {
                // 0. Non-ANSI type declaration that is really a port, but we haven't resolved yet
                // Earlier moved any valuep() under the duplicate to the IO declaration
                UINFO(9, "VarInit case0 " << nodep);
            } else if (nodep->isParam() || nodep->isGenVar()
                       || (m_ftaskp && (nodep->isNonOutput() || nodep->isFuncReturn()))
                       || (m_rsProdp && nodep->isNonOutput()) || m_schemap) {
                // 1. Parameters, function inputs, randsequence production formal
                // ports (IEEE 1800-2023 18.17.7): default to use if not overridden.
                // Variables of a let, sequence or property keep it too.
                UINFO(9, "VarInit case1 " << nodep);
            } else if (!m_ftaskp && !VN_IS(m_modp, Class) && nodep->isNonOutput()
                       && !nodep->isInput()) {
                // 2. Module inout/ref/constref: default is illegal
                UINFO(9, "VarInit case2 " << nodep);
                if (nodep->valuep()) {
                    nodep->v3error("Default value on port "
                                   << nodep->prettyNameQ() << ", but it is "
                                   << nodep->direction().prettyName()
                                   << ", not input (IEEE 1800-2023 23.2.2.4)\n"
                                   << nodep->warnMore()
                                   << "... Suggest declare the port as input,"
                                      " or remove the default");
                    nodep->valuep()->unlinkFrBack()->deleteTree();
                }
            } else if (m_blockp || m_ftaskp) {
                // 3. Under blocks, it's an initial value to be under an assign
                UINFO(9, "VarInit case3 " << nodep);
                // An automatic one is set on each entry; a static one is reset by the
                // constructor, as it may be read before its initial value is set (see case 4)
                if (nodep->lifetime().isAutomatic()) nodep->noCReset(true);
                FileLine* const newfl = new FileLine{fl};
                newfl->warnOff(V3ErrorCode::E_CONSTWRITTEN, true);
                AstAssign* const assp
                    = new AstAssign{newfl, new AstParseRef{newfl, nodep->name()}, createValuep()};
                if (nodep->lifetime().isAutomatic()) {
                    // May later make: new AstInitialAutomaticStmt{newfl, assp};
                    m_blockAddAutomaticStmtp = AstNode::addNext(m_blockAddAutomaticStmtp, assp);
                } else {
                    // May later make: new AstInitialStaticStmt{newfl, assp};
                    m_blockAddStaticStmtp = AstNode::addNext(m_blockAddStaticStmtp, assp);
                }
            } else if (m_valueModp) {
                // 4. Under modules/class, it's the time 0 initialziation value
                // Making an AstAssign (vs AstAssignW) to a wire is an error, suppress it
                // V3Assert relies on this initialization directly following the variable
                UINFO(9, "VarInit case4 " << nodep);
                if (nodep->valuep()) {
                    // Still reset by the constructor, so that it holds a value of its type
                    // where read before its initial value is set, as by another static's
                    // initial value (IEEE 1800-2023 6.8)
                    FileLine* const newfl = new FileLine{fl};
                    newfl->warnOff(V3ErrorCode::PROCASSWIRE, true);
                    newfl->warnOff(V3ErrorCode::E_CONSTWRITTEN, true);
                    // Create a ParseRef to the wire. We cannot use the var as it may be deleted if
                    // it's a port (see t_var_set_link.v)
                    AstAssign* const assp = new AstAssign{
                        newfl, new AstParseRef{newfl, nodep->name()}, createValuep()};
                    AstNode* newInitp;
                    // Must make a unique InitialAutomatic/Static for each
                    // variable or otherwise V3Gate will assume ordering
                    // within, and not properly optimize.
                    if (nodep->lifetime().isAutomatic()) {
                        newInitp = new AstInitialAutomatic{newfl, assp};
                    } else {
                        newInitp = new AstInitialStatic{newfl, assp};
                    }
                    nodep->addNextHere(newInitp);
                }
            } else if (nodep->valuep()) {
                nodep->v3fatalSrc("Variable with initializer in unexpected position");
            }
        }
    }
    static bool isNegative(const AstConst* constp) {
        return constp->isSigned() && constp->num().bitIs1(constp->width() - 1);
    }
    void visit(AstRange* nodep) override {
        static constexpr uint64_t MAX_RANGE_ELEMENTS = 1 << 28;  // Same limit as V3Width
        // Literal bounds are checked here as V3Width sees only int-wrapped values; a literal
        // 32'hFFFF_FFFF reads there as -1, indistinguishable from a legitimate negative bound
        const AstConst* const leftp = VN_CAST(nodep->leftp(), Const);
        const AstConst* const rightp = VN_CAST(nodep->rightp(), Const);
        if (leftp && rightp && leftp->width() <= 64 && rightp->width() <= 64 && !isNegative(leftp)
            && !isNegative(rightp)) {
            const uint64_t left = leftp->toUQuad();
            const uint64_t right = rightp->toUQuad();
            const uint64_t span = std::max(left, right) - std::min(left, right);
            if (span >= MAX_RANGE_ELEMENTS) {
                nodep->v3error("Width of bit range is huge; vector of over 1 billion bits: 0x"
                               << std::hex << span + 1 << std::dec);
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstConst* nodep) override {
        if (nodep->num().autoExtend() && nodep->fileline()->language() < V3LangCode::L1800_2005) {
            nodep->v3warn(NEWERSTD, "Unbased unsized literals require IEEE 1800-2005 or later.");
        }
    }

    void visit(AstAttrOf* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        if (nodep->attrType() == VAttrType::DT_PUBLIC) {
            AstTypedef* const typep = VN_AS(nodep->backp(), Typedef);
            UASSERT_OBJ(typep, nodep, "Attribute not attached to typedef");
            typep->attrPublic(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FORCEABLE) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->setForceable();
            v3Global.setHasForceableSignals();
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_PUBLIC) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->sigUserRWPublic(true);
            m_varp->sigModPublic(true);
            m_varp->sigCppPublic(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_PUBLIC_FLAT) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->sigUserRWPublic(true);
            m_varp->sigCppPublic(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_PUBLIC_FLAT_RD) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->sigUserRdPublic(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_PUBLIC_FLAT_RW) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->sigUserRWPublic(true);
            m_varp->sigFlatRWPublic(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_SFORMAT) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrSFormat(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_SPLIT_VAR) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            if (!VN_IS(m_modp, Module)) {
                m_varp->v3warn(
                    SPLITVAR,
                    m_varp->prettyNameQ()
                        << " has split_var metacomment, "
                           "but will not be split because it is not declared in a module.");
            } else {
                m_varp->attrSplitVar(true);
            }
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_ARC_INCLUDE_COND) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmArcInclCond(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_ARC_INCLUDE_COND_AUTO) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmArcInclCond(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::AUTO);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_ARC_INCLUDE_COND_AUTO_EXPAND) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmArcInclCond(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::AUTO_EXPAND);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_ARC_INCLUDE_COND_FULL) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmArcInclCond(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::FULL);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_STATE) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmState(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_STATE_AUTO) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmState(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::AUTO);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_STATE_AUTO_EXPAND) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmState(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::AUTO_EXPAND);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_FSM_STATE_FULL) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrFsmState(true);
            m_varp->attrFsmStateExpand(VFsmExpandType::FULL);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_SC_BIGUINT) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrScBigUint(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (nodep->attrType() == VAttrType::VAR_SC_BV) {
            UASSERT_OBJ(m_varp, nodep, "Attribute not attached to variable");
            m_varp->attrScBv(true);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        }
    }

    void visit(AstDefImplicitDType* nodep) override {
        cleanFileline(nodep);
        UINFO(8, "   DEFIMPLICIT " << nodep);
        // Must remember what names we've already created, and combine duplicates
        // so that for "var enum {...} a,b" a & b will share a common typedef.
        // Change to unique name space per module so that an addition of
        // a new type won't change every verilated module.
        AstTypedef* defp = nullptr;
        const ImplTypedefMap::iterator it = m_implTypedef.find(nodep->name());
        if (it != m_implTypedef.end()) {
            defp = it->second;
            UINFO(9, "Reused impltypedef " << nodep << "  -->  " << defp);
        } else {
            bool inDimensions = true;  // Only unpacked dimensions are between it and its container
            for (const AstNode* backp = nodep->backp(); backp && backp != m_implAbovep;
                 backp = backp->backp()) {
                if (!VN_IS(backp, NodeDType) || VN_IS(backp, MemberDType)
                    || VN_IS(backp, PackArrayDType)) {
                    inDimensions = false;
                    break;
                }
            }
            UASSERT_OBJ(m_implAbovep, nodep,
                        "Implicit enum/struct type created under unexpected node type");
            AstNodeDType* const dtypep = nodep->childDTypep();
            // An unpacked struct or union is named and emitted through the typedef holding it, so
            // one in unpacked dimensions of a typedef needs a typedef of its own. In a packed
            // dimension it is an error, reported later.
            AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType);
            const bool ownTypedef = VN_IS(m_implAbovep, Typedef) && inDimensions
                                    && nodep->backp() != m_implAbovep && sdtypep
                                    && !sdtypep->packed();
            dtypep->unlinkFrBack();
            if ((VN_IS(m_implAbovep, Typedef) || VN_IS(m_implAbovep, ParamTypeDType))
                && !ownTypedef) {
                // A typedef doesn't need us to make yet another level of typedefing
                // For typedefs just remove the AstRefDType level of abstraction
                nodep->replaceWith(dtypep);
                VL_DO_DANGLING(nodep->deleteTree(), nodep);
                return;
            } else {
                defp = new AstTypedef{nodep->fileline(), nodep->name(), nullptr, VFlagChildDType{},
                                      dtypep};
                // So the type stays anonymous in C
                if (sdtypep) sdtypep->implicitTypedef(true);
                m_implTypedef.emplace(defp->name(), defp);
                // Rename so that name doesn't change if a type is added/removed elsewhere
                // But the m_implTypedef is stil by old name so we can find it for next new lookups
                defp->name("__typeimpmod" + cvtToStr(m_implTypedef.size()));
                UINFO(9, "New impltypedef " << defp);
                if (AstNodeBlock* const blockp = VN_CAST(m_implAbovep, NodeBlock)) {
                    blockp->addDeclsp(defp);
                } else if (AstGenBlock* const genp = VN_CAST(m_implAbovep, GenBlock)) {
                    genp->addItemsp(defp);
                } else if (AstGenFor* const forp = VN_CAST(m_implAbovep, GenFor)) {
                    forp->addItemsp(defp);
                } else if (AstNodeModule* const modp = VN_CAST(m_implAbovep, NodeModule)) {
                    modp->addStmtsp(defp);
                } else if (AstNodeFTask* const ftaskp = VN_CAST(m_implAbovep, NodeFTask)) {
                    ftaskp->addDeclsp(defp);
                } else if (VN_IS(m_implAbovep, Var) && VN_AS(m_implAbovep, Var)->isFuncReturn()) {
                    // The type a function returns is needed outside of the function
                    m_ftaskp->addNextHere(defp);
                } else {
                    // Right after the variable or typedef that needed it
                    m_implAbovep->addNextHere(defp);
                }
                iterate(defp);  // As may be in a list that was already iterated
            }
        }
        nodep->replaceWith(new AstRefDType{nodep->fileline(), defp->name()});
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }

    void visit(AstDelay* nodep) override {
        cleanFileline(nodep);
        UASSERT_OBJ(m_modp, nodep, "Delay not under module");
        nodep->timeunit(m_modp->timeunit());
        iterateChildren(nodep);
    }

    void visit(AstForeach* nodep) override {
        // FOREACH(array, loopvars, body)
        UINFO(9, "FOREACH " << nodep);
        cleanFileline(nodep);
        // Separate iteration vars from base from variable
        // Input:
        //      v--- arrayp
        //   1. DOT(DOT(first, second), ASTSELLOOPVARS(third, var0..var1))
        // Separated:
        //   bracketp = ASTSELLOOPVARS(...)
        //   arrayp = DOT(DOT(first, second), third)
        //   firstVarp = var0..var1
        // Other examples
        //   2. ASTSELBIT(first, var0))
        //   3. ASTSELLOOPVARS(first, var0..var1))
        //   4. DOT(DOT(first, second), ASTSELBIT(third, var0))
        AstForeachHeader* const headerp = nodep->headerp();
        if (!headerp->elementsp()) {
            nodep->v3error("Foreach missing bracketed loop variable is no-operation"
                           " (IEEE 1800-2023 12.7.3)");
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }
        iterateChildren(nodep);
    }
    void visit(AstRepeat* nodep) override {
        cleanFileline(nodep);
        checkIndent(nodep, nodep->stmtsp());
        iterateChildren(nodep);
    }
    void visit(AstLoop* nodep) override {
        cleanFileline(nodep);
        if (VN_IS(nodep->stmtsp(), LoopTest)) {
            checkIndent(nodep, nodep->stmtsp()->nextp());
        } else {
            checkIndent(nodep, nodep->stmtsp());
        }
        iterateChildren(nodep);
    }
    void visit(AstWait* nodep) override {
        cleanFileline(nodep);
        {
            VL_RESTORER(m_inWaitCond);
            m_inWaitCond = true;
            iterate(nodep->condp());
        }
        iterateAndNextNull(nodep->stmtsp());
        if (nodep->condp()->isZero()) {
            // Special case "wait(0)" we won't throw WAITCONST as user wrote
            // it that way with presumed intent - UVM does this.
            FileLine* const newfl = nodep->fileline();
            newfl->warnOff(V3ErrorCode::WAITCONST, true);
            nodep->fileline(newfl);
        }
    }
    void visit(AstNodeAssign* nodep) override {
        cleanFileline(nodep);
        if (!m_inWaitCond) {
            iterateChildren(nodep);
            return;
        }
        nodep->v3error("Assignment operator not allowed in a wait statement condition "
                       "(IEEE 1800-2023 11.3.6)\n"
                       << nodep->warnMore()
                       << "... Suggest move the assignment out of the wait condition");
        AstConst* const newp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
        nodep->replaceWith(new AstStmtExpr{nodep->fileline(), newp});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstNodeUniop* nodep) override {
        cleanFileline(nodep);
        if (!m_inWaitCond
            || !(VN_IS(nodep, PostInc) || VN_IS(nodep, PostDec) || VN_IS(nodep, PreInc)
                 || VN_IS(nodep, PreDec))) {
            iterateChildren(nodep);
            return;
        }
        nodep->v3error(
            "Pre/post increment/decrement operator not allowed in a wait statement condition "
            "(IEEE 1800-2023 11.3.6)\n"
            << nodep->warnMore()
            << "... Suggest move the increment or decrement out of the wait condition");
        nodep->replaceWith(new AstConst{nodep->fileline(), AstConst::BitFalse{}});
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // Return what of a nested program is unsupported, or nullptr if supported
    static const char* nestedProgramUnsupported(const AstModule* progp) {
        UASSERT_OBJ(progp->isProgram(), progp, "Only a program nests in a module or interface");
        const char* unsupportedp = progp->hasParameterList() ? "parameter ports" : nullptr;
        for (const AstNode* const itemp : progp->stmtspList()) {
            const AstPragma* const pragp = VN_CAST(itemp, Pragma);
            if (VN_IS(itemp, Port)) {
                unsupportedp = "ports";
            } else if (pragp && pragp->isTimescale()) {
                unsupportedp = "its own timeunit or timeprecision";
            }
        }
        return unsupportedp;
    }
    void replaceNestedProgram(AstModule* progp) {
        // A program nested in a module or interface without ports is implicitly instantiated
        // once with its declaration name (IEEE 1800-2023 24.3), so is a named generate block
        AstGenBlock* const blockp
            = new AstGenBlock{progp->fileline(), progp->name(), nullptr, false};
        blockp->program(true);
        if (progp->stmtsp()) blockp->addItemsp(progp->stmtsp()->unlinkFrBackWithNext());
        progp->replaceWith(blockp);
        VL_DO_DANGLING(pushDeletep(progp), progp);
    }
    void visit(AstNodeModule* nodep) override {
        AstModule* const modp = VN_CAST(nodep, Module);
        if (m_modp && modp) {
            if (const char* const unsupportedp = nestedProgramUnsupported(modp)) {
                modp->v3warn(E_UNSUPPORTED, "Unsupported: program with "
                                                << unsupportedp << " nested in "
                                                << m_modp->verilogKwd() << " "
                                                << m_modp->prettyNameQ() << ".");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            m_nestedProgramps.push_back(modp);
        }
        ++m_statModules;
        if (VN_IS(nodep, Class) && VN_CAST(nodep, Class)->isInterfaceClass()
            && VN_IS(m_modp, Class) && VN_CAST(m_modp, Class)->isInterfaceClass()) {
            nodep->v3error("Interface class shall not be nested within another interface class."
                           " (IEEE 1800-2023 8.26)");
        }

        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        VL_RESTORER(m_modp);
        VL_RESTORER(m_inInterface);
        VL_RESTORER(m_anonUdpId);
        VL_RESTORER(m_genblkAbove);
        VL_RESTORER(m_genblkNum);
        VL_RESTORER(m_beginDepth);
        VL_RESTORER(m_lifetime);
        VL_RESTORER_COPY(m_programName);
        VL_RESTORER_CLEAR(m_nestedProgramps);
        VL_RESTORER_CLEAR(m_missingCellps);
        VL_RESTORER(m_lifetimeAllowed);
        VL_RESTORER(m_moduleWithGenericIface);
        VL_RESTORER(m_randSequenceNum);
        VL_RESTORER(m_valueModp);
        VL_RESTORER_CLEAR(m_implTypedef);

        // Module: Create sim table for entire module and iterate
        cleanFileline(nodep);
        // Classes inherit from upper package
        if (m_modp && nodep->timeunit().isNone()) nodep->timeunit(m_modp->timeunit());
        m_modp = nodep;
        if (VN_IS(nodep, Iface)) m_inInterface = true;  // Start or stay within interface
        m_anonUdpId = 0;
        m_genblkAbove = 0;
        m_genblkNum = 0;
        m_beginDepth = 0;
        m_valueModp = nodep;
        m_lifetime = nodep->lifetime().makeImplicit();
        m_programName = modp && modp->isProgram() ? modp->name() : "";
        m_lifetimeAllowed = VN_IS(nodep, Class);
        m_moduleWithGenericIface = false;
        m_randSequenceNum = 0;

        if (m_lifetime.isNone()) {
            m_lifetime
                = VN_IS(nodep, Class) ? VLifetime::AUTOMATIC_IMPLICIT : VLifetime::STATIC_IMPLICIT;
        }
        if (nodep->name() == "TOP") {
            // May mess up scope resolution and cause infinite loop
            nodep->v3warn(E_UNSUPPORTED, "Module cannot be named 'TOP' as conflicts with "
                                         "Verilator top-level internals");
        }

        VL_RESTORER_COPY(m_portDups);
        collectPorts(nodep->stmtsp());
        VL_RESTORER_CLEAR(m_genblkDeclNames);
        collectGenblkDeclNames(nodep->stmtsp());

        iterateChildren(nodep);
        if (modp) modp->hasGenericIface(m_moduleWithGenericIface);
        checkNestedProgramInstances();
        for (AstModule* const progp : m_nestedProgramps) replaceNestedProgram(progp);
    }
    void checkNestedProgramInstances() {
        if (m_missingCellps.empty() || m_nestedProgramps.empty()) return;
        std::unordered_map<std::string, const AstModule*> progps;
        for (const AstModule* const progp : m_nestedProgramps) {
            progps.emplace(progp->name(), progp);
        }
        for (AstCell* const cellp : m_missingCellps) {
            const auto it = progps.find(cellp->modName());
            if (it == progps.end()) continue;
            cellp->v3warn(E_UNSUPPORTED, "Unsupported: instance of program "
                                             << it->second->prettyNameQ() << " nested in "
                                             << m_modp->verilogKwd() << " "
                                             << m_modp->prettyNameQ()
                                             << ", which is instantiated implicitly"
                                                " (IEEE 1800-2023 24.3).");
            VL_DO_DANGLING(pushDeletep(cellp->unlinkFrBack()), cellp);
        }
    }
    void visitIterateNoValueMod(AstNode* nodep) {
        // Iterate a node which any Var within shouldn't create an InitialAutomatic procedure
        cleanFileline(nodep);
        VL_RESTORER(m_valueModp);
        m_valueModp = nullptr;
        iterateChildren(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        AstInitial* const initialp = VN_CAST(nodep, Initial);
        if (initialp && initialp->fromSource()) initialp->programName(m_programName);
        VL_RESTORER(m_lifetimeAllowed);
        m_lifetimeAllowed = true;
        VL_RESTORER(m_procedurep);
        m_procedurep = nodep;
        visitIterateNoValueMod(nodep);
    }
    void visit(AstInitial* nodep) override {
        const AstModule* const modp = VN_CAST(m_modp, Module);
        nodep->inReactive(modp && modp->isProgram());
        visit(static_cast<AstNodeProcedure*>(nodep));
    }
    void visit(AstCover* nodep) override { visitIterateNoValueMod(nodep); }
    void visit(AstRestrict* nodep) override { visitIterateNoValueMod(nodep); }
    void visit(AstPropSpec* nodep) override {
        cleanFileline(nodep);
        AstSClocked* const clockedp = VN_CAST(nodep->propp(), SClocked);
        if (clockedp && !nodep->sensesp()) {
            nodep->addSensesp(clockedp->sensesp()->unlinkFrBackWithNext());
            clockedp->replaceWith(clockedp->exprp()->unlinkFrBack());
            VL_DO_DANGLING(pushDeletep(clockedp), clockedp);
        }
        iterateChildren(nodep);
    }

    void visit(AstGenBlock* nodep) override {
        V3Control::applyCoverageBlock(m_modp, nodep);
        cleanFileline(nodep);
        VL_RESTORER(m_implAbovep);
        if (!nodep->genforp()) m_implAbovep = nodep;  // Else see visit(AstGenFor*)
        VL_RESTORER(m_beginDepth);
        ++m_beginDepth;
        // It's not FOR(BEGIN(...)) but we earlier changed it to BEGIN(FOR(...))
        if (AstGenFor* const forp = nodep->genforp()) {
            ++m_genblkNum;
            // Each generate block of the loop has an implicit localparam with the name and type
            // of the loop index (IEEE 1800-2023 27.4), V3UnrollGen gives it the index value
            const AstNode* const indexp = VN_AS(forp->initsp(), Assign)->lhsp();
            FileLine* const flp = new FileLine{indexp->fileline()};
            flp->warnOff(V3ErrorCode::NEWERSTD, true);  // No value until unrolled
            flp->warnOff(V3ErrorCode::UNUSEDPARAM, true);
            AstVar* const paramp
                = new AstVar{flp, VVarType::LPARAM, indexp->name(), VFlagChildDType{},
                             new AstBasicDType{flp, VBasicDTypeKwd::INTEGER}};
            paramp->declTyped(true);
            forp->prependItemsp(paramp);
        }
        if (implicitlyNamed(nodep) && nodep->name() == "") {
            const string num = cvtToStr(nodep->genforp() ? m_genblkNum : m_genblkAbove);
            // A generate block even without begin-end, so a hierarchy level (IEEE 1800-2023 27.5)
            if (!nodep->genforp()) nodep->implied(false);
            // IEEE 1800-2023 27.6: Add leading zeros until no conflict with a declared name
            string zeros;
            while (m_genblkDeclNames.count("genblk" + zeros + num)) zeros += '0';
            nodep->name("genblk" + zeros + num);
            if (nodep->itemsp()) {
                nodep->v3warn(GENUNNAMED,
                              "Unnamed generate block "
                                  << nodep->prettyNameQ() << " (IEEE 1800-2023 27.6)\n"
                                  << nodep->warnMore()
                                  << "... Suggest assign a label with 'begin : gen_<label_name>'");
            }
        }

        if (nodep->name() != "") {
            VL_RESTORER(m_genblkAbove);
            VL_RESTORER(m_genblkNum);
            VL_RESTORER_CLEAR(m_genblkDeclNames);
            m_genblkAbove = 0;
            m_genblkNum = 0;
            collectGenblkDeclNames(nodep->itemsp());
            if (nodep->genforp()) collectGenblkDeclNames(nodep->genforp()->itemsp());
            iterateChildren(nodep);
        } else {
            iterateChildren(nodep);
        }
    }
    void visit(AstGenFor* nodep) override {
        cleanFileline(nodep);
        // The loop control is evaluated outside of the generate blocks the loop creates
        iterateAndNextNull(nodep->initsp());
        iterateAndNextNull(nodep->condp());
        iterateAndNextNull(nodep->incsp());
        // Types in the body may depend on the loop index, so are needed in each iteration
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        iterateAndNextNull(nodep->itemsp());
    }
    void visit(AstGenCase* nodep) override {
        ++m_genblkNum;
        cleanFileline(nodep);
        VL_RESTORER(m_genblkAbove);
        VL_RESTORER(m_genblkNum);
        m_genblkAbove = m_genblkNum;
        m_genblkNum = 0;
        iterateChildren(nodep);
    }
    void visit(AstGenIf* nodep) override {
        cleanFileline(nodep);
        checkIndent(nodep, nodep->elsesp() ? nodep->elsesp() : nodep->thensp());
        const bool nestedIf = (VN_IS(nodep->backp(), GenBlock)
                               && nestedIfBegin(VN_CAST(nodep->backp(), GenBlock)));
        if (nestedIf) {
            iterateChildren(nodep);
        } else {
            ++m_genblkNum;
            VL_RESTORER(m_genblkAbove);
            VL_RESTORER(m_genblkNum);
            m_genblkAbove = m_genblkNum;
            m_genblkNum = 0;
            iterateChildren(nodep);
        }
    }
    void visit(AstCell* nodep) override {
        if (VN_IS(nodep->modp(), NotFoundModule)) m_missingCellps.push_back(nodep);
        if (nodep->origName().empty()) {
            if (!VN_IS(nodep->modp(), Primitive)) {  // Module/Program/Iface
                nodep->modNameFileline()->v3error("Instance of " << nodep->modp()->verilogKwd()
                                                                 << " must be named");
            }
            // UDPs can have empty instance names. Assigning unique names for them to prevent any
            // conflicts
            const string newName = "$unnamedudp" + cvtToStr(++m_anonUdpId);
            nodep->name(newName);
            nodep->origName(newName);
        }
        iterateChildren(nodep);
    }
    void visit(AstRSProd* nodep) override {
        VL_RESTORER(m_rsProdp);
        m_rsProdp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeBlock* nodep) override {
        VL_RESTORER(m_implAbovep);
        m_implAbovep = nodep;
        VL_RESTORER(m_blockAddAutomaticStmtp);
        m_blockAddAutomaticStmtp = nullptr;
        VL_RESTORER(m_blockAddStaticStmtp);
        m_blockAddStaticStmtp = nullptr;
        {
            VL_RESTORER(m_blockp);
            m_blockp = nodep;
            iterateAndNextNull(nodep->declsp());
        }

        if (AstBegin* const beginp = VN_CAST(nodep, Begin)) {
            V3Control::applyCoverageBlock(m_modp, beginp);
        }
        cleanFileline(nodep);
        iterateAndNextNull(nodep->stmtsp());
        if (AstFork* const forkp = VN_CAST(nodep, Fork)) iterateAndNextNull(forkp->forksp());
        // Add statements created by AstVar vistor; can't do as-go because iteration
        // would then get confused, additionally we did already iterate the contents
        nodep->prependStmtsp(getBlockAdds());
    }
    void visit(AstCase* nodep) override {
        V3Control::applyCase(nodep);
        // Check for unsupported case matches (for tagged union)
        if (nodep->caseMatches()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: case matches (for tagged union)");
        }
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstCaseItem* nodep) override {
        // Move default caseItems to the bottom of the list
        // That saves us from having to search each case list twice, for non-defaults and defaults
        iterateChildren(nodep);
        if (!nodep->user2() && nodep->isDefault() && nodep->nextp()) {
            nodep->user2(true);
            AstNode* const nextp = nodep->nextp();
            nodep->unlinkFrBack();
            nextp->addNext(nodep);
        }
    }
    void visit(AstDot* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        const AstParseRef* const lhsRefp = VN_CAST(nodep->lhsp(), ParseRef);
        if (lhsRefp && lhsRefp->isSuper() && VN_IS(nodep->rhsp(), New)) {
            if (!m_ftaskp || m_ftaskp->name() != "new") {
                nodep->rhsp()->v3error(
                    "'super.new' only allowed in a class constructor (IEEE 1800-2023 8.15)");
                return;
            }
            // Look for other statements until hit function start
            AstNode* scanp = nodep;
            // Skip over the New's statement
            for (; scanp && !VN_IS(scanp, StmtExpr); scanp = scanp->backp()) {}
            if (VN_IS(scanp, StmtExpr)) {  // Ignore warning if something not understood
                scanp = scanp->backp();
                for (; scanp; scanp = scanp->backp()) {
                    if (VN_IS(scanp, NodeStmt) || VN_IS(scanp, NodeModule)
                        || VN_IS(scanp, NodeFTask))
                        break;
                }
                if (!VN_IS(scanp, NodeFTask)) {
                    nodep->rhsp()->v3error(
                        "'super.new' not first statement in new function (IEEE 1800-2023 8.15)\n"
                        << nodep->rhsp()->warnContextPrimary() << scanp->warnOther()
                        << "... Location of earlier statement\n"
                        << scanp->warnContextSecondary());
                }
            }
        }
    }
    void visit(AstIf* nodep) override {
        cleanFileline(nodep);
        checkIndent(nodep, nodep->elsesp() ? nodep->elsesp() : nodep->thensp());
        iterateChildren(nodep);
    }
    void visit(AstPrintTimeScale* nodep) override {
        // Inlining may change hierarchy, so just save timescale where needed
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->name(m_modp->name());
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstRandSequence* nodep) override {
        cleanFileline(nodep);
        nodep->name("__Vrs" + std::to_string(m_randSequenceNum++));
        iterateChildren(nodep);
    }
    void visit(AstSFormatF* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstFScanF* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstSScanF* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstTime* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstTimeD* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstTimeImport* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstTimeUnit* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        nodep->timeunit(m_modp->timeunit());
    }
    void visit(AstEventControl* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        AstAlways* const alwaysp = VN_CAST(nodep->backp(), Always);
        if (alwaysp
            && (alwaysp->keyword() == VAlwaysKwd::ALWAYS_COMB
                || alwaysp->keyword() == VAlwaysKwd::ALWAYS_LATCH)) {
            const bool isLatch = alwaysp->keyword() == VAlwaysKwd::ALWAYS_LATCH;
            alwaysp->v3error("Event control statements not legal under "
                             << alwaysp->keyword().ascii() << " (IEEE 1800-2023 "
                             << (isLatch ? "9.2.2.3" : "9.2.2.2.2") << ")\n"
                             << alwaysp->warnMore() << "... Suggest use a normal 'always'");
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        } else if (alwaysp && !alwaysp->sentreep()) {
            // If the event control is at the top, move the sentree to the always
            if (AstSenTree* const sentreep = nodep->sentreep()) {
                sentreep->unlinkFrBackWithNext();
                alwaysp->sentreep(sentreep);
            }
            if (nodep->stmtsp()) alwaysp->addStmtsp(nodep->stmtsp()->unlinkFrBackWithNext());
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
        }
    }
    void visit(AstClocking* nodep) override {
        cleanFileline(nodep);
        VL_RESTORER(m_defaultInSkewp);
        VL_RESTORER(m_defaultOutSkewp);
        // Find default input and output skews
        for (AstNode* const itemp : nodep->itemspList()) {
            if (AstClockingItem* citemp = VN_CAST(itemp, ClockingItem)) {
                if (citemp->exprp() || citemp->assignp()) continue;
                if (citemp->skewp()) {
                    if (citemp->direction() == VDirection::INPUT) {
                        // Disallow default redefinition; note some simulators allow this
                        if (m_defaultInSkewp) {
                            citemp->skewp()->v3error("Multiple default input skews not allowed");
                        }
                        m_defaultInSkewp = citemp->skewp();
                    } else if (citemp->direction() == VDirection::OUTPUT) {
                        // Disallow default redefinition; note some simulators allow this
                        if (m_defaultOutSkewp) {
                            citemp->skewp()->v3error("Multiple default output skews not allowed");
                        }
                        m_defaultOutSkewp = citemp->skewp();
                    } else {
                        citemp->v3fatalSrc("Incorrect direction");
                    }
                }
                VL_DO_DANGLING2(pushDeletep(citemp->unlinkFrBack()), citemp, itemp);
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstClockingItem* nodep) override {
        cleanFileline(nodep);
        if (nodep->direction() == VDirection::OUTPUT) {
            if (!nodep->skewp()) {
                if (m_defaultOutSkewp) {
                    nodep->skewp(m_defaultOutSkewp->cloneTree(false));
                } else {
                    // Default is 0 (IEEE 1800-2023 14.3)
                    nodep->skewp(new AstConst{nodep->fileline(), 0});
                }
            }
        } else if (nodep->direction() == VDirection::INPUT) {
            if (!nodep->skewp()) {
                if (m_defaultInSkewp) {
                    nodep->skewp(m_defaultInSkewp->cloneTree(false));
                } else {
                    // Default is 1step (IEEE 1800-2023 14.3)
                    nodep->skewp(new AstConst{nodep->fileline(), AstConst::OneStep{}});
                }
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstPackageImport* nodep) override {
        cleanFileline(nodep);
        if (m_modp && !m_ftaskp && VN_IS(m_modp, Class)) {
            nodep->v3error("Import statement directly within a class scope is illegal");
        }
        iterateChildren(nodep);
    }

    // Tagged union features - flag as unsupported early
    void visit(AstTaggedExpr* nodep) override {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: tagged union");
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstTaggedPattern* nodep) override {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: tagged pattern");
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstPatternVar* nodep) override {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: pattern variable");
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstPatternStar* nodep) override {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: pattern wildcard");
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstMatches* nodep) override {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: matches operator");
        cleanFileline(nodep);
        iterateChildren(nodep);
    }
    void visit(AstBasicDType* nodep) override {
        // Check for void type used in tagged unions
        if (nodep->keyword() == VBasicDTypeKwd::CVOID) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: void (for tagged unions)");
        }
        warnPackedSize(nodep->rangep());
        cleanFileline(nodep);
        iterateChildren(nodep);
    }

    // Add to funcp, for each arg in argsp, a parameter plus a "this.<member> = <param>"
    // assignment before its statements.  The parameter is a clone of the covergroup member and
    // so shares its name; 'this.' on the LHS targets the member, otherwise the same-named local
    // parameter shadows it and the assignment self-assigns the parameter, leaving the member
    // unwritten.
    static void addArgMemberCopies(AstFunc* funcp, AstNode* argsp, bool readOnlyRefs) {
        AstNodeStmt* copiesp = nullptr;
        for (AstNode* const argp : VNList<AstNode>{argsp}) {
            AstVar* const origVarp = VN_AS(argp, Var);
            AstVar* const paramp = origVarp->cloneTree(false);
            FileLine* const fl = new FileLine{paramp->fileline()};
            fl->warnOff(V3ErrorCode::VARHIDDEN, true);
            paramp->fileline(fl);
            paramp->funcLocal(true);
            paramp->direction(origVarp->direction());
            if (readOnlyRefs && origVarp->isRef()) paramp->direction(VDirection::CONSTREF);
            funcp->addDeclsp(paramp);
            AstNodeExpr* const lhsp = new AstDot{
                origVarp->fileline(), false, AstParseRef::newThis(origVarp->fileline()),
                new AstParseRef{origVarp->fileline(), origVarp->name()}};
            AstNodeExpr* const rhsp = new AstParseRef{paramp->fileline(), paramp->name()};
            copiesp = AstNode::addNext(copiesp, new AstAssign{origVarp->fileline(), lhsp, rhsp});
        }
        funcp->prependStmtsp(copiesp);
    }

    // Create boilerplate covergroup methods on the given AstClass.
    // argsp/sampleArgsp are the raw arg lists still owned by the caller; they are iterated
    // (cloned) but not deleted here.
    static void createCovergroupMethods(AstClass* nodep, AstFunc* newFuncp, AstNode* argsp,
                                        AstNode* sampleArgsp) {
        // Hidden static to take unspecified reference argument results
        AstVar* const defaultVarp
            = new AstVar{nodep->fileline(), VVarType::MEMBER, "__Vint", nodep->findIntDType()};
        defaultVarp->lifetime(VLifetime::STATIC_EXPLICIT);
        nodep->addMembersp(defaultVarp);

        // Handle constructor arguments - add function parameters and assignments
        if (argsp) {
            UASSERT_OBJ(newFuncp, nodep,
                        "Covergroup class must have a 'new' constructor function");
            // The arg assignments run before the coverage body
            addArgMemberCopies(newFuncp, argsp, true);
        }

        // IEEE: option / type_option members allow external access (cg_inst.option.X)
        // and require std:: types; std:: is kept because importIfInStd() is called
        // at parse time for every covergroup declaration.
        {
            AstVar* const varp
                = new AstVar{nodep->fileline(), VVarType::MEMBER, "option", VFlagChildDType{},
                             new AstRefDType{nodep->fileline(), "vl_covergroup_options_t",
                                             new AstClassOrPackageRef{nodep->fileline(), "std",
                                                                      nullptr, nullptr},
                                             nullptr}};
            nodep->addMembersp(varp);
        }
        {
            // IEEE 1800-2023 19.10: type_option is a static member, shared by all instances
            AstVar* const varp
                = new AstVar{nodep->fileline(), VVarType::MEMBER, "type_option", VFlagChildDType{},
                             new AstRefDType{nodep->fileline(), "vl_covergroup_type_options_t",
                                             new AstClassOrPackageRef{nodep->fileline(), "std",
                                                                      nullptr, nullptr},
                                             nullptr}};
            varp->lifetime(VLifetime::STATIC_EXPLICIT);
            nodep->addMembersp(varp);
        }

        // IEEE: function void sample([arguments])
        {
            AstFunc* const funcp = new AstFunc{nodep->fileline(), "sample"};
            addArgMemberCopies(funcp, sampleArgsp, false);
            funcp->classMethod(true);
            funcp->keepAlive(true);  // TODO create AstFuncRef and hold until findMethod("sample")
            nodep->addMembersp(funcp);
        }

        // IEEE: function void start(), void stop()
        for (const string& name : {"start"s, "stop"s}) {
            AstFunc* const funcp = new AstFunc{nodep->fileline(), name};
            funcp->classMethod(true);
            nodep->addMembersp(funcp);
        }

        // IEEE: static function real get_coverage(optional ref int, optional ref int)
        // IEEE: function real get_inst_coverage(optional ref int, optional ref int)
        for (const string& name : {"get_coverage"s, "get_inst_coverage"s}) {
            AstFunc* const funcp = new AstFunc{nodep->fileline(), name, nodep->findDoubleDType()};
            funcp->fileline()->warnOff(V3ErrorCode::NORETURN, true);
            funcp->isStatic(name == "get_coverage");
            funcp->classMethod(true);
            nodep->addMembersp(funcp);
            for (const string& varname : {"covered_bins"s, "total_bins"s}) {
                AstVar* const varp = new AstVar{nodep->fileline(), VVarType::MEMBER, varname,
                                                nodep->findIntDType()};
                varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                varp->funcLocal(true);
                varp->direction(VDirection::REF);
                varp->valuep(new AstVarRef{nodep->fileline(), defaultVarp, VAccess::READ});
                funcp->addDeclsp(varp);
            }
        }

        // IEEE: function void set_inst_name(string)
        {
            AstFunc* const funcp = new AstFunc{nodep->fileline(), "set_inst_name"};
            funcp->classMethod(true);
            nodep->addMembersp(funcp);
            AstVar* const varp = new AstVar{nodep->fileline(), VVarType::MEMBER, "name",
                                            nodep->findStringDType()};
            varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
            varp->funcLocal(true);
            varp->direction(VDirection::INPUT);
            funcp->addDeclsp(varp);
        }
    }

    bool dropDeprecatedCoverageOption(AstCgOptionAssign* const nodep) {
        if (!(nodep->optType() == VCoverOptionType::CROSS_AUTO_BIN_MAX)) return false;
        cleanFileline(nodep);
        nodep->v3warn(NONSTD, "Coverage option 'option."
                                  << nodep->optType().ascii()
                                  << "' is deprecated and ignored; it was removed from the "
                                     "IEEE LRM because it was poorly defined.");
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        return true;
    }

    void visit(AstCgOptionAssign* nodep) override {
        if (dropDeprecatedCoverageOption(nodep)) return;
        cleanFileline(nodep);
        iterateChildren(nodep);
    }

    void visit(AstCovergroup* nodep) override {
        // AstCovergroup can only appear inside a module/class/package; never at root level.
        UASSERT_OBJ(m_modp, nodep, "AstCovergroup not under module");
        // If we're already inside a covergroup class, this is the sentinel AstCovergroup
        // node carrying the clocking event for V3Covergroup - don't re-transform it.
        if (VN_IS(m_modp, Class) && VN_AS(m_modp, Class)->isCovergroup()) return;

        // Transform raw parse-time AstCovergroup into a fully-formed AstClass
        cleanFileline(nodep);
        // Embedded, so of an anonymous type, the instance variable having the covergroup's name
        if (VN_IS(m_modp, Class)) nodep->name(AstClass::embeddedCovergroupTypeName(nodep->name()));

        const string libname = m_modp->libname();
        AstClass* const cgClassp = new AstClass{nodep->fileline(), nodep->name(), libname};
        cgClassp->fileline()->warnOff(V3ErrorCode::UNUSEDSIGNAL, true);
        cgClassp->fileline()->warnOff(V3ErrorCode::UNDRIVEN, true);
        cgClassp->isCovergroup(true);
        cgClassp->covergroupEnclosingClassp(VN_CAST(m_modp, Class));
        v3Global.useCovergroup(true);

        // Clocking event: unlink before deleteTree, attach as AstCovergroup child on class
        if (AstSenTree* const eventp = nodep->eventp()) {
            eventp->unlinkFrBack();
            AstCovergroup* const cgNodep = new AstCovergroup{
                nodep->fileline(), nodep->name(), nullptr, nullptr, nullptr, eventp};
            cgClassp->addMembersp(cgNodep);
        }

        // Convert constructor args to member variables
        for (AstNode* const argp : nodep->argspList()) {
            AstVar* const origVarp = VN_AS(argp, Var);
            if (origVarp->direction() == VDirection::OUTPUT
                || origVarp->direction() == VDirection::INOUT) {
                origVarp->v3error("Covergroup formal arguments cannot be output or inout"
                                  " (IEEE 1800-2023 19.3)");
                origVarp->direction(VDirection::INPUT);
            }
            if ((origVarp->isRef() || origVarp->isConstRef()) && origVarp->valuep()) {
                origVarp->v3warn(E_UNSUPPORTED,
                                 "Unsupported: default value on ref or const ref covergroup "
                                 "formal argument");
            }
            AstVar* const memberp = origVarp->cloneTree(false);
            memberp->varType(VVarType::MEMBER);
            memberp->funcLocal(false);
            memberp->direction(VDirection::NONE);
            if (origVarp->isRef() || origVarp->isConstRef()) memberp->noReset(true);
            cgClassp->addMembersp(memberp);
        }

        // Convert sample args to member variables
        for (AstNode* const argp : nodep->sampleArgspList()) {
            AstVar* const origVarp = VN_AS(argp, Var);
            if (!origVarp->isInput()) {
                origVarp->v3error("Covergroup sample formal argument must have input direction "
                                  "(IEEE 1800-2023 19.8.1).");
                origVarp->direction(VDirection::INPUT);
            }
            AstVar* const memberp = origVarp->cloneTree(false);
            memberp->varType(VVarType::MEMBER);
            memberp->funcLocal(false);
            memberp->direction(VDirection::NONE);
            cgClassp->addMembersp(memberp);
        }

        // Create the constructor
        AstFunc* const newFuncp = new AstFunc{nodep->fileline(), "new"};
        newFuncp->fileline()->warnOff(V3ErrorCode::NORETURN, true);
        newFuncp->classMethod(true);
        newFuncp->isConstructor(true);
        newFuncp->dtypep(cgClassp->dtypep());
        cgClassp->addMembersp(newFuncp);

        // Add all boilerplate covergroup methods (reads argsp/sampleArgsp from nodep)
        createCovergroupMethods(cgClassp, newFuncp, nodep->argsp(), nodep->sampleArgsp());

        // Detach membersp (coverage body) and use as declarations of the constructor, after its
        // arguments
        if (AstNode* const bodyp = nodep->membersp()) {
            bodyp->unlinkFrBackWithNext();
            newFuncp->addDeclsp(bodyp);
        }

        // Replace AstCovergroup with AstClass and process the new class normally.
        // Reset the unnamed-coverpoint counter so synthesized names are stable and
        // independent of unrelated covergroups elsewhere in the file.
        VL_RESTORER(m_coverpointNum);
        VL_RESTORER_CLEAR(m_coverpoints);
        m_coverpointNum = 0;
        for (const AstNode* const declp : newFuncp->declspList()) {
            if (const AstCoverpoint* const pointp = VN_CAST(declp, Coverpoint)) {
                m_coverpoints.emplace(coverpointName(pointp), pointp);
            }
        }
        nodep->replaceWith(cgClassp);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
        iterate(cgClassp);
    }

    // The name of a coverpoint, before visit(AstCoverpoint) names an unlabeled one: its label,
    // else that of its single variable (IEEE 1800-2023 19.5), else empty
    static string coverpointName(const AstCoverpoint* nodep) {
        if (!nodep->name().empty()) return nodep->name();
        // A single-identifier coverpoint expression is the only form that parses to an
        // AstParseRef with a usable name here; a dotted/scoped/select/concatenation/call
        // expression is either a different node (so the cast yields null) or a name-less
        // AstParseRef (e.g. a member-select).
        const AstParseRef* const refp = VN_CAST(nodep->exprp(), ParseRef);
        return refp ? refp->name() : "";
    }

    AstVar* createCoverItemOption(AstNodeFuncCovItem* itemp, const string& typeName) {
        AstClass* const cgClassp = VN_AS(m_modp, Class);
        AstVar* const optionp = new AstVar{
            cgClassp->fileline(), VVarType::MEMBER, "__Vcg_" + itemp->name() + "__option",
            VFlagChildDType{},
            new AstRefDType{itemp->fileline(), typeName,
                            new AstClassOrPackageRef{itemp->fileline(), "std", nullptr, nullptr},
                            nullptr}};
        optionp->isInternal(true);
        cgClassp->addMembersp(optionp);
        itemp->optionVarp(optionp);
        return optionp;
    }

    // The coverpoint of the current covergroup a cross item names, or null
    const AstCoverpoint* findCoverpoint(const AstCoverpointRef* refp) const {
        if (refp->exprp()) return nullptr;  // A hierarchical reference, unsupported
        const auto it = m_coverpoints.find(refp->name());
        return it == m_coverpoints.end() ? nullptr : it->second;
    }

    void visit(AstCoverpoint* nodep) override {
        cleanFileline(nodep);
        // Give every coverpoint a guaranteed-unique, deterministic name so all downstream
        // consumers (generated bin-variable names, the cross coverpoint map, hierarchical
        // report names) see a consistent identifier.  Unlabeled coverpoints arrive from the
        // grammar with an empty name; left empty, two of them in one covergroup collide on
        // the generated "__Vcov__<bin>" variable name (e.g. duplicate "__Vcov__auto_0").
        if (nodep->name().empty()) {
            // Compound expression (member/part select, concatenation, ...): synthesize
            // a unique name.  Leading "__V" keeps it out of the user namespace.
            const string name = coverpointName(nodep);
            nodep->name(name.empty() ? "__Vcoverpoint" + cvtToStr(m_coverpointNum++) : name);
        }
        createCoverItemOption(nodep, "vl_coverpoint_options_t");
        // Re-sort the parse-time mixed bins list (AstCoverBin + AstCgOptionAssign)
        // into the typed binsp and optionsp slots.  The grammar attaches both node types
        // to binsp (op2) as a raw List[AstNode]; now that they are properly parented we
        // can iterate and split them without any temporary-parent tricks.
        for (AstNode* const itemp : nodep->binspList()) {
            if (AstCgOptionAssign* const optp = VN_CAST(itemp, CgOptionAssign)) {
                if (dropDeprecatedCoverageOption(optp)) continue;
                optp->unlinkFrBack();
                if (optp->optType() == VCoverOptionType::AT_LEAST
                    || optp->optType() == VCoverOptionType::AUTO_BIN_MAX
                    || optp->optType() == VCoverOptionType::WEIGHT) {
                    nodep->addOptionsp(new AstCoverOption{optp->fileline(), optp->typeOption(),
                                                          optp->optType(),
                                                          optp->valuep()->cloneTree(false)});
                } else {
                    optp->v3warn(COVERIGN,
                                 "Ignoring unsupported coverage option: " + optp->prettyNameQ());
                }
                VL_DO_DANGLING(optp->deleteTree(), optp);
            }
        }
        VL_RESTORER(m_coverpointp);
        m_coverpointp = nodep;
        iterateChildren(nodep);
    }

    void visit(AstCoverBin* nodep) override {
        cleanFileline(nodep);
        // Outside a coverpoint, as of a bare '{ bins ... }' item, there is nothing to bin
        if (!m_coverpointp) {
            if (VN_IS(nodep->rangesp(), CoverWith)) {
                // A 'with' filter's candidates are of its coverpoint's type
                nodep->rangesp()->v3warn(COVERIGN, "Unsupported: 'with' in cover bin outside a "
                                                   "coverpoint; bin "
                                                       << nodep->prettyNameQ() << " ignored");
            }
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        iterateChildren(nodep);
    }

    void visit(AstCoverWith* nodep) override {
        cleanFileline(nodep);
        UASSERT_OBJ(m_coverpointp, nodep, "Bin 'with' filter outside a coverpoint");
        if (const AstCoverpointRef* const refp = VN_CAST(nodep->subp(), CoverpointRef)) {
            if (refp->name() != m_coverpointp->name()) {
                refp->v3error("A bin 'with' filter may name only its own coverpoint "
                              << m_coverpointp->prettyNameQ() << ", not " << refp->prettyNameQ()
                              << " (IEEE 1800-2023 19.5.1.1)");
            }
        }
        // The candidate value, of the coverpoint's type, which a filter need not read.  The
        // standard names it, so it hides another 'item' in the filter without a warning.
        FileLine* const fl = nodep->fileline();
        FileLine* const flNoWarn = new FileLine{fl};
        flNoWarn->modifyWarnOff(V3ErrorCode::UNUSEDSIGNAL, true);
        flNoWarn->modifyWarnOff(V3ErrorCode::VARHIDDEN, true);
        AstVar* const varp = new AstVar{flNoWarn, VVarType::VAR, "item", VFlagChildDType{},
                                        new AstRefDType{fl, AstRefDType::FlagTypeOfExpr{},
                                                        m_coverpointp->exprp()->cloneTree(false)}};
        varp->funcLocal(true);
        varp->noReset(true);
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        nodep->itemp(varp);
        iterateChildren(nodep);
    }

    void visit(AstCoverBinsof* nodep) override {
        cleanFileline(nodep);
        AstCoverpointRef* const refp = nodep->pointp();
        const AstParseRef* pointp = VN_CAST(refp->exprp(), ParseRef);
        const AstParseRef* binp = nullptr;
        const AstDot* const dotp = VN_CAST(refp->exprp(), Dot);
        if (dotp) {
            pointp = VN_CAST(dotp->lhsp(), ParseRef);
            binp = VN_CAST(dotp->rhsp(), ParseRef);
        }
        if (!pointp || (dotp && !binp)) {
            nodep->v3warn(COVERIGN, "Unsupported: 'binsof' in coverage select expression");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        // These names belong to the coverage namespace, not the sampled variables.
        if (binp) nodep->name(binp->name());
        refp->replaceWith(new AstCoverpointRef{pointp->fileline(), pointp->name()});
        VL_DO_DANGLING(pushDeletep(refp), refp);
        iterateChildren(nodep);
    }

    void visit(AstCoverCrossBin* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        if (!nodep->selectp()) {
            nodep->v3warn(COVERIGN, "Unsupported: explicit coverage cross bins");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        }
    }

    void visit(AstCoverCrossSelect* nodep) override {
        cleanFileline(nodep);
        iterateChildren(nodep);
        if (!nodep->lhsp()
            || !nodep->rhsp()) {  // Due to earlier Unsupported errors dropping only one operand
                                  // would silently change the selected set.
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        }
    }

    void visit(AstCoverCross* nodep) override {
        cleanFileline(nodep);
        createCoverItemOption(nodep, "vl_cross_options_t");
        // Move options out of the mixed parse-time body, leaving only cross bins.
        for (AstNode* const itemp : nodep->binspList()) {
            if (VN_IS(itemp, CoverCrossBin)) continue;
            AstCgOptionAssign* const optp = VN_AS(itemp, CgOptionAssign);
            if (dropDeprecatedCoverageOption(optp)) continue;
            itemp->unlinkFrBack();
            const VCoverOptionType optType = optp->optType();
            if (!(optType == VCoverOptionType::AT_LEAST || optType == VCoverOptionType::WEIGHT)) {
                optp->v3warn(COVERIGN,
                             "Ignoring unsupported coverage cross option: " + optp->prettyNameQ());
            }
            // Always preserve the option node so V3Coverage can track its source line
            // for coverage annotation, even when the option itself is unsupported.
            nodep->addOptionsp(new AstCoverOption{optp->fileline(), optp->typeOption(), optType,
                                                  optp->valuep()->cloneTree(false)});
            VL_DO_DANGLING(optp->deleteTree(), optp);
        }
        VL_RESTORER(m_crossp);
        m_crossp = nodep;
        iterateChildren(nodep);
    }

    void visit(AstCoverCrossWith* nodep) override {
        cleanFileline(nodep);
        UASSERT_OBJ(m_crossp, nodep, "Cross bin 'with' filter outside a cross");
        if (nodep->selectp()) {
            // The candidate value of each cross item, of its coverpoint's type (IEEE 1800-2023
            // 19.6.1.3).  The standard names them, so they hide others in the filter without a
            // warning.  A cross of an item that is not a coverpoint is unsupported (V3Covergroup).
            FileLine* const fl = nodep->fileline();
            FileLine* const flNoWarn = new FileLine{fl};
            flNoWarn->modifyWarnOff(V3ErrorCode::UNUSEDSIGNAL, true);
            flNoWarn->modifyWarnOff(V3ErrorCode::VARHIDDEN, true);
            std::set<string> names;
            for (const AstNode* const itemp : m_crossp->itemspList()) {
                const AstCoverpointRef* const refp = VN_AS(itemp, CoverpointRef);
                const AstCoverpoint* const pointp = findCoverpoint(refp);
                if (!pointp || !names.insert(refp->name()).second) continue;
                AstVar* const varp
                    = new AstVar{flNoWarn, VVarType::VAR, refp->name(), VFlagChildDType{},
                                 new AstRefDType{fl, AstRefDType::FlagTypeOfExpr{},
                                                 pointp->exprp()->cloneTree(false)}};
                varp->funcLocal(true);
                varp->noReset(true);
                varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                nodep->addVarsp(varp);
            }
        }
        iterateChildren(nodep);
        // A filter of an unsupported selection, which was dropped, is dropped in turn
        if (!nodep->selectp()) VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }

    void visit(AstSystemCSection* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process only once.
        cleanFileline(nodep);
        m_modp->addScSectionsp(nodep->unlinkFrBack());
    }

    void visit(AstNode* nodep) override {
        // Default: Just iterate
        cleanFileline(nodep);
        iterateChildren(nodep);
    }

public:
    // CONSTRUCTORS
    explicit LinkParseVisitor(AstNetlist* rootp) { iterate(rootp); }
    ~LinkParseVisitor() override {
        V3Stats::addStatSum(V3Stats::STAT_SOURCE_MODULES, m_statModules);
    }
};

//######################################################################
// Link class functions

void V3LinkParse::linkParse(AstNetlist* rootp) {
    UINFO(4, __FUNCTION__ << ": ");
    { LinkParseVisitor{rootp}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("linkparse", 0, dumpTreeEitherLevel() >= 6);
}
