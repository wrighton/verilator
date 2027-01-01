// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Emit C++ for tree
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

#ifndef VERILATOR_V3EMITCFUNC_H_
#define VERILATOR_V3EMITCFUNC_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3EmitCConstInit.h"
#include "V3Global.h"
#include "V3MemberMap.h"

#include <algorithm>
#include <map>
#include <unordered_map>
#include <unordered_set>
#include <vector>

// Number of VL_CONST_W_*X's in verilated.h (IE VL_CONST_W_8X is last)
constexpr int EMITC_NUM_CONSTW = 8;

//######################################################################
// Emit lazy forward declarations

class EmitCLazyDecls final : public VNVisitorConst {
    // NODE STATE/TYPES
    // None allowed to support threaded emitting

    // MEMBERS
    std::unordered_set<string> m_emittedManually;  // Set of names already declared manually.
    EmitCBaseVisitorConst& m_emitter;  // For access to file output
    bool m_needsBlankLine = false;  // Emit blank line if any declarations were emitted (cosmetic)
    std::set<AstNode*> m_emitted;  // -> in set. Already emitted decl for symbols.

    // METHODS
    bool declaredOnce(AstNode* nodep) { return m_emitted.insert(nodep).second; }

    void lazyDeclare(AstCFunc* funcp) {
        // Already declared in this compilation unit
        if (!declaredOnce(funcp)) return;
        // Check if this kind of function is lazily declared
        if (!(funcp->isMethod() && funcp->isLoose()) && !funcp->dpiImportPrototype()) return;
        // Already declared manually
        if (m_emittedManually.count(funcp->nameProtect())) return;
        // Needs lazy declaration, emit one
        m_emitter.emitCFuncDecl(funcp, EmitCParentModule::get(funcp), funcp->dpiImportPrototype());
        m_needsBlankLine = true;
    }

    void lazyDeclareConstPoolVar(AstVar* varp) {
        if (!declaredOnce(varp)) return;  // Already declared
        const string nameProtect = EmitCUtil::constPoolName(varp);
        m_emitter.putns(varp, "extern const ");
        m_emitter.puts(varp->dtypep()->cType(nameProtect, false, false));
        m_emitter.puts(";\n");
        m_needsBlankLine = true;
    }

    // VISITORS
    void visit(AstNodeCCall* nodep) override {
        lazyDeclare(nodep->funcp());
        iterateChildrenConst(nodep);
    }

    void visit(AstAddrOfCFunc* nodep) override {
        lazyDeclare(nodep->funcp());
        iterateChildrenConst(nodep);
    }
    void visit(AstNbaEnqueue* nodep) override {
        lazyDeclare(nodep->funcp());
        iterateChildrenConst(nodep);
    }

    void visit(AstVarRef* nodep) override {
        AstVar* const varp = nodep->varp();
        // Only constant pool symbols are lazy declared for now ...
        if (varp->constPoolEntry()) lazyDeclareConstPoolVar(varp);
    }

    void visit(AstExecGraph* nodep) override {
        if (!declaredOnce(nodep)) return;
        m_emitter.putns(nodep, "extern VlExecGraph " + EmitCUtil::execGraphName(nodep) + ";\n");
        m_needsBlankLine = true;
    }

    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    explicit EmitCLazyDecls(EmitCBaseVisitorConst& emitter)
        : m_emitter{emitter} {}
    void emit(AstNode* nodep) {
        m_needsBlankLine = false;
        iterateChildrenConst(nodep);
        if (m_needsBlankLine) m_emitter.puts("\n");
    }
    void emit(const string& prefix, const string& name, const string& suffix) {
        m_emittedManually.insert(name);
        m_emitter.ensureNewLine();
        m_emitter.puts(prefix);
        m_emitter.puts(name);
        m_emitter.puts(suffix);
        m_emitter.ensureNewLine();
    }
    void declared(AstCFunc* nodep) { m_emitted.insert(nodep); }
    void reset() { m_emitted.clear(); }
};

class VarResetCode;

// ######################################################################
//  Emit statements and expressions

class EmitCFunc VL_NOT_FINAL : public EmitCConstInit {
    VMemberMap m_memberMap;  // Map to find members of classes
    AstVarRef* m_wideTempRefp = nullptr;  // Variable that _WW macros should be setting
    std::unordered_map<AstJumpBlock*, size_t> m_labelNumbers;  // Label numbers for AstJumpBlocks
    bool m_createdScopeHash = false;  // Already created a scope hash
    bool m_xAssignDefault = false;  // Resetting the default of an associative array's elements
    bool m_resetNullsHandles = false;  // Resetting class handles to null
    // Pinned select warning at run time of a missing associative array element read as a copy,
    // while selecting the element it is selected from
    const AstNodeSel* m_refCopySelp = nullptr;

protected:
    VL_DEFINE_DEBUG_FUNCTIONS;

    EmitCLazyDecls m_lazyDecls{*this};  // Visitor for emitting lazy declarations
    bool m_useSelfForThis = false;  // Replace "this" with "vlSelf"
    bool m_inAwait = false;  // Under a co_await, whose call may read through references after
                             // other processes ran
    bool m_renewEvents = false;  // The reset emitted makes events new events
    bool m_usevlSelfRef = false;  // Use vlSelfRef reference instead of vlSelf pointer
    const AstNodeModule* m_modp = nullptr;  // Current module being emitted
    const AstCFunc* m_cfuncp = nullptr;  // Current function being emitted
    bool m_instantiatesOwnProcess = false;  // Statement that instantiates its own process
    // Current class's ClassPackage (or the class itself if it has none), or current ClassPackage
    const AstNodeModule* m_classOrPackagep = nullptr;
    string m_classOrPackageHash;  // Hash of class or package name

    bool constructorNeedsProcess(const AstClass* const classp) {
        const AstNode* const newp = m_memberMap.findMember(classp, "new");
        if (!newp) return false;
        const AstCFunc* const ctorp = VN_CAST(newp, CFunc);
        if (!ctorp) return false;
        UASSERT_OBJ(ctorp->isConstructor(), ctorp, "`new` is not a constructor!");
        return ctorp->needsVlProcess();
    }

    bool constructorNeedsProcess(const AstNodeDType* const dtypep) {
        if (const AstClassRefDType* const crefdtypep = VN_CAST(dtypep, ClassRefDType))
            return constructorNeedsProcess(crefdtypep->classp());
        return false;
    }

    bool coverageUsesLocalCounter(AstNodeCoverDecl* const declp) const {
        // Only functions with an object receiver can address the module-local
        // coverage array. Static/package/class helper functions still use the
        // symbol-table array, as they may have vlSymsp but no vlSelf/this.
        // Also require the coverage declaration to belong to the current
        // module; cloned task bodies can increment declarations owned by a
        // different module, and those must keep using the global array.
        return m_cfuncp && !m_cfuncp->isStatic() && !VN_IS(m_modp, Class)
               && !VN_IS(m_modp, ClassPackage)
               && EmitCParentModule::get(declp->dataDeclThisp()) == m_modp;
    }
    int coverageBinNum(AstNodeCoverDecl* const declp, bool forceGlobal = false) const {
        return !forceGlobal && coverageUsesLocalCounter(declp)
                   ? declp->dataDeclThisp()->localBinNum()
                   : declp->dataDeclThisp()->binNum();
    }
    void putCoverageArray(AstNodeCoverDecl* const declp, bool forceGlobal = false) {
        if (!forceGlobal && coverageUsesLocalCounter(declp)) {
            // Keep counters on the module object when possible, so every
            // no-inline instance has storage available if coverage output is
            // later written with forcePerInstance.
            puts(m_cfuncp->isLoose() ? "vlSelf->__Vcoverage" : "this->__Vcoverage");
        } else {
            // Static/package/class helper functions do not have vlSelf, so
            // keep using the shared symbol-table coverage array there.
            puts("vlSymsp->__Vcoverage");
        }
    }
    void emitCoverOtherDeclInsert(AstCoverOtherDecl* nodep, bool forceGlobal = false) {
        putns(nodep, "vlSelf->__vlCoverInsert(");  // As Declared in emitCoverageDecl
        putCoverageArray(nodep, forceGlobal);
        puts(" + ");
        puts(cvtToStr(coverageBinNum(nodep, forceGlobal)));
        // first controls whether duplicate module instances are collapsed in
        // the default coverage view. The following flag says whether countp
        // points to an object-local counter; only those counters must be kept
        // real for later instances so forcePerInstance can split hierarchy.
        puts(", first");  // Enable, passed from __Vconfigure parameter
        puts(", ");
        puts(!forceGlobal && coverageUsesLocalCounter(nodep) ? "true" : "false");
        puts(", ");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(", ");
        puts(cvtToStr(nodep->offset() + nodep->fileline()->firstColumn()));
        puts(", ");
        putsQuoted(
            (!nodep->hier().empty() ? "." : "")
            + VIdProtect::protectWordsIf(AstNode::prettyName(nodep->hier()), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->page(), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->comment(), nodep->protect()));
        puts(", ");
        putsQuoted(nodep->linescov());
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->fsmVar(), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->fsmFrom(), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->fsmTo(), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->fsmTag(), nodep->protect()));
        puts(");\n");
    }
    void emitCoverToggleDeclInsert(AstCoverToggleDecl* nodep) {
        putns(nodep, "vlSelf->__vlCoverToggleInsert(");  // As Declared in emitCoverageDecl
        puts(cvtToStr(nodep->range().right()));
        puts(", ");
        puts(cvtToStr(nodep->range().left()));
        puts(", ");
        puts(cvtToStr(nodep->range().ranged()));
        puts(", ");
        putCoverageArray(nodep);
        puts(" + ");
        puts(cvtToStr(coverageBinNum(nodep)));
        // first controls whether duplicate module instances are collapsed in
        // the default coverage view. The following flag says whether countp
        // points to an object-local counter; only those counters must be kept
        // real for later instances so forcePerInstance can split hierarchy.
        puts(", first");  // Enable, passed from __Vconfigure parameter
        puts(", ");
        puts(coverageUsesLocalCounter(nodep) ? "true" : "false");
        puts(", ");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->firstColumn()));
        puts(", ");
        putsQuoted(
            (!nodep->hier().empty() ? "." : "")
            + VIdProtect::protectWordsIf(AstNode::prettyName(nodep->hier()), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->page(), nodep->protect()));
        puts(", ");
        putsQuoted(VIdProtect::protectWordsIf(nodep->comment(), nodep->protect()));
        puts(");\n");
    }

private:
    // Most terms of a trigger test ORed in one chain
    static constexpr size_t TRIGGER_CHAIN_MAX = 16;

    // Emit 'count' terms of a trigger test from 'begin', ORed as a balanced tree of short chains,
    // as the time and memory a C++ compiler takes grow with the square of the depth of a chain of
    // operators
    void emitTriggeredTerms(AstTriggered* nodep,
                            const std::vector<std::pair<uint32_t, uint64_t>>& terms, size_t begin,
                            size_t count) {
        if (count > TRIGGER_CHAIN_MAX) {
            // Each half has more than one term
            const size_t half = count / 2;
            puts("(");
            emitTriggeredTerms(nodep, terms, begin, half);
            puts(")\n| (");
            emitTriggeredTerms(nodep, terms, begin + half, count - half);
            puts(")");
            return;
        }
        for (size_t i = begin; i < begin + count; ++i) {
            if (i != begin) puts("\n| ");
            const bool allOnes = terms[i].second == ~0ULL;
            if (!allOnes) {
                puts("(" + V3Number{nodep, 64}.setQuad(terms[i].second).emitC() + " & ");
            }
            iterateConst(nodep->trigRefp());
            puts("[" + std::to_string(terms[i].first) + "U]");
            if (!allOnes) puts(")");
        }
    }

public:
    // METHODS
    bool displayEmitHeader(AstNode* nodep);
    void displayNode(AstNode* nodep, AstSFormatF* fmtp, const string& vformat, AstNode* exprsp,
                     bool isScan);

    bool emitSimpleOk(AstNodeExpr* nodep);
    void emitIQW(const AstNode* nodep) {
        // See "Type letters" in verilated.h
        // Other abbrevs: "C"har, "S"hort, "F"loat, "D"ouble, stri"N"g, "R"=queue, "U"npacked
        puts(nodep->dtypep()->skipRefp()->charIQWN());
    }
    void emitRU(const AstNode* nodep) {
        const AstNodeDType* dtp = nodep->dtypep()->skipRefp();
        // See "Type letters" in verilated.h
        if (VN_IS(dtp, UnpackArrayDType))
            puts("U");
        else if (VN_IS(dtp, QueueDType) || VN_IS(dtp, DynArrayDType))
            puts("R");
    }
    void emitScIQW(AstVar* nodep) {
        UASSERT_OBJ(nodep->isSc(), nodep, "emitting SystemC operator on non-SC variable");
        puts(nodep->isScBigUint()                           ? "SB"
             : (nodep->isScUint() || nodep->isScUintBool()) ? "SU"
             : nodep->isScBv()                              ? "SW"
             : nodep->isDouble()                            ? "SD"
                                                            : (nodep->isScQuad() ? "SQ" : "SI"));
    }
    void emitDatap(const AstNode* nodep) {
        // When passing to a function with va_args the compiler doesn't
        // know need a pointer so when wide, need to look inside VlWide
        if (nodep->isWide()) puts(".data()");
    }
    void emitOpName(AstNode* nodep, const string& format, AstNode* lhsp, AstNode* rhsp,
                    AstNode* thsp);
    void emitCCallArgs(const AstNodeCCall* nodep, const string& selfPointer, bool inProcess);
    // Emit an operand of an assignment or of a wide operation: a wide argument of a public
    // function is a C array, passed as a handle
    void emitWideOperand(AstNode* nodep) {
        const AstVarRef* const refp = VN_CAST(nodep, VarRef);
        if (refp && m_cfuncp && m_cfuncp->funcPublic() && refp->varp()->isFuncLocal()
            && refp->varp()->isIO() && refp->varp()->cPubArgIsArray()) {
            puts(refp->access().isReadOnly() ? "WDataInP::external(" : "WDataOutP::external(");
            iterateConst(nodep);
            puts(")");
        } else {
            iterateAndNextConstNull(nodep);
        }
    }
    void emitDereference(AstNode* nodep, const string& pointer);
    std::string dereferenceString(const std::string& pointer) const;
    void emitCvtPackStr(AstNode* nodep);
    void emitConstant(AstConst* nodep);
    void emitConstantString(const AstConst* nodep);
    void emitVarReset(const string& prefix, AstVar* varp, bool constructing);
    VarResetCode emitVarResetRecurse(const AstVar* varp, bool constructing,
                                     const string& varNameProtected, AstNodeDType* dtypep,
                                     int depth, const string& suffix, AstNode* valuep);
    void emitVarResetScopeHash();
    void emitChangeDet();
    void putCommaIterateNext(AstNode* nodep, bool comma = false) {
        for (AstNode* const subnodep : VNList<AstNode>{nodep}) {
            if (comma) puts(", ");
            iterateConst(subnodep);
            comma = true;
        }
    }
    template <typename T>
    string optionalProcArg(const T* const nodep) {
        return (nodep && constructorNeedsProcess(nodep)) ? "vlProcess, " : "";
    }

    void emitConstantW(AstConst* nodep, AstVarRef* assigntop) {
        // For tradition and compilation speed, assign each word directly into
        // output variable instead of using '='
        putns(nodep, "");
        if (nodep->num().isFourState()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: 4-state numbers in this context");
            return;
        }

        int upWidth = nodep->num().widthToFit();
        int chunks = 0;
        if (upWidth > EMITC_NUM_CONSTW * VL_EDATASIZE) {
            // Output e.g. 8 words in groups of e.g. 8
            chunks = (upWidth - 1) / (EMITC_NUM_CONSTW * VL_EDATASIZE);
            upWidth %= (EMITC_NUM_CONSTW * VL_EDATASIZE);
            if (upWidth == 0) upWidth = (EMITC_NUM_CONSTW * VL_EDATASIZE);
        }
        {  // Upper e.g. 8 words
            if (chunks) {
                putnbs(nodep, "VL_CONSTHI_W_");
                puts(cvtToStr(VL_WORDS_I(upWidth)));
                puts("X(");
                puts(cvtToStr(nodep->widthMin()));
                puts(",");
                puts(cvtToStr(chunks * EMITC_NUM_CONSTW * VL_EDATASIZE));
            } else {
                putnbs(nodep, "VL_CONST_W_");
                puts(cvtToStr(VL_WORDS_I(upWidth)));
                puts("X(");
                puts(cvtToStr(nodep->widthMin()));
            }
            puts(",");
            iterateConst(assigntop);
            for (int word = VL_WORDS_I(upWidth) - 1; word >= 0; word--) {
                // Only 32 bits - llx + long long here just to appease CPP format warning
                ofp()->printf(",0x%08" PRIx64, static_cast<uint64_t>(nodep->num().edataWord(
                                                   word + chunks * EMITC_NUM_CONSTW)));
            }
            puts(")");
        }
        for (chunks--; chunks >= 0; chunks--) {
            puts(";\n");
            putbs("VL_CONSTLO_W_");
            puts(cvtToStr(EMITC_NUM_CONSTW));
            puts("X(");
            puts(cvtToStr(chunks * EMITC_NUM_CONSTW * VL_EDATASIZE));
            puts(",");
            iterateConst(assigntop);
            for (int word = EMITC_NUM_CONSTW - 1; word >= 0; word--) {
                // Only 32 bits - llx + long long here just to appease CPP format warning
                ofp()->printf(",0x%08" PRIx64, static_cast<uint64_t>(nodep->num().edataWord(
                                                   word + chunks * EMITC_NUM_CONSTW)));
            }
            puts(")");
        }
    }

    void emitNodesWithText(AstNode* nodesp, bool useSelfForThis, bool tracking,
                           const std::string& separator) {
        for (AstNode* const nodep : VNList<AstNode>{nodesp}) {
            if (const AstText* const textp = VN_CAST(nodep, Text)) {
                const std::string text
                    = VSelfPointerText::replaceThis(useSelfForThis, textp->text());
                if (tracking) {
                    puts(text);
                } else {
                    ofp()->putsNoTracking(text);
                }
            } else {
                iterateConst(nodep);
            }
            if (nodep->nextp()) puts(separator);
        }
    }

    void putConstructorSubinit(const AstClass* classp, const AstCNew* superNewp) {
        // Direct non-virtual bases in declaration order
        for (const AstClassExtends* const extp : classp->extendspList()) {
            if (extp->classp()->isInterfaceClass()) continue;
            if (extp->classp()->useVirtualPublic()) continue;
            const AstCFunc* const ctorp
                = VN_CAST(m_memberMap.findMember(extp->classp(), "new"), CFunc);
            // A coroutine constructor only calls kill(), which returns at once or never
            // resumes, so the arguments need not keep their handles (see m_inAwait)
            if (ctorp && ctorp->isCoroutine()) puts("co_await ");
            puts(EmitCUtil::prefixNameProtect(extp->classp()));
            puts("::init");
            if (constructorNeedsProcess(extp->classp())) {
                puts("(vlProcess, vlSymsp");
            } else {
                puts("(vlSymsp");
            }
            putCommaIterateNext(superNewp->argsp(), true);
            puts(")");
            // Since SystemVerilog allows only for extending from one class, for sure there won't
            // be any more constructors to be called. Even if there are some classes which are
            // "implemented", those are interface classes which do not have constructors.
            break;
        }
    }

    // VISITORS
    using EmitCConstInit::visit;
    void visit(AstCFunc* const nodep) override {
        // Emit SV class's C++ class constructor, just before its 'init' constructor
        if (nodep->isConstructor()) {
            const std::string className = EmitCUtil::prefixNameProtect(m_modp);
            puts("\n");
            putns(nodep, className + "::" + className + "() = default;\n");
        }
        // emptyBody() excludes virtual destructors, so they are emitted as a normal function
        if (nodep->isDestructor() && nodep->emptyBody()) {
            puts("\n");
            emitCFuncHeader(nodep, m_modp, true);
            puts(" = default;\n");
            return;
        }
        if (nodep->emptyBody() && !nodep->isLoose()) return;
        VL_RESTORER(m_useSelfForThis);
        VL_RESTORER(m_cfuncp);
        VL_RESTORER(m_instantiatesOwnProcess);
        VL_RESTORER(m_createdScopeHash);
        m_cfuncp = nodep;
        m_instantiatesOwnProcess = false;
        m_labelNumbers.clear();  // No need to save/restore, all Jumps must be within the function

        splitSizeInc(nodep);

        puts("\n");
        m_lazyDecls.emit(nodep);
        if (nodep->ifdef() != "") putns(nodep, "#ifdef " + nodep->ifdef() + "\n");
        emitCFuncHeader(nodep, m_modp, /* withScope: */ true);

        puts(" {\n");

        // "+" in the debug indicates a print from the model
        puts("VL_DEBUG_IF(VL_DBG_MSGF(\"+  ");
        for (int i = 0; i < m_modp->level(); ++i) puts("  ");
        puts(EmitCUtil::prefixNameProtect(m_modp));
        puts(nodep->isLoose() ? "__" : "::");
        puts(nodep->nameProtect() + "\\n\"); );\n");

        if (nodep->isLoose()) {
            m_lazyDecls.declared(nodep);  // Defined here, so no longer needs declaration
            if (!nodep->isStatic()) {  // Standard prologue
                m_useSelfForThis = true;
                if (nodep->voidSelf()) {
                    const string className = EmitCUtil::prefixNameProtect(m_modp);
                    puts(className + "* const vlSelf = static_cast<" + className
                         + "*>(vlVoidSelf);\n");
                }
                if (!VN_IS(m_modp, Class)) {
                    puts(EmitCUtil::symClassAssign());  // Uses vlSelf
                } else {
                    puts("(void)vlSelf;  // Prevent unused variable warning\n");
                }
            }
        }

        // Instantiate a process class if it's going to be needed somewhere later
        nodep->forall([&](const AstNodeCCall* ccallp) -> bool {
            if (ccallp->passesVlProcess()) {
                if (!nodep->needsVlProcess() && !m_instantiatesOwnProcess) {
                    m_instantiatesOwnProcess = true;
                    return false;
                }
            }
            return true;
        });
        if (m_instantiatesOwnProcess) {
            AstCStmt* const vlprocp = new AstCStmt{nodep->fileline()};
            vlprocp->add("VlProcessRef vlProcess = std::make_shared<VlProcess>();\n");
            if (nodep->isCoroutine()) {
                // The returned VlCoroutine makes the caller's process current again.
                vlprocp->add("VlProcess::currentp(vlProcess.get());");
            } else {
                vlprocp->add(
                    "const VlProcessCurrentGuard __VprocessCurrentGuard{vlProcess.get()};");
            }
            nodep->prependStmtsp(vlprocp);
        } else if (nodep->needsVlProcess() && nodep->stmtsp() && !nodep->isOutlinePart()) {
            // Set current process so VlRNG() constructors in this function seed from it.
            // Statements moved out of a function keep the current process of where they were.
            AstCStmt* const setProcessp = new AstCStmt{nodep->fileline()};
            if (nodep->newVlProcess()) {
                setProcessp->add(
                    "const VlProcessSameRngGuard __VprocessSameRngGuard{vlProcess.get()};");
            } else {
                setProcessp->add("VlProcess::currentp(vlProcess.get());");
            }
            nodep->prependStmtsp(setProcessp);
        }

        for (AstVar* const varp : nodep->argspList()) {
            if (varp->isFuncReturn()) emitVarDecl(varp);
            // Bind the closure argument to the closure passed (see cFuncArgs)
            if (const AstStructDType* const dtypep = closureDTypep(varp)) {
                const std::string type = EmitCUtil::prefixNameProtect(dtypep);
                puts(type + "& " + varp->nameProtect() + " = *static_cast<" + type + "*>("
                     + varp->nameProtect() + "p);\n");
            }
        }

        if (m_useSelfForThis) {
            m_usevlSelfRef = true;
            // Using reference to the vlSelf pointer will help the C++
            // compiler to have dereferenceable hints, which can help to
            // reduce the need for branch instructions in the generated
            // code to allow the compiler to generate load store after the
            // if condition (including short-circuit evaluation)
            // speculatively and also reduce the data cache pollution when
            // executing in the wrong path to make Verilated code faster.
            puts("auto& vlSelfRef = std::ref(*vlSelf).get();\n");
        }

        if (nodep->varsp()) {
            putsDecoration(nodep, "// Locals\n");
            iterateAndNextConstNull(nodep->varsp());
        }

        // The host may call these after it changed the time, before it evaluates the model
        if (v3Global.hasEvents() && (nodep->dpiExportImpl() || nodep->funcPublic())
            && !VN_IS(m_modp, Class)) {
            puts("vlSymsp->startStep();\n");
        }

        // Counts the initial until it ends or the coroutine is destroyed
        if (nodep->isProgramInitial()) {
            puts("VlProgramInitial __VprogramInitial{vlSymsp->_vm_contextp__};\n");
        }

        if (nodep->stmtsp()) {
            putsDecoration(nodep, "// Body\n");
            iterateAndNextConstNull(nodep->stmtsp());
        }

        m_usevlSelfRef = false;

        if (nodep->isProgramInitial()) puts("__VprogramInitial.end();\n");

        if (nodep->isCoroutine()) {
            // Sometimes coroutines don't have co_awaits,
            // so emit a co_return at the end to avoid compile errors.
            puts("co_return;\n");
        }

        puts("}\n");
        if (nodep->ifdef() != "") puts("#endif  // " + nodep->ifdef() + "\n");
    }

    void visit(AstVar* nodep) override {
        UASSERT_OBJ(m_cfuncp, nodep, "Cannot emit non-local variable");
        emitVarDecl(nodep);
    }

    // Emit the source of nodep; a fixed-size one with descending inner dimensions is read with
    // them reversed, as its outermost dimension is reversed by the conversion if descending; for
    // a bit-stream cast, checked to be a whole number of elements
    void emitArrayToArraySource(const AstCvtArrayToArray* nodep) {
        const std::string reverseCall
            = VN_IS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType)
                  ? EmitCUtil::unpackReverseCall(nodep->fromp()->dtypep(), true,
                                                 "VL_UNPACKED_DIRS")
                  : "";
        if (nodep->castWhole()) puts("VL_STREAM_WHOLE_Q(");
        if (nodep->castBits()) puts("VL_STREAM_SIZED_Q(");
        if (!reverseCall.empty()) puts(reverseCall + "(");
        iterateAndNextConstNull(nodep->fromp());
        if (!reverseCall.empty()) puts(")");
        if (nodep->castBits()) {
            puts(", " + cvtToStr(nodep->srcElementBits()) + ", " + cvtToStr(nodep->castBits())
                 + "U, ");
            putsQuoted(protect(nodep->fileline()->filename()));
            puts(", " + cvtToStr(nodep->fileline()->lineno()) + ")");
        }
        if (nodep->castWhole()) {
            puts(", " + cvtToStr(nodep->srcElementBits()) + ", "
                 + cvtToStr(nodep->dstElementBits()) + ", ");
            putsQuoted(protect(nodep->fileline()->filename()));
            puts(", " + cvtToStr(nodep->fileline()->lineno()) + ")");
        }
    }
    void visit(AstCvtArrayToArray* nodep) override {
        // A descending fixed-size target takes the first element at its highest index
        const std::string reverseCall = VN_IS(nodep->dtypep()->skipRefp(), UnpackArrayDType)
                                            ? EmitCUtil::unpackReverseCall(nodep->dtypep())
                                            : "";
        if (!reverseCall.empty()) puts(reverseCall + "(");
        // The result type, as its elements and bound may differ from the source's
        puts(nodep->reverse() ? "VL_REVCLONE_Q<" : "VL_CLONE_Q<");
        puts(nodep->dtypep()->cType("", false, false));
        puts(">(");
        emitArrayToArraySource(nodep);
        puts(", ");
        puts(cvtToStr(nodep->blockSize()) + "U");
        puts(", ");
        puts(cvtToStr(nodep->srcElementBits()));
        puts(", ");
        puts(cvtToStr(nodep->dstElementBits()));
        if (nodep->unpack()) puts(", true");
        puts(")");
        if (!reverseCall.empty()) puts(")");
    }

    void visit(AstStreamCheck* nodep) override {
        putns(nodep, nodep->warnedp() ? "VL_STREAM_CHECK_ONCE(" : "VL_STREAM_CHECK(");
        if (const AstNodeExpr* const fromp = nodep->fromp()) {
            puts("(");
            iterateConst(nodep->fromp());
            puts(").size(), " + cvtToStr(fromp->dtypep()->skipRefp()->subDTypep()->width()));
        } else {
            puts(cvtToStr(nodep->bits()) + ", 1");
        }
        puts(", " + cvtToStr(nodep->minBits()) + "ULL");
        puts(", " + cvtToStr(nodep->maxBits()) + "ULL");
        puts(", " + cvtToStr(nodep->unitBits()) + "ULL, ");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", " + cvtToStr(nodep->fileline()->lineno()));
        if (nodep->warnedp()) {
            puts(", ");
            iterateConst(nodep->warnedp());
        }
        puts(");\n");
    }
    void visit(AstCvtArrayToPacked* nodep) override {
        AstNodeDType* const fromDtp = nodep->fromp()->dtypep()->skipRefp();
        AstNodeDType* const elemDtp = fromDtp->subDTypep()->skipRefp();
        puts("VL_PACK_");
        emitIQW(nodep);
        puts("_");
        emitRU(fromDtp);
        emitIQW(elemDtp);
        // A wide result is written to a temporary of the dtype's width
        UASSERT_OBJ(nodep->isWide() ? nodep->packedWidth() == nodep->widthMin()
                                    : nodep->packedWidth() <= VL_QUADSIZE,
                    nodep, "Packed width does not fit the result");
        const string packedWidth = cvtToStr(nodep->packedWidth());
        emitOpName(nodep,
                   "(" + packedWidth + ", %rw, %P, "
                       + EmitCUtil::unpackReverseCall(fromDtp, false, "VL_UNPACKED_DIRS")
                       + "(%li))",
                   nodep->fromp(), elemDtp, nullptr);
    }

    void visit(AstCvtArrayToString* nodep) override {
        const bool unpacked = VN_IS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
        putns(nodep, unpacked ? "VL_CVT_UNPACK_TO_N(" : "VL_CVT_Q_TO_N(");
        iterateAndNextConstNull(nodep->fromp());
        puts(")");
    }
    void visit(AstCvtStringToQueue* nodep) override {
        putns(nodep, "VL_CVT_N_TO_Q<");
        puts(nodep->dtypep()->cType("", false, false));
        puts(">(");
        iterateAndNextConstNull(nodep->fromp());
        puts(")");
    }
    void visit(AstCvtUnpackToQueue* nodep) override {
        const AstUnpackArrayDType* const arrayp
            = VN_AS(nodep->fromp()->dtypep()->skipRefp(), UnpackArrayDType);
        AstNodeDType* const elemDTypep = arrayp->subDTypep();
        const string format = arrayp->declRange().ascending()
                                  ? nodep->emitC()
                                  : "VL_CVT_UNPACK_TO_Q_REVERSED(%P, %li)";
        emitOpName(nodep, format, nodep->fromp(), elemDTypep, nullptr);
    }
    void visit(AstCvtQueueToUnpack* nodep) override {
        // Whether each unpacked dimension is reversed, the first for the outermost
        std::vector<bool> reverses;
        // Flags needed down to the last dynamic array or queue, which each take one
        size_t neededFlags = 0;
        const AstNodeDType* toDtp = nodep->dtypep()->skipRefp();
        const AstNodeDType* fromDtp = nodep->fromp()->dtypep()->skipRefp();
        while (true) {
            if (const AstUnpackArrayDType* const toArrayp = VN_CAST(toDtp, UnpackArrayDType)) {
                // A dynamic array or queue is indexed from the left, as is a source unpacked array
                const AstUnpackArrayDType* const fromArrayp = VN_CAST(fromDtp, UnpackArrayDType);
                if (!fromArrayp) neededFlags = reverses.size() + 1;
                reverses.push_back(!fromArrayp ? !toArrayp->declRange().ascending()
                                               : toArrayp->declRange().ascending()
                                                     != fromArrayp->declRange().ascending());
            } else if (!toDtp->isNonPackedArray()) {
                break;
            }
            // Other arrays have each element converted, so their levels take no flag
            toDtp = toDtp->subDTypep()->skipRefp();
            fromDtp = fromDtp->subDTypep()->skipRefp();
        }
        while (reverses.size() > neededFlags && !reverses.back()) reverses.pop_back();
        putns(nodep, "VL_CVT_Q_TO_UNPACK<");
        puts(nodep->dtypep()->cType("", false, false));
        for (const bool reverse : reverses) puts(reverse ? ", 1" : ", 0");
        puts(">(");
        iterateAndNextConstNull(nodep->fromp());
        puts(")");
    }
    void visit(AstCvtUnpackToUnpack* nodep) override {
        // Whether each dimension is reversed, the first for the outermost, up to the last that is
        std::vector<bool> reverses;
        // Other arrays have each element converted, so their levels take no flag
        const AstNodeDType* toDtp = nodep->dtypep()->skipRefp();
        const AstNodeDType* fromDtp = nodep->fromp()->dtypep()->skipRefp();
        while (true) {
            if (const AstUnpackArrayDType* const toArrayp = VN_CAST(toDtp, UnpackArrayDType)) {
                const AstUnpackArrayDType* const fromArrayp = VN_AS(fromDtp, UnpackArrayDType);
                reverses.push_back(toArrayp->declRange().ascending()
                                   != fromArrayp->declRange().ascending());
            } else if (!toDtp->isNonPackedArray()) {
                break;
            }
            toDtp = toDtp->subDTypep()->skipRefp();
            fromDtp = fromDtp->subDTypep()->skipRefp();
        }
        while (!reverses.back()) reverses.pop_back();
        putns(nodep, "VL_CVT_UNPACK_TO_UNPACK<");
        for (size_t i = 0; i < reverses.size(); ++i) {
            if (i) puts(", ");
            puts(reverses[i] ? "1" : "0");
        }
        puts(">(");
        iterateAndNextConstNull(nodep->fromp());
        puts(")");
    }

    void visit(AstNodeAssign* nodep) override {
        if (AstCReset* const resetp = VN_CAST(nodep->rhsp(), CReset)) {
            VL_RESTORER(m_renewEvents);
            m_renewEvents = resetp->renewsEvents();
            VL_RESTORER(m_resetNullsHandles);
            m_resetNullsHandles = resetp->nullsHandles();
            // TODO get rid of emitVarReset and instead let AstNodeAssign understand how to init
            // anything
            AstNode* fromp = nodep->lhsp();
            // Fork needs to use a member select.  Nothing else should be possible before VarRef.
            if (AstMemberRef* const memberRefp = VN_CAST(fromp, MemberRef)) {
                // Fork-DynScope generated pointer to previously automatic variable
                AstVar* const memberVarp = memberRefp->varp();
                fromp = memberRefp->fromp();
                if (AstNullCheck* const sfromp = VN_CAST(fromp, NullCheck)) fromp = sfromp->lhsp();
                AstNodeVarRef* const fromVarRefp = VN_AS(fromp, NodeVarRef);
                emitVarReset(
                    ("VL_NULL_CHECK("s
                     + (fromVarRefp->selfPointer().isEmpty()
                            ? ""
                            : dereferenceString(fromVarRefp->selfPointerProtect(m_useSelfForThis)))
                     + varName(fromVarRefp->varp()) + ", \""
                     + V3OutFormatter::quoteNameControls(protect(nodep->fileline()->filename()))
                     + "\", " + std::to_string(nodep->fileline()->lineno()) + ")->"),
                    memberVarp, resetp->constructing());
            } else {
                AstNodeVarRef* const fromVarRefp = VN_AS(fromp, NodeVarRef);
                AstVar* const varp = fromVarRefp->varp();
                const string prefix
                    = fromVarRefp->selfPointer().isEmpty()
                          ? ""
                          : dereferenceString(
                                VN_AS(fromp, NodeVarRef)->selfPointerProtect(m_useSelfForThis));
                emitVarReset(prefix, varp, resetp->constructing());
            }
            return;
        }
        bool paren = true;
        bool decind = false;
        bool rhs = true;
        const AstSel* partialSelp = nullptr;  // Target of VL_ASSIGNSEL_PARTIAL_*
        // Set for CvtPackedToArray/CvtArrayToArray with descending dimensions
        std::string reverseUnpackCall;
        const AstUnpackArrayDType* const unpackDtp
            = VN_CAST(nodep->dtypep()->skipRefp(), UnpackArrayDType);
        if (AstSel* const selp = VN_CAST(nodep->lhsp(), Sel)) {
            UASSERT_OBJ(selp->widthMin() == selp->widthConst(), selp, "Width mismatch");
            if (selp->partialWrite()) {
                // Within the select below it, if any, of the variable written; at a signed
                // 64-bit position, or a narrowed constant one
                partialSelp = selp;
                const AstSel* const lowerp = VN_CAST(selp->fromp(), Sel);
                AstNodeExpr* const basep = lowerp ? lowerp->fromp() : selp->fromp();
                putnbs(nodep, "VL_ASSIGNSEL_PARTIAL_");
                emitIQW(basep);
                emitIQW(nodep->rhsp());
                puts("(");
                putns(basep, cvtToStr(basep->widthMin()) + ", ");
                puts(cvtToStr(nodep->widthMin()) + ", ");
                const int lsbWidth = selp->lsbp()->widthMin();
                if (lsbWidth < VL_QUADSIZE) puts("VL_EXTENDS_QI(64, " + cvtToStr(lsbWidth) + ", ");
                iterateAndNextConstNull(selp->lsbp());
                if (lsbWidth < VL_QUADSIZE) puts(")");
                puts(", ");
                emitWideOperand(basep);
                puts(", ");
            } else if (selp->widthMin() == 1) {
                putnbs(nodep, "VL_ASSIGNBIT_");
                emitIQW(selp->fromp());
                if (nodep->rhsp()->isAllOnesV()) {
                    puts("O(");
                    rhs = false;
                } else {
                    puts("I(");
                }
                iterateAndNextConstNull(selp->lsbp());
                puts(", ");
                emitWideOperand(selp->fromp());
                if (rhs) puts(", ");
            } else {
                putnbs(nodep, "VL_ASSIGNSEL_");
                emitIQW(selp->fromp());
                emitIQW(nodep->rhsp());
                puts("(");
                putns(selp->fromp(), cvtToStr(selp->fromp()->widthMin()) + ", ");
                puts(cvtToStr(nodep->widthMin()) + ", ");
                iterateAndNextConstNull(selp->lsbp());
                puts(", ");
                emitWideOperand(selp->fromp());
                puts(", ");
            }
        } else if (const AstGetcRefN* const selp = VN_CAST(nodep->lhsp(), GetcRefN)) {
            // The string is reached once, as reaching it may insert an element
            putnbs(selp, "VL_PUTC_INPLACE_N(");
            iterateAndNextConstNull(selp->lhsp());
            puts(", ");
            iterateAndNextConstNull(selp->rhsp());
            puts(", ");
        } else if (AstVar* const varp = AstVar::scVarRecurse(nodep->lhsp())) {
            putnbs(varp, "VL_ASSIGN_");  // Set a systemC variable
            emitScIQW(varp);
            emitIQW(nodep);
            puts("(");
            puts(cvtToStr(nodep->widthMin()) + ", ");
            iterateAndNextConstNull(nodep->lhsp());
            puts(", ");
        } else if (AstVar* const varp = AstVar::scVarRecurse(nodep->rhsp())) {
            putnbs(varp, "VL_ASSIGN_");  // Get a systemC variable
            emitIQW(nodep);
            emitScIQW(varp);
            puts("(");
            puts(cvtToStr(nodep->widthMin()) + ", ");
            iterateAndNextConstNull(nodep->lhsp());
            puts(", ");
        } else if (const AstCvtPackedToArray* const castp
                   = VN_CAST(nodep->rhsp(), CvtPackedToArray)) {
            putns(castp, "VL_UNPACK_");
            emitRU(nodep);
            emitIQW(nodep->dtypep()->subDTypep());
            puts("_");
            emitRU(castp->fromp());
            emitIQW(castp->fromp());
            puts("(");
            putns(castp->dtypep(), cvtToStr(castp->dtypep()->subDTypep()->widthMin()));
            puts(", ");
            puts(cvtToStr(castp->fromp()->widthMin()));
            puts(", ");
            iterateAndNextConstNull(nodep->lhsp());
            puts(", ");
            rhs = false;
            iterateAndNextConstNull(castp->fromp());
            reverseUnpackCall
                = EmitCUtil::unpackReverseCall(castp->dtypep(), false, "VL_REVERSE_UNPACKED");
        } else if (const AstCvtArrayToArray* const castp
                   = VN_CAST(nodep->rhsp(), CvtArrayToArray)) {
            if (castp->reverse()) {
                putns(castp, "VL_REVCOPY_Q(");
            } else {
                putns(castp, "VL_COPY_Q(");
            }
            iterateAndNextConstNull(nodep->lhsp());
            puts(", ");
            rhs = false;
            emitArrayToArraySource(castp);
            puts(", ");
            puts(cvtToStr(castp->blockSize()) + "U");
            puts(", ");
            puts(cvtToStr(castp->srcElementBits()));
            puts(", ");
            puts(cvtToStr(castp->dstElementBits()));
            if (castp->unpack()) puts(", true");
            // Descending unpacked dest: reverse after copy
            if (unpackDtp) {
                reverseUnpackCall
                    = EmitCUtil::unpackReverseCall(unpackDtp, false, "VL_REVERSE_UNPACKED");
            }
        } else if (nodep->isWide() && !unpackDtp && VN_IS(nodep->lhsp(), VarRef)  //
                   && !VN_IS(nodep->rhsp(), CExpr)  //
                   && !VN_IS(nodep->rhsp(), CMethodHard)  //
                   // Although not here currently, note putting !VN_IS(Const) works,
                   // and means using '=' and bypasses using emitConstantW.
                   // Whuch we don't want to do as slows compiler down.
                   && !VN_IS(nodep->rhsp(), VarRef)  //
                   && !VN_IS(nodep->rhsp(), LambdaArgRef)  //
                   && !VN_IS(nodep->rhsp(), ConsArray)  //
                   && !VN_IS(nodep->rhsp(), NodeSel)  //
                   && !VN_IS(nodep->rhsp(), MemberRef)  //
                   && !VN_IS(nodep->rhsp(), StructSel)  //
                   && !VN_IS(nodep->rhsp(), ExprStmt)) {
            // Wide functions assign into the array directly, don't need separate assign statement
            m_wideTempRefp = VN_AS(nodep->lhsp(), VarRef);
            paren = false;
        } else if (nodep->isWide() && !unpackDtp && !VN_IS(nodep->rhsp(), Const)) {
            putnbs(nodep, "VL_ASSIGN_W(");
            puts(cvtToStr(nodep->widthMin()) + ", ");
            emitWideOperand(nodep->lhsp());
            puts(", ");
        } else if (VN_IS(nodep->lhsp()->dtypep()->skipRefp(), QueueDType)
                   && (VN_IS(nodep->rhsp(), StreamL) || VN_IS(nodep->lhsp(), StreamL)
                       || VN_IS(nodep->rhsp(), StreamR) || VN_IS(nodep->lhsp(), StreamR)
                       || VN_IS(nodep->rhsp(), StreamR))) {
            //if either side is streamL or streamR don't emit lhsp everything will be passed by
            //reference

            paren = false;

        } else {
            paren = false;
            iterateAndNextConstNull(nodep->lhsp());
            puts(" ");
            ofp()->blockInc();
            decind = true;
            if (!VN_IS(nodep->rhsp(), Const)) ofp()->putBreak();
            putns(nodep, "= ");
        }
        if (rhs) emitWideOperand(nodep->rhsp());
        if (partialSelp) {
            // The window written within
            puts(", ");
            if (const AstSel* const lowerp = VN_CAST(partialSelp->fromp(), Sel)) {
                UASSERT_OBJ(!VN_IS(lowerp->fromp(), Sel), lowerp, "Select of a select");
                iterateAndNextConstNull(lowerp->lsbp());
                puts(", " + cvtToStr(lowerp->widthConst()));
            } else {
                puts("0, " + cvtToStr(partialSelp->fromp()->widthMin()));
            }
        }
        if (paren) puts(")");
        if (decind) ofp()->blockDec();
        puts(";\n");
        if (!reverseUnpackCall.empty()) {
            // In place, as a copy of the array may not fit on the stack
            puts(reverseUnpackCall + "(");
            iterateAndNextConstNull(nodep->lhsp());
            puts(");\n");
        }
    }
    void visit(AstAssocSel* nodep) override { emitAssocSel(nodep); }
    void visit(AstDynArraySel* nodep) override {
        // An element only read by a const ref is pinned without making it writable
        const bool constPin = nodep->refPin() && !nodep->writesAccessor();
        // A missing associative array element it is selected from is warned of
        iterateRefFrom(nodep->fromp(), constPin                  ? nodep
                                       : nodep->writesAccessor() ? nullptr
                                                                 : m_refCopySelp);
        VL_RESTORER(m_refCopySelp);
        m_refCopySelp = nullptr;
        // Out of range writes go to a temporary (IEEE 1800-2023 7.4.6)
        const std::string atFunc = constPin                  ? ".atRef("
                                   : nodep->refPin()         ? ".atWriteRef("
                                   : nodep->writesAccessor() ? ".atWrite("
                                                             : ".at(";
        putns(nodep, atFunc);
        iterateAndNextConstNull(nodep->bitp());
        puts(")");
    }
    void visit(AstQueueSel* nodep) override {
        // Only read by a const ref, so pinned without being made writable, not appended
        const bool constPin = nodep->refPin() && !nodep->isLValue();
        // A missing associative array element it is selected from is warned of
        iterateRefFrom(nodep->fromp(), constPin                  ? nodep
                                       : nodep->writesAccessor() ? nullptr
                                                                 : m_refCopySelp);
        VL_RESTORER(m_refCopySelp);
        m_refCopySelp = nullptr;
        std::string atFunc = ".at";
        if (constPin) {
            putns(nodep, nodep->fromBack() ? ".atBackRef(" : ".atRef(");
            iterateAndNextConstNull(nodep->bitp());
            puts(")");
            return;
        }
        if (nodep->writer()) {
            // Made writable for a select from it, so does not append, except as the writable
            // form of '$'
            atFunc = nodep->fromBack() ? ".atWriteAppend" : ".atWrite";
        } else if (nodep->isLValue()) {
            // Writing one past the last element appends (IEEE 1800-2023 7.10.1)
            atFunc = ".atWriteAppend";
        }
        if (nodep->fromBack()) atFunc += "Back";
        if (nodep->refPin()) {
            UASSERT_OBJ(nodep->isLValue(), nodep, "Pinned queue element should be written");
            atFunc += "Ref";
        }
        putns(nodep, atFunc + "(");
        iterateAndNextConstNull(nodep->bitp());
        puts(")");
    }
    void visit(AstWildcardSel* nodep) override { emitAssocSel(nodep); }
    // Iterate 'fromp', which an element pinned without being created, or one it is selected
    // from, is selected from, so a missing associative array element is warned of as 'selp' does
    void iterateRefFrom(AstNodeExpr* fromp, const AstNodeSel* selp) {
        VL_RESTORER(m_refCopySelp);
        m_refCopySelp
            = (VN_IS(fromp, AssocSel) || VN_IS(fromp, WildcardSel) || VN_IS(fromp, DynArraySel)
               || VN_IS(fromp, QueueSel) || VN_IS(fromp, StructSel) || VN_IS(fromp, ArraySel))
                  ? selp
                  : nullptr;
        // Parenthesize a constructed value, as its commas would split the argument of a macro
        const bool constructed = VN_IS(fromp, NodeCons);
        if (constructed) puts("(");
        iterateAndNextConstNull(fromp);
        if (constructed) puts(")");
    }
    // Associative or wildcard array element; a pin of an element only read does not create it,
    // nor the elements it is selected from
    void emitAssocSel(AstNodeSel* nodep) {
        const AstNodeSel* const warnSelp = nodep->refPin() ? nodep : m_refCopySelp;
        const bool copyWarn = warnSelp && warnSelp->refCopySite() && !nodep->writesAccessor();
        iterateRefFrom(nodep->fromp(), copyWarn ? warnSelp : nullptr);
        VL_RESTORER(m_refCopySelp);
        m_refCopySelp = nullptr;
        std::string atFunc = nodep->writesAccessor() ? ".atWrite" : ".at";
        if (nodep->refPin()) {
            atFunc += "Ref";
        } else if (copyWarn) {
            atFunc += "RefFrom";
        }
        putns(nodep, atFunc + "(");
        iterateAndNextConstNull(nodep->bitp());
        if (copyWarn) {
            // A missing element is read as a copy, warned of at run time once for the line
            puts(", vlSymsp->__Vm_refCopyWarned, " + std::to_string(warnSelp->refCopySite() - 1)
                 + ", ");
            putsQuoted(protect(warnSelp->fileline()->filename()));
            puts(", " + std::to_string(warnSelp->fileline()->lineno()));
        }
        puts(")");
    }
    void visit(AstCCall* nodep) override {
        const AstCFunc* const funcp = nodep->funcp();
        const AstNodeModule* const funcModp = EmitCParentModule::get(funcp);
        putnbs(nodep, "");
        if (funcp->dpiImportPrototype()) {
            // Calling DPI import
            putns(nodep, funcp->name());
        } else if (funcp->isProperMethod() && funcp->isStatic()) {
            // Call static method via the containing class
            putns(funcModp, EmitCUtil::prefixNameProtect(funcModp) + "::");
            putns(nodep, funcp->nameProtect());
        } else if (nodep->superReference()) {
            // Calling superclass method
            putns(funcModp, EmitCUtil::prefixNameProtect(funcModp) + "::");
            putns(nodep, funcp->nameProtect());
        } else if (funcp->isLoose()) {
            // Calling loose method
            putns(nodep, funcNameProtect(funcp));
        } else {
            // Calling regular method/function
            if (!nodep->selfPointer().isEmpty()) {
                emitDereference(nodep, nodep->selfPointerProtect(m_useSelfForThis));
            }
            putns(nodep, funcp->nameProtect());
        }
        emitCCallArgs(nodep, nodep->selfPointerProtect(m_useSelfForThis),
                      m_cfuncp->needsVlProcess());
    }
    void visit(AstCMethodCall* nodep) override {
        const AstCFunc* const funcp = nodep->funcp();
        UASSERT_OBJ(!funcp->isLoose(), nodep, "Loose method called via AstCMethodCall");
        iterateConst(nodep->fromp());
        putnbs(nodep, "->");
        if (nodep->superReference()) {
            // Super call, so the base implementation is used rather than the override
            const AstNodeModule* const funcModp = EmitCParentModule::get(funcp);
            putns(funcModp, EmitCUtil::prefixNameProtect(funcModp) + "::");
        }
        putns(funcp, funcp->nameProtect());
        emitCCallArgs(nodep, "", m_cfuncp->needsVlProcess());
    }
    void visit(AstCAwait* nodep) override {
        UASSERT_OBJ(m_cfuncp && m_cfuncp->isCoroutine(), nodep, "AstCAwait must be in coroutine");
        if (nodep->resultp()) {
            iterateConst(nodep->resultp());
            puts(" = ");
        }
        putns(nodep, "co_await ");
        VL_RESTORER(m_inAwait);
        m_inAwait = true;
        iterateConst(nodep->exprp());
        puts(";\n");
    }
    void visit(AstFireEvent* nodep) override {
        UASSERT_OBJ(!nodep->isDelayed(), nodep, "'->>' should have been lowered by V3Delayed");
        putns(nodep, "vlSymsp->fireEvent(");
        iterateConst(nodep->operandp());
        puts(");\n");
    }
    void visit(AstNbaCommit* nodep) override {
        iterateConst(nodep->queuep());
        puts(".commit(vlSymsp);\n");
    }
    void visit(AstNbaEnqueue* nodep) override {
        const AstClosurePoolDType* const poolDTypep
            = VN_AS(nodep->poolp()->varp()->dtypep(), ClosurePoolDType);
        const AstStructDType* const dtypep = VN_AS(poolDTypep->subDTypep(), StructDType);
        putns(nodep, "{\n");
        puts(EmitCUtil::prefixNameProtect(dtypep) + "& __Vclosure = ");
        iterateConst(nodep->poolp());
        puts(".allocate();\n");
        puts("__Vclosure.m_funcp = &" + funcNameProtect(nodep->funcp()) + ";\n");
        const AstMemberDType* memberp = dtypep->membersp();
        for (AstNodeExpr* const argp : nodep->argspList()) {
            puts("__Vclosure." + memberp->nameProtect() + " = ");
            iterateConst(argp);
            puts(";\n");
            memberp = VN_AS(memberp->nextp(), MemberDType);
        }
        if (const AstCMethodHard* const delayp = nodep->delayp()) {
            iterateConst(delayp->fromp());
            puts(".delayedNba(");
            putCommaIterateNext(delayp->pinsp());
            puts(", ");
            iterateConst(nodep->queuep());
            puts(", ");
            iterateConst(nodep->poolp());
            puts(", __Vclosure);\n");
        } else {
            iterateConst(nodep->queuep());
            puts(".enqueue(&__Vclosure);\n");
        }
        puts("}\n");
    }
    void visit(AstCNew* nodep) override {
        if (VN_IS(nodep->dtypep(), VoidDType)) {  // super.new case
            putConstructorSubinit(VN_AS(m_cfuncp->scopep()->modp(), Class), nodep);
            return;
        }
        const bool isCoroutine = nodep->funcp()->isCoroutine();
        const string className = EmitCUtil::prefixNameProtect(nodep->dtypep());
        putns(nodep, (isCoroutine ? "VL_NEW_ASYNC(" : "VL_NEW(") + className + ", "
                         + optionalProcArg(nodep->dtypep()) + "vlSymsp");
        putCommaIterateNext(nodep->argsp(), true);
        puts(")");
    }
    void visit(AstCMethodHard* nodep) override {
        iterateConst(nodep->fromp());
        putns(nodep, nodep->usePtr() ? "->" : ".");
        putns(nodep, nodep->name());
        if (nodep->method() == VCMethod::FORCE_READ_SEL) {
            emitIQW(nodep);
            if (nodep->isWide()) puts("<" + cvtToStr(nodep->dtypep()->widthWords()) + ">");
        } else if (nodep->method() == VCMethod::ARRAY_SLICE
                   || nodep->method() == VCMethod::ARRAY_SLICE_REF) {
            // VlUnpacked::slice<N_Out>(loIdx) - N_Out is the (fixed) result array size
            const AstUnpackArrayDType* const adtypep
                = VN_AS(nodep->dtypep()->skipRefp(), UnpackArrayDType);
            puts("<" + cvtToStr(adtypep->elementsConst()) + ">");
        } else if (nodep->method() == VCMethod::COVERGROUP_ADD_COVERPOINT) {
            // The hit-list bound is a template argument of the returned VlCoverpointT<>, and the
            // node's own dtype is that type, so it is the one source of truth for both.
            const AstCoverpointDType* const cpdtypep
                = VN_AS(nodep->dtypep()->skipRefp(), CoverpointDType);
            puts("<" + cvtToStr(cpdtypep->hitBound()) + ">");
        } else if (nodep->method() == VCMethod::COVERGROUP_ADD_CROSS) {
            const AstCoverCrossDType* const cxdtypep
                = VN_AS(nodep->dtypep()->skipRefp(), CoverCrossDType);
            puts("<" + cxdtypep->cppTemplateArgs() + ">");
        }
        if (nodep->method() == VCMethod::RANDOMIZER_HARD
            || nodep->method() == VCMethod::RANDOMIZER_SOFT
            || nodep->method() == VCMethod::RANDOMIZER_SOFT_DIST) {
            // Pins are (constraint, variables) or (constraint, variables, filename, line,
            // source, column); the filename is located by position below
            const size_t npins = nodep->pinspList().size();
            UASSERT_OBJ(npins == 2 || npins == 6, nodep, "Unexpected hard()/soft() pin layout");
        }
        puts("(");
        if (nodep->method() == VCMethod::EVENT_IS_TRIGGERED) {
            // A sequence samples its operands at each evaluation, not each time step, so its end
            // points hold only until the next one
            const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
            const bool sequence = refp && refp->varp()->sequenceEvent();
            puts(sequence ? "vlSymsp->__Vm_evalStamp" : "vlSymsp->__Vm_stepStamp");
        }
        bool comma = false;
        int argNum = 0;
        for (AstNode* const subnodep : nodep->pinspList()) {
            if (comma) puts(", ");
            if (((nodep->method() == VCMethod::RANDOMIZER_HARD
                  || nodep->method() == VCMethod::RANDOMIZER_SOFT
                  || nodep->method() == VCMethod::RANDOMIZER_SOFT_DIST
                  || nodep->method() == VCMethod::RANDOMIZER_DIST_ADD)
                 && argNum == 2)
                || ((nodep->method() == VCMethod::RANDOMIZER_FAIL_PENDING
                     || nodep->method() == VCMethod::RANDOMIZER_WARN_IGNORED
                     || nodep->method() == VCMethod::RANDOMIZER_STATE_CONSTR)
                    && argNum == 1)
                || (nodep->method() == VCMethod::RANDOMIZER_CANDIDATE && argNum == 8)) {
                // For the filename argument of RANDOMIZER_HARD/SOFT (after the constraint and
                // the variables it names), of RANDOMIZER_DIST_ADD (after its softness and
                // target), of RANDOMIZER_FAIL_PENDING/WARN_IGNORED/STATE_CONSTR (after their
                // message or read) and of RANDOMIZER_CANDIDATE (after the read), apply
                // protect() similar to VL_STOP for --protected
                if (const AstCExpr* const cexprp = VN_CAST(subnodep, CExpr)) {
                    // Extract filename from the CExpr (which contains "filename")
                    std::string filename;
                    for (const AstNode* const textnodep : cexprp->nodespList()) {
                        if (const AstText* const textp = VN_CAST(textnodep, Text)) {
                            filename = textp->text();
                            break;
                        }
                    }
                    // Remove surrounding quotes if present
                    if (filename.size() >= 2 && filename.front() == '"'
                        && filename.back() == '"') {
                        filename = filename.substr(1, filename.size() - 2);
                    }
                    // Emit with protect()
                    putsQuoted(protect(filename));
                } else {
                    iterateConst(subnodep);
                }
            } else {
                iterateConst(subnodep);
            }
            comma = true;
            argNum++;
        }
        if (nodep->withp()) {
            if (comma) puts(", ");
            iterateConst(nodep->withp());
        }
        puts(")");
    }
    void visit(AstCFuncHard* nodep) override {
        putns(nodep, nodep->name());
        puts("(");
        putCommaIterateNext(nodep->pinsp());
        puts(")");
    }
    void visit(AstLambdaArgRef* nodep) override { putbs(nodep->nameProtect()); }
    void visit(AstWith* nodep) override {
        // With uses a C++11 lambda, marked if it may change its array
        if (nodep->mayChange()) puts("vlWithMayChange(");
        putnbs(nodep, "[&](");
        if (auto* const argrefp = nodep->indexArgRefp()) {
            putnbs(argrefp, argrefp->dtypep()->cType(argrefp->nameProtect(), false, false));
            puts(", ");
        }
        if (auto* const argrefp = nodep->valueArgRefp()) {
            putnbs(argrefp, argrefp->dtypep()->cType(argrefp->nameProtect(), false, false));
        }
        puts(") -> ");
        putnbs(nodep, nodep->dtypep()->cType("", false, false));
        puts(" {\n");
        VL_RESTORER(m_createdScopeHash);
        iterateAndNextConstNull(nodep->exprp());
        puts("}\n");
        if (nodep->mayChange()) puts(")");
    }
    void visit(AstCase* nodep) override {  // LCOV_EXCL_LINE
        // In V3Case...
        nodep->v3fatalSrc("Case statements should have been reduced out");
    }
    void visit(AstComment* nodep) override {
        string at;
        if (nodep->showAt()) {
            at = " at " + nodep->fileline()->ascii();
            // If protecting, passthru less information about the design
            if (!v3Global.opt.protectIds()) return;
        }
        if (!(nodep->protect() && v3Global.opt.protectIds())) {
            putsDecoration(nodep, "// "s + nodep->name() + at + "\n");
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstCoverInsert* nodep) override {
        if (AstCoverOtherDecl* const declp = VN_CAST(nodep->declp(), CoverOtherDecl)) {
            emitCoverOtherDeclInsert(declp);
            if (coverageUsesLocalCounter(declp)) {
                // Some task bodies are cloned into a caller module where the
                // original instance-local counter is not addressable. Those clones
                // fall back to the global bin number, so register that slot too.
                emitCoverOtherDeclInsert(declp, true);
            }
        } else {
            emitCoverToggleDeclInsert(VN_AS(nodep->declp(), CoverToggleDecl));
        }
    }
    void visit(AstCoverInc* nodep) override {
        if (VN_IS(nodep->declp(), CoverOtherDecl) && nodep->countp()) {
            putns(nodep, v3Global.opt.threads() > 1 ? "VL_COV_ADD_MT(" : "VL_COV_ADD_ST(");
            putCoverageArray(nodep->declp());
            puts("[");
            puts(cvtToStr(coverageBinNum(nodep->declp())));
            puts("], ");
            iterateConst(nodep->countp());
            puts(");\n");
        } else if (VN_IS(nodep->declp(), CoverOtherDecl)) {
            if (v3Global.opt.threads() > 1) {
                putns(nodep, "");
                putCoverageArray(nodep->declp());
                puts("[");
                puts(cvtToStr(coverageBinNum(nodep->declp())));
                puts("].fetch_add(1, std::memory_order_relaxed);\n");
            } else {
                putns(nodep, "++(");
                putCoverageArray(nodep->declp());
                puts("[");
                puts(cvtToStr(coverageBinNum(nodep->declp())));
                puts("]);\n");
            }
        } else {
            puts("VL_COV_TOGGLE_CHG_");
            if (v3Global.opt.threads() > 1) {
                puts("MT_");
            } else {
                puts("ST_");
            }
            emitIQW(nodep->toggleExprp());
            puts("(");
            // Each bit of variable has 2 counters, so the size of variable is half of the size of
            // coverpoint
            puts(cvtToStr(nodep->declp()->size() / 2));
            puts(", ");
            // Toggle update uses the same object-local counter array that
            // __vlCoverToggleInsert registered.
            putCoverageArray(nodep->declp());
            puts(" + ");
            puts(cvtToStr(coverageBinNum(nodep->declp())));
            puts(", ");
            iterateConst(nodep->toggleExprp());
            puts(", ");
            iterateConst(nodep->toggleCovExprp());
            puts(");\n");
        }
    }
    void visit(AstDisableFork* nodep) override { putns(nodep, "vlProcess->disableFork();\n"); }
    void visit(AstCReturn* nodep) override {
        putns(nodep, "return (");
        iterateAndNextConstNull(nodep->lhsp());
        puts(");\n");
    }
    void visit(AstDisplay* nodep) override {
        string text = nodep->fmtp()->text();
        if (nodep->addNewline()) text += "\n";
        displayNode(nodep, nodep->fmtp(), text, nodep->fmtp()->exprsp(), false);
    }
    void visit(AstDumpCtl* nodep) override {
        switch (nodep->ctlType()) {
        case VDumpCtlType::FILE:
            putns(nodep, "vlSymsp->_vm_contextp__->dumpfile(");
            iterateConst(nodep->exprp());
            puts(");\n");
            break;
        case VDumpCtlType::VARS:
            // We ignore number of levels to dump in exprp()
            if (v3Global.opt.trace()) {
                putns(nodep, "vlSymsp->_traceDumpOpen();\n");
            } else {
                putns(nodep, "VL_PRINTF_MT(\"-Info: ");
                puts(V3OutFormatter::quoteNameControls(protect(nodep->fileline()->filename())));
                puts(":");
                puts(cvtToStr(nodep->fileline()->lineno()));
                puts(": $dumpvar ignored, as Verilated without --trace");
                puts("\\n\");\n");
            }
            break;
        case VDumpCtlType::ALL:
            // $dumpall currently ignored
            break;
        case VDumpCtlType::FLUSH:
            // $dumpall currently ignored; would need rework of VCD single thread,
            // or flag we pass-through to next eval() iteration
            break;
        case VDumpCtlType::LIMIT:
            // $dumplimit currently ignored
            break;
        case VDumpCtlType::OFF:
            if (v3Global.opt.trace()) putns(nodep, "vlSymsp->_traceDumpOff();\n");
            break;
        case VDumpCtlType::ON:
            if (v3Global.opt.trace()) putns(nodep, "vlSymsp->_traceDumpOn();\n");
            break;
        default: nodep->v3fatalSrc("Bad case, unexpected " << nodep->ctlType().ascii());
        }
    }
    void visit(AstScopeName* nodep) override {
        // For use under AstCCalls for dpiImports.  ScopeNames under
        // displays are handled in AstDisplay
        if (!nodep->dpiExport()) {
            // this is where the DPI import context scope is set
            const string scope = nodep->scopeDpiName();
            putnbs(nodep, "(vlSymsp->" + protect("__Vscopep_" + scope) + ")");
        }
    }
    void visit(AstSFormat* nodep) override {
        displayNode(nodep, nodep->fmtp(), nodep->fmtp()->text(), nodep->fmtp()->exprsp(), false);
    }
    void visit(AstSFormatF* nodep) override {
        displayNode(nodep, nodep, nodep->text(), nodep->exprsp(), false);
    }
    void visit(AstFScanF* nodep) override {
        displayNode(nodep, nullptr, nodep->text(), nodep->exprsp(), true);
    }
    void visit(AstSScanF* nodep) override {
        displayNode(nodep, nullptr, nodep->text(), nodep->exprsp(), true);
    }
    void visit(AstValuePlusArgs* nodep) override {
        putns(nodep, "VL_VALUEPLUSARGS_IN");
        emitIQW(nodep->outp());
        puts("(");
        puts(cvtToStr(nodep->outp()->widthMin()));
        puts(", ");
        iterateConst(nodep->searchp());
        puts(", ");
        putbs("");
        iterateAndNextConstNull(nodep->outp());
        puts(")");
    }
    void visit(AstTestPlusArgs* nodep) override {
        putns(nodep, "VL_TESTPLUSARGS_I(");
        iterateConst(nodep->searchp());
        puts(")");
    }
    void visit(AstFError* nodep) override {
        putns(nodep, "VL_FERROR_I");
        puts(nodep->strp()->isString() ? "N(" : "W(");
        iterateAndNextConstNull(nodep->filep());
        putbs(", ");
        if (nodep->strp()->isString()) {
            iterateAndNextConstNull(nodep->strp());
        } else {
            puts(cvtToStr(nodep->strp()->widthMin()));
            putbs(", &(");
            iterateAndNextConstNull(nodep->strp());
            puts(")");
        }
        puts(")");
    }
    void visit(AstFGetS* nodep) override {
        emitOpName(nodep, nodep->emitC(), nodep->strgp(), nodep->filep(), nullptr);
    }
    void visit(AstFOpen* nodep) override {
        putns(nodep, "VL_FOPEN_NN(");
        iterateConst(nodep->filenamep());
        putbs(", ");
        iterateConst(nodep->modep());
        puts(");\n");
    }
    void visit(AstFOpenMcd* nodep) override {
        putns(nodep, "VL_FOPEN_MCD_N(");
        iterateConst(nodep->filenamep());
        puts(");\n");
    }
    void visit(AstNodeReadWriteMem* nodep) override {
        putns(nodep, nodep->cFuncPrefixp());
        puts("N(");
        puts(nodep->isHex() ? "true" : "false");
        putbs(", ");
        // The memory may be an element or member, not only a variable
        const AstNodeDType* const dtypep = nodep->memp()->dtypep()->skipRefp();
        // Need real storage width
        puts(cvtToStr(dtypep->subDTypep()->widthMin()));
        uint32_t array_lo = 0;
        bool memUsePtr = true;
        {
            if (VN_IS(dtypep, AssocArrayDType) || VN_IS(dtypep, DynArrayDType)
                || VN_IS(dtypep, QueueDType)) {
                // nodep->memp() below will when verilated code is compiled create a C++ template
                memUsePtr = false;
            } else if (const AstUnpackArrayDType* const adtypep
                       = VN_CAST(dtypep, UnpackArrayDType)) {
                putbs(", ");
                puts(cvtToStr(adtypep->arrayUnpackedElements()));
                array_lo = adtypep->lo();
                putbs(", ");
                puts(cvtToStr(array_lo));
            } else {
                nodep->v3fatalSrc("Unexpected memory data type (V3Width rejects it)");
            }
        }
        putbs(", ");
        iterateConst(nodep->filenamep());
        putbs(", ");
        {
            if (memUsePtr) puts(" &(");
            iterateAndNextConstNull(nodep->memp());
            if (memUsePtr) puts(")");
        }
        putbs(", ");
        if (nodep->lsbp()) {
            iterateAndNextConstNull(nodep->lsbp());
        } else {
            puts(cvtToStr(array_lo));
        }
        putbs(", ");
        if (nodep->msbp()) {
            iterateAndNextConstNull(nodep->msbp());
        } else {
            puts("~0ULL");
        }
        puts(");\n");
    }
    void visit(AstFClose* nodep) override {
        putns(nodep, "VL_FCLOSE_I(");
        iterateAndNextConstNull(nodep->filep());
        puts("); ");
    }
    void visit(AstFFlush* nodep) override {
        if (!nodep->filep()) {
            putns(nodep, "VL_FFLUSH_MT();");
        } else {
            putns(nodep, "VL_FFLUSH_I(");
            iterateAndNextConstNull(nodep->filep());
            puts(");\n");
        }
    }
    void visit(AstFSeek* nodep) override {
        putns(nodep, "(VL_FSEEK_I(");
        iterateAndNextConstNull(nodep->filep());
        puts(", ");
        iterateAndNextConstNull(nodep->offset());
        puts(", ");
        iterateAndNextConstNull(nodep->operation());
        puts(") == -1 ? -1 : 0)");
    }
    void visit(AstFTell* nodep) override {
        putns(nodep, "VL_FTELL_I(");
        iterateAndNextConstNull(nodep->filep());
        puts(")");
    }
    void visit(AstFRewind* nodep) override {
        putns(nodep, "(VL_FSEEK_I(");
        iterateAndNextConstNull(nodep->filep());
        puts(", 0, 0) == -1 ? -1 : 0)");
    }
    void visit(AstFRead* nodep) override {
        putns(nodep, "VL_FREAD_I(");
        puts(cvtToStr(nodep->memp()->widthMin()));  // Need real storage width
        putbs(", ");
        uint32_t array_lo = 0;
        uint32_t array_size = 0;
        {
            const AstVarRef* const varrefp = VN_CAST(nodep->memp(), VarRef);
            if (!varrefp) {
                nodep->v3error(nodep->verilogKwd() << " loading non-variable");
            } else if (VN_CAST(varrefp->varp()->dtypeSkipRefp(), BasicDType)) {
            } else if (const AstUnpackArrayDType* const adtypep
                       = VN_CAST(varrefp->varp()->dtypeSkipRefp(), UnpackArrayDType)) {
                array_lo = adtypep->lo();
                array_size = adtypep->elementsConst();
            } else {
                nodep->v3error(nodep->verilogKwd()
                               << " loading other than unpacked-array variable");
            }
        }
        puts(cvtToStr(array_lo));
        putbs(", ");
        puts(cvtToStr(array_size));
        putbs(", ");
        puts("&(");
        iterateAndNextConstNull(nodep->memp());
        puts(")");
        putbs(", ");
        iterateAndNextConstNull(nodep->filep());
        putbs(", ");
        if (nodep->startp()) {
            iterateAndNextConstNull(nodep->startp());
        } else {
            puts(cvtToStr(array_lo));
        }
        putbs(", ");
        if (nodep->countp()) {
            iterateAndNextConstNull(nodep->countp());
        } else {
            puts(cvtToStr(array_size));
        }
        puts(")");
    }
    void visit(AstStackTraceF* nodep) override { putns(nodep, "VL_STACKTRACE_N()"); }
    void visit(AstStackTraceT* nodep) override { putns(nodep, "VL_STACKTRACE();\n"); }
    void visit(AstSystemT* nodep) override {
        putns(nodep, "(void)VL_SYSTEM_I");
        emitIQW(nodep->lhsp());
        puts("(");
        if (nodep->lhsp()->isWide()) {
            puts(cvtToStr(nodep->lhsp()->widthWords()));
            putbs(", ");
        }
        iterateAndNextConstNull(nodep->lhsp());
        puts(");\n");
    }
    void visit(AstSystemF* nodep) override {
        putns(nodep, "VL_SYSTEM_I");
        emitIQW(nodep->lhsp());
        puts("(");
        if (nodep->lhsp()->isWide()) {
            puts(cvtToStr(nodep->lhsp()->widthWords()));
            putbs(", ");
        }
        iterateAndNextConstNull(nodep->lhsp());
        puts(")");
    }
    void visit(AstStmtExpr* nodep) override {
        if (VN_IS(nodep->exprp()->dtypep()->skipRefp(), VoidDType)) {
            putns(nodep, "");
        } else {
            putns(nodep, "std::ignore = ");
        }
        iterateConst(nodep->exprp());
        puts(";\n");
    }
    void visit(AstJumpBlock* nodep) override {
        // Allocate label number
        const size_t n = m_labelNumbers.size();
        const bool newEntry = m_labelNumbers.emplace(nodep, n).second;
        UASSERT_OBJ(newEntry, nodep, "AstJumpBlock visited twide");
        VL_RESTORER(m_createdScopeHash);
        // The block closes before the label, so a jump to it never crosses a declaration
        putns(nodep, "{\n");
        iterateAndNextConstNull(nodep->stmtsp());
        puts("}\n");
        puts("__Vlabel" + std::to_string(n) + ": ;\n");
    }
    void visit(AstJumpGo* nodep) override {
        // Retrieve target label number - must already exist (from enclosing AstJumpBlock)
        const size_t n = m_labelNumbers.at(nodep->blockp());
        // Emit
        putns(nodep, "goto __Vlabel" + std::to_string(n) + ";\n");
    }
    void visit(AstLoop* nodep) override {
        UASSERT_OBJ(!nodep->contsp(), nodep, "'contsp' only used before LinkJump");
        VL_RESTORER(m_createdScopeHash);
        // Special case when the AstLoopTest is first for output readability
        if (AstLoopTest* const testp = VN_CAST(nodep->stmtsp(), LoopTest)) {
            putns(nodep, "while (");
            iterateConst(testp->condp());
            puts(") {\n");
            iterateAndNextConstNull(testp->nextp());
            puts("}\n");
            return;
        }
        // Special case when the AstLoopTest is last for output readability
        if (AstNode* lastp = nodep->stmtsp()) {
            while (AstNode* const nextp = lastp->nextp()) lastp = nextp;
            if (AstLoopTest* const testp = VN_CAST(lastp, LoopTest)) {
                putns(nodep, "do {\n");
                for (AstNode* p = nodep->stmtsp(); p != lastp; p = p->nextp()) iterateConst(p);
                puts("} while (");
                iterateConst(testp->condp());
                puts(");\n");
                return;
            }
        }
        // Emit generic case directly
        putns(nodep, "while (true) {\n");
        iterateAndNextConstNull(nodep->stmtsp());
        puts("}\n");
    }
    void visit(AstLoopTest* nodep) override {
        VL_RESTORER(m_createdScopeHash);
        putns(nodep, "if (!(");
        iterateAndNextConstNull(nodep->condp());
        puts(")) break;\n");
    }
    void visit(AstCLocalScope* nodep) override {
        putns(nodep, "{\n");
        VL_RESTORER(m_createdScopeHash);
        if (nodep->varsp()) {
            putsDecoration(nodep, "// Locals\n");
            iterateAndNextConstNull(nodep->varsp());
        }
        if (nodep->stmtsp()) {
            putsDecoration(nodep, "// Body\n");
            iterateAndNextConstNull(nodep->stmtsp());
        }
        puts("}\n");
    }
    void visit(AstIf* nodep) override {
        putns(nodep, "if (");
        if (!nodep->branchPred().unknown()) {
            puts(nodep->branchPred().ascii());
            puts("((");  // Two parens, so that VL_UNLIKELY((class<foo,bar>)) works
        }
        iterateAndNextConstNull(nodep->condp());
        if (!nodep->branchPred().unknown()) puts("))");
        puts(") {\n");
        {
            VL_RESTORER(m_createdScopeHash);
            iterateAndNextConstNull(nodep->thensp());
        }
        puts("}");
        if (!nodep->elsesp()) {
            puts("\n");
        } else {
            if (VN_IS(nodep->elsesp(), If) && !nodep->elsesp()->nextp()) {
                puts(" else ");
                iterateAndNextConstNull(nodep->elsesp());
            } else {
                VL_RESTORER(m_createdScopeHash);
                puts(" else {\n");
                iterateAndNextConstNull(nodep->elsesp());
                puts("}\n");
            }
        }
    }
    void visit(AstExprStmt* nodep) override {
        VL_RESTORER(m_createdScopeHash);
        // Searched only in a coroutine, as only one awaits (see visit(AstCAwait)): searching each
        // of statements nested in others would take time growing with the square of the depth
        const bool containsAwait = m_cfuncp && m_cfuncp->isCoroutine()
                                   && nodep->exists([](AstCAwait*) -> bool { return true; });
        if (containsAwait) {
            putnbs(nodep, "(co_await ([&]() -> VlCoroutine {\n");
            iterateAndNextConstNull(nodep->stmtsp());
            puts("co_return;\n");
            puts("}()), ");
            iterateAndNextConstNull(nodep->resultp());
            puts(")");
            return;
        }
        // GCC allows compound statements in expressions, but this is not standard.
        // So we use an immediate-evaluation lambda and comma operator
        putnbs(nodep, "([&]() {\n");
        iterateAndNextConstNull(nodep->stmtsp());
        puts("}(), ");
        iterateAndNextConstNull(nodep->resultp());
        puts(")");
    }
    void visit(AstStop* nodep) override {
        putns(nodep, "VL_STOP_MT(");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(", \"\"");
        if (nodep->isFatal() || nodep->process()) puts(nodep->isFatal() ? ", false" : ", true");
        if (nodep->process()) puts(", " + cvtToStr(nodep->process()) + "U");
        puts(");\n");
    }
    void visit(AstFinish* nodep) override {
        // Disable all the forks so they don't operate after simulation is finished.
        if (m_cfuncp && m_cfuncp->needsVlProcess()) putns(nodep, "vlProcess->disableFork();\n");
        putns(nodep, "VL_FINISH_MT(");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(", \"\"");
        if (nodep->process()) puts(", " + cvtToStr(nodep->process()) + "U");
        puts(");\n");
    }
    void visit(AstFinishFork* nodep) override {
        // Disable all the forks so they don't operate after simulation is finished.
        if (m_cfuncp && m_cfuncp->needsVlProcess()) putns(nodep, "vlProcess->disableFork();\n");
        putns(nodep, "VL_FINISH_MT(");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(", \"\");\n");
        if (m_cfuncp->isCoroutine()) {
            putns(nodep, "co_return;\n");
        } else {
            putns(nodep, "return;\n");
        }
    }
    void visit(AstPrintTimeScale* nodep) override {
        putns(nodep, "VL_PRINTTIMESCALE(");
        putsQuoted(protect(nodep->prettyName()));
        puts(", ");
        putsQuoted(nodep->timeunit().ascii());
        puts(", vlSymsp->_vm_contextp__);\n");
    }
    void visit(AstRand* nodep) override {
        emitOpName(nodep, nodep->emitC(), nodep->seedp(), nullptr, nullptr);
    }
    void visit(AstRandRNG* nodep) override {
        emitOpName(nodep, nodep->emitC(), nullptr, nullptr, nullptr);
    }
    void visit(AstTime* nodep) override {
        putns(nodep, "VL_TIME_UNITED_Q(");
        UASSERT_OBJ(!nodep->timeunit().isNone(), nodep, "$time has no units");
        const double time
            = nodep->timeunit().multiplier() / v3Global.rootp()->timeprecision().multiplier();
        UASSERT_OBJ(time >= 1, nodep, "TimeQ is less than 1, will result in division by zero");
        puts(cvtToStr(time));
        puts(")");
    }
    void visit(AstTimeD* nodep) override {
        putns(nodep, "VL_TIME_UNITED_D(");
        UASSERT_OBJ(!nodep->timeunit().isNone(), nodep, "$realtime has no units");
        puts(cvtToStr(nodep->timeunit().multiplier()
                      / v3Global.rootp()->timeprecision().multiplier()));
        puts(")");
    }
    void visit(AstGetInitialRandomSeed* nodep) override {
        putns(nodep, "vlSymsp->_vm_contextp__->randSeed()");
    }
    void visit(AstTimeFormat* nodep) override {
        putns(nodep, "VL_TIMEFORMAT_IINI(");
        if (nodep->unitsp()) {
            puts("true, ");
            iterateAndNextConstNull(nodep->unitsp());
        } else {
            puts("false, 0");
        }
        puts(", ");
        if (nodep->precisionp()) {
            puts("true, ");
            iterateAndNextConstNull(nodep->precisionp());
        } else {
            puts("false, 0");
        }
        puts(", ");
        if (nodep->suffixp()) {
            puts("true, ");
            iterateAndNextConstNull(nodep->suffixp());
        } else {
            puts("false, \"\"");
        }
        puts(", ");
        if (nodep->widthp()) {
            puts("true, ");
            iterateAndNextConstNull(nodep->widthp());
        } else {
            puts("false, 0");
        }
        puts(", vlSymsp->_vm_contextp__);\n");
    }
    void visit(AstTimePrecision* nodep) override {
        putns(nodep, "vlSymsp->_vm_contextp__->timeprecision()");
    }

    // Nodes involing AstText
    void visit(AstText* nodep) override {
        // All Text should be under TextBlock/CStmt/CStmtUser/CExpr/CExprUser
        nodep->v3fatalSrc("Text node in unexpected position");
    }
    void visit(AstTextBlock* nodep) override {
        putnbs(nodep, "");
        puts(nodep->prefix());
        emitNodesWithText(nodep->nodesp(), false, true, nodep->separator());
        puts(nodep->suffix());
    }
    void visit(AstCStmt* nodep) override {
        putnbs(nodep, "");
        emitNodesWithText(nodep->nodesp(), false, true, "");
        ensureNewLine();
    }
    void visit(AstCExpr* nodep) override {
        putnbs(nodep, "");
        emitNodesWithText(nodep->nodesp(), false, true, "");
    }
    void visit(AstCStmtUser* nodep) override {
        putnbs(nodep, "");
        ofp()->putsNoTracking("\n");
        if (nodep->fromDollarC() && v3Global.opt.decoration() && !v3Global.opt.protectIds()) {
            ofp()->putsNoTracking("// $c statement at " + nodep->fileline()->ascii() + "\n");
        }
        emitNodesWithText(nodep->nodesp(), m_useSelfForThis, false, "");
        puts("\n");
    }
    void visit(AstCExprUser* nodep) override {
        putnbs(nodep, "");
        ofp()->putsNoTracking("\n");
        if (/* is always from $c */ v3Global.opt.decoration() && !v3Global.opt.protectIds()) {
            ofp()->putsNoTracking(
                (nodep->isPure() ? "// $cpure expression at " : "// $c expression at ")
                + nodep->fileline()->ascii() + "\n");
        }
        emitNodesWithText(nodep->nodesp(), m_useSelfForThis, false, "");
        puts("\n");
    }

    // Operators
    void visit(AstNodeTermop* nodep) override {
        emitOpName(nodep, nodep->emitC(), nullptr, nullptr, nullptr);
    }
    void visit(AstNodeUniop* nodep) override {
        if (nodep->emitCheckMaxWords()
            && (nodep->widthWords() > VL_MULS_MAX_WORDS
                || nodep->lhsp()->widthWords() > VL_MULS_MAX_WORDS)) {
            nodep->v3warn(
                E_UNSUPPORTED,
                "Unsupported: "
                    << nodep->prettyOperatorName() << " operator of " << nodep->width()
                    << " bits exceeds hardcoded limit VL_MULS_MAX_WORDS in verilatedos.h");
        }
        if (emitSimpleOk(nodep)) {
            putnbs(nodep, "(");
            puts(nodep->emitSimpleOperator());
            puts(" ");
            iterateAndNextConstNull(nodep->lhsp());
            puts(")");
        } else {
            emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nullptr, nullptr);
        }
    }
    void visit(AstToStringN* nodep) override {
        const std::string call = EmitCUtil::toStringCall(nodep->lhsp()->dtypep(), "%li");
        if (call.empty()) {
            visit(static_cast<AstNodeUniop*>(nodep));
            return;
        }
        emitOpName(nodep, call, nodep->lhsp(), nullptr, nullptr);
    }
    void visit(AstNodeBiop* nodep) override {
        if (nodep->emitCheckMaxWords() && nodep->widthWords() > VL_MULS_MAX_WORDS) {
            nodep->v3warn(
                E_UNSUPPORTED,
                "Unsupported: "
                    << nodep->prettyOperatorName() << " operator of " << nodep->width()
                    << " bits exceeds hardcoded limit VL_MULS_MAX_WORDS in verilatedos.h");
        }
        if (emitSimpleOk(nodep)) {
            putnbs(nodep, "(");
            iterateAndNextConstNull(nodep->lhsp());
            puts(" ");
            putbs(nodep->emitSimpleOperator());
            puts(" ");
            iterateAndNextConstNull(nodep->rhsp());
            puts(")");
        } else {
            emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nullptr);
        }
    }
    void visit(AstNodeTriop* nodep) override {
        UASSERT_OBJ(!emitSimpleOk(nodep), nodep, "Triop cannot be described in a simple way");
        emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nodep->thsp());
    }
    void visit(AstCvtPackString* nodep) override { emitCvtPackStr(nodep->lhsp()); }
    void visit(AstRedXor* nodep) override {
        if (nodep->lhsp()->isWide()) {
            visit(static_cast<AstNodeUniop*>(nodep));
        } else {
            const AstVarRef* const vrefp = VN_CAST(nodep->lhsp(), VarRef);
            const int widthPow2 = vrefp ? vrefp->varp()->dtypep()->widthPow2()
                                        : nodep->lhsp()->dtypep()->widthPow2();
            UASSERT_OBJ(widthPow2 > 1, nodep,
                        "Reduction over single bit value should have been folded");
            putnbs(nodep, "VL_REDXOR_");
            puts(cvtToStr(widthPow2));
            puts("(");
            iterateAndNextConstNull(nodep->lhsp());
            puts(")");
        }
    }
    void visit(AstCCast* nodep) override {
        // Extending a value of the same word width is just a NOP.
        if (const AstClassRefDType* const classDtypep
            = VN_CAST(nodep->dtypep()->skipRefp(), ClassRefDType)) {
            putns(nodep, "(" + classDtypep->cType("", false, false) + ")(");
        } else if (nodep->size() <= VL_BYTESIZE) {
            putns(nodep, "(::CData)(");
        } else if (nodep->size() <= VL_SHORTSIZE) {
            putns(nodep, "(::SData)(");
        } else if (nodep->size() <= VL_IDATASIZE) {
            putns(nodep, "(::IData)(");
        } else {
            putns(nodep, "(::QData)(");
        }
        iterateAndNextConstNull(nodep->lhsp());
        puts(")");
    }
    void visit(AstCond* nodep) override {
        // Widths match up already, so we'll just use C++'s operator w/o any temps. An array is one
        // object, even if its elements are wide.
        if (nodep->thenp()->isWide() && !VN_IS(nodep->dtypep()->skipRefp(), UnpackArrayDType)) {
            emitOpName(nodep, nodep->emitC(), nodep->condp(), nodep->thenp(), nodep->elsep());
        } else {
            putnbs(nodep, "(");
            iterateAndNextConstNull(nodep->condp());
            putbs(" ? ");
            iterateAndNextConstNull(nodep->thenp());
            putbs(" : ");
            iterateAndNextConstNull(nodep->elsep());
            puts(")");
        }
    }
    void visit(AstMatchMasked* nodep) override {
        emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->matchp(), nullptr);
    }
    void visit(AstMemberRef* nodep) override {
        const AstVar* const varp = nodep->varp();
        const bool dereferenceCovergroupRef
            = varp->covergroupRefMember() && nodep->access().isReadOrRW();
        if (dereferenceCovergroupRef) putnbs(nodep, "(*");
        iterateAndNextConstNull(nodep->fromp());
        putnbs(nodep, "->");
        if (varp->isIfaceRef()) {
            // varp is the __Viftop companion (e.g. "tx__Viftop"); use the
            // MemberRef name which matches the cell's C++ member (e.g. "tx").
            puts(nodep->nameProtect());
        } else {
            // A member of the handle's class may shadow a base class member
            const AstNodeModule* const varModp = EmitCParentModule::get(varp);
            const AstClassRefDType* const refDTypep
                = VN_CAST(nodep->fromp()->dtypep()->skipRefp(), ClassRefDType);
            if (refDTypep && refDTypep->classp() != varModp) {
                puts(EmitCUtil::prefixNameProtect(varModp) + "::");
            }
            puts(varName(varp));
        }
        if (dereferenceCovergroupRef) puts(")");
    }
    void visit(AstStructSel* nodep) override {
        iterateRefFrom(nodep->fromp(), m_refCopySelp);
        putnbs(nodep, ".");
        puts(nodep->nameProtect());
    }
    void visit(AstNullCheck* nodep) override {
        // A call awaited may read through the reference after other processes ran
        putns(nodep, m_inAwait ? "VL_NULL_CHECK_OWNED(" : "VL_NULL_CHECK(");
        iterateAndNextConstNull(nodep->lhsp());
        puts(", ");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(")");
    }
    void visit(AstNewCopy* nodep) override {
        // Polymorphic shallow clone: preserves runtime type via virtual clone()
        // VL_NULL_CHECK enforces null check per IEEE 1800-2023 8.7
        // TODO instead tree should have AstNullCheck and rely on visit(AstNullCheck
        putns(nodep, "VL_NULL_CHECK(");
        if (VN_IS(nodep->rhsp(), Const) && VN_AS(nodep->rhsp(), Const)->isNull()) {
            // V3Const folded rhs to null: emit a typed empty ref so VL_NULL_CHECK fires
            const AstClassRefDType* const refDTypep
                = VN_CAST(nodep->dtypep()->skipRefp(), ClassRefDType);
            puts(refDTypep->cType("", false, false) + "{}");
        } else {
            iterateAndNextConstNull(nodep->rhsp());
        }
        puts(", ");
        putsQuoted(protect(nodep->fileline()->filename()));
        puts(", ");
        puts(cvtToStr(nodep->fileline()->lineno()));
        puts(").clone(vlSymsp->__Vm_deleter)");
    }
    void visit(AstSel* nodep) override {
        // Note ASSIGN checks for this on a LHS
        UASSERT_OBJ(nodep->widthMin() == nodep->widthConst(), nodep, "Width mismatch");
        emitOpName(nodep, nodep->emitC(), nodep->fromp(), nodep->lsbp(), nullptr);
    }
    void visit(AstReplicate* nodep) override {
        if (nodep->srcp()->widthMin() == 1 && !nodep->isWide()) {
            UASSERT_OBJ((static_cast<int>(VN_AS(nodep->countp(), Const)->toUInt())
                         * nodep->srcp()->widthMin())
                            == nodep->widthMin(),
                        nodep, "Replicate non-constant or width miscomputed");
            putns(nodep, "VL_REPLICATE_");
            emitIQW(nodep);
            puts("OI(");
            if (nodep->srcp()) puts(cvtToStr(nodep->srcp()->widthMin()));
            puts(", ");
            iterateAndNextConstNull(nodep->srcp());
            puts(", ");
            iterateAndNextConstNull(nodep->countp());
            puts(")");
        } else {
            emitOpName(nodep, nodep->emitC(), nodep->srcp(), nodep->countp(), nullptr);
        }
    }
    void emitStreamR(AstStreamR* nodep, AstNode* parentp) {
        //TODO: This might need to handle more cases like the visit(AstStreamR) function
        emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nullptr);
    }
    void visit(AstStreamR* nodep) override {
        //The parrent node of our AstStreamR will give just enough info for what streamR should
        //output. A later list element, e.g. a call argument, has no queue result context.
        if (!nodep->firstAbovep()) {
            if (VN_IS(nodep->lhsp()->dtypep()->skipRefp(), QueueDType)) {
                emitOpName(nodep, "VL_STREAMR_%nq%lq%rq(%lw, %P, %li, %ri)", nodep->lhsp(),
                           nodep->rhsp(), nullptr);
            } else {
                emitStreamR(nodep, nodep->backp());
            }
            return;
        }
        const AstQueueDType* const qdtp
            = VN_IS(nodep->backp(), NodeAssign)
                  ? VN_CAST(nodep->backp()->dtypep()->skipRefp(), QueueDType)
                  : nullptr;
        if (qdtp) {
            if (nodep->lhsp()->isWide()) {
                emitOpName(nodep,
                           "VL_STREAMR_%nq%lq%rq(%lw," + std::to_string(qdtp->subDTypep()->width())
                               + ", %P, %li, %ri)",
                           nodep->lhsp(), nodep->rhsp(), nullptr);
            } else {
                emitOpName(nodep, "VL_STREAMR_%nq%lq%rq(%lw, %P, %li, %ri)", nodep->lhsp(),
                           nodep->rhsp(), nullptr);
            }
        } else if (VN_IS(nodep->lhsp()->dtypep()->skipRefp(), QueueDType)) {
            if (!((nodep->backp()->op1p() && nodep->backp()->op1p()->isWide())
                  || (nodep->backp()->op2p() && nodep->backp()->op2p()->isWide()))) {
                //If our lhsp is a queue make sure we streamR and return the correct type.
                //If either side is wide or the previous node is string type dont use this case
                emitOpName(nodep->backp(), "VL_STREAMR_%nq%lq%rq(%lw, %P, %li, %ri)",
                           nodep->lhsp(), nodep->rhsp(), nullptr);
            } else {
                emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nullptr);
            }
        } else {
            emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nullptr);
        }
    }
    void visit(AstStreamL* nodep) override {
        // Attempt to use a "fast" stream function for slice size = power of 2
        if (!nodep->isWide()) {
            const uint32_t isPow2 = VN_AS(nodep->rhsp(), Const)->num().countOnes() == 1;
            const uint32_t sliceSize = VN_AS(nodep->rhsp(), Const)->toUInt();
            if (isPow2 && sliceSize <= (nodep->isQuad() ? sizeof(uint64_t) : sizeof(uint32_t))) {
                putns(nodep, "VL_STREAML_FAST_");
                bool usesQueue = false;
                AstQueueDType* qtypep
                    = nodep->backp()->op2p()
                          ? VN_CAST(nodep->backp()->op2p()->dtypep()->skipRefp(), QueueDType)
                          : nullptr;
                if (VN_IS(nodep->backp(), Assign)
                    && qtypep) {  // If we are assigning to a queue then emit the correct symbol
                    puts("R");  // R for queue
                    usesQueue = true;
                } else {
                    emitIQW(nodep);
                }
                emitIQW(nodep->lhsp());
                puts("I(");
                puts(cvtToStr(nodep->lhsp()->widthMin()));
                puts(", ");
                if (usesQueue) {
                    iterateAndNextConstNull(nodep->backp()->op2p());
                    puts(", ");
                }
                iterateAndNextConstNull(nodep->lhsp());
                puts(", ");
                const uint32_t rd_log2 = V3Number::log2b(VN_AS(nodep->rhsp(), Const)->toUInt());
                puts(cvtToStr(rd_log2) + ")");
                return;
            }
        }
        if (VN_IS(nodep->backp(), Assign)
            && VN_IS(nodep->backp()->op2p()->dtypep()->skipRefp(), QueueDType)) {
            int queueWidth
                = nodep->backp()->op2p()->dtypep()->subDTypep()->width();  //We need to know the
                                                                           //width of both sides
            emitOpName(nodep,
                       "VL_STREAML_%nq%lq%rq(%lw," + std::to_string(queueWidth)
                           + ", %P, %li, %ri)",
                       nodep->lhsp(), nodep->rhsp(), nullptr);
        } else {
            emitOpName(nodep, nodep->emitC(), nodep->lhsp(), nodep->rhsp(), nullptr);
        }
    }
    void visit(AstCastDynamic* nodep) override {
        putnbs(nodep, "VL_CAST_DYNAMIC(");
        iterateAndNextConstNull(nodep->fromp());
        puts(", ");
        iterateAndNextConstNull(nodep->top());
        puts(")");
    }
    void visit(AstCountBits* nodep) override {
        putnbs(nodep, "VL_COUNTBITS_");
        emitIQW(nodep->lhsp());
        puts("(");
        puts(cvtToStr(nodep->lhsp()->widthMin()));
        puts(", ");
        if (nodep->lhsp()->isWide()) {
            puts(cvtToStr(nodep->lhsp()->widthWords()));  // Note argument width, not node width
                                                          // (which is always 32)
            puts(", ");
        }
        iterateAndNextConstNull(nodep->lhsp());
        puts(", ");
        iterateAndNextConstNull(nodep->rhsp());
        puts(", ");
        iterateAndNextConstNull(nodep->thsp());
        puts(", ");
        iterateAndNextConstNull(nodep->fhsp());
        puts(")");
    }
    void visit(AstTriggered* nodep) override {
        // Test each word of the trigger vector with a mask of the relevant bits
        std::map<uint32_t, uint64_t> wordMasks;
        for (const uint32_t index : nodep->indices()) {
            wordMasks[VL_BITWORD_Q(index)] |= VL_BIT_Q(index);
        }
        putns(nodep, "((");
        emitTriggeredTerms(nodep, {wordMasks.begin(), wordMasks.end()}, 0, wordMasks.size());
        puts(") != 0ULL)");
    }
    // Terminals
    void visit(AstVarRef* nodep) override {
        const AstVar* const varp = nodep->varp();

        // Reference to constant pool variable is special
        if (varp->constPoolEntry()) {
            putns(nodep, EmitCUtil::constPoolName(varp));
            return;
        }

        const AstNodeModule* const varModp = EmitCParentModule::get(varp);
        const bool dereference
            = varp->isIndirect() || (varp->covergroupRefMember() && nodep->access().isReadOrRW());
        if (dereference) putns(nodep, "(*");
        if (VN_IS(varModp, Class) && varModp != m_modp) {
            // Superclass member reference
            putns(nodep, EmitCUtil::prefixNameProtect(varModp) + "::");
        } else if (varp->isIfaceRef()) {
            putns(nodep, nodep->selfPointerProtect(m_useSelfForThis));
            return;
        } else if (!nodep->selfPointer().isEmpty()) {
            emitDereference(nodep, nodep->selfPointerProtect(m_useSelfForThis));
        }
        putns(nodep, varName(varp));
        if (dereference) puts(")");
    }
    void visit(AstAddrOfCFunc* nodep) override {
        // Note: Can be thought to handle more, but this is all that is needed right now
        const AstCFunc* const funcp = nodep->funcp();
        UASSERT_OBJ(funcp->isLoose() || funcp->dpiImportPrototype(), nodep,
                    "Cannot take address of non-loose method");
        // A DPI import is global, and an argument of the caller may have its name
        putns(nodep, funcp->dpiImportPrototype() ? "&::" : "&");
        puts(funcNameProtect(funcp));
    }
    void visit(AstConst* nodep) override {  //
        if (m_wideTempRefp && nodep->isWide()) {
            UASSERT_OBJ(m_wideTempRefp, nodep, "Wide Constant w/ no temp");
            emitConstantW(nodep, m_wideTempRefp);
            m_wideTempRefp = nullptr;  // We used it, fail if set it a second time
        } else {
            emitConstant(nodep);
        }
    }
    void visit(AstNodeCons* nodep) override { emitValCons(nodep); }
    void visit(AstThisRef* nodep) override {
        putnbs(nodep, nodep->dtypep()->cType("", false, false));
        puts("{");
        puts(VSelfPointerText::replaceThis(m_useSelfForThis, "this"));
        puts("}");
    }
    void visit(AstNodeSel* nodep) override {
        if (!VN_IS(nodep, ArraySel) && !VN_IS(nodep, WordSel)) {
            visit(static_cast<AstNodeBiop*>(nodep));
            return;
        }
        // ArraySel or WordSel
        iterateRefFrom(nodep->fromp(), m_refCopySelp);
        // Special case constant index for readability
        if (AstConst* const idxp = VN_CAST(nodep->bitp(), Const)) {
            puts("[" + std::to_string(idxp->toUInt()) + "U]");
            return;
        }
        VL_RESTORER(m_refCopySelp);
        m_refCopySelp = nullptr;
        putbs("[");
        iterateAndNextConstNull(nodep->bitp());
        puts("]");
    }

    //
    void visit(AstExecGraph* nodep) override {
        // The location of the AstExecGraph within the containing AstCFunc is where we want to
        // invoke the graph and wait for it to complete. The run-time library does just that.
        putns(nodep, "vl_invokeExecGraph(" + EmitCUtil::execGraphName(nodep) + ", vlSelf, ");
        iterateConst(nodep->triggerp());
        puts(".data());\n");
        // Handle the messages of its mtasks now, in parallel or not, before code that runs later
        // in the eval. A hierarchical block hands them to the mtask of its parent instead.
        if (!v3Global.opt.hierChild()) puts("Verilated::endOfEval(vlSymsp->__Vm_evalMsgQp);\n");
    }

    // Default
    void visit(AstNode* nodep) override {  // LCOV_EXCL_START
        putns(nodep, "\n???? // "s + nodep->prettyTypeNameQ() + "\n");
        iterateChildrenConst(nodep);
        if (!v3Global.opt.lintOnly()) {  // An internal problem, so suppress
            nodep->v3fatalSrc("Unknown node type reached emitter: " << nodep->prettyTypeNameQ());
        }
    }  // LCOV_EXCL_STOP

protected:
    EmitCFunc() = default;
    ~EmitCFunc() override = default;
};

#endif  // guard
